#include "raidbars.h"
#include "citadel_services.h"
#include "raid_snapshot.h"

#include <algorithm>
#include <array>
#include <charconv>
#include <chrono>
#include <cctype>
#include <cstring>
#include <fstream>
#include <limits>
#include <sstream>
#include <tuple>
#include <utility>

namespace bastion::raidbars {
namespace {
constexpr std::array<const char*, 16> classes{"WAR","CLR","PAL","RNG","SHD","DRU","MNK","BRD","ROG","SHM","NEC","WIZ","MAG","ENC","BST","BER"};
constexpr std::array<const char*,3> manager_action_ids{"bastion.manager.list","bastion.manager.grant","bastion.manager.revoke"};
constexpr std::size_t max_presentation_bytes = 4096;
constexpr std::int64_t max_presentation_revision = std::numeric_limits<std::int64_t>::max() >> 4;
constexpr auto presentation_filename = "raidbars-layout.cfg";
std::int64_t next_revision(std::int64_t previous) {
    // A Lua presentation can survive a DLL reload in the same folder.
    const auto now = std::chrono::duration_cast<std::chrono::microseconds>(
        std::chrono::steady_clock::now().time_since_epoch()).count();
    return std::min(max_presentation_revision, std::max<std::int64_t>(previous + 1, now));
}
bool valid_presentation(std::string_view text) {
    if (text.empty()) return true;
    if (text.size() > max_presentation_bytes || !(text == "RP1" || text.starts_with("RP1|"))) return false;
    return std::all_of(text.begin(), text.end(), [](unsigned char c) {
        return (c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
            std::string_view(" |=,:#-_.+").find(static_cast<char>(c)) != std::string_view::npos;
    });
}
std::filesystem::path presentation_io_path(std::filesystem::path path, std::error_code& error) {
#ifdef _WIN32
    // The layout and its recovery siblings can exceed MAX_PATH.
    if (!path.is_absolute()) path = std::filesystem::absolute(path, error);
    if (error) return {};
    path = path.lexically_normal().make_preferred();
    const auto& native = path.native();
    if (!native.starts_with(L"\\\\?\\") && !native.starts_with(L"\\\\.\\")) {
        path = native.starts_with(L"\\\\") ? L"\\\\?\\UNC\\" + native.substr(2) : L"\\\\?\\" + native;
    }
#else
    error.clear();
#endif
    return path;
}
std::string read_presentation(const std::filesystem::path& file) {
    std::error_code error;
    auto path = presentation_io_path(file, error);
    if (error) return {};
    std::ifstream input(path, std::ios::binary);
    if (!input) {
        path += ".previous";
        input.open(path, std::ios::binary);
    }
    std::array<char, max_presentation_bytes + 1> bytes{};
    input.read(bytes.data(), static_cast<std::streamsize>(bytes.size()));
    if (input.bad()) return {};
    const std::string_view text(bytes.data(), static_cast<std::size_t>(input.gcount()));
    return valid_presentation(text) ? std::string(text) : std::string();
}
constexpr auto settings_filename = "raidbars.cfg";
constexpr auto rollback_filename = "raidbars.apply-pending";
constexpr std::size_t max_settings_bytes = 8192;

bool parse_settings(std::string_view text, Settings& next, bool stored) {
    if (text.size() > max_settings_bytes || text.find('\0') != text.npos) return false;
    std::vector<std::string_view> seen;
    while (!text.empty()) {
        const auto end = text.find('\n');
        auto line = text.substr(0, end);
        text = end == text.npos ? std::string_view{} : text.substr(end + 1);
        if (line.ends_with('\r')) line.remove_suffix(1);
        if (line.empty()) continue;
        const auto at = line.find('=');
        if (!at || at == line.npos) return false;
        const auto key = line.substr(0, at), value = line.substr(at + 1);
        if (stored && key != "priority" && !next.values.contains(key)) continue;
        if (std::find(seen.begin(), seen.end(), key) != seen.end()) return false;
        seen.push_back(key);
        if (key == "priority") {
            if (!next.set_priority(value)) return false;
        } else {
            int number = 0;
            const auto parsed = std::from_chars(value.data(), value.data() + value.size(), number);
            if (parsed.ec != std::errc{} || parsed.ptr != value.data() + value.size() || !next.set(key, number))
                return false;
        }
    }
    // Management is a session-only mode, including on profiles saved by older builds.
    if (stored) next.set("manage", 0);
    return !stored || !seen.empty();
}

std::optional<Settings> read_settings(const std::filesystem::path& file) {
    std::ifstream input(file, std::ios::binary);
    if (!input) return {};
    std::array<char, max_settings_bytes + 1> bytes{};
    input.read(bytes.data(), static_cast<std::streamsize>(bytes.size()));
    Settings next;
    if (input.bad() || !parse_settings({bytes.data(), static_cast<std::size_t>(input.gcount())}, next, true))
        return {};
    return next;
}

std::string encode_settings(const Settings& settings) {
    std::ostringstream text;
    for (const auto& [key, value] : settings.values) text << key << '=' << value << '\n';
    text << "priority=" << settings.priority_text() << '\n';
    return text.str();
}

// A marker exists only while both targets are being replaced. Keep the backups
// intact until it is gone, so even an interrupted rollback can be retried.
bool recover_pair(const std::filesystem::path& directory) {
    std::error_code ec;
    const auto marker = directory / rollback_filename;
    if (!std::filesystem::exists(marker, ec)) return !ec;
    if (!std::filesystem::is_regular_file(marker, ec)) return false;
    std::ifstream journal(marker, std::ios::binary);
    std::array<char, 4> record{};
    if (!journal.read(record.data(), record.size()) || record[0]!='R' || record[1]!='1' ||
        (record[2]!='0' && record[2]!='1') || (record[3]!='0' && record[3]!='1')) return false;
    journal.close();
    std::size_t at = 2;
    for (const auto* name : {settings_filename, presentation_filename}) {
        const auto target = directory / name;
        auto backup = target;
        backup += ".previous";
        if (record[at++] == '1') {
            if (!std::filesystem::copy_file(backup, target, std::filesystem::copy_options::overwrite_existing, ec))
                return false;
        } else if (std::filesystem::exists(target, ec)) {
            if (!std::filesystem::is_regular_file(target, ec)) return false;
            std::filesystem::remove(target, ec);
        }
        if (ec) return false;
    }
    return std::filesystem::remove(marker, ec);
}

std::string_view save_files(const std::filesystem::path& directory, const Settings* settings,
                            std::optional<std::string_view> layout) {
    std::error_code ec;
    std::filesystem::create_directories(directory, ec);
    if (ec || !recover_pair(directory)) return "Raid settings could not be recovered in the character directory.";
    const bool paired = settings && layout;
    const auto marker = directory / rollback_filename;
    const auto encoded = settings ? encode_settings(*settings) : std::string{};
    struct Replacement {
        std::filesystem::path target, staged, backup;
        std::string_view value;
    };
    std::vector<Replacement> changes;
    const auto add = [&](const char* name, std::string_view value) {
        const auto target = directory / name;
        auto staged = target, backup = target;
        staged += ".pending." + std::to_string(services::token());
        backup += ".previous";
        changes.push_back({target, staged, backup, value});
    };
    if (settings) add(settings_filename, encoded);
    if (layout) add(presentation_filename, *layout);
    const auto fail = [&](std::string_view reason) {
        std::error_code ignored;
        for (const auto& item : changes) std::filesystem::remove(item.staged, ignored);
        return reason;
    };
    std::string history = "R1";
    for (const auto& item : changes) {
        std::ofstream staged(item.staged, std::ios::binary | std::ios::trunc);
        staged.write(item.value.data(), static_cast<std::streamsize>(item.value.size()));
        staged.close();
        if (!staged) return fail("Raid settings could not be written.");
        const bool existing = std::filesystem::exists(item.target, ec);
        if (ec || (existing && !std::filesystem::is_regular_file(item.target, ec)))
            return fail("The previous raid settings could not be read.");
        const bool backup_exists = std::filesystem::exists(item.backup, ec);
        history += existing || backup_exists ? '1' : '0';
        if (backup_exists && !std::filesystem::is_regular_file(item.backup, ec))
            return fail("The raid settings backup is unavailable.");
        if (ec || (existing && !std::filesystem::copy_file(item.target, item.backup,
                std::filesystem::copy_options::overwrite_existing, ec)))
            return fail("The previous raid settings could not be preserved.");
    }
    if (paired) {
        std::ofstream journal(marker, std::ios::binary);
        journal << history;
        journal.close();
        if (!journal) {
            std::filesystem::remove(marker, ec);
            return fail("The raid settings transaction could not be started.");
        }
    }
    for (const auto& item : changes) {
        std::filesystem::rename(item.staged, item.target, ec);
        if (ec) break;
    }
    if (!ec && paired) std::filesystem::remove(marker, ec);
    if (ec) {
        if (paired && !recover_pair(directory)) return fail("Raid settings recovery is pending. Check the character directory.");
        return fail("The previous raid settings were retained.");
    }
    for (const auto& item : changes) std::filesystem::remove(item.backup, ec);
    return {};
}

std::string bounded(const char* text, std::size_t maximum) {
    if (!text) return {};
    std::size_t n = 0; while (n < maximum && text[n]) ++n;
    return {text, n};
}
template<std::size_t N> std::string bounded(const char (&text)[N]) { return bounded(text, N); }
std::optional<std::uint64_t> token(std::string_view text) {
    if (text.empty() || text.size() > 20 || (text.size() > 1 && text.front() == '0')) return {};
    std::uint64_t value = 0;
    const auto parsed = std::from_chars(text.data(), text.data() + text.size(), value);
    return parsed.ec == std::errc{} && parsed.ptr == text.data() + text.size() && value ? std::optional(value) : std::nullopt;
}
bool character_name(std::string_view name) {
    return !name.empty() && name.size() < 64 && std::all_of(name.begin(), name.end(), [](char c) {
        return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z');
    });
}
using raid::same_name;
bool raid_spawn(const PluginHostApi* host, std::uint32_t id, HailstoneSpawn& spawn) {
    spawn = {};
    spawn.size = sizeof(spawn);
    return id && HAILSTONE_HOST_HAS(host, get_spawn) &&
           host->get_spawn(host->host, id, &spawn) &&
           spawn.size >= offsetof(HailstoneSpawn, incarnation) + sizeof(spawn.incarnation) &&
           spawn.id == id && spawn.incarnation && !spawn.is_corpse;
}
void set_vitals(Row& row, const HailstoneSpawn& spawn) {
    if (spawn.size >= offsetof(HailstoneSpawn, observation_flags) + sizeof(spawn.observation_flags)) {
        row.health = {(spawn.observation_flags & HAILSTONE_SPAWN_HP_KNOWN) != 0 &&
                      spawn.hp_percent <= 100, spawn.hp_percent};
    }
    if (spawn.size >= offsetof(HailstoneSpawn, mana_percent) + sizeof(spawn.mana_percent)) {
        row.mana = {(spawn.observation_flags & HAILSTONE_SPAWN_MANA_KNOWN) != 0 &&
                    spawn.mana_percent <= 100, spawn.mana_percent};
    }
    if (spawn.size >= offsetof(HailstoneSpawn, endurance_percent) + sizeof(spawn.endurance_percent)) {
        row.endurance = {(spawn.observation_flags & HAILSTONE_SPAWN_ENDURANCE_KNOWN) != 0 &&
                         spawn.endurance_percent <= 100, spawn.endurance_percent};
    }
}
bool manager_commands_available(const PluginHostApi* host) {
    // The callback stays installed when server permissions change. /say is held to live CHAT caps.
    return HAILSTONE_HOST_HAS(host,do_command) && HAILSTONE_HOST_HAS(host,caps) &&
           (host->caps(host->host)&HAILSTONE_CAP_CHAT)!=0;
}
void number(const PluginHostApi& api, HailstoneOut* out, std::int64_t value) {
    HailstoneValue v{}; v.kind = HAILSTONE_INT; v.i = value; api.out_value(api.host, out, &v);
}
void integer(const PluginHostApi& api, HailstoneOut* out, const char* key, std::int64_t value) {
    api.out_key(api.host, out, key); number(api, out, value);
}
void string_value(const PluginHostApi& api, HailstoneOut* out, const std::string& text) {
    HailstoneValue v{}; v.kind = HAILSTONE_STRING; v.s = text.c_str(); api.out_value(api.host, out, &v);
}
void string(const PluginHostApi& api, HailstoneOut* out, const char* key, const std::string& text) {
    api.out_key(api.host, out, key); string_value(api, out, text);
}
bool same_row_structure(const std::vector<Row>& before, const std::vector<Row>& after) {
    const auto fields = [](const Row& row) {
        return std::tie(row.name, row.group, row.class_id, row.level, row.flags, row.spawn_id,
            row.owner_id, row.incarnation, row.pet, row.self);
    };
    return std::equal(before.begin(), before.end(), after.begin(), after.end(), [&](const Row& a, const Row& b) {
        return fields(a) == fields(b) && same_row_structure(a.pets, b.pets);
    });
}
std::uint32_t packed_vitals(const Row& row) {
    const auto pack = [](Vital vital) { return vital.known ? vital.percent : 127u; };
    return pack(row.health) | (pack(row.mana) << 7) | (pack(row.endurance) << 14);
}
void vital_changes(const PluginHostApi& api, HailstoneOut* out, const std::vector<Row>& before,
                   const std::vector<Row>& after, std::int64_t& index) {
    for (std::size_t i = 0; i < after.size(); ++i) {
        ++index;
        const auto packed = packed_vitals(after[i]);
        if (packed != packed_vitals(before[i])) {
            number(api, out, index);
            number(api, out, packed);
        }
        vital_changes(api, out, before[i].pets, after[i].pets, index);
    }
}
void row_table(const PluginHostApi& h, HailstoneOut* out, const Row& row) {
    h.out_begin_table(h.host, out);
    string(h,out,"name",row.name); integer(h,out,"group",row.group); integer(h,out,"class_id",row.class_id);
    integer(h,out,"level",row.level);integer(h,out,"flags",row.flags);integer(h,out,"spawn_id",row.spawn_id);
    string(h,out,"incarnation",std::to_string(row.incarnation));integer(h,out,"pet",row.pet);
    integer(h,out,"health_known",row.health.known);integer(h,out,"health",row.health.percent);
    integer(h,out,"mana_known",row.mana.known);integer(h,out,"mana",row.mana.percent);
    integer(h,out,"endurance_known",row.endurance.known);integer(h,out,"endurance",row.endurance.percent);
    integer(h,out,"self",row.self);
    h.out_key(h.host,out,"pets");h.out_begin_array(h.host,out);
    for (const auto& pet : row.pets) row_table(h,out,pet);
    h.out_end(h.host,out);h.out_end(h.host,out);
}
} // namespace

const std::vector<Setting>& settings_definitions() {
    static const std::vector<Setting> values{
        {"enabled",0,1,0},{"hide_group",0,1,0},{"edit",0,1,0},{"clickable",0,1,1},{"clickthrough",0,1,0},
        {"show_all",0,1,1},{"group_sort",0,1,1},{"show_pets",0,1,0},{"combine_pets",0,1,1},
        {"debug",0,1,0},{"background",0,100,80},{"threshold",0,100,100},
        {"bar_width",0,500,150},{"bar_height",0,80,28},{"pet_width",0,500,0},{"pet_height",0,50,12},
        {"left",0,16384,24},{"top",0,16384,160},{"rows",1,72,12},{"columns",1,72,6},
        {"always",0,65535,0},{"never",0,65535,0},{"filter",0,65535,0},{"mana",0,1,0},
        {"endurance",0,1,0},{"manage",0,1,0},{"filter_groups",0,1,0},{"class_colors",0,1,1},
        {"show_self",0,1,1},{"show_empty",0,1,1},{"right",0,16384,0},{"bottom",0,16384,0}
    };
    return values;
}
Settings::Settings() { for (const auto& def : settings_definitions()) values.emplace(def.key,def.initial); }
int Settings::get(std::string_view key) const { const auto found=values.find(key);return found==values.end()?0:found->second; }
bool Settings::set(std::string_view key,int value) {
    const auto found=std::find_if(settings_definitions().begin(),settings_definitions().end(),[&](const Setting& d){return key==d.key;});
    if(found==settings_definitions().end()||value<found->minimum||value>found->maximum)return false;
    values[std::string(key)]=value;return true;
}
bool Settings::set_priority(std::string_view names) {
    if(names.size()>128)return false;
    std::vector<std::uint32_t> next;std::istringstream input{std::string(names)};std::string word;
    while(input>>word){
        for(char& c:word)c=static_cast<char>(std::toupper(static_cast<unsigned char>(c)));
        const auto found=std::find(classes.begin(),classes.end(),word);
        if(found==classes.end())return false;
        const auto id=static_cast<std::uint32_t>(found-classes.begin()+1);
        if(std::find(next.begin(),next.end(),id)==next.end())next.push_back(id);
    }
    priority=std::move(next);return true;
}
std::string Settings::priority_text()const{
    std::string result;for(auto id:priority){if(!result.empty())result+=' ';result+=classes[id-1];}return result;
}
namespace {
bool visible(const Row& row,const Settings& config) {
    if (row.self && (!config.get("show_self") || !config.get("group_sort"))) return false;
    // Citadel's group view is a complete roster; class rules are optional there.
    if (config.get("group_sort") && !config.get("filter_groups")) return true;
    const auto bit=row.class_id>=1 && row.class_id<=16 ? 1u<<(row.class_id-1) : 0u;
    if (static_cast<unsigned>(config.get("never")) & bit) return false;
    if (config.get("show_all") || (static_cast<unsigned>(config.get("always")) & bit)) return true;
    const auto threshold=(static_cast<unsigned>(config.get("filter")) & bit) ? config.get("threshold") : 99;
    return row.health.known && row.health.percent<static_cast<unsigned>(threshold);
}

void sort_indices(std::vector<std::size_t>& order,const std::vector<Row>& rows,const Settings& config) {
    constexpr std::array<std::uint32_t,16> defaults{1,3,5,14,12,7,4,9,15,8,2,10,6,13,11,16};
    std::array<std::size_t,17> ranks{};
    ranks[0]=defaults.size()+config.priority.size();
    for (std::size_t i=0;i<defaults.size();++i) ranks[defaults[i]]=config.priority.size()+i;
    for (std::size_t i=0;i<config.priority.size();++i)
        if (config.priority[i]<ranks.size()) ranks[config.priority[i]]=i;
    const auto rank=[&](std::uint32_t id){return ranks[id<ranks.size() ? id : 0];};
    const bool grouped=config.get("group_sort")!=0;
    order.resize(rows.size());
    for (std::size_t i=0;i<rows.size();++i) order[i]=i;
    std::stable_sort(order.begin(),order.end(),[&](auto left,auto right){
        const auto& a=rows[left];
        const auto& b=rows[right];
        if (grouped && a.group!=b.group) return (a.group?a.group:13)<(b.group?b.group:13);
        if (grouped && ((a.flags&HS_BULK_RAID_GROUP_LEADER)!=0)!=((b.flags&HS_BULK_RAID_GROUP_LEADER)!=0))
            return (a.flags&HS_BULK_RAID_GROUP_LEADER)!=0;
        if (rank(a.class_id)!=rank(b.class_id)) return rank(a.class_id)<rank(b.class_id);
        return a.name<b.name;
    });
}

void filter_rows(std::vector<Row>& out,const std::vector<Row>& rows,
                 const std::vector<std::size_t>& order,const Settings& config) {
    const bool separate=config.get("show_pets") && !config.get("combine_pets");
    std::size_t used=0;
    const auto append=[&](const Row& value) {
        if (used==out.size()) out.emplace_back();
        out[used++]=value;
    };
    for (const auto index : order) {
        const auto& row=rows[index];
        if (!visible(row,config)) continue;
        append(row);
        if (separate) {
            out[used-1].pets.clear();
            for (const auto& pet : row.pets) append(pet);
        }
    }
    out.resize(used);
}
}

std::vector<Row> visible_rows(std::vector<Row> rows,const Settings& config){
    std::vector<std::size_t> order;
    sort_indices(order,rows,config);
    std::vector<Row> result;
    filter_rows(result,rows,order,config);
    return result;
}
void Adapter::set_host(const PluginHostApi* api){shutdown();host_=api;}
void Adapter::initialize(){
    if(initialized_||!HAILSTONE_HOST_HAS(host_,add_ui_function))return;
    initialized_=host_->add_ui_function(host_->host,"raidbars",callback,this)!=0;
    stock_function_=host_->add_ui_function(host_->host,"raid_manager_action",stock_callback,this)!=0;
    flags_function_=host_->add_ui_function(host_->host,"raidbar_flags",flags_callback,this)!=0;
}
void Adapter::shutdown(){
    directory_cache_.reset();
    if(HAILSTONE_HOST_HAS(host_,remove_ui_function)){
        if(initialized_)host_->remove_ui_function(host_->host,"raidbars");
        if(stock_function_)host_->remove_ui_function(host_->host,"raid_manager_action");
        if(flags_function_)host_->remove_ui_function(host_->host,"raidbar_flags");
    }
    initialized_=stock_function_=flags_function_=false;clear_roster();
    display_.reset();
    file_.clear();presentation_.clear();
}
void Adapter::peer(bool selected) {
    directory_cache_.reset(); clear_roster(); display_.reset(); selected_=selected;
    finish_management();
    if (!selected) {
        in_zone_=false; file_.clear(); presentation_.clear(); preferences_=Settings{}; settings_=preferences_;
    }
}
void Adapter::game_state(int state) {
    directory_cache_.reset();
    in_zone_=state==GAMESTATE_INGAME;
    if (!in_zone_) {
        finish_management(); file_.clear(); presentation_.clear(); clear_roster(); display_.reset();
    }
}
void Adapter::begin_zone() {
    directory_cache_.reset(); in_zone_=false; finish_management(); clear_roster(); display_.reset();
}
void Adapter::finish_management() {
    if (!settings_.get("manage")) return;
    settings_=preferences_;
    manager_review_.reset();
    order_.clear();
    display_.reset();
}
void Adapter::load_settings() {
    const auto directory=directory_cache_.get(host_);
    const auto file=directory/settings_filename;
    if (!directory.empty() && file==file_) return;
    clear_roster();
    file_.clear();
    preferences_=Settings{};
    settings_=preferences_;
    presentation_.clear();
    error_.clear();
    std::error_code ec;
    if (directory.empty()) { error_="Character settings directory is unavailable."; return; }
    const auto io_directory=presentation_io_path(directory,ec);
    if (ec || !recover_pair(io_directory)) {
        error_="Raid settings could not be recovered. Check the character settings directory.";
        return;
    }
    file_=file;
    presentation_=read_presentation(io_directory/presentation_filename);
    presentation_revision_=next_revision(presentation_revision_);
    const auto primary=io_directory/settings_filename;
    auto backup=primary;
    backup+=".previous";
    auto stored=read_settings(primary);
    if (!stored) {
        stored=read_settings(backup);
        if (stored) {
            // Repair before a later save can replace this last good backup.
            std::filesystem::copy_file(backup,primary,std::filesystem::copy_options::overwrite_existing,ec);
            if (ec) {
                file_.clear();
                error_="Raid settings restored from backup but the original file could not be repaired.";
            }
        } else if (std::filesystem::exists(primary,ec) || ec) {
            error_="Raid settings could not be read. Defaults are active.";
        }
    }
    if (stored) {
        preferences_=std::move(*stored);
        settings_=preferences_;
    }
}
Settings Adapter::editable_settings() const {
    auto next=preferences_;
    next.set("manage",settings_.get("manage"));
    return next;
}
bool Adapter::commit(Settings next, std::optional<std::string_view> layout) {
    if (file_.empty()) { error_="Character settings are unavailable."; return false; }
    const bool manage=next.get("manage")!=0;
    next.set("manage",0);
    if (next.get("edit") && !preferences_.get("edit")) next.set("enabled",1);
    const bool changed=next!=preferences_;
    if (changed || layout) {
        std::error_code ec;
        const auto directory=presentation_io_path(file_.parent_path(),ec);
        if (ec) { error_="Character settings directory is unavailable."; return false; }
        error_=save_files(directory,changed ? &next : nullptr,layout);
        if (!error_.empty()) return false;
        if (layout) presentation_=*layout;
        preferences_=std::move(next);
        presentation_revision_=next_revision(presentation_revision_);
    }
    error_.clear();
    if (!changed && manage==bool(settings_.get("manage"))) return true;
    settings_=preferences_;
    if (manage) {
        for (const auto* name : {"manage","enabled","group_sort","show_all","clickable"})
            settings_.set(name,1);
        settings_.set("filter_groups",0);
        settings_.set("clickthrough",0);
    } else manager_review_.reset();
    order_.clear();
    invalidate_pets();
    display_.reset();
    return true;
}
void Adapter::clear_roster() {
    roster_state_ = {};
    roster_locked_ = false;
    local_leader_=false;
    local_group_=0;
    group_counts_.fill(0);
    roster_members_.clear();
    order_.clear();
    owners_.clear();
    invalidate_pets();
    manager_review_.reset();
    stock_manager_review_.reset();
}
void Adapter::observe_pets(bool force) {
    // The bulk roster identifies a single primary pet. Other owned actors
    // have no ownership revision, so reconcile additions on events and a
    // bounded interval. Every displayed identity is resolved on every read.
    const auto now=HAILSTONE_HOST_HAS(host_,monotonic_ms) ? host_->monotonic_ms(host_->host) :
        static_cast<std::uint64_t>(std::chrono::duration_cast<std::chrono::milliseconds>(
            std::chrono::steady_clock::now().time_since_epoch()).count());
    const auto eligible=[](const HailstoneSpawn& s) {
        return s.owner_id && s.incarnation && s.is_npc && !s.is_corpse && !s.is_mercenary && !s.rider_id;
    };
    if (force || pets_dirty_ || now<last_pet_scan_ || now-last_pet_scan_>=500) {
        last_pet_scan_=now;
        pets_dirty_=false;
        owners_.clear();
        for (std::size_t i=0;i<observed_.size();++i) {
            if (!observed_[i].spawn_id) continue;
            auto& owner=owners_[observed_[i].spawn_id];
            owner.index=i;
            owner.ids[0]=snapshot_.members[i].petSpawnID;
        }
        if (HAILSTONE_HOST_HAS(host_,next_spawn) && !owners_.empty()) {
            std::uint32_t after=0;
            for (unsigned work=0;work<4096;++work) {
                HailstoneSpawn spawn{};spawn.size=sizeof(spawn);
                if (!host_->next_spawn(host_->host,after,&spawn) ||
                    spawn.size<offsetof(HailstoneSpawn,incarnation)+sizeof(spawn.incarnation) || spawn.id<=after) break;
                after=spawn.id;
                if (!eligible(spawn)) continue;
                const auto found=owners_.find(spawn.owner_id);
                if (found==owners_.end()) continue;
                auto& ids=found->second.ids;
                if (ids[0]==spawn.id) continue;
                const auto free=std::find(ids.begin(),ids.end(),0u);
                if (free!=ids.end()) *free=spawn.id;
            }
        }
    }
    for (const auto& [owner_id,entry] : owners_) {
        auto& owner=observed_[entry.index];
        for (const auto id : entry.ids) {
            if (!id) continue;
            HailstoneSpawn spawn{};
            if (!raid_spawn(host_,id,spawn) || spawn.owner_id!=owner_id || !eligible(spawn)) {
                // The local pet window can retain its focused ID after
                // despawn. A full scan cannot fix that stale hint. Recheck
                // it directly while normal events and expiry find additions.
                if (id!=snapshot_.members[entry.index].petSpawnID) invalidate_pets();
                continue;
            }
            Row pet;pet.name=bounded(spawn.name);pet.group=owner.group;pet.class_id=owner.class_id;pet.owner_id=owner_id;
            pet.spawn_id=spawn.id;pet.incarnation=spawn.incarnation;pet.pet=true;set_vitals(pet,spawn);
            owner.pets.push_back(std::move(pet));
        }
    }
}
bool Adapter::sample(RosterState& roster,std::vector<Row>& rows,bool refresh_pets) {
    const auto unavailable = [&] {
        rows.clear(); clear_roster();
        return false;
    };
    roster = {};
    HailstonePlayer player{};
    if (!in_zone_ || !HAILSTONE_HOST_HAS(host_,get_raid_data_bulk) || !observe_player(player)) return unavailable();
    load_settings();
    if (!raid::read_into(host_,snapshot_)) return unavailable();
    if (!snapshot_.header.active) {
        rows.clear(); clear_roster(); finish_management();
        return true;
    }
    HailstoneSpawn player_spawn{};
    if (!raid_spawn(host_, player.spawn_id, player_spawn) || player_spawn.is_npc) return unavailable();

    local_leader_ = false;
    local_group_ = 0;
    group_counts_.fill(0);
    auto& members=members_scratch_;
    members.resize(snapshot_.members.size());
    observed_.resize(members.size());
    for (std::size_t i=0;i<members.size();++i) {
        const auto& member=snapshot_.members[i];
        auto& row=observed_[i];
        row.pets.clear();
        row.spawn_id=0;row.incarnation=0;
        row.health={};row.mana={};row.endurance={};
        row.name = bounded(member.name);
        row.group = static_cast<std::uint32_t>(member.group + 1);
        row.class_id = member.classID>0 ? static_cast<std::uint32_t>(member.classID) : 0;
        row.level = member.level>0 ? static_cast<std::uint32_t>(member.level) : 0;
        row.flags = member.flags;
        row.self = (member.flags & HS_BULK_RAID_ME) != 0 || member.spawnID == player.spawn_id;
        if (row.self) local_group_ = row.group;
        local_leader_ |= row.self && (member.flags & HS_BULK_RAID_LEADER) != 0;
        ++group_counts_[row.group];

        HailstoneSpawn spawn = player_spawn;
        const bool observed = member.spawnID == player_spawn.id || raid_spawn(host_, member.spawnID, spawn);
        if (observed && !spawn.is_npc && same_name(bounded(spawn.name), row.name)) {
            row.spawn_id = member.spawnID;
            row.incarnation = spawn.incarnation;
            set_vitals(row, spawn);
            // Local pools come from the player profile. A remote zero in
            // the bulk snapshot alone cannot establish a known observation.
            if (row.self && spawn.id==player.spawn_id) {
                const auto prefer=[](Vital& value, std::int32_t percent) {
                    if (percent>=0 && percent<=100) value={true,static_cast<std::uint32_t>(percent)};
                };
                prefer(row.health,member.pctHPs);
                prefer(row.mana,member.pctMana);
                prefer(row.endurance,member.pctEndurance);
            }
        }
        members[i]={row.name,row.self,row.group,row.class_id,row.level,row.flags,row.spawn_id,row.incarnation};
        if (row.spawn_id && member.petSpawnID) {
            const auto it=owners_.find(row.spawn_id);
            if (it==owners_.end() || it->second.ids[0]!=member.petSpawnID) invalidate_pets();
        }
    }
    const bool locked = snapshot_.header.locked != 0;
    if (!roster_state_.revision || roster_state_.owner_incarnation != player_spawn.incarnation ||
        roster_locked_ != locked || roster_members_ != members) {
        roster_state_ = {services::token(), player_spawn.incarnation, members.size()};
        roster_locked_ = locked;
        roster_members_.swap(members);
        order_.clear();
        invalidate_pets();
    }
    if (!roster_state_.revision) return unavailable();
    roster = roster_state_;
    if (settings_.get("show_pets")) observe_pets(refresh_pets);
    if (order_.empty()) sort_indices(order_,observed_,settings_);
    filter_rows(rows,observed_,order_,settings_);
    return true;
}
bool Adapter::observe_player(HailstonePlayer& player) const {
    player.size=sizeof(player);
    return selected_ && HAILSTONE_HOST_HAS(host_,get_player) &&
        host_->get_player(host_->host,&player) && player.size>=offsetof(HailstonePlayer,in_zone)+sizeof(player.in_zone) &&
        player.in_zone && player.game_state==GAMESTATE_INGAME;
}
bool Adapter::select(const std::vector<Row>& rows,std::uint32_t id,std::uint64_t incarnation,
                     std::string_view intent,std::uint32_t pet_id,std::uint64_t pet_incarnation) {
    const auto match=[&](const Row& row){return row.spawn_id==id && row.incarnation==incarnation;};
    const Row* found=nullptr;
    for (const auto& row:rows) {
        if (match(row)) found=&row;
        for (const auto& pet:row.pets) if (match(pet)) found=&pet;
    }
    if (!found) return false;
    if (intent!="target" && !intent.empty() && intent!="cycle") return false;
    if (intent=="cycle" && (!settings_.get("combine_pets") || found->pet || found->pets.empty() ||
        found->pets.front().spawn_id!=pet_id || found->pets.front().incarnation!=pet_incarnation)) return false;
    HailstonePlayer player{};
    if (intent!="target" && settings_.get("combine_pets") && !found->pet && !found->pets.empty() &&
        observe_player(player) && player.target_id==id) {
        const auto& pet=found->pets.front();
        // Old UI packs omit the intent. When they have displayed a pet,
        // require that same actor before redirecting an owner click.
        if (intent.empty() && display_) {
            const auto old=std::find_if(display_->rows.begin(),display_->rows.end(),match);
            if (old==display_->rows.end() || old->pets.empty() || old->pets.front().spawn_id!=pet.spawn_id ||
                old->pets.front().incarnation!=pet.incarnation) return false;
        }
        id=pet.spawn_id;
        incarnation=pet.incarnation;
    }
    return host_->select_raid_member(host_->host,id,incarnation)!=0;
}
int Adapter::callback(void* self,const HailstoneArgs* args,HailstoneOut* out) noexcept {
    if (!self) return 0;
    auto &owner = *static_cast<Adapter*>(self);
    return services::guarded_ui(owner.host_, [&] { return owner.ui(args,out); });
}
int Adapter::flags_callback(void* self,const HailstoneArgs* args,HailstoneOut* out) noexcept {
    if (!self) return 0;
    auto& owner=*static_cast<Adapter*>(self);
    return services::guarded_ui(owner.host_, [&] {
        const auto* host=owner.host_;
        if (!HAILSTONE_HOST_HAS(host,out_value)) return 0;
        HailstonePlayer player{};
        const bool observing=owner.in_zone_ && owner.observe_player(player);
        const bool available=observing && HAILSTONE_HOST_HAS(host,get_raid_data_bulk);
        const bool in_raid=observing && player.in_raid;
        HailstoneValue open{};
        const bool panel=available && HAILSTONE_HOST_HAS(host,arg) && host->arg(host->host,args,0,&open) &&
            open.kind==HAILSTONE_BOOL && open.i!=0;
        if (available && (in_raid || panel)) owner.load_settings();
        if (!available || !in_raid) {
            if (owner.roster_state_.revision) owner.clear_roster();
            owner.finish_management();
        }
        const bool overlay=available && in_raid && owner.settings_.get("enabled");
        if (!overlay && !panel) owner.display_.reset();
        const auto revision = available && !owner.file_.empty() ? owner.presentation_revision_ : 0;
        const auto mask = (available ? 1 : 0) | (in_raid ? 2 : 0) |
            (overlay ? 4 : 0) |
            (available && in_raid && manager_commands_available(host) ? 8 : 0);
        number(*host,out,(revision << 4) | mask);
        return 1;
    });
}
int Adapter::stock_callback(void* self,const HailstoneArgs* args,HailstoneOut* out) noexcept {
    if(!self)return 0;
    auto& owner=*static_cast<Adapter*>(self);
    return services::guarded_ui(owner.host_,[&]{return owner.stock_action(args,out);});
}
void Adapter::retire_manager_reviews(const RosterState& roster,bool available){
    const auto stale=[&](const ManagerReview& review){
        return !available||!roster.count||!manager_commands_available(host_)||review.revision!=roster.revision||
            review.owner_incarnation!=roster.owner_incarnation||
            std::none_of(roster_members_.begin(),roster_members_.end(),[&](const ManagerMember& row){return row.name==review.name;});
    };
    if(manager_review_&&(!settings_.get("manage")||stale(*manager_review_)))manager_review_.reset();
    if(stock_manager_review_&&stale(*stock_manager_review_))stock_manager_review_.reset();
}
bool Adapter::manager_request(const RosterState& roster,bool available,std::optional<std::uint64_t> revision,
                             std::string_view verb,std::string_view target,bool stock,
                             std::string_view review_token,std::string& error){
    auto& pending=stock?stock_manager_review_:manager_review_;
    if(verb=="cancel"){
        if(!stock){pending.reset();return true;}
        if(pending&&pending->token==review_token&&same_name(pending->name,target)){pending.reset();return true;}
        error="This delegation review is no longer active.";return false;
    }
    if(!available||!roster.count||!revision||*revision!=roster.revision)
        error="The raid roster changed. Choose a current member and review the request again.";
    else if(!manager_commands_available(host_))error="Bastion raid manager requests require current chat permission.";
    else if(verb=="list"){
        // The server restricts List to the actual raid leader; its response is chat.
        host_->do_command(host_->host,"/say #raidmanager list");return true;
    }else if(!stock&&!settings_.get("manage"))error="Enable raid management before reviewing a delegation.";
    else{
        const auto member=std::find_if(roster_members_.begin(),roster_members_.end(),
            [&](const ManagerMember& row){return character_name(target)&&same_name(row.name,target);});
        const bool reviewing=verb=="review_add"||verb=="review_remove";
        const bool confirming=verb=="confirm_add"||verb=="confirm_remove";
        const auto requested=verb=="review_add"||verb=="confirm_add"?"add":"remove";
        if(member==roster_members_.end())error="Choose a current raid character with a valid name.";
        else if(reviewing){
            const auto id=stock?services::token():0;
            if(stock&&!id){error="A new delegation review could not be created.";return false;}
            pending=ManagerReview{roster.revision,roster.owner_incarnation,requested,member->name,stock?std::to_string(id):std::string{}};
            return true;
        }else if(confirming){
            const auto reviewed=std::exchange(pending,std::nullopt);
            if(reviewed&&reviewed->revision==roster.revision&&reviewed->owner_incarnation==roster.owner_incarnation&&
               reviewed->name==member->name&&reviewed->action==requested&&(!stock||reviewed->token==review_token)){
                // Delegates see a client leader alias. Real leader/member/bot checks remain server-authoritative.
                const auto command="/say #raidmanager "+reviewed->action+" "+member->name;
                host_->do_command(host_->host,command.c_str());return true;
            }
            error="Review this exact delegation before confirming it.";
        }else error="Unknown raid manager request.";
    }
    return false;
}
int Adapter::stock_action(const HailstoneArgs* args,HailstoneOut* out){
    services::Output result{host_,out};if(!result.valid())return 0;
    const auto window=services::argument(host_,args,0,32),id=services::argument(host_,args,1,64),
        phase=services::argument(host_,args,2,16),selection=services::argument(host_,args,3,64),
        review_token=services::argument(host_,args,4,128);
    RosterState roster{};const bool available=in_zone_&&sample(roster,rows_scratch_);
    retire_manager_reviews(roster,available);
    bool okay=false;std::string message;std::string returned_token;
    if(!selected_||!stock_function_||!window||*window!="RaidWindow"||!id||!phase||!selection||!review_token)
        message="Bastion raid manager actions are unavailable.";
    else{
        const bool list=*id==manager_action_ids[0],grant=*id==manager_action_ids[1],revoke=*id==manager_action_ids[2];
        std::string verb;
        if(list&&*phase=="invoke")verb="list";
        else if((grant||revoke)&&(*phase=="review"||*phase=="confirm"))verb=*phase+(grant?"_add":"_remove");
        else if((grant||revoke)&&*phase=="cancel")verb="cancel";
        if(verb.empty())message="Unknown raid manager action.";
        else{
            okay=manager_request(roster,available,roster.revision?std::optional(roster.revision):std::nullopt,
                                 verb,*selection,true,*review_token,message);
            if(okay){
                if(verb=="list")message="Manager list requested. Read the server reply in chat.";
                else if(verb=="cancel")message="Delegation review cancelled.";
                else if(*phase=="review"&&stock_manager_review_){
                    returned_token=stock_manager_review_->token;
                    message=(grant?"Grant raid management to ":"Revoke raid management from ")+stock_manager_review_->name+
                        "? Only the actual raid leader can do this. Bastion checks membership and excludes bots and the raid leader.";
                }else message="Request sent. Check server chat for confirmation.";
            }
        }
    }
    result.begin();integer(*host_,out,"ok",okay);string(*host_,out,"message",message);
    if(!returned_token.empty())string(*host_,out,"review_token",returned_token);
    result.end();return 1;
}
int Adapter::ui(const HailstoneArgs* args,HailstoneOut* out){
    if(!HAILSTONE_HOST_HAS(host_,out_end)||!HAILSTONE_HOST_HAS(host_,out_begin_array)||!HAILSTONE_HOST_HAS(host_,arg))return 0;
    const auto arg=[&](std::size_t at){HailstoneValue v{};host_->arg(host_->host,args,at,&v);return v;};
    const auto op=arg(0);if(op.kind!=HAILSTONE_STRING||!op.s)return 0;
    const auto operation=bounded(op.s,17);
    if (operation=="apply" || operation=="set" || operation=="presentation_set" || operation=="presentation") {
        HailstonePlayer player{};
        const bool scoped=in_zone_ && observe_player(player);
        if (scoped) load_settings();
        if (operation=="presentation") {
            const std::string empty;
            string_value(*host_,out,scoped ? presentation_ : empty);
            return 1;
        }
        std::string_view error;
        if (!scoped || file_.empty()) error="Enter the world before saving raid settings.";
        else {
            auto next=editable_settings();
            std::optional<std::string> layout;
            if (operation=="set") {
                const auto key=services::argument(host_,args,1,40);
                const auto value=arg(2);
                bool valid=false;
                if (key && *key=="priority") {
                    const auto priority=services::argument(host_,args,2,128);
                    valid=priority && next.set_priority(*priority);
                } else if (key && value.kind==HAILSTONE_INT && value.i>=0 && value.i<=std::numeric_limits<int>::max())
                    valid=next.set(*key,static_cast<int>(value.i));
                if (!valid) error="Invalid raid setting.";
            } else {
                const bool batch=operation=="apply";
                const auto expected=arg(batch?1:2);
                if (expected.kind!=HAILSTONE_INT || expected.i!=presentation_revision_)
                    error="The raid settings changed. Reopen Design before saving.";
                else {
                    if (batch) {
                        const auto fields=services::argument(host_,args,2,max_settings_bytes);
                        if (!fields || !parse_settings(*fields,next,false)) error="Invalid raid settings.";
                    }
                    if (!batch || arg(3).kind!=HAILSTONE_NIL) {
                        layout=services::argument(host_,args,batch?3:1,max_presentation_bytes);
                        if (!layout || !valid_presentation(*layout)) error="The raid presentation data is invalid.";
                    }
                }
            }
            if (error.empty() && !commit(std::move(next),layout)) error=error_;
        }
        host_->out_begin_table(host_->host,out);
        integer(*host_,out,"ok",error.empty());
        integer(*host_,out,"revision",scoped && !file_.empty() ? presentation_revision_ : 0);
        string(*host_,out,"error",std::string(error));
        host_->out_end(host_->host,out);
        return 1;
    }
    if(operation=="status"){
        HailstonePlayer player{};
        const bool available=HAILSTONE_HOST_HAS(host_,get_raid_data_bulk)&&observe_player(player);
        if(available)load_settings();
        if(!available||!player.in_raid){clear_roster();finish_management();}
        host_->out_begin_table(host_->host,out);
        integer(*host_,out,"available",available);integer(*host_,out,"in_zone",available&&in_zone_);
        integer(*host_,out,"in_raid",available&&player.in_raid);
        integer(*host_,out,"manager_supported",available&&manager_commands_available(host_));
        host_->out_key(host_->host,out,"settings");host_->out_begin_table(host_->host,out);
        integer(*host_,out,"enabled",settings_.get("enabled"));host_->out_end(host_->host,out);
        host_->out_end(host_->host,out);return 1;
    }
    RosterState roster{};auto& rows=rows_scratch_;
    const bool available=sample(roster,rows,operation=="select");
    const bool manager_supported=manager_commands_available(host_);
    retire_manager_reviews(roster,available);
    if(operation=="state"){
        const bool in_zone=in_zone_ && available;
        const bool manage_supported=HAILSTONE_HOST_HAS(host_,raid_action)||HAILSTONE_HOST_HAS(host_,do_command);
        const auto previous=arg(1);
        const bool current_revision=display_ && previous.kind==HAILSTONE_INT && previous.i==display_revision_;
        const bool metadata_changed=!display_ || display_->available!=available || display_->in_zone!=in_zone ||
            display_->roster_revision!=roster.revision || display_->manager_supported!=manager_supported ||
            display_->raid_count!=roster.count || display_->local_group!=local_group_ || display_->manage_supported!=manage_supported ||
            display_->can_manage!=local_leader_ || display_->error!=error_ || display_->settings!=settings_ ||
            display_->manager_review!=manager_review_;
        const bool rows_changed=!display_ || display_->rows!=rows;
        if (!metadata_changed && current_revision) {
            if (!rows_changed) {
                HailstoneValue unchanged{};
                unchanged.kind=HAILSTONE_BOOL;
                host_->out_value(host_->host,out,&unchanged);
                return 1;
            }
            const auto allow_delta=arg(2);
            if (allow_delta.kind==HAILSTONE_BOOL && allow_delta.i!=0 && same_row_structure(display_->rows,rows)) {
                display_revision_=next_revision(display_revision_);
                host_->out_begin_table(host_->host,out);
                integer(*host_,out,"display_revision",display_revision_);
                host_->out_key(host_->host,out,"vitals");host_->out_begin_array(host_->host,out);
                std::int64_t index=0;
                vital_changes(*host_,out,display_->rows,rows,index);
                host_->out_end(host_->host,out);host_->out_end(host_->host,out);
                display_->rows.swap(rows);
                return 1;
            }
        }
        if (metadata_changed || rows_changed) {
            display_revision_=next_revision(display_revision_);
            display_=DisplayState{error_,roster.revision,roster.count,local_group_,available,in_zone,manager_supported,
                manage_supported,local_leader_,settings_,manager_review_,std::move(rows)};
        }
        host_->out_begin_table(host_->host,out);integer(*host_,out,"available",available);string(*host_,out,"error",error_);
        integer(*host_,out,"display_revision",display_revision_);
        string(*host_,out,"roster_revision",std::to_string(roster.revision));
        integer(*host_,out,"in_zone",in_zone_&&available);
        integer(*host_,out,"in_raid",roster.count>0);
        integer(*host_,out,"raid_count",static_cast<std::int64_t>(roster.count));
        integer(*host_,out,"local_group",local_group_);
        integer(*host_,out,"manage_supported",manage_supported);
        integer(*host_,out,"can_manage",local_leader_);
        integer(*host_,out,"manager_supported",manager_supported);
        host_->out_key(host_->host,out,"roster_members");host_->out_begin_array(host_->host,out);
        if(available)for(const auto& row:roster_members_){
            host_->out_begin_table(host_->host,out);string(*host_,out,"name",row.name);integer(*host_,out,"self",row.self);host_->out_end(host_->host,out);
        }
        host_->out_end(host_->host,out);
        host_->out_key(host_->host,out,"manager_review");host_->out_begin_table(host_->host,out);
        integer(*host_,out,"active",manager_review_.has_value());
        if(manager_review_){
            string(*host_,out,"name",manager_review_->name);string(*host_,out,"action",manager_review_->action);
            string(*host_,out,"roster_revision",std::to_string(manager_review_->revision));
        }
        host_->out_end(host_->host,out);
        host_->out_key(host_->host,out,"group_counts");host_->out_begin_array(host_->host,out);
        for(const auto count:group_counts_)number(*host_,out,count);
        host_->out_end(host_->host,out);
        const auto emit_settings=[&](const char* name,const Settings& config){
            host_->out_key(host_->host,out,name);host_->out_begin_table(host_->host,out);
            for(const auto& [key,value]:config.values)integer(*host_,out,key.c_str(),value);
            string(*host_,out,"priority",config.priority_text());host_->out_end(host_->host,out);
        };
        emit_settings("settings",settings_);
        if(settings_.get("manage"))emit_settings("preferences",preferences_);
        host_->out_key(host_->host,out,"rows");host_->out_begin_array(host_->host,out);
        if(available)for(const auto& row:display_->rows)row_table(*host_,out,row);
        host_->out_end(host_->host,out);host_->out_end(host_->host,out);return 1;
    }
    bool okay=false;std::string request_error;
    if(available&&operation=="select"&&settings_.get("clickable")&&!settings_.get("clickthrough")&&HAILSTONE_HOST_HAS(host_,select_raid_member)){
        const auto rev=arg(1),id=arg(2),identity=arg(3);
        const auto expected=rev.kind==HAILSTONE_STRING&&rev.s?token(bounded(rev.s,21)):std::nullopt;
        const auto incarnation=identity.kind==HAILSTONE_STRING&&identity.s?token(bounded(identity.s,21)):std::nullopt;
        if(expected&&*expected==roster.revision&&incarnation&&id.kind==HAILSTONE_INT&&id.i>0&&id.i<=0xffffffffll){
            const auto intent=arg(4);
            const auto pet=arg(5);
            const auto identity_text=services::argument(host_,args,6,20);
            const auto pet_token=identity_text ? token(*identity_text).value_or(0) : 0;
            const auto pet_id=pet.kind==HAILSTONE_INT && pet.i>0 && pet.i<=0xffffffffll ? static_cast<std::uint32_t>(pet.i) : 0;
            if(intent.kind==HAILSTONE_NIL || (intent.kind==HAILSTONE_STRING && intent.s && intent.s[0]))
                okay=select(rows,static_cast<std::uint32_t>(id.i),*incarnation,
                            intent.kind==HAILSTONE_NIL ? "" : intent.s,pet_id,pet_token);
        }
    }else if(operation=="manager"){
        const auto rev=arg(1),action=arg(2),name=arg(3);
        const auto verb=action.kind==HAILSTONE_STRING&&action.s?bounded(action.s,20):std::string{};
        const auto expected=rev.kind==HAILSTONE_STRING&&rev.s?token(bounded(rev.s,21)):std::nullopt;
        const auto target=name.kind==HAILSTONE_STRING&&name.s?bounded(name.s,65):std::string{};
        okay=manager_request(roster,available,expected,verb,target,false,{},request_error);
    }else if(available&&operation=="action"&&settings_.get("manage")){
        const auto rev=arg(1),name=arg(2),action=arg(3),group=arg(4);
        const auto expected=rev.kind==HAILSTONE_STRING&&rev.s?token(bounded(rev.s,21)):std::nullopt;
        if(expected&&*expected==roster.revision&&name.kind==HAILSTONE_STRING&&name.s&&
           action.kind==HAILSTONE_INT&&(action.i==1||action.i==2)&&group.kind==HAILSTONE_INT&&group.i>=0&&group.i<=12){
            const auto member=bounded(name.s,65);
            const auto current=std::find_if(rows.begin(),rows.end(),[&](const Row& row){return !row.pet&&row.name==member;});
            const auto destination=static_cast<std::uint32_t>(group.i);
            const bool room=action.i!=1||destination==0||group_counts_[destination]<6||
                            (current!=rows.end()&&current->group==destination);
            if(member.size()<64&&current!=rows.end()&&room){
                if(action.i==HAILSTONE_RAID_MOVE&&HAILSTONE_HOST_HAS(host_,raid_action))
                    okay=host_->raid_action(host_->host,member.c_str(),HAILSTONE_RAID_MOVE,
                                            static_cast<std::int32_t>(destination)-1)!=0;
                // Bastion also authorizes delegated managers server-side (#raidmanager).
                // An explicit fallback preserves Citadel's requests without inventing a local permission bit.
                // Success here means requested, never server acceptance.
                if(!okay&&character_name(member)&&HAILSTONE_HOST_HAS(host_,do_command)){
                    const auto command=action.i==2?"/say #raidpromote "+member:
                                       "/say #raidmove "+member+" "+std::to_string(destination);
                    host_->do_command(host_->host,command.c_str());okay=true;
                }
            }
        }
    }
    host_->out_begin_table(host_->host,out);integer(*host_,out,"ok",okay);string(*host_,out,"error",okay?"":!request_error.empty()?request_error:error_.empty()?(operation=="action"?"Raid request refused. Check leadership, raid lock, group capacity and current membership.":"The roster, settings or selected actor changed."):error_);host_->out_end(host_->host,out);return 1;
}
bool Adapter::command(std::string_view args) {
    while(!args.empty()&&args.front()==' ')args.remove_prefix(1);
    while(!args.empty()&&args.back()==' ')args.remove_suffix(1);
    const auto say=[&](const std::string& message){if(HAILSTONE_HOST_HAS(host_,write_chat))host_->write_chat(host_->host,message.c_str(),0);};
    if(args.empty()||args=="help") {
        say("/raidbars on|off|toggle; edit|manage|groups|showall|pets|combine|clickable|clickthrough on|off|toggle");
        say("/raidbars position left top [right bottom]; grid rows columns; barwidth|barheight|petwidth|petheight|background|threshold value");
        say("/raidbars always|never|filter|priority <class codes>; status; set <setting> <integer>");
        return true;
    }
    HailstonePlayer player{};
    if(!in_zone_ || !observe_player(player)){say("Enter the world before using raid bar commands.");return false;}
    if(args=="status"){
        if(!player.in_raid){
            load_settings();
            finish_management();
            say(settings_.get("enabled")?"Raid bars on. You are not in a raid.":"Raid bars off. You are not in a raid.");
            return true;
        }
        RosterState roster{};auto& rows=rows_scratch_;
        if(!sample(roster,rows)){say("Raid roster unavailable.");return false;}
        const std::string status=settings_.get("enabled")?"Raid bars on":"Raid bars off";
        say(status+", "+std::to_string(roster.count)+" raid members, "+std::to_string(rows.size())+" rows before UI visibility rules.");
        return true;
    }
    if(args=="font"||args.starts_with("font ")){say("Raid bars use the active Hailstone UI font and scale.");return true;}
    load_settings();
    auto next=editable_settings();bool okay=false;
    const bool toggle_overlay=args=="on"||args=="off"||args=="toggle";
    if(toggle_overlay)okay=next.set("enabled",args=="toggle"?!next.get("enabled"):args=="on"?1:0);
    else if(args.starts_with("priority "))okay=next.set_priority(args.substr(9));
    else if(args.starts_with("set ")) {
        args.remove_prefix(4);const auto split=args.find(' ');
        if(split!=std::string_view::npos){const auto number=args.substr(split+1);int value=0;
            const auto parsed=std::from_chars(number.data(),number.data()+number.size(),value);
            if(parsed.ec==std::errc{}&&parsed.ptr==number.data()+number.size())okay=next.set(args.substr(0,split),value);}
    }else{
        std::istringstream input{std::string(args)};std::string key,value,extra;input>>key;
        const std::map<std::string,std::string,std::less<>> aliases{{"groups","group_sort"},{"showall","show_all"},{"pets","show_pets"},{"combine","combine_pets"},{"barwidth","bar_width"},{"barheight","bar_height"},{"petwidth","pet_width"},{"petheight","pet_height"}};
        if(const auto it=aliases.find(key);it!=aliases.end())key=it->second;
        if(key=="position"||key=="grid"){
            int a=0,b=0,c=0,d=0;
            if(input>>a>>b){
                if(key=="grid")okay=!(input>>extra)&&next.set("rows",a)&&next.set("columns",b);
                else{
                    okay=next.set("left",a)&&next.set("top",b);
                    if(input>>extra){
                        const auto read=std::from_chars(extra.data(),extra.data()+extra.size(),c);
                        okay=okay&&read.ec==std::errc{}&&read.ptr==extra.data()+extra.size()&&bool(input>>d)&&!(input>>extra)&&c>a&&d>b&&next.set("right",c)&&next.set("bottom",d);
                    }else if(okay){next.set("right",0);next.set("bottom",0);}
                }
            }
        }else if(key=="always"||key=="never"||key=="filter"){
            std::string names;std::getline(input,names);Settings parsed;
            if(names==" none"||names==" clear")names.clear();
            okay=parsed.set_priority(names);unsigned mask=0;
            if(okay){for(auto id:parsed.priority)mask|=1u<<(id-1);okay=next.set(key,static_cast<int>(mask));}
        }else if(input>>value&&!(input>>extra)){
            const auto definition=std::find_if(settings_definitions().begin(),settings_definitions().end(),[&](const Setting& v){return key==v.key;});
            if(definition!=settings_definitions().end()){
                int number=0;const auto read=std::from_chars(value.data(),value.data()+value.size(),number);
                if(definition->maximum==1&&(value=="on"||value=="off"||value=="toggle")){
                    number=value=="toggle"?!next.get(key):value=="on"?1:0;okay=next.set(key,number);
                }else if(read.ec==std::errc{}&&read.ptr==value.data()+value.size())okay=next.set(key,number);
            }
        }
    }
    if(!okay){say("Raid bar command was not understood. Use /raidbars help.");return false;}
    if(!commit(std::move(next))){say(error_);return false;}
    if(toggle_overlay){
        if(preferences_.get("enabled"))say(player.in_raid?"Raid bars on.":"Raid bars on. You are not in a raid.");
        else say(settings_.get("manage")?"Raid bars will turn off when raid management ends.":"Raid bars off.");
    }
    return true;
}
} // namespace bastion::raidbars
