// SPDX-License-Identifier: MIT
#include "hailstone_plugin.h"
#include "hailstone_byte_io.h"
#include "citadel_hub.h"
#include "follow_addon.h"
#include "raidbars.h"
#include "raid_ready_check.h"
#include "expedition_journal.h"
#include "tradeskill_plans.h"
#include "factions_addon.h"
#include "saved_expeditions_addon.h"
#include "pet_inventory_addon.h"
#include "home_city_addon.h"
#include "gear_score_addon.h"
#include "kinbound.h"
#include "item_discovery.h"
#include "telegraphs_adapter.h"
#include "firefell.h"
#include "server_commands.h"
#include "integrity.h"
#include "twist.h"
#include "fast_camp.h"
#include "waypoint.h"
#include "nameplate_status.h"
#include "marks.h"
#include <algorithm>
#include <chrono>
#include <cstring>
#include <exception>
#include <string>
#include <string_view>

HAILSTONE_PLUGIN

namespace {
static_assert(bastion::ready_check::kOpcode != bastion::gear_score::kOpcode);
static_assert(bastion::ready_check::kOpcode != bastion::firefell::opcode);
static_assert(bastion::journal::kOpcode != bastion::ready_check::kOpcode);
static_assert(bastion::tradeskill_plans::kOpcode != bastion::journal::kOpcode);

bool selected=false, initialized=false, saw_world_announcement=false;
bastion::CitadelHub hub;
bastion::follow::Addon follow;
bastion::raidbars::Adapter raid;
bastion::ready_check::Adapter ready_check;
bastion::journal::Adapter journal;
bastion::tradeskill_plans::Adapter tradeskill_plans;
bastion::factions::Adapter factions;
bastion::saved_expeditions::Adapter expeditions;
bastion::pet_inventory::Adapter pets;
bastion::home_city::Adapter home;
bastion::gear_score::Addon gear;
bastion::KinboundCatalog kinbound;
bastion::ItemDiscovery item_discovery;
bastion::telegraphs::Adapter telegraphs;
bastion::firefell::Adapter firefell;
bastion::ServerCommands commands;
bastion::integrity::Adapter integrity;
bastion::twist::Adapter twist;
bastion::fast_camp::Adapter fast_camp;
bastion::Waypoint waypoint;
bastion::Marks marks;
#ifdef HAILSTONE_NAMEPLATE_DETECTS_INVIS
bastion::NameplateStatus nameplates;
#endif
std::string description;
std::string corpse_command;

int ui_visibility(void*, const HailstoneArgs*, HailstoneOut* out) noexcept {
    return bastion::services::guarded_ui(host, [&] {
        const bastion::services::Output result{host, out};
        if (!result.valid()) return 0;
        const auto flags = [](const auto& window, int shift) {
            return window.active() ? (window.shown() ? 3 : 1) << shift : 0;
        };
        // Window pairs (active, shown) occupy bits 0-11, wake hints 12-14.
        // The private row uses bit 15 and the shared row's audience uses bits 16-17.
        const int hints = selected ? (1 << 12) | (journal.shown() ? 1 << 13 : 0) |
                                     (telegraphs.may_warn() ? 1 << 14 : 0) : 0;
        result.number(flags(hub, 0) | flags(factions, 2) | flags(home, 4) |
                      flags(pets, 6) | flags(expeditions, 8) | flags(tradeskill_plans, 10) | hints |
                      (marks.shown() ? 1 << 15 : 0) | (static_cast<int>(marks.shared_bar()) << 16));
        return 1;
    });
}

int ui_mark_bar(void*, const HailstoneArgs* args, HailstoneOut* out) noexcept {
    return bastion::services::guarded_ui(host, [&] { return marks.bar(args, out); });
}

int ui_waypoint(void*, const HailstoneArgs*, HailstoneOut* out) noexcept {
    return bastion::services::guarded_ui(host, [&] {
        const auto at = waypoint.destination();
        const bastion::services::Output result{host, out};
        if (!at || !result.valid()) return 0;
        result.begin();
        result.real("x", (*at)[0]);
        result.real("y", (*at)[1]);
        result.end();
        return 1;
    });
}

std::string item_value_text(const HailstoneItem* item) {
    constexpr auto required = offsetof(HailstoneItem, base_value_copper) + sizeof(std::uint32_t);
    if (!item || item->size < required || !item->id || !item->base_value_copper) return {};
    struct Coin { std::uint32_t copper; const char* suffix; };
    constexpr Coin coins[] = {{1000, "pp"}, {100, "gp"}, {10, "sp"}, {1, "cp"}};
    auto remaining = item->base_value_copper;
    std::string result = "Value:";
    for (const auto& coin : coins) {
        const auto count = remaining / coin.copper;
        remaining %= coin.copper;
        if (count) {
            result += ' ';
            result += std::to_string(count);
            result += coin.suffix;
        }
    }
    return result;
}

const char* describe_item(const HailstoneItem* item) {
    description.clear();
    const auto append = [](std::string_view text, std::string_view separator = "\n\n") {
        if (text.empty()) return;
        if (!description.empty()) description += separator;
        description += text;
    };
    if (const auto* text = kinbound.item_description_append(item)) append(text);
    if (const auto* text = gear.item_description_append(item)) append(text);
    const auto* discoverer = item_discovery.item_description_append(item);
    if (discoverer) append(discoverer);
    append(item_value_text(item), discoverer ? "\n" : "\n\n");
    return description.empty() ? nullptr : description.c_str();
}

template<class F> void guarded(F&& action) noexcept {
    bastion::services::guarded_ui(host,[&] { action(); return 1; });
}

// An individual adapter may invoke a throwing host service, even during teardown. Retire its
// session before continuing, then retry it only after the next successful peer selection.
template<class Module> bool retired = false;
template<class Module, class F> void visit(Module& module, F& operation) noexcept {
    try {
        operation(module);
    } catch (...) {
        retired<Module> = true;
        bastion::services::observing=nullptr;
        try { module.peer(false); } catch (...) {}
        using Clock=std::chrono::steady_clock;
        static auto next=Clock::time_point{};
        const auto now=Clock::now();
        if (now>=next) {
            next=now+std::chrono::seconds(30);
            try {
                if (HAILSTONE_HOST_HAS(host,log)) host->log(host->host,3,"Bastion disabled a module after a lifecycle callback failed.");
            } catch (...) {}
        }
    }
}
template<class F> void each_module(F operation) noexcept {
    visit(waypoint,operation);
    visit(marks,operation);
#ifdef HAILSTONE_NAMEPLATE_DETECTS_INVIS
    visit(nameplates,operation);
#endif
    visit(hub,operation); visit(follow,operation); visit(raid,operation); visit(ready_check,operation);
    visit(journal,operation); visit(factions,operation); visit(expeditions,operation); visit(pets,operation);
    visit(tradeskill_plans,operation); visit(item_discovery,operation); visit(home,operation);
    visit(gear,operation); visit(telegraphs,operation); visit(firefell,operation); visit(commands,operation);
    visit(integrity,operation); visit(twist,operation); visit(fast_camp,operation);
}
void peer(bool value) {
    bool map_support=false;
    if(value && HAILSTONE_HOST_HAS(host,get_map_policy)) {
        try {
            HailstoneMapPolicy policy{};policy.size=sizeof(policy);
            constexpr auto required=offsetof(HailstoneMapPolicy,context)+sizeof(policy.context);
            // Older readers preserve the caller's size while copying only their prefix.
            // A world announcement has a host-issued context in the extended record.
            map_support=host->get_map_policy(host->host,&policy)!=0 && policy.size>=required && policy.context!=0;
        } catch(...) {}
    }
    if(value && (!HAILSTONE_HOST_HAS(host,world_surface_patch) || !HAILSTONE_HOST_HAS(host,measure_binary) ||
                 !map_support)) {
        value=false;
        if(HAILSTONE_HOST_HAS(host,write_chat)) host->write_chat(host->host,"Bastion needs the matching Hailstone update for server addons and maps.",0);
        if(HAILSTONE_HOST_HAS(host,log)) host->log(host->host,2,"Bastion addon requires server addon services and map policy revision/context support; features remain inactive.");
    }
#ifdef BASTION_OPTIONAL_ADDON_UCS
    // The host applies this shared default only when the player permits it.
    if (selected != value && (initialized || !value) && HAILSTONE_HOST_HAS(host, set_addon_ucs_per_minute))
        guarded([value] { host->set_addon_ucs_per_minute(host->host, value ? 1000u : 0u); });
#endif
    selected=value;
    each_module([value]<class Module>(Module& module) {
        module.peer(value);
        retired<Module> = false;
    });
    kinbound.clear();
}
std::string lower(std::string_view text) {
    std::string result(text);
    for (auto& c:result) if(c>='A' && c<='Z') c=static_cast<char>(c+'a'-'A');
    return result;
}
bool official_world() {
    if (!HAILSTONE_HOST_HAS(host, server_info)) return false;
    HailstoneServer server{};
    server.size = sizeof(server);
    return host->server_info(host->host, &server) &&
           lower(bastion::services::bounded(server.host)) == "login.bastiongame.com" &&
           lower(bastion::services::bounded(server.world)) == "bastion - production";
}
void state(int value) {
    if (value==GAMESTATE_PRECHARSELECT || value==GAMESTATE_UNLOADING) {
        saw_world_announcement=false;
        peer(false);
    }
    // With no cached rules or a late consent, required plugins can first load at zone-in.
    if (value==GAMESTATE_INGAME && !selected && !saw_world_announcement && official_world()) peer(true);
    each_module([value](auto& module) {
        if constexpr (requires { module.game_state(value); }) module.game_state(value);
    });
    if(value==GAMESTATE_CHARSELECT || value==GAMESTATE_PRECHARSELECT || value==GAMESTATE_UNLOADING) kinbound.clear();
}
std::string_view word(std::string_view& text) {
    while(!text.empty() && (text.front()==' ' || text.front()=='\t')) text.remove_prefix(1);
    const auto end=text.find_first_of(" \t"); const auto result=text.substr(0,end);
    text=end==text.npos ? std::string_view{} : text.substr(end+1);
    while(!text.empty() && (text.front()==' ' || text.front()=='\t')) text.remove_prefix(1);
    return result;
}
bool family(std::string_view raw) {
    const auto name=lower(raw);
    if(name=="bastion" || name=="bastiondev" || name=="basdev") return true;
    if(!name.starts_with("bastion") || name.size()<=7) return false;
    if(name[7]!='_' && name[7]!='-' && !(name[7]>='0' && name[7]<='9')) return false;
    if((name[7]=='_' || name[7]=='-') && name.size()==8) return false;
    return std::all_of(name.begin()+7,name.end(),[](char c) {
        return (c>='a' && c<='z') || (c>='0' && c<='9') || c=='_' || c=='-';
    });
}
bool open(std::string_view feature) {
    if(feature=="faction" || feature=="factions") return factions.command("open");
    if(feature=="dz" || feature=="dzmanager") return expeditions.command("open");
    if(feature=="expeditionjournal" || feature=="journal") return journal.open();
    if(feature=="tradeskillplans") return tradeskill_plans.open();
    if(feature=="petinventory") return pets.command("open");
    if(feature=="homecity") return home.command("open");
    if(feature=="raidbars" || feature=="citadel_follow" || feature=="telegraphs" || feature=="gear_score" || feature=="firefell" ||
        feature=="settings" || feature=="commands" || feature=="tools") { hub.open(feature); return true; }
    return false;
}
const char* command_impl(const char* line) {
    if(!selected || !line) return nullptr;
    constexpr std::size_t max_line=1024;
    std::size_t length=0; while(length<=max_line && line[length]) ++length;
    if(length>max_line || std::string_view(line,length).find_first_of("\r\n")!=std::string_view::npos) return nullptr;
    std::string_view args(line,length);
    const auto root=lower(word(args));
    if (root=="/pmark" || root=="/smark" || root=="/targetmark" || root=="/nameplates") {
        const auto action = root=="/nameplates" ? lower(word(args)) : root=="/pmark" ? "mark" :
                            root=="/smark" ? "markshared" : "targetmark";
        if (action!="mark" && action!="targetmark" && action!="markshared") return nullptr;
        const auto icon = lower(word(args));
        if (action=="markshared") return marks.share(args.empty() ? icon : "");
        return marks.command(action=="targetmark", args.empty() ? icon : "");
    }
    if(root=="/hcl") return "/hidecorpses looted";
    if(root=="/hca") return "/hidecorpses all";
    if(root=="/hcn") return "/hidecorpses none";
    if(root=="/hc" || root=="/hideco" || root=="/hidec") {
        constexpr std::string_view native="/hidecorpses";
        if(args.size()>max_line-native.size()-1) return nullptr;
        corpse_command=native;
        if(!args.empty()) { corpse_command+=' '; corpse_command+=args; }
        return corpse_command.c_str();
    }
    twist.observe_command(line);
    fast_camp.observe_command(line);
    auto panel_args=args;
    if(root=="/bastion" && lower(word(panel_args))=="follow" && panel_args.empty()) {
        hub.open("citadel_follow"); return "";
    }
    const auto normalized=root=="/cit" || root=="/bastion" ? "/citadel "+std::string(args) : std::string(line);
    if(follow.command(normalized)) return "";
    if(twist.command(line)) return "";
    if(fast_camp.command(line)) return "";
    if(root=="/faction" || root=="/factions") { factions.command(args); return ""; }
    if(root=="/petinv") { pets.command(args.empty() ? "open" : args); return ""; }
    if(root=="/petinventory" || root=="/petgear") { pets.command(args); return ""; }
    if(root=="/dzmanager") { expeditions.command(args); return ""; }
    if(root=="/expeditionjournal" || root=="/ej" || root=="/journal") { if(args.empty()) journal.open(); return ""; }
    if(root=="/tradeskillplans") { if(args.empty()) tradeskill_plans.open(); return ""; }
    if(root=="/raidbars") { if(args.empty()) hub.open("raidbars"); else raid.command(args); return ""; }
    if(root=="/rightclicksell") { hub.command("rightclicksell "+lower(args)); return ""; }
    if(root=="/setstartcity") { home.command(args); return ""; }
    if(root=="/telegraphs" || root=="/telegraph") { if(args.empty()) hub.open("telegraphs"); else telegraphs.command(lower(args)); return ""; }
    if(root=="/gearratings") { hub.open("gear_score"); return ""; }
    if(root=="/firefell") { hub.open("firefell"); return ""; }
    if(root=="/outputfile") { const auto kind=lower(word(args)); if(kind=="faction" || kind=="factions") { factions.export_file(args); return ""; } return nullptr; }
    if(commands.shortcut(line)) return "";
    if(root!="/citadel" && root!="/cit" && root!="/bastion") return nullptr;
    const auto original=args;
    const auto feature=lower(word(args));
    if(feature=="twist" || feature=="sing" || feature=="stoptwist") twist.command("/"+feature+" "+std::string(args));
    else if(feature=="fastcamp") fast_camp.command("/fastcamp "+std::string(args));
    else if(feature=="faction" || feature=="factions") factions.command(args);
    else if(feature=="dz" || feature=="dzmanager") expeditions.command(args);
    else if((feature=="expeditionjournal" || feature=="journal") && args.empty()) journal.open();
    else if(feature=="tradeskillplans" && args.empty()) tradeskill_plans.open();
    else if(feature=="petinventory" || feature=="petgear") pets.command(args);
    else if(feature=="raidbars") { if(args.empty()) hub.open("raidbars"); else raid.command(args); }
    else if(feature=="telegraphs") { if(args.empty()) hub.open("telegraphs"); else telegraphs.command(lower(args)); }
    else if(feature=="homecity") home.command(args);
    else if(feature=="gear" || feature=="ratings") hub.open("gear_score");
    else if(feature=="firefell") hub.open("firefell");
    else if(feature=="commands" || feature=="settings" || feature=="tools") hub.open(feature);
    else if(feature=="follow" && args.empty()) hub.open("citadel_follow");
    else if(!hub.command(lower(original)) && HAILSTONE_HOST_HAS(host,write_chat)) host->write_chat(host->host,"Use /citadel help.",0);
    return "";
}
const char* command(const char* line) noexcept {
    const char* result=nullptr; guarded([&] { result=command_impl(line); }); return result;
}
// Bastion selects the spell ceiling for each zone connection independently.
constexpr std::uint32_t extended_spell_limit = 100000;
std::uint32_t requested_spell_limit() noexcept {
    if (!initialized || !selected || !HAILSTONE_HOST_HAS(host, spell_id_limit) ||
        !HAILSTONE_HOST_HAS(host, spell_data_ready)) return 0;
    return extended_spell_limit;
}

void advertise_spell_limit(HailstonePacket& packet) {
    // RoF2 ZoneEntry has a 4-byte prefix, a 64-byte name and two file CRCs.
    // The server reads SPX1 in the prefix. Leave the name and both CRCs intact.
    if (packet.opcode != 0x5089 || !packet.data || packet.size != 76) return;
    if (!packet.data[4] || !std::memchr(packet.data+4, 0, 64)) return;
    if (!requested_spell_limit() || host->spell_id_limit(host->host) != extended_spell_limit ||
        !host->spell_data_ready(host->host)) return;
    std::memcpy(packet.data, "SPX1", 4);
}

int packet(int stream,int direction,HailstonePacket* p) {
    if(!initialized || !p) return 0;
    if(stream==HAILSTONE_STREAM_WORLD) {
        if(direction==HAILSTONE_OUT && p->opcode==0x7a09) {
            // RoF2 LoginInfo's zoning flag is the sole field needed here. Never
            // inspect or retain its account/key strings. Invalid records retire state.
            const bool zoning=p->data&&p->size==464&&p->data[188]==1;
            integrity.world_login(zoning);
            twist.world_login(zoning);
            saw_world_announcement=false;
            peer(false);
        }
        if(direction==HAILSTONE_IN && p->opcode==0x7ceb) {
            saw_world_announcement=true;
            peer(false);
            if(p->data && p->size==560) {
                const char* name=reinterpret_cast<const char*>(p->data)+36;
                const char* end=std::find(name,name+32,'\0');
                if(end!=name+32) peer(family(std::string_view(name,static_cast<std::size_t>(end-name))));
            }
        }
        if(selected && direction==HAILSTONE_IN && integrity.packet(p->opcode,p->data,p->size)) return 1;
        if(direction==HAILSTONE_OUT && bastion::integrity::login_checkpoint(p->opcode)) {
            // Late consent may load the addon after LogServer but before EnterWorld.
            // Only the exact official endpoint can fill in a missed announcement.
            if(!selected && !saw_world_announcement && official_world()) peer(true);
            if(selected) integrity.world_outgoing(p->opcode);
        }
    }
    if(selected && stream==HAILSTONE_STREAM_ZONE && direction==HAILSTONE_OUT) {
        advertise_spell_limit(*p);
        fast_camp.outgoing(p->opcode);
        waypoint.outgoing(*p);
    }
    if(!selected || stream!=HAILSTONE_STREAM_ZONE || direction!=HAILSTONE_IN) return 0;
    if(p->opcode==bastion::shared_marks::opcode) {
        marks.packet(*p);
        return 0; // Other nameplate providers may observe shared symbols too.
    }
#ifdef HAILSTONE_NAMEPLATE_DETECTS_INVIS
    if(p->opcode==bastion::NameplateStatus::opcode) {
        nameplates.packet(*p);
        return 0; // Other observers can still read this stream.
    }
#endif
    waypoint.incoming(*p);
    if(p->opcode==0x7d20) { kinbound.receive(p->data,p->size); return 1; }
    if(p->opcode==0x7d1f) { telegraphs.receive(p->data,p->size); return 1; }
    return item_discovery.packet(p->opcode,p->data,p->size) ||
        factions.packet(p->opcode,p->data,p->size) || expeditions.packet(p->opcode,p->data,p->size) ||
        pets.packet(p->opcode,p->data,p->size) || home.packet(p->opcode,p->data,p->size) ||
        gear.packet(p->opcode,p->data,p->size) || firefell.packet(p->opcode,p->data,p->size) ||
        ready_check.packet(p->opcode,p->data,p->size) || journal.packet(p->opcode,p->data,p->size) ||
        tradeskill_plans.packet(p->opcode,p->data,p->size);
}
}
HAILSTONE_API uint32_t hailstone_plugin_caps(void) {
    return HAILSTONE_CAP_READ|HAILSTONE_CAP_COMMANDS|HAILSTONE_CAP_TARGET|HAILSTONE_CAP_ACTIONS|
        HAILSTONE_CAP_MOVE|HAILSTONE_CAP_CHAT|HAILSTONE_CAP_EVENTS|HAILSTONE_CAP_UI|
        HAILSTONE_CAP_PACKETS|HAILSTONE_CAP_EXTEND|HAILSTONE_CAP_LOGIN;
}
HAILSTONE_API void InitializePlugin(void) noexcept { guarded([] {
    waypoint.set_host(host);
    marks.set_host(host);
#ifdef HAILSTONE_NAMEPLATE_DETECTS_INVIS
    nameplates.set_host(host);
#endif
    hub.set_host(host); follow.set_host(host); raid.set_host(host); ready_check.set_host(host); journal.set_host(host);
    tradeskill_plans.set_host(host);
    factions.set_host(host); expeditions.set_host(host); pets.set_host(host);
    item_discovery.set_host(host);
    home.set_host(host); gear.set_host(host); telegraphs.set_host(host); firefell.set_host(host); commands.set_host(host); integrity.set_host(host); twist.set_host(host); fast_camp.set_host(host);
    hub.initialize(open); follow.initialize(); raid.initialize(); ready_check.initialize(); journal.initialize(); factions.initialize(); expeditions.initialize(); pets.initialize();
    tradeskill_plans.initialize();
    home.initialize(); gear.initialize(); telegraphs.initialize(); firefell.initialize(); commands.initialize(); integrity.initialize(); twist.initialize(); fast_camp.initialize();
    if (HAILSTONE_HOST_HAS(host, add_ui_function)) {
        host->add_ui_function(host->host, "ui_visibility", ui_visibility, nullptr);
        host->add_ui_function(host->host, "mark_bar", ui_mark_bar, nullptr);
        host->add_ui_function(host->host, "waypoint", ui_waypoint, nullptr);
    }
    saw_world_announcement=false;
    peer(false); initialized=true;
    HailstonePlayer player{};
    player.size = sizeof(player);
    if (HAILSTONE_HOST_HAS(host, get_player) && host->get_player(host->host, &player) && player.in_zone)
        state(player.game_state);
}); }
HAILSTONE_API void ShutdownPlugin(void) noexcept { guarded([] {
    initialized=false; peer(false);
    if (HAILSTONE_HOST_HAS(host, remove_ui_function)) {
        guarded([] { host->remove_ui_function(host->host, "ui_visibility"); });
        guarded([] { host->remove_ui_function(host->host, "mark_bar"); });
        guarded([] { host->remove_ui_function(host->host, "waypoint"); });
    }
    each_module([](auto& module) { module.set_host(nullptr); });
}); }
HAILSTONE_API void SetGameState(int value) noexcept { guarded([&] { state(value); }); }
HAILSTONE_API void OnZoned(void) noexcept { guarded([] { state(GAMESTATE_INGAME); }); }
HAILSTONE_API void OnBeginZone(void) noexcept { guarded([] {
    each_module([](auto& module) {
        if constexpr (requires { module.begin_zone(); }) module.begin_zone();
    });
}); }
HAILSTONE_API void OnAddSpawn(std::uint32_t) noexcept { raid.invalidate_pets(); }
HAILSTONE_API void OnRemoveSpawn(std::uint32_t id) noexcept {
    raid.invalidate_pets();
    guarded([&] { marks.remove(id); });
#ifdef HAILSTONE_NAMEPLATE_DETECTS_INVIS
    nameplates.remove(id);
#endif
}
HAILSTONE_API void OnPulse(void) noexcept { guarded([] {
    if (!initialized) return;
    bastion::services::PulseContext observations(host);
    each_module([]<class Module>(Module& module) {
        if constexpr (requires { module.pulse(); }) {
            if (!retired<Module>) module.pulse();
        }
    });
}); }
HAILSTONE_API int OnIncomingChat(const char* line,std::uint32_t) noexcept {
    if(initialized && selected && line) guarded([&] { twist.incoming_chat(line); });
    return 0;
}
HAILSTONE_API int OnPacket(int stream,int direction,HailstonePacket* p) noexcept {
    int result=0; guarded([&] { result=packet(stream,direction,p); }); return result;
}
HAILSTONE_API const HailstoneHooks* hailstone_plugin_hooks(void) {
    static const auto hooks=[] {
        HailstoneHooks h{}; h.size=sizeof(h); h.command_line=command;
        h.spell_id_limit=requested_spell_limit;
#ifdef HAILSTONE_NAMEPLATE_DETECTS_INVIS
        h.nameplate_status=[](std::uint32_t id, std::uint64_t incarnation) {
            std::uint32_t result = 0;
            guarded([&] { result = nameplates.status(id, incarnation); });
            return result;
        };
#endif
        h.follow_profile=[](HailstoneFollowProfile* out) { int r=0; guarded([&] { r=follow.follow_profile(out); }); return r; };
        h.mount_profile=[](HailstoneMountProfile* out) { int r=0; guarded([&] { r=follow.mount_profile(out); }); return r; };
        h.map_spawn=[](const HailstoneSpawn* s,HailstoneMapSpawn* out) { int r=0; guarded([&] { r=hub.map_spawn(s,out); }); return r; };
        h.map_visible=[](const HailstoneSpawn* s,uint32_t purpose) { int r=selected ? 0 : -1; guarded([&] { r=hub.map_visible(s,purpose); }); return r; };
        h.map_policy=[](HailstoneMapPolicy* out) { int r=0; guarded([&] { r=hub.map_policy(out); }); return r; };
        h.merchant_right_click=[](const HailstoneMerchantSellContext* c) { int r=0; guarded([&] { r=hub.merchant_right_click(c); }); return r; };
        h.zone_display_name=[](uint32_t zone,uint32_t instance)->const char* { const char* r=nullptr; guarded([&] { r=firefell.name(zone,instance); }); return r; };
        h.item_flags=[](const HailstoneItem* item,const char* flags)->const char* { const char* r=nullptr; if(selected) guarded([&] { r=kinbound.item_flags(item,flags); }); return r; };
        h.item_description_append=[](const HailstoneItem* item)->const char* {
            if(!selected) return nullptr;
            const char* result=nullptr;
            guarded([&] { result=describe_item(item); });
            return result;
        };
        h.item_presentation_revision=[] {
            return selected ? kinbound.revision()+gear.revision()+item_discovery.revision() : std::uint64_t{0};
        };
        h.loot_confirmation=[](const HailstoneItem* item,const uint32_t* ids,std::size_t count,int complete)->const char* { const char* r=nullptr; if(selected) guarded([&] { r=kinbound.loot_confirmation(item,ids,count,complete!=0); }); return r; };
        h.label=[](int id,const char*)->const char* { const char* r=nullptr; if(selected) guarded([&] { r=gear.label(id); }); return r; };
        h.world_frame=[](const HailstoneWorldFrame* frame) {
            guarded([&] { telegraphs.world_frame(frame); });
            guarded([&] { waypoint.world_frame(frame); });
        };
        h.world_frame_result=[](const HailstoneWorldReceipt* receipt) { guarded([&] { telegraphs.world_result(receipt); }); };
        return h;
    }();
    return &hooks;
}
