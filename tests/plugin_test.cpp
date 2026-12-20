#include "citadel_test_host.h"
#include "citadel_services.h"
#include "hailstone_byte_io.h"
#include <algorithm>
#include <array>
#include <iostream>
extern "C" std::uint32_t hailstone_plugin_abi();
extern "C" void hailstone_plugin_set_host(const PluginHostApi*);
extern "C" void InitializePlugin();
extern "C" void ShutdownPlugin();
extern "C" void SetGameState(int);
extern "C" void OnBeginZone();
extern "C" void OnRemoveSpawn(std::uint32_t);
extern "C" void OnPulse();
extern "C" int OnPacket(int,int,HailstonePacket*);
extern "C" const HailstoneHooks* hailstone_plugin_hooks();
using namespace citadel_test;
struct HailstoneArgs { std::vector<HailstoneValue> values; };
struct HailstoneOut {
    std::string key,panel,status,checksum;
    std::vector<std::string> icon_names;
    unsigned shapes=0;
    std::int64_t scalar=-1;
    bool shown=false,requires_reconnect=false,legacy_submitted=false,accepted=false;
};
int legacy_map_policy_read(HailstoneMapPolicy* out,std::size_t prefix) {
    if(!out||out->size<sizeof(out->size))return 0;
    const auto caller_size=out->size;
    HailstoneMapPolicy value{};value.size=static_cast<std::uint32_t>(prefix);value.revision=37;
    // Native give() copies its known prefix, then preserves the caller's requested extent.
    std::memcpy(out,&value,std::min(static_cast<std::size_t>(caller_size),prefix));
    out->size=caller_size;
    return 1;
}
int main() { try {
    {
        Host scope;
        using namespace bastion::services;
        PulseContext pulse(&scope.api);
        check(context(&scope.api,true,true)->incarnation==10,"pulse did not read the active character");
        scope.incarnation=44;
        check(context(&scope.api,true,true)->incarnation==10 && !context(&scope.api,false,true),
              "pulse did not share one valid observation or ignored eligibility");
        guarded_ui(&scope.api,[] { return 1; });
        check(context(&scope.api,true,true)->incarnation==44,"nested action saw a stale pulse");
    }
    check(hailstone_plugin_abi()==HAILSTONE_PLUGIN_ABI,"plugin export does not report the SDK ABI");
    Host binding;
    static unsigned binding_calls=0;
    binding.api.add_ui_function=[](void*,const char*,HailstoneUiFn,void*) { ++binding_calls;return 1; };
    binding.api.get_player=[](void*,HailstonePlayer*) { ++binding_calls;return 0; };
    binding.api.get_map_policy=[](void*,HailstoneMapPolicy*) { ++binding_calls;return 0; };
    binding.api.write_chat=[](void*,const char*,std::uint32_t) { ++binding_calls; };
    binding.api.log=[](void*,int,const char*) { ++binding_calls; };
    binding.api.do_command=[](void*,const char*) { ++binding_calls; };
    binding.api.send_packet=[](void*,int,std::uint16_t,const void*,std::size_t) { ++binding_calls;return 0; };
    hailstone_plugin_set_host(&binding.api);
    check(binding_calls==0&&binding.functions.empty()&&binding.commands.empty()&&binding.sent.empty(),
          "binding invoked host services before initialization");
    Host h;
    h.api.world_surface_patch=[](void*,const HailstoneWorldSurfacePatch*,HailstoneWorldSurfacePatchResult*) -> int { return HAILSTONE_WORLD_PATCH_DEFERRED; };
    h.api.measure_binary=[](void*,std::uint32_t,HailstoneBinaryMeasurement*) -> int { return 0; };
    h.api.get_map_policy=[](void*,HailstoneMapPolicy* out) -> int {
        if(!out||out->size<sizeof(*out))return 0;
        *out={};out->size=sizeof(*out);out->revision=37;out->context=91;return 1;
    };
    hailstone_plugin_set_host(&h.api);
    InitializePlugin(); SetGameState(GAMESTATE_INGAME);
    const auto* hooks=hailstone_plugin_hooks();
#ifdef HAILSTONE_NAMEPLATE_DETECTS_INVIS
    check(hooks && hooks->nameplate_status && !hooks->nameplate_status(0,0),"nameplate support before world selection");
#endif
    check(hooks && hooks->map_visible && hooks->map_policy && hooks->merchant_right_click,"missing extension hooks");
    check(hooks->spell_id_limit && hooks->spell_id_limit()==0,"spell expansion before world selection");
    static std::uint32_t limit=100000;
    static int ready=1;
    h.api.spell_id_limit=[](void*) {return limit;};
    h.api.spell_data_ready=[](void*) {return ready;};
    const auto zone_entry=[&](bool advertise, int stream=HAILSTONE_STREAM_ZONE, int direction=HAILSTONE_OUT,
                              std::uint16_t opcode=0x5089, std::size_t size=76) {
        std::array<std::uint8_t,77> bytes{};
        for(std::size_t i=0;i<bytes.size();++i) bytes[i]=static_cast<std::uint8_t>(i+1);
        std::memcpy(bytes.data()+4,"Cleric",7);
        auto expected=bytes;
        if(advertise) std::memcpy(expected.data(),"SPX1",4);
        HailstonePacket entry{opcode,bytes.data(),size};
        check(!OnPacket(stream,direction,&entry),"zone entry was dropped");
        check(entry.size==size && entry.opcode==opcode && bytes==expected,
              "unexpected ZoneEntry change, including name or file checksums");
    };
    zone_entry(false);
    HailstoneItem priced_item{};
    priced_item.size=sizeof(priced_item);
    priced_item.id=10001;
    priced_item.base_value_copper=12034;
    check(!hooks->item_description_append(&priced_item),"item value activated outside Bastion");
    check(hooks->command_line("/twist 1 2")==nullptr && hooks->command_line("/fastcamp")==nullptr,
          "server-specific song or camp commands activated before announcement");
    check(hooks->command_line("/hcl")==nullptr,"corpse shortcut activated before a Bastion announcement");
    check(!hooks->command_line("/pmark skull") && !hooks->command_line("/pmark bar") && !hooks->command_line("/nameplates mark skull") &&
          !hooks->command_line("/targetmark skull") && !hooks->command_line("/smark bar") &&
          !hooks->command_line("/smark skull"),"marks activated outside Bastion");
    check(hooks->command_line("/petinv")==nullptr,"pet inventory shortcut activated before a Bastion announcement");
    check(hooks->command_line("/ej")==nullptr && hooks->command_line("/journal")==nullptr,
          "Expedition Journal aliases activated before a Bastion announcement");
    constexpr auto policy_flags=HAILSTONE_MAP_POLICY_CUSTOM_SPAWNS|HAILSTONE_MAP_POLICY_HIDE_STOCK_NPCS;
    HailstoneMapPolicy policy{};policy.size=sizeof(policy);
    check(hooks->map_policy(&policy)==0&&policy.flags==0,"map ownership began before a Bastion announcement");
    HailstoneSpawn s{}; s.size=sizeof(s); s.id=9; s.incarnation=9; s.is_npc=1;
    check(hooks->map_visible(&s,0)==-1,"addon active before announcement");
    Bytes data(560); text(data,36,"BasDev"); HailstonePacket p{}; p.opcode=0x7ceb; p.data=reinterpret_cast<std::uint8_t*>(data.data()); p.size=data.size();
    OnPacket(HAILSTONE_STREAM_WORLD,HAILSTONE_IN,&p);
    check(hooks->map_visible(&s,0)==0,"selected peer lost visibility policy");
    {
        const auto get_player=h.api.get_player;
        h.api.get_player=[](void*,HailstonePlayer* out) {
            out->spawn_id=7; out->target_id=42; out->in_zone=1; return 1;
        };
        h.api.caps=[](void*) { return HAILSTONE_CAP_READ|HAILSTONE_CAP_TARGET|HAILSTONE_CAP_EXTEND; };
        const auto packets=h.sent.size(), lines=h.commands.size();
        const auto expect=[&](const char* line,std::string_view expected) {
            const auto* replacement=hooks->command_line(line);
            check(replacement && replacement==expected,"incorrect personal mark command routing");
        };
        expect(" /Nameplates MARK  Skull  ","");
        expect("/targetmark SKULL","/target id 42 targetable");
        expect("/pmark moon extra","");
        expect("/targetmark moon","");
        expect("/nameplates targetmark skull","/target id 42 targetable");
        expect("/pmark\tMOON","");
        expect("/targetmark skull","");
        expect("/targetmark moon","/target id 42 targetable");
        OnRemoveSpawn(42);
        expect("/targetmark moon","");
        for(const auto* line:{"/mark","/marknpc 1","/rmarknpc 2","/gmarknpc 3","/clearmarks",
                              "/nameplates settings","/targetmarking skull","/target id 42"})
            check(!hooks->command_line(line),"personal marks captured another command");
        check(h.sent.size()==packets && h.commands.size()==lines,"personal marks sent a packet or nested command");
        h.api.get_player=get_player;
        h.api.caps=nullptr;
    }
#ifdef HAILSTONE_NAMEPLATE_DETECTS_INVIS
    {
        const auto spawn_reader=h.api.get_spawn;
        h.api.get_spawn=[](void*,std::uint32_t id,HailstoneSpawn* out) {
            out->id=id;out->incarnation=87;out->is_npc=1;return 1;
        };
        h.api.caps=[](void*) {return HAILSTONE_CAP_READ|HAILSTONE_CAP_PACKETS|HAILSTONE_CAP_UI|HAILSTONE_CAP_EXTEND;};
        const auto query=hooks->nameplate_status;
        check(query(0,0)==(HAILSTONE_NAMEPLATE_DETECTS_INVIS|HAILSTONE_NAMEPLATE_PACIFIED|HAILSTONE_NAMEPLATE_MEZZED),
              "selected world did not advertise all three nameplate states");
        hailstone::ByteWriter writer;
        writer.le<std::uint32_t>(0x4e505331);
        writer.le<std::uint8_t>(1);writer.le<std::uint8_t>(1);writer.le<std::uint16_t>(1);
        writer.le<std::uint32_t>(1);writer.le<std::uint16_t>(0);writer.le<std::uint16_t>(1);
        writer.le<std::uint16_t>(42);writer.le<std::uint8_t>(3);writer.le<std::uint8_t>(0);
        auto bytes=writer.take();
        HailstonePacket update{0x7d1d,reinterpret_cast<std::uint8_t*>(bytes.data()),bytes.size()};
        OnPacket(HAILSTONE_STREAM_ZONE,HAILSTONE_OUT,&update);
        OnPacket(HAILSTONE_STREAM_WORLD,HAILSTONE_IN,&update);
        check(!query(42,87),"accepted status from wrong stream or direction");
        check(!OnPacket(HAILSTONE_STREAM_ZONE,HAILSTONE_IN,&update) &&
              query(42,87)==(HAILSTONE_NAMEPLATE_PACIFIED|HAILSTONE_NAMEPLATE_MEZZED),
              "incoming NPC effects were dropped or missing");
        OnRemoveSpawn(42);
        check(!query(42,87),"effect survived removal");
        h.api.get_spawn=spawn_reader;
        h.api.caps=nullptr;
    }
#endif
    check(hooks->spell_id_limit()==100000,"Bastion did not request extended spell IDs");
    zone_entry(true);
    zone_entry(false,HAILSTONE_STREAM_WORLD);
    zone_entry(false,HAILSTONE_STREAM_ZONE,HAILSTONE_IN);
    zone_entry(false,HAILSTONE_STREAM_ZONE,HAILSTONE_OUT,0x5088);
    for(std::size_t bytes:{0u,75u,77u}) zone_entry(false,HAILSTONE_STREAM_ZONE,HAILSTONE_OUT,0x5089,bytes);
    HailstonePacket no_data{0x5089,nullptr,76};
    check(!OnPacket(HAILSTONE_STREAM_ZONE,HAILSTONE_OUT,&no_data),"null ZoneEntry dropped");
    for(auto ceiling:{0u,45000u,90000u,100001u}) {limit=ceiling;zone_entry(false);}
    limit=100000;
    ready=0;zone_entry(false);
    ready=1;
    const auto host_size=h.api.size;
    h.api.size=offsetof(PluginHostApi,spell_data_ready);
    check(!hooks->spell_id_limit(),"truncated host requested expansion");
    zone_entry(false);
    h.api.size=host_size;
    const auto saved_ready=h.api.spell_data_ready;
    h.api.spell_data_ready=nullptr;
    check(!hooks->spell_id_limit(),"missing readiness callback requested expansion");
    zone_entry(false);
    h.api.spell_data_ready=saved_ready;
    const auto saved_limit=h.api.spell_id_limit;
    h.api.spell_id_limit=nullptr;
    check(!hooks->spell_id_limit(),"missing limit callback requested expansion");
    zone_entry(false);
    h.api.spell_id_limit=saved_limit;
    check(h.functions.contains("twist") && h.functions.contains("fast_camp"),"new module callbacks missing");
    for(const auto* line:{"/twist help","/sing 1","/stoptwist","/fastcamp","/citadel twist help","/bastion stoptwist","/cit fastcamp cancel"})
        check(hooks->command_line(line)!=nullptr,"song/camp command alias escaped addon routing");
    const auto corpse_alias=[&](const char* line,std::string_view expected) {
        const auto* replacement=hooks->command_line(line);
        check(replacement && replacement==expected,"corpse alias did not route to the native command");
    };
    corpse_alias(" /HCL\t","/hidecorpses looted");
    corpse_alias("/hca","/hidecorpses all");
    corpse_alias("/hcn","/hidecorpses none");
    corpse_alias("/hc","/hidecorpses");
    corpse_alias("/HideCo\tALWAYS","/hidecorpses ALWAYS");
    corpse_alias("/hidec allbutgroup","/hidecorpses allbutgroup");
    check(hooks->command_line("/hidecorpses npc")==nullptr && hooks->command_line("/hclong")==nullptr,
          "corpse aliases intercepted a native or unrelated command");
    const auto oversized=std::string("/hc ")+std::string(1012,'x');
    check(hooks->command_line(oversized.c_str())==nullptr && hooks->command_line("/hcl\n/hcn")==nullptr,
          "corpse aliases rewrote oversized or multiline input");
    check(hooks->map_policy(&policy)==1&&policy.flags==policy_flags&&
          policy.npc_find_mode==HAILSTONE_NPC_FIND_SERVER_ONLY&&
          policy.size==sizeof(policy)&&std::string(policy.name)=="Bastion",
          "selected peer did not publish its authoritative map presentation policy");
#ifdef HAILSTONE_MAP_ACTOR_GUIDES
    check(policy.actor_guides==HAILSTONE_MAP_ACTOR_GUIDES,"extended host lost actor guides");
    policy.size=offsetof(HailstoneMapPolicy,actor_guides);
    policy.actor_guides=37;
    check(hooks->map_policy(&policy)==1&&policy.size==offsetof(HailstoneMapPolicy,actor_guides)&&
          policy.flags==policy_flags&&policy.npc_find_mode==HAILSTONE_NPC_FIND_SERVER_ONLY&&policy.actor_guides==37,
          "96-byte hosts lost server Find or received an out-of-bounds actor-guide field");
#endif
    policy.size=offsetof(HailstoneMapPolicy,npc_find_mode);
    policy.npc_find_mode=37;
    check(hooks->map_policy(&policy)==1&&policy.size==offsetof(HailstoneMapPolicy,npc_find_mode)&&
          policy.flags==(policy_flags|HAILSTONE_MAP_POLICY_DISABLE_NPC_FIND)&&policy.npc_find_mode==37,
          "88-byte hosts lost their NPC Find fallback or received out-of-bounds fields");
    OnBeginZone();
    zone_entry(true);
    policy={};policy.size=sizeof(policy);
    check(hooks->map_policy(&policy)==1&&policy.flags==policy_flags,"zoning released the selected peer's stock-map restrictions");
    check(hooks->map_visible(&s,HAILSTONE_MAP_MARKER)==0&&hooks->map_visible(&s,HAILSTONE_MAP_FIND)==0,
          "zoning selected peer exposed a stale snapshot or another map provider");
    const auto price_text=[&]() {
        const auto* result=hooks->item_description_append(&priced_item);
        return result ? std::string(result) : std::string();
    };
    check(price_text()=="Value: 12pp 3sp 4cp","item details did not format the template value");
    priced_item.base_value_copper=4294967295u;
    check(price_text()=="Value: 4294967pp 2gp 9sp 5cp","large item value overflowed");
    priced_item.size=offsetof(HailstoneItem,base_value_copper);
    check(price_text().empty(),"older host record was read past its end");
    priced_item.size=sizeof(priced_item);
    priced_item.base_value_copper=0;
    check(price_text().empty(),"zero-value item added an empty price");
    SetGameState(GAMESTATE_INGAME);
    const auto player_getter=h.api.get_player;
    h.api.get_player=[](void*,HailstonePlayer*) -> int { throw std::runtime_error("Injected map observation failure"); };
    check(hooks->map_visible(&s,HAILSTONE_MAP_MARKER)==0,"map hook exception escaped or failed open");
    h.api.get_player=player_getter;
    static unsigned moves=0;
    h.api.manual_follow=[](void*,const char*) { ++moves; return 1; };
    check(hooks->command_line("/bastion follow")!=nullptr && moves==0,"opening follow tool moved the player");
    h.api.arg=[](void*,const HailstoneArgs* args,std::size_t index,HailstoneValue* out) { if(index>=args->values.size()) return 0; *out=args->values[index]; return 1; };
    h.api.out_begin_table=[](void*,HailstoneOut*) {}; h.api.out_begin_array=[](void*,HailstoneOut*) {}; h.api.out_end=[](void*,HailstoneOut*) {};
    h.api.out_key=[](void*,HailstoneOut* out,const char* key) { out->key=key; };
    h.api.out_value=[](void*,HailstoneOut* out,const HailstoneValue* value) {
        if(out->key=="name" && value->kind==HAILSTONE_STRING) out->icon_names.emplace_back(value->s);
        if(out->key=="color" && value->kind==HAILSTONE_INT) ++out->shapes;
        if(out->key.empty() && value->kind==HAILSTONE_INT) out->scalar=value->i;
        if(out->key=="panel" && value->kind==HAILSTONE_STRING) out->panel=value->s;
        if(out->key=="shown" && value->kind==HAILSTONE_BOOL) out->shown=value->i!=0;
        if(out->key=="status" && value->kind==HAILSTONE_STRING) out->status=value->s;
        if(out->key=="legacy_checksum" && value->kind==HAILSTONE_STRING) out->checksum=value->s;
        if(out->key=="requires_reconnect" && value->kind==HAILSTONE_BOOL) out->requires_reconnect=value->i!=0;
        if(out->key=="legacy_submitted" && value->kind==HAILSTONE_BOOL) out->legacy_submitted=value->i!=0;
        if(out->key=="accepted" && value->kind==HAILSTONE_BOOL) out->accepted=value->i!=0;
    };
    const auto visibility=[&] {
        const auto function=h.functions.at("ui_visibility");
        HailstoneArgs args; HailstoneOut out;
        check(function.fn(function.self,&args,&out)==1,"shared visibility query failed");
        return out.scalar;
    };
    check((visibility()&0x555)==0x555,"active Bastion session did not expose all six window flags");
    constexpr int wake_hints=1<<12, journal_shown=1<<13, possible_warning=1<<14;
    check((visibility()&(wake_hints|journal_shown|possible_warning))==wake_hints,
          "quiet session missing wake hints or marked an idle tool active");
    {
        constexpr int bar_shown=1<<15;
        const auto bar=h.functions.at("mark_bar");
        const auto press=[&](const char* name,HailstoneOut& out,const char* scope="personal") {
            HailstoneValue value{}; value.kind=HAILSTONE_STRING; value.s=name;
            HailstoneValue audience=value; audience.s=scope;
            HailstoneArgs args{{value,audience}};
            return bar.fn(bar.self,&args,&out);
        };
        const auto packets=h.sent.size(), lines=h.commands.size();
        HailstoneOut icons, result;
        check(!(visibility()&bar_shown) && !press("icons",icons),"mark bar started open");
        hooks->command_line("/targetmark bar");
        hooks->command_line("/pmark bar extra");
        check(!(visibility()&bar_shown),"invalid bar command changed visibility");
        hooks->command_line("/PMARK bAr");
        check((visibility()&bar_shown) && press("icons",icons),"mark bar did not open without a target");
        check(icons.icon_names==std::vector<std::string>{"star","sun","moon","diamond","triangle","cross","skull","sword"} &&
              icons.shapes>=24,"bar did not export the eight icons");
        h.api.get_player=[](void*,HailstonePlayer* out) {
            out->spawn_id=7; out->target_id=43; out->in_zone=1; return 1;
        };
        h.api.caps=[](void*) { return HAILSTONE_CAP_READ|HAILSTONE_CAP_UI|HAILSTONE_CAP_TARGET|HAILSTONE_CAP_EXTEND; };
        check(press("skull",result) && !press("clearall",result) && !press("bar",result),
              "bar failed to restrict clicks to icon names");
        hooks->command_line("/pmark bar");
        check(!(visibility()&bar_shown) && !press("star",result),"closed mark bar accepted a stale click");
        const auto* target=hooks->command_line("/targetmark skull");
        check(target && std::string_view(target)=="/target id 43 targetable",
              "bar click did not assign the current target or hiding the bar cleared it");
        check(h.sent.size()==packets && h.commands.size()==lines,"bar issued a packet or command");
        hooks->command_line("/pmark clearall");
        constexpr int group_bar=1<<16;
        static bool assist=false;
        h.api.caps=[](void*) { return HAILSTONE_CAP_READ|HAILSTONE_CAP_UI|HAILSTONE_CAP_PACKETS|HAILSTONE_CAP_EXTEND; };
        h.api.get_player=[](void*,HailstonePlayer* out) {
            out->spawn_id=7; out->target_id=43; out->in_zone=1; out->in_group=1; return 1;
        };
        h.api.parse=[](void*,const char*,char* out,std::size_t size) {
            const auto* roles=assist?"FALSE TRUE":"FALSE FALSE";
            if (size<=std::strlen(roles)) return -1;
            std::memcpy(out,roles,std::strlen(roles)+1);
            return static_cast<int>(std::strlen(roles));
        };
        hooks->command_line("/smark bar");
        hooks->command_line("/smark skull");
        check(!(visibility()&group_bar) && !press("skull",result,"group") && h.sent.size()==packets,
              "ordinary group member could share a mark");
        assist=true;
        OnPulse();
        const auto before_click=h.sent.size();
        check(std::ranges::none_of(h.sent,[](const auto& sent) { return sent.opcode==0x7d1c; }),
              "role update sent an unrequested shared mark");
        check((visibility()&group_bar) && !(visibility()&bar_shown),"group assist did not get the shared bar");
        check(!press("sun",result,"raid") && !press("sun",result) && press("sun",result,"group"),
              "shared bar ignored the audience of a click");
        check(h.sent.size()==before_click+1 && h.sent.back().opcode==0x7d1c && h.sent.back().bytes.size()==16 &&
              h.sent.back().bytes[6]==std::byte{2} && h.sent.back().bytes[8]==std::byte{43},
              "group assist click sent the wrong symbol or target");
        assist=false;
        press("moon",result,"group");
        check(h.sent.size()==before_click+1 && !(visibility()&group_bar),"a stale assist role authorized another mark");
        hooks->command_line("/smark bar");
        h.sent.resize(packets);
        h.api.parse=nullptr;
        h.api.get_player=player_getter;
        h.api.caps=nullptr;
    }
    constexpr int pet_inventory_shown=1<<7;
    check(!(visibility()&pet_inventory_shown),"pet inventory started open");
    const auto* petinv=hooks->command_line("/petinv");
    check(petinv && !*petinv && (visibility()&pet_inventory_shown),"pet inventory shortcut failed to open the window");
    petinv=hooks->command_line("/PETINV");
    check(petinv && !*petinv && (visibility()&pet_inventory_shown),"repeating the shortcut closed pet inventory");
    const auto* petinventory=hooks->command_line("/petinventory");
    check(petinventory && !*petinventory && !(visibility()&pet_inventory_shown),"existing pet inventory command lost its toggle");
    const auto journal=h.functions.at("expedition_journal");
    HailstoneValue journal_action{}; journal_action.kind=HAILSTONE_STRING;
    HailstoneValue visible_only{}; visible_only.kind=HAILSTONE_STRING; visible_only.s="visible";
    for(const auto* line:{"/expeditionjournal","/EJ\t","/journal"}) {
        journal_action.s="close";
        HailstoneArgs close{{journal_action}}; HailstoneOut closed;
        check(journal.fn(journal.self,&close,&closed)==1,"failed to close the Expedition Journal for alias testing");
        check(!(visibility()&journal_shown),"closed Journal still requested updates");
        journal_action.s="window";
        HailstoneArgs window{{journal_action,visible_only}}; HailstoneOut current;
        check(journal.fn(journal.self,&window,&current)==0,"Expedition Journal was open before the command");
        const auto* replacement=hooks->command_line(line);
        check(replacement && !*replacement && journal.fn(journal.self,&window,&current)==1 && current.shown,
              "Expedition Journal command failed to open its window");
        check(visibility()&journal_shown,"opened Journal did not wake");
        replacement=hooks->command_line(line);
        check(replacement && !*replacement && journal.fn(journal.self,&window,&current)==1 && current.shown,
              "repeating the Expedition Journal command closed its window");
    }
    h.sent.clear();
    for(const auto* destination:{"settings","commands","tools"}) {
        HailstoneValue operation{},argument{}; operation.kind=argument.kind=HAILSTONE_STRING; operation.s="open"; argument.s=destination;
        HailstoneArgs args{{operation,argument}}; HailstoneOut out;
        const auto function=h.functions.at("citadel"); check(function.fn(function.self,&args,&out)==1,"hub action failed");
        check(out.shown && out.panel==destination,"tool card did not open its destination page");
        check((visibility()&3)==3,"shared visibility failed to reflect a hub open");
    }
    check(!h.functions.contains("sentinel") && !h.functions.contains("nameplates"),"excluded addon bundled");
    Bytes zone(76); p.opcode=0x5089; p.data=reinterpret_cast<std::uint8_t*>(zone.data()); p.size=zone.size();
    OnPacket(HAILSTONE_STREAM_ZONE,HAILSTONE_OUT,&p); check(zone==Bytes(76),"empty name announced spell support");
    zone.assign(76,std::byte{1});p.data=reinterpret_cast<std::uint8_t*>(zone.data());
    OnPacket(HAILSTONE_STREAM_ZONE,HAILSTONE_OUT,&p);
    check(zone==Bytes(76,std::byte{1}),"unterminated name announced spell support");
    p.opcode=0x7d1d; check(!OnPacket(HAILSTONE_STREAM_ZONE,HAILSTONE_IN,&p),"nameplate stream consumed");
    data.assign(560,std::byte{}); text(data,36,"OtherWorld"); p.opcode=0x7ceb; p.data=reinterpret_cast<std::uint8_t*>(data.data()); p.size=data.size();
    OnPacket(HAILSTONE_STREAM_WORLD,HAILSTONE_IN,&p); check(hooks->map_visible(&s,0)==-1,"world switch leaked policy");
    check(visibility()==0,"world switch leaked shared Bastion visibility");
    check(hooks->command_line("/twist 1 2")==nullptr && hooks->command_line("/fastcamp")==nullptr,
          "server-specific song or camp command survived a world switch");
    check(hooks->command_line("/hcl")==nullptr,"corpse shortcut survived a world switch");
    policy={};policy.size=sizeof(policy);
    check(hooks->map_policy(&policy)==0&&policy.flags==0,"non-Bastion world retained stock-map restrictions");
    ShutdownPlugin(); check(h.functions.empty(),"unload left UI callbacks");
    const auto policy_reader=h.api.get_map_policy;
    for(const auto table_size:{offsetof(PluginHostApi,get_raid_data_bulk),offsetof(PluginHostApi,get_map_policy),sizeof(PluginHostApi)}) {
        h.api.size=static_cast<std::uint32_t>(table_size);
        h.api.get_map_policy=table_size==sizeof(PluginHostApi)?nullptr:policy_reader;
        InitializePlugin(); SetGameState(GAMESTATE_INGAME);
        data.assign(560,std::byte{}); text(data,36,"BasDev"); p.data=reinterpret_cast<std::uint8_t*>(data.data()); p.size=data.size();
        OnPacket(HAILSTONE_STREAM_WORLD,HAILSTONE_IN,&p);
        check(hooks->map_visible(&s,0)==-1,"host without usable map-policy service partially activated Bastion");
        policy={};policy.size=sizeof(policy);
        check(hooks->map_policy(&policy)==0&&policy.flags==0,"unsupported host retained a partial map presentation policy");
        ShutdownPlugin(); check(h.functions.empty(),"old host unload left callbacks");
    }
    static_assert(offsetof(HailstoneMapPolicy,revision)==72);
    static_assert(offsetof(HailstoneMapPolicy,context)==80);
    static_assert(offsetof(HailstoneMapPolicy,npc_find_mode)==88);
#ifdef HAILSTONE_MAP_ACTOR_GUIDES
    static_assert(offsetof(HailstoneMapPolicy,actor_guides)==96);
    static_assert(sizeof(HailstoneMapPolicy)==104);
#else
    static_assert(sizeof(HailstoneMapPolicy)==96);
#endif
    struct PolicyReaderCase {
        const char* name;
        decltype(h.api.get_map_policy) reader;
        bool accepted;
    };
    const PolicyReaderCase reader_cases[]={
        {"full map policy",policy_reader,true},
        {"legacy 96-byte policy with host context",[](void*,HailstoneMapPolicy* out) -> int {
            if (!legacy_map_policy_read(out,96)) return 0;
            out->context=91;return 1;
        },true},
        {"legacy 88-byte policy with host context",[](void*,HailstoneMapPolicy* out) -> int {
            if (!legacy_map_policy_read(out,offsetof(HailstoneMapPolicy,npc_find_mode))) return 0;
            out->context=91;return 1;
        },true},
        {"full result without host context",[](void*,HailstoneMapPolicy* out) -> int {
            *out={};out->size=sizeof(*out);out->revision=37;return 1;
        },false},
        {"original 72-byte prefix",[](void*,HailstoneMapPolicy* out) -> int {
            std::memset(out,0,offsetof(HailstoneMapPolicy,revision));
            out->size=static_cast<std::uint32_t>(offsetof(HailstoneMapPolicy,revision));return 1;
        },false},
        {"80-byte revision-only prefix",[](void*,HailstoneMapPolicy* out) -> int {
            std::memset(out,0,offsetof(HailstoneMapPolicy,context));
            out->size=static_cast<std::uint32_t>(offsetof(HailstoneMapPolicy,context));return 1;
        },false},
        {"legacy 72-byte give preserves caller size",[](void*,HailstoneMapPolicy* out) -> int {
            return legacy_map_policy_read(out,offsetof(HailstoneMapPolicy,revision));
        },false},
        {"legacy 80-byte give preserves caller size",[](void*,HailstoneMapPolicy* out) -> int {
            return legacy_map_policy_read(out,offsetof(HailstoneMapPolicy,context));
        },false},
        {"failed map-policy read",[](void*,HailstoneMapPolicy* out) -> int {
            out->size=sizeof(*out);return 0;
        },false},
        {"throwing map-policy reader",[](void*,HailstoneMapPolicy*) -> int {
            throw std::runtime_error("Injected map-policy reader failure");
        },false},
        {"full map-policy reader restored",policy_reader,true}
    };
    h.api.size=sizeof(h.api);
    for(const auto& test:reader_cases) {
        h.api.get_map_policy=test.reader;
        InitializePlugin();SetGameState(GAMESTATE_INGAME);
        data.assign(560,std::byte{});text(data,36,"BasDev");
        p.opcode=0x7ceb;p.data=reinterpret_cast<std::uint8_t*>(data.data());p.size=data.size();
        OnPacket(HAILSTONE_STREAM_WORLD,HAILSTONE_IN,&p);
        const auto because=[&](const char* detail) { return std::string(test.name)+": "+detail; };
        check(hooks->map_visible(&s,HAILSTONE_MAP_MARKER)==(test.accepted?0:-1),
              because("map activation ignored the negotiated result extent").c_str());
        policy={};policy.size=sizeof(policy);
        const auto owns_map=hooks->map_policy(&policy);
        check(test.accepted ? owns_map==1&&policy.flags==policy_flags&&
                              policy.npc_find_mode==HAILSTONE_NPC_FIND_SERVER_ONLY&&std::string(policy.name)=="Bastion" :
                              owns_map==0&&policy.flags==0,
              because("unsupported map reader left presentation ownership active").c_str());
        check((hooks->command_line("/bastion settings")!=nullptr)==test.accepted,
              because("command activation disagrees with map-policy service support").c_str());
        ShutdownPlugin();check(h.functions.empty(),because("unload left callbacks").c_str());
    }

    struct ServerFixture { const char* host; const char* world; bool already_in_zone; };
    static ServerFixture server{};
    h.api.server_info=[](void*,HailstoneServer* out) {
        std::copy_n(server.host,std::strlen(server.host)+1,out->host);
        std::copy_n(server.world,std::strlen(server.world)+1,out->world);
        return 1;
    };
    h.api.get_player=[](void*,HailstonePlayer* out) {
        out->game_state=server.already_in_zone?GAMESTATE_INGAME:GAMESTATE_PRECHARSELECT;
        out->in_zone=server.already_in_zone;
        return 1;
    };
    h.api.get_map_policy=policy_reader;
    const auto active = [&] { return hooks->command_line("/bastion settings")!=nullptr; };
    server={"login.bastiongame.com","Bastion - Production",true};
#ifdef BASTION_OPTIONAL_ADDON_UCS
    {
        static std::vector<std::uint32_t> requests;
        h.api.set_addon_ucs_per_minute=[](void*,std::uint32_t value) { requests.push_back(value); return 1; };
        h.api.size=offsetof(PluginHostApi,set_addon_ucs_per_minute);
        InitializePlugin();
        check(active(),"an older client lost Bastion support without a UCS default service");
        ShutdownPlugin();
        check(requests.empty(),"Bastion called beyond the older client's host table");
        h.api.size=sizeof(h.api);

        server.already_in_zone=false;
        InitializePlugin();
        const auto announce_peer=[&](const char* name) {
            Bytes world(560); text(world,36,name);
            HailstonePacket event{0x7ceb,reinterpret_cast<std::uint8_t*>(world.data()),world.size()};
            OnPacket(HAILSTONE_STREAM_WORLD,HAILSTONE_IN,&event);
        };
        announce_peer("OtherWorld");
        h.api.get_map_policy=nullptr;
        announce_peer("BasDev");
        check(requests.empty(),"unrelated or unsupported world requested a UCS default");
        h.api.get_map_policy=policy_reader;
        announce_peer("BasDev");
        SetGameState(GAMESTATE_INGAME);
        check(requests==std::vector<std::uint32_t>{1000},"Bastion should request the UCS default once at selection");
        announce_peer("OtherWorld");
        check(requests==std::vector<std::uint32_t>{1000,0},"switching worlds left the Bastion UCS default in effect");
        ShutdownPlugin();

        requests.clear();
        server.already_in_zone=true;
        InitializePlugin();
        check(requests==std::vector<std::uint32_t>{1000},"late Bastion selection missed its UCS default");
        ShutdownPlugin();
        check(requests==std::vector<std::uint32_t>{1000,0},"unloading did not withdraw the Bastion UCS default");
        h.api.set_addon_ucs_per_minute=nullptr;
    }
#endif
    InitializePlugin();
    check(active(),"late load in the Bastion production zone did not activate");
    data.assign(560,std::byte{});text(data,36,"OtherWorld");
    p.opcode=0x7ceb;p.data=reinterpret_cast<std::uint8_t*>(data.data());p.size=data.size();
    OnPacket(HAILSTONE_STREAM_WORLD,HAILSTONE_IN,&p);SetGameState(GAMESTATE_INGAME);
    check(!active(),"fallback overrode an explicit non-Bastion announcement");
    check(!hooks->spell_id_limit(),"another world retained Bastion spell expansion");
    zone_entry(false);
    ShutdownPlugin();

    server.already_in_zone=false;
    InitializePlugin();
    check(!active(),"late fallback ran before zone-in");
    SetGameState(GAMESTATE_INGAME);
    check(active(),"late fallback failed on the Bastion zone-in event");
    ShutdownPlugin();

    for(const auto& unrelated:{ServerFixture{"localhost","Bastion - Production",true},
                              ServerFixture{"login.bastiongame.com","Unrelated World",true}}) {
        server=unrelated;
        InitializePlugin();SetGameState(GAMESTATE_INGAME);
        check(!active(),"late fallback accepted an unrelated server");
        ShutdownPlugin();
    }

    static unsigned measurements=0;
    h.api.abi=HAILSTONE_PLUGIN_ABI;
    h.api.measure_binary=[](void*,std::uint32_t kind,HailstoneBinaryMeasurement* out) -> int {
        ++measurements;
        check(kind==HAILSTONE_BINARY_CALLING_PLUGIN,"legacy route measured an unrelated binary");
        *out={};out->size=sizeof(*out);out->kind=kind;out->byte_count=123456;
        out->fnv1a63=0x123456789abcdef;out->sha256[0]=1;return 1;
    };
    server={"login.bastiongame.com","Bastion - Production",false};
    InitializePlugin();
    check(!active(),"initialization activated the addon without a login checkpoint");
    Bytes checksum(8);put(checksum,0,17,8);const auto original=checksum;
    p={};p.opcode=0x0f13;p.data=reinterpret_cast<std::uint8_t*>(checksum.data());p.size=checksum.size();
    const auto checkpoint=p;
    h.sent.clear();
    check(OnPacket(HAILSTONE_STREAM_ZONE,HAILSTONE_OUT,&p)==0&&measurements==0,
          "zone traffic triggered the WORLD DLL check");
    check(OnPacket(HAILSTONE_STREAM_WORLD,HAILSTONE_IN,&p)==0&&measurements==0,
          "incoming traffic triggered the DLL check");
    h.during_send=[&] {
        HailstonePacket nested{};nested.opcode=0x7d1a;
        check(OnPacket(HAILSTONE_STREAM_WORLD,HAILSTONE_OUT,&nested)==0,"addon consumed its own outgoing report");
        check(OnPacket(HAILSTONE_STREAM_WORLD,HAILSTONE_OUT,&p)==0,"recursive checkpoint was consumed");
    };
    check(OnPacket(HAILSTONE_STREAM_WORLD,HAILSTONE_OUT,&p)==0,"legacy report consumed the original CRC1");
    check(active()&&measurements==1&&h.sent.size()==1,"late login activation did not submit exactly one DLL report");
    check(p.opcode==checkpoint.opcode&&p.data==checkpoint.data&&p.size==checkpoint.size&&checksum==original,
          "legacy report modified the original checksum packet");
    check(h.sent[0].opcode==0x7d1a&&h.sent[0].bytes.size()==16,"legacy WORLD report has the wrong envelope");
    hailstone::ByteReader report(h.sent[0].bytes.data(),h.sent[0].bytes.size());
    check(report.le<std::uint32_t>()==0x43495431&&report.le<std::uint32_t>()==2&&
          report.le<std::uint64_t>()==0x123456789abcdef,"legacy route did not send the measured module checksum");
    h.during_send={};
    p.opcode=0x578f;
    check(OnPacket(HAILSTONE_STREAM_WORLD,HAILSTONE_OUT,&p)==0&&measurements==1&&h.sent.size()==1,
          "EnterWorld repeated the DLL measurement or report");
    p.opcode=0x7a09;
    OnPacket(HAILSTONE_STREAM_WORLD,HAILSTONE_OUT,&p);
    check(!active(),"new WORLD login retained the previous integrity session");
    p.opcode=0x578f;
    check(OnPacket(HAILSTONE_STREAM_WORLD,HAILSTONE_OUT,&p)==0&&measurements==2&&h.sent.size()==2,
          "EnterWorld fallback failed to start the next login's DLL report");
    ShutdownPlugin();

    InitializePlugin();h.sent.clear();
    data.assign(560,std::byte{});text(data,36,"OtherWorld");
    p.opcode=0x7ceb;p.data=reinterpret_cast<std::uint8_t*>(data.data());p.size=data.size();
    OnPacket(HAILSTONE_STREAM_WORLD,HAILSTONE_IN,&p);
    p.opcode=0x0f13;
    check(OnPacket(HAILSTONE_STREAM_WORLD,HAILSTONE_OUT,&p)==0&&!active()&&measurements==2&&h.sent.empty(),
          "login fallback overrode an explicit unrelated WORLD announcement");
    ShutdownPlugin();
    server={"localhost","Bastion - Production",false};
    InitializePlugin();
    p.opcode=0x578f;
    check(OnPacket(HAILSTONE_STREAM_WORLD,HAILSTONE_OUT,&p)==0&&!active()&&measurements==2&&h.sent.empty(),
          "legacy login fallback accepted an unrelated endpoint");
    ShutdownPlugin();

    const auto integrity_state=[&] {
        HailstoneValue operation{};operation.kind=HAILSTONE_STRING;operation.s="state";
        HailstoneArgs args{{operation}};HailstoneOut out;
        const auto function=h.functions.at("integrity");
        check(function.fn(function.self,&args,&out)==1,"integrity state callback became unavailable");
        return out;
    };
    const auto world_out=[&](std::uint16_t opcode,Bytes& body) {
        const auto original_body=body;
        HailstonePacket outgoing{opcode,reinterpret_cast<std::uint8_t*>(body.data()),body.size()};
        const auto original_packet=outgoing;
        check(OnPacket(HAILSTONE_STREAM_WORLD,HAILSTONE_OUT,&outgoing)==0&&body==original_body&&
              outgoing.opcode==original_packet.opcode&&outgoing.data==original_packet.data&&outgoing.size==original_packet.size,
              "integrity login routing consumed or modified the caller's original WORLD packet");
    };
    const auto announce=[&] {
        Bytes announcement(560);text(announcement,36,"Bastion");
        HailstonePacket incoming{0x7ceb,reinterpret_cast<std::uint8_t*>(announcement.data()),announcement.size()};
        check(OnPacket(HAILSTONE_STREAM_WORLD,HAILSTONE_IN,&incoming)==0,"integrity routing consumed WORLD announcement");
    };
    server={"login.bastiongame.com","Bastion - Production",true};
    InitializePlugin();h.sent.clear();const auto late_measurements=measurements;
    check(active()&&integrity_state().requires_reconnect&&!integrity_state().legacy_submitted,
          "late in-zone load did not expose its missed fresh-login checkpoint");
    Bytes login(464);put(login,188,1,1);Bytes enter;
    world_out(0x7a09,login);SetGameState(GAMESTATE_PRECHARSELECT);announce();
    world_out(0x578f,enter);SetGameState(GAMESTATE_INGAME);h.now+=10000;OnPulse();
    check(measurements==late_measurements&&h.sent.empty()&&integrity_state().requires_reconnect,
          "late-load zoning fallback sent an integrity report that WORLD will ignore during transfer");
    put(login,188,0,1);world_out(0x7a09,login);SetGameState(GAMESTATE_PRECHARSELECT);announce();
    world_out(0x0f13,checksum);SetGameState(GAMESTATE_INGAME);
    const auto fresh=integrity_state();
    check(measurements==late_measurements+1&&h.sent.size()==1&&fresh.legacy_submitted&&!fresh.requires_reconnect&&
          !fresh.accepted&&fresh.checksum=="81985529216486895",
          "returning through full login did not submit and expose the exact calling-addon checksum");
    for(unsigned n=0;n<3;++n) {
        put(login,188,1,1);world_out(0x7a09,login);SetGameState(GAMESTATE_PRECHARSELECT);announce();
        world_out(0x578f,enter);SetGameState(GAMESTATE_INGAME);h.now+=10000;OnPulse();
        const auto current=integrity_state();
        check(measurements==late_measurements+1&&h.sent.size()==1&&current.legacy_submitted&&
              !current.requires_reconnect&&!current.accepted&&current.checksum==fresh.checksum&&current.status==fresh.status,
              "ordinary zoning retired, rehashed or retransmitted the original fresh-login receipt");
    }
    // Only the exact wire record and its actual zoning byte may preserve a receipt.
    for(const std::size_t size:{std::size_t{0},std::size_t{188},std::size_t{189},std::size_t{463}}) {
        Bytes truncated_login(size);
        if(size>188)put(truncated_login,188,1,1);
        const auto old_measurements=measurements;
        const auto old_sent=h.sent.size();
        world_out(0x7a09,truncated_login);announce();world_out(0x0f13,checksum);
        check(measurements==old_measurements+1&&h.sent.size()==old_sent+1,
              "an absent/truncated LoginInfo record was misread as a zoning login");
    }
    login.assign(464,std::byte{});put(login,187,1,1);
    const auto old_measurements=measurements;
    const auto old_sent=h.sent.size();
    world_out(0x7a09,login);announce();world_out(0x0f13,checksum);
    check(measurements==old_measurements+1&&h.sent.size()==old_sent+1,
          "a byte outside LoginInfo.zoning preserved an earlier login's receipt");
    ShutdownPlugin();
    InitializePlugin();
    h.api.remove_ui_function=[](void* raw,const char* name) {
        auto& functions=static_cast<Host*>(raw)->functions;
        functions.erase(name);
        if (std::string_view(name)=="citadel") throw std::runtime_error("fixture removal failure");
    };
    ShutdownPlugin();
    check(h.functions.empty(),"an early unload failure skipped an unrelated module");
    std::cout<<checks<<" plugin checks passed\n"; return 0;
} catch(const std::exception& e) { std::cerr<<e.what()<<'\n'; return 1; } }
