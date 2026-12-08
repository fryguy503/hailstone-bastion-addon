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
std::vector<Row> visible_rows(std::vector<Row> rows,const Settings& config){
    std::erase_if(rows,[&](const Row& row){
        if(row.self&&(!config.get("show_self")||!config.get("group_sort")))return true;
        // Citadel's group view is a complete roster; class rules are optional there.
        if(config.get("group_sort")&&!config.get("filter_groups"))return false;
        const auto bit=row.class_id>=1&&row.class_id<=16?1u<<(row.class_id-1):0u;
        if((static_cast<unsigned>(config.get("never"))&bit)!=0)return true;
        if(config.get("show_all")||(static_cast<unsigned>(config.get("always"))&bit)!=0)return false;
        const auto threshold=(static_cast<unsigned>(config.get("filter"))&bit)!=0?config.get("threshold"):99;
        return !row.health.known||row.health.percent>=static_cast<unsigned>(threshold);
    });
    constexpr std::array<std::uint32_t,16> defaults{1,3,5,14,12,7,4,9,15,8,2,10,6,13,11,16};
    const auto rank=[&](std::uint32_t id){const auto it=std::find(config.priority.begin(),config.priority.end(),id);
        if(it!=config.priority.end())return static_cast<std::size_t>(it-config.priority.begin());
        const auto fallback=std::find(defaults.begin(),defaults.end(),id);
        return config.priority.size()+static_cast<std::size_t>(fallback-defaults.begin());};
    std::stable_sort(rows.begin(),rows.end(),[&](const Row& a,const Row& b){
        if(config.get("group_sort")&&a.group!=b.group)return (a.group?a.group:13)<(b.group?b.group:13);
        if(config.get("group_sort")&&((a.flags&HS_BULK_RAID_GROUP_LEADER)!=0)!=((b.flags&HS_BULK_RAID_GROUP_LEADER)!=0))
            return (a.flags&HS_BULK_RAID_GROUP_LEADER)!=0;
        if(rank(a.class_id)!=rank(b.class_id))return rank(a.class_id)<rank(b.class_id);
        return a.name<b.name;
    });
    if(config.get("show_pets")&&!config.get("combine_pets")){
        std::vector<Row> expanded;
        for(auto& row:rows){auto pets=std::move(row.pets);row.pets.clear();expanded.push_back(std::move(row));
            for(auto& pet:pets)expanded.push_back(std::move(pet));}
        return expanded;
    }
    return rows;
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
    file_.clear();identity_.clear();presentation_.clear();
}
void Adapter::peer(bool selected){directory_cache_.reset();clear_roster();display_.reset();selected_=selected;if(!selected){in_zone_=false;identity_.clear();file_.clear();presentation_.clear();settings_=Settings{};}}
void Adapter::game_state(int state){directory_cache_.reset();in_zone_=state==GAMESTATE_INGAME;if(!in_zone_){identity_.clear();file_.clear();presentation_.clear();clear_roster();display_.reset();}}
void Adapter::begin_zone(){directory_cache_.reset();in_zone_=false;clear_roster();display_.reset();}
void Adapter::load_settings(){
    const auto directory=directory_cache_.get(host_);
    if(directory.empty()){
        if(!identity_.empty())clear_roster();
        file_.clear();identity_.clear();presentation_.clear();settings_=Settings{};manager_review_.reset();stock_manager_review_.reset();
        error_="Character settings directory is unavailable.";return;
    }
    const auto file=directory/"raidbars.cfg";
    if(file.generic_string()==identity_)return;
    clear_roster();file_=file;identity_=file.generic_string();settings_=Settings{};error_.clear();
    presentation_=read_presentation(directory/presentation_filename);
    presentation_revision_=next_revision(presentation_revision_);
    std::error_code error;const auto bytes=std::filesystem::file_size(file,error);
    if(error||bytes>8192)return;
    std::ifstream input(file);std::string line;Settings next;
    while(std::getline(input,line)){
        const auto at=line.find('=');if(at==std::string::npos)continue;
        const auto key=line.substr(0,at),value=line.substr(at+1);
        if(key=="priority"){if(!next.set_priority(value))return;}
        else{int number=0;const auto read=std::from_chars(value.data(),value.data()+value.size(),number);
            if(read.ec!=std::errc{}||read.ptr!=value.data()+value.size()||!next.set(key,number))return;}
    }
    if(!input.bad())settings_=std::move(next);
}
bool Adapter::save_settings(){
    if(file_.empty()){error_="Character settings are unavailable.";return false;}
    std::error_code directory_error;std::filesystem::create_directories(file_.parent_path(),directory_error);
    if(directory_error){error_="Character settings directory could not be created.";return false;}
    auto pending=file_;pending+=".pending";std::ofstream out(pending,std::ios::trunc);
    for(const auto& [key,value]:settings_.values)out<<key<<'='<<value<<'\n';
    out<<"priority="<<settings_.priority_text()<<'\n';out.close();
    if(!out){error_="Raid bar settings could not be saved.";return false;}
    std::error_code error;auto backup=file_;backup+=".previous";
    if(std::filesystem::exists(file_,error)){
        std::filesystem::remove(backup,error);error.clear();std::filesystem::rename(file_,backup,error);
        if(error){error_="Raid bar settings could not be replaced.";return false;}
    }
    std::filesystem::rename(pending,file_,error);
    if(error){std::error_code ignored;if(std::filesystem::exists(backup,ignored))std::filesystem::rename(backup,file_,ignored);
        error_="Raid bar settings could not be replaced.";return false;}
    error_.clear();return true;
}
std::string_view Adapter::save_presentation(std::string_view value) {
    std::error_code ec;
    const auto directory = presentation_io_path(file_.parent_path(), ec);
    if (ec) return "The character settings directory is unavailable.";
    const auto target = directory / presentation_filename;
    const auto temporary = directory / (std::string(presentation_filename) + ".pending." + std::to_string(services::token()));
    const auto backup = directory / (std::string(presentation_filename) + ".previous");
    std::filesystem::create_directories(directory, ec);
    if (ec) return "The character settings directory is unavailable.";
    std::ofstream file(temporary, std::ios::binary | std::ios::trunc);
    file.write(value.data(), static_cast<std::streamsize>(value.size()));
    file.close();
    const auto fail = [&](std::string_view error) {
        std::error_code ignored;
        std::filesystem::remove(temporary, ignored);
        return error;
    };
    if (!file) return fail("Raid presentation could not be saved.");
    const bool existing = std::filesystem::exists(target, ec);
    if (ec || (existing && !std::filesystem::is_regular_file(target, ec)))
        return fail("The existing raid presentation could not be read.");
    if (existing) {
        std::filesystem::remove(backup, ec);
        if (!ec) std::filesystem::rename(target, backup, ec);
        if (ec) return fail("The existing raid presentation could not be preserved.");
    }
    std::filesystem::rename(temporary, target, ec);
    if (ec) {
        std::error_code ignored;
        if (existing) std::filesystem::rename(backup, target, ignored);
        return fail("Raid presentation could not be replaced.");
    }
    std::filesystem::remove(backup, ec);
    return {};
}
void Adapter::clear_roster() {
    roster_state_ = {};
    roster_locked_ = false;
    local_leader_=false;
    local_group_=0;
    group_counts_.fill(0);
    roster_members_.clear();
    manager_review_.reset();
    stock_manager_review_.reset();
}
bool Adapter::sample(RosterState& roster,std::vector<Row>& rows){
    const auto unavailable = [&] {
        clear_roster();
        return false;
    };
    roster = {};
    HailstonePlayer player{};player.size=sizeof(player);
    if(!HAILSTONE_HOST_HAS(host_,get_raid_data_bulk)||!observe_player(player))return unavailable();
    load_settings();
    const auto snapshot = raid::read(host_);
    if (!snapshot) return unavailable();
    // Settings and the preview remain usable when the character is outside a raid.
    if (snapshot->header.active == 0) {
        clear_roster();
        return true;
    }
    HailstoneSpawn player_spawn{};
    if (!raid_spawn(host_, player.spawn_id, player_spawn) || player_spawn.is_npc) return unavailable();

    local_leader_ = false;
    local_group_ = 0;
    group_counts_.fill(0);
    std::vector<ManagerMember> members;
    members.reserve(snapshot->members.size());
    rows.reserve(snapshot->members.size());
    for (const auto& member : snapshot->members) {
        Row row;
        row.name = bounded(member.name);
        row.group = static_cast<std::uint32_t>(member.group + 1);
        row.class_id = static_cast<std::uint32_t>(std::max(member.classID, 0));
        row.level = static_cast<std::uint32_t>(std::max(member.level, 0));
        row.flags = member.flags;
        row.self = (member.flags & HS_BULK_RAID_ME) != 0 || member.spawnID == player.spawn_id;
        if (row.self) local_group_ = row.group;
        local_leader_ |= row.self && (member.flags & HS_BULK_RAID_LEADER) != 0;
        ++group_counts_[row.group];

        HailstoneSpawn spawn = player_spawn;
        const bool observed = member.spawnID == player_spawn.id || raid_spawn(host_, member.spawnID, spawn);
        // The bulk snapshot names the actor; get_spawn supplies its current identity and reported vitals.
        if (observed && !spawn.is_npc && same_name(bounded(spawn.name), row.name)) {
            row.spawn_id = member.spawnID;
            row.incarnation = spawn.incarnation;
            set_vitals(row, spawn);
        }
        members.push_back({row.name, row.self, row.group, row.class_id, row.level, row.flags, row.spawn_id, row.incarnation});
        rows.push_back(std::move(row));
    }
    // The SDK returns a fresh roster per read. Keep a separate identity for UI requests and reviews
    // so movement, vitals and target updates don't stale the UI's roster revision.
    const bool locked = snapshot->header.locked != 0;
    if (!roster_state_.revision || roster_state_.owner_incarnation != player_spawn.incarnation ||
        roster_locked_ != locked || roster_members_ != members) {
        roster_state_ = {services::token(), player_spawn.incarnation, members.size()};
        roster_locked_ = locked;
        roster_members_ = std::move(members);
    }
    if (!roster_state_.revision) {
        rows.clear();
        return unavailable();
    }
    roster = roster_state_;
    if(settings_.get("show_pets")&&HAILSTONE_HOST_HAS(host_,next_spawn)){
        std::uint32_t after=0;
        for(unsigned work=0;work<4096;++work){
            HailstoneSpawn spawn{};spawn.size=sizeof(spawn);
            if(!host_->next_spawn(host_->host,after,&spawn)||spawn.size<offsetof(HailstoneSpawn,incarnation)+sizeof(spawn.incarnation)||spawn.id<=after)break;
            after=spawn.id;
            if(!spawn.owner_id||!spawn.incarnation||spawn.is_corpse)continue;
            auto owner=std::find_if(rows.begin(),rows.end(),[&](const Row& row){return !row.pet&&row.spawn_id==spawn.owner_id&&row.incarnation;});
            if(owner==rows.end())continue;
            Row pet;pet.name=bounded(spawn.name);pet.group=owner->group;pet.class_id=owner->class_id;pet.owner_id=owner->spawn_id;
            pet.spawn_id=spawn.id;pet.incarnation=spawn.incarnation;pet.pet=true;set_vitals(pet,spawn);
            if(owner->pets.size()<4)owner->pets.push_back(std::move(pet));
        }
    }
    rows=visible_rows(std::move(rows),settings_);return true;
}
bool Adapter::observe_player(HailstonePlayer& player) const {
    return selected_ && HAILSTONE_HOST_HAS(host_,get_player) &&
        host_->get_player(host_->host,&player) && player.size>=offsetof(HailstonePlayer,in_zone)+sizeof(player.in_zone) &&
        player.in_zone && player.game_state==GAMESTATE_INGAME;
}
bool Adapter::select(const std::vector<Row>& rows,std::uint32_t id,std::uint64_t incarnation){
    const Row* found=nullptr;
    for(const auto& row:rows){
        if(row.spawn_id==id&&row.incarnation==incarnation)found=&row;
        for(const auto& pet:row.pets)if(pet.spawn_id==id&&pet.incarnation==incarnation)found=&pet;
    }
    if(!found)return false;
    HailstonePlayer player{};player.size=sizeof(player);
    if(settings_.get("combine_pets")&&!found->pet&&!found->pets.empty()&&
       host_->get_player(host_->host,&player)&&player.target_id==id){
        const auto& pet=found->pets.front();id=pet.spawn_id;incarnation=pet.incarnation;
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
        HailstonePlayer player{};player.size=sizeof(player);
        const bool observing=owner.in_zone_ && owner.observe_player(player);
        const bool available=observing && HAILSTONE_HOST_HAS(host,get_raid_data_bulk);
        const bool in_raid=observing && player.in_raid;
        HailstoneValue open{};
        const bool panel=available && HAILSTONE_HOST_HAS(host,arg) && host->arg(host->host,args,0,&open) &&
            open.kind==HAILSTONE_BOOL && open.i!=0;
        if (available && (in_raid || panel)) owner.load_settings();
        if ((!available || !in_raid) && owner.roster_state_.revision) owner.clear_roster();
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
    RosterState roster{};std::vector<Row> rows;const bool available=in_zone_&&sample(roster,rows);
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
    if (operation=="presentation" || operation=="presentation_set") {
        HailstonePlayer player{};player.size=sizeof(player);
        const bool scoped=in_zone_ && observe_player(player);
        if (scoped) load_settings();
        if (operation=="presentation") {
            const std::string empty;
            string_value(*host_,out,scoped ? presentation_ : empty);
            return 1;
        }
        const auto value=arg(1),expected=arg(2);
        const auto text=value.kind==HAILSTONE_STRING && value.s ? bounded(value.s,max_presentation_bytes+1) : std::string();
        std::string_view error;
        if (!scoped || file_.empty()) error="Enter the world before saving a raid presentation.";
        else if (expected.kind!=HAILSTONE_INT || expected.i!=presentation_revision_)
            error="The raid presentation changed. Reopen it before saving.";
        else if (value.kind!=HAILSTONE_STRING || !value.s || !valid_presentation(text))
            error="The raid presentation data is invalid.";
        else {
            error=save_presentation(text);
            if (error.empty()) {
                presentation_=text;
                presentation_revision_=next_revision(presentation_revision_);
            }
        }
        host_->out_begin_table(host_->host,out);
        integer(*host_,out,"ok",error.empty());
        string(*host_,out,"error",std::string(error));
        host_->out_end(host_->host,out);
        return 1;
    }
    if(operation=="status"){
        HailstonePlayer player{};player.size=sizeof(player);
        const bool available=HAILSTONE_HOST_HAS(host_,get_raid_data_bulk)&&observe_player(player);
        if(available)load_settings();
        if(!available||!player.in_raid)clear_roster();
        host_->out_begin_table(host_->host,out);
        integer(*host_,out,"available",available);integer(*host_,out,"in_zone",available&&in_zone_);
        integer(*host_,out,"in_raid",available&&player.in_raid);
        integer(*host_,out,"manager_supported",available&&manager_commands_available(host_));
        host_->out_key(host_->host,out,"settings");host_->out_begin_table(host_->host,out);
        integer(*host_,out,"enabled",settings_.get("enabled"));host_->out_end(host_->host,out);
        host_->out_end(host_->host,out);return 1;
    }
    RosterState roster{};std::vector<Row> rows;
    const bool available=sample(roster,rows);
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
                display_->rows=std::move(rows);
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
        host_->out_key(host_->host,out,"settings");host_->out_begin_table(host_->host,out);
        for(const auto& [key,value]:settings_.values)integer(*host_,out,key.c_str(),value);
        string(*host_,out,"priority",settings_.priority_text());host_->out_end(host_->host,out);
        host_->out_key(host_->host,out,"rows");host_->out_begin_array(host_->host,out);
        if(available)for(const auto& row:display_->rows)row_table(*host_,out,row);
        host_->out_end(host_->host,out);host_->out_end(host_->host,out);return 1;
    }
    bool okay=false;std::string request_error;
    if(available&&operation=="set"){
        const auto key=arg(1),value=arg(2);const auto previous=settings_;
        if(key.kind==HAILSTONE_STRING&&key.s){
            const auto name=bounded(key.s,40);
            if(name=="priority"&&value.kind==HAILSTONE_STRING&&value.s)okay=settings_.set_priority(bounded(value.s,129));
            else if(value.kind==HAILSTONE_INT&&value.i>=0&&value.i<=std::numeric_limits<int>::max())okay=settings_.set(name,static_cast<int>(value.i));
            if(okay&&value.kind==HAILSTONE_INT&&value.i==1&&(name=="manage"||name=="edit"))settings_.set("enabled",1);
            if(okay&&value.kind==HAILSTONE_INT&&value.i==1&&name=="manage"){
                settings_.set("group_sort",1);settings_.set("show_all",1);settings_.set("filter_groups",0);
                settings_.set("clickable",1);settings_.set("clickthrough",0);
            }
            if(okay&&!save_settings()){settings_=previous;okay=false;}
        }
    }else if(available&&operation=="select"&&settings_.get("clickable")&&!settings_.get("clickthrough")&&HAILSTONE_HOST_HAS(host_,select_raid_member)){
        const auto rev=arg(1),id=arg(2),identity=arg(3);
        const auto expected=rev.kind==HAILSTONE_STRING&&rev.s?token(bounded(rev.s,21)):std::nullopt;
        const auto incarnation=identity.kind==HAILSTONE_STRING&&identity.s?token(bounded(identity.s,21)):std::nullopt;
        if(expected&&*expected==roster.revision&&incarnation&&id.kind==HAILSTONE_INT&&id.i>0&&id.i<=0xffffffffll){
            okay=select(rows,static_cast<std::uint32_t>(id.i),*incarnation);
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
    RosterState roster{};std::vector<Row> rows;if(!sample(roster,rows))return false;
    if(args=="status"){
        say(std::string("Raid bars ")+(settings_.get("enabled")?"on":"off")+", "+std::to_string(roster.count)+" raid members, "+std::to_string(rows.size())+" displayed rows; unknown resources remain unavailable.");return true;
    }
    if(args=="font"||args.starts_with("font ")){say("Raid bars use the active Hailstone UI font and scale.");return true;}
    const auto previous=settings_;bool okay=false;
    if(args=="on"||args=="off"||args=="toggle")okay=settings_.set("enabled",args=="toggle"?!settings_.get("enabled"):args=="on"?1:0);
    else if(args.starts_with("priority "))okay=settings_.set_priority(args.substr(9));
    else if(args.starts_with("set ")) {
        args.remove_prefix(4);const auto split=args.find(' ');
        if(split!=std::string_view::npos){const auto number=args.substr(split+1);int value=0;
            const auto parsed=std::from_chars(number.data(),number.data()+number.size(),value);
            if(parsed.ec==std::errc{}&&parsed.ptr==number.data()+number.size())okay=settings_.set(args.substr(0,split),value);}
    }else{
        std::istringstream input{std::string(args)};std::string key,value,extra;input>>key;
        const std::map<std::string,std::string,std::less<>> aliases{{"groups","group_sort"},{"showall","show_all"},{"pets","show_pets"},{"combine","combine_pets"},{"barwidth","bar_width"},{"barheight","bar_height"},{"petwidth","pet_width"},{"petheight","pet_height"}};
        if(const auto it=aliases.find(key);it!=aliases.end())key=it->second;
        if(key=="position"||key=="grid"){
            int a=0,b=0,c=0,d=0;
            if(input>>a>>b){
                if(key=="grid")okay=!(input>>extra)&&settings_.set("rows",a)&&settings_.set("columns",b);
                else{
                    okay=settings_.set("left",a)&&settings_.set("top",b);
                    if(input>>extra){
                        const auto read=std::from_chars(extra.data(),extra.data()+extra.size(),c);
                        okay=okay&&read.ec==std::errc{}&&read.ptr==extra.data()+extra.size()&&bool(input>>d)&&!(input>>extra)&&c>a&&d>b&&settings_.set("right",c)&&settings_.set("bottom",d);
                    }else if(okay){settings_.set("right",0);settings_.set("bottom",0);}
                }
            }
        }else if(key=="always"||key=="never"||key=="filter"){
            std::string names;std::getline(input,names);Settings parsed;
            if(names==" none"||names==" clear")names.clear();
            okay=parsed.set_priority(names);unsigned mask=0;
            if(okay){for(auto id:parsed.priority)mask|=1u<<(id-1);okay=settings_.set(key,static_cast<int>(mask));}
        }else if(input>>value&&!(input>>extra)){
            const auto definition=std::find_if(settings_definitions().begin(),settings_definitions().end(),[&](const Setting& v){return key==v.key;});
            if(definition!=settings_definitions().end()){
                int number=0;const auto read=std::from_chars(value.data(),value.data()+value.size(),number);
                if(definition->maximum==1&&(value=="on"||value=="off"||value=="toggle")){
                    number=value=="toggle"?!settings_.get(key):value=="on"?1:0;okay=settings_.set(key,number);
                }else if(read.ec==std::errc{}&&read.ptr==value.data()+value.size())okay=settings_.set(key,number);
            }
        }
        if(okay&&(key=="manage"||key=="edit")&&settings_.get(key))settings_.set("enabled",1);
        if(okay&&key=="manage"&&settings_.get(key)){
            settings_.set("group_sort",1);settings_.set("show_all",1);settings_.set("filter_groups",0);
            settings_.set("clickable",1);settings_.set("clickthrough",0);
        }
    }
    if(!okay){settings_=previous;say("Raid bar command was not understood. Use /raidbars help.");return false;}
    if(!save_settings()){settings_=previous;say(error_);return false;}
    return true;
}
} // namespace bastion::raidbars
