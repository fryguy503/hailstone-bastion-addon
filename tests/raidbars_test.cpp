#include "raidbars.h"
#include <algorithm>
#include <chrono>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <iterator>
#include <map>
#include <stdexcept>
#include <utility>

struct HailstoneArgs { std::vector<HailstoneValue> values; };
struct Node { std::string text;std::int64_t integer=0;std::map<std::string,Node> fields;std::vector<Node> array;bool is_array=false;int kind=0; };
struct HailstoneOut { Node root;std::vector<Node*> stack;std::string key; };
namespace {
unsigned checks=0;
void check(bool value,const char* why){++checks;if(!value)throw std::runtime_error(why);}
Node& next(HailstoneOut& out){
    if(out.stack.empty())return out.root;
    auto& parent=*out.stack.back();if(parent.is_array){parent.array.emplace_back();return parent.array.back();}
    return parent.fields[std::exchange(out.key,{})];
}
HailstoneValue text(const char* value){HailstoneValue out{};out.kind=HAILSTONE_STRING;out.s=value;return out;}
HailstoneValue number(std::int64_t value){HailstoneValue out{};out.kind=HAILSTONE_INT;out.i=value;return out;}
HailstoneValue boolean(bool value){HailstoneValue out{};out.kind=HAILSTONE_BOOL;out.i=value;return out;}
struct Host {
    PluginHostApi api{};HailstonePlayer player{};std::vector<HS_BulkRaidData> members;std::map<std::uint32_t,HailstoneSpawn> actors;
    unsigned selected=0,moved=0;std::uint32_t selected_id=0;bool active=true,native_moves=true;std::vector<std::string> commands;
    std::string message;
    std::int32_t last_destination=0;
    bool truncated_roster=false, extended_record=false;
    std::uint32_t capabilities=HAILSTONE_CAP_READ|HAILSTONE_CAP_CHAT;
    HailstoneUiFn function=nullptr;void* user=nullptr;
    HailstoneUiFn stock_function=nullptr;void* stock_user=nullptr;
    HailstoneUiFn flags_function=nullptr;void* flags_user=nullptr;
    bool accept_stock_function=true;
    bool directory_available=true,server_available=true;
    std::uint64_t context=71,now=1000;
    unsigned roster_reads=0,spawn_reads=0,walk_reads=0,directory_reads=0;
    std::filesystem::path path=std::filesystem::temp_directory_path()/
        ("hailstone-raidbars-"+std::to_string(std::chrono::steady_clock::now().time_since_epoch().count()));
    std::filesystem::path cleanup_root=path;
    Host(){
        std::filesystem::create_directories(path);api.size=sizeof(api);api.host=this;
        api.caps=[](void* h){return static_cast<Host*>(h)->capabilities;};
        player.size=sizeof(player);player.spawn_id=1;player.in_zone=1;player.in_raid=1;player.game_state=GAMESTATE_INGAME;
        for(std::uint32_t id=1;id<=3;++id){
            HS_BulkRaidData member{};
            member.group=0;member.classID=static_cast<std::int32_t>(id);member.spawnID=id==3?0:id;
            member.flags=id==1?HS_BULK_RAID_LEADER:0;
            const std::string label=id==1?"Self":id==2?"Healer":"Off-zone member";
            std::memcpy(member.name,label.c_str(),label.size()+1);members.push_back(member);
            if (member.spawnID) {
                HailstoneSpawn actor{};
                actor.size=sizeof(actor);actor.id=id;actor.incarnation=id*10;
                actor.observation_flags=HAILSTONE_SPAWN_HP_KNOWN;
                std::memcpy(actor.name,label.c_str(),label.size()+1);
                actors.emplace(id,actor);
            }
        }
        api.get_player=[](void* h,HailstonePlayer* out){
            if(!out || out->size!=sizeof(*out))return 0;
            *out=static_cast<Host*>(h)->player;return 1;
        };
        api.write_chat=[](void* h,const char* line,std::uint32_t){static_cast<Host*>(h)->message=line;};
        api.get_raid_data_bulk=[](void* h,unsigned char* out,std::int32_t size) -> std::int32_t {
            auto& fixture=*static_cast<Host*>(h);++fixture.roster_reads;
            HS_BulkRaidHeader header{};
            header.size=HS_BULK_RAID_HEADER_SIZE;
            header.version=1;
            header.active=fixture.active;
            header.total=fixture.active?static_cast<std::uint32_t>(fixture.members.size()):0;
            header.count=fixture.truncated_roster&&header.total?header.total-1:header.total;
            header.recordSize=HS_BULK_RAID_RECORD_SIZE+(fixture.extended_record?8:0);
            const auto bytes=static_cast<std::int32_t>(header.size+header.count*header.recordSize);
            if (size<bytes) return 0;
            std::memset(out,0,static_cast<std::size_t>(bytes));
            std::memcpy(out,&header,sizeof(header));
            for (std::size_t index=0;index<header.count;++index)
                std::memcpy(out+header.size+index*header.recordSize,&fixture.members[index],sizeof(HS_BulkRaidData));
            return bytes;
        };
        api.get_spawn=[](void* h,std::uint32_t id,HailstoneSpawn* out){auto& fixture=*static_cast<Host*>(h);++fixture.spawn_reads;auto& received=fixture.actors;const auto it=received.find(id);if(it==received.end())return 0;*out=it->second;return 1;};
        api.next_spawn=[](void* h,std::uint32_t after,HailstoneSpawn* out){auto& fixture=*static_cast<Host*>(h);++fixture.walk_reads;auto& received=fixture.actors;const auto it=received.upper_bound(after);if(it==received.end())return 0;*out=it->second;return 1;};
        api.select_raid_member=[](void* h,std::uint32_t id,std::uint64_t incarnation){auto& fixture=*static_cast<Host*>(h);const auto found=fixture.actors.find(id);if(found==fixture.actors.end()||incarnation!=found->second.incarnation)return 0;++fixture.selected;fixture.selected_id=id;fixture.player.target_id=id;return 1;};
        api.raid_action=[](void* h,const char*,std::uint32_t action,std::int32_t group){
            auto& fixture=*static_cast<Host*>(h);
            if(action!=HAILSTONE_RAID_MOVE||group< -1||group>11||!fixture.native_moves)return 0;
            ++fixture.moved;fixture.last_destination=group;return 1;
        };
        api.do_command=[](void* h,const char* line){static_cast<Host*>(h)->commands.emplace_back(line);};
        api.add_ui_function=[](void* h,const char* name,HailstoneUiFn fn,void* callback_user){auto& fixture=*static_cast<Host*>(h);
            if(std::string_view(name)=="raidbars"){fixture.function=fn;fixture.user=callback_user;}
            else if(std::string_view(name)=="raidbar_flags"){fixture.flags_function=fn;fixture.flags_user=callback_user;}
            else{check(std::string_view(name)=="raid_manager_action","wrong UI function");if(!fixture.accept_stock_function)return 0;fixture.stock_function=fn;fixture.stock_user=callback_user;}return 1;};
        api.remove_ui_function=[](void* h,const char* name){auto& fixture=*static_cast<Host*>(h);
            if(std::string_view(name)=="raidbars")fixture.function=nullptr;
            else if(std::string_view(name)=="raidbar_flags")fixture.flags_function=nullptr;
            else fixture.stock_function=nullptr;};
        api.arg=[](void*,const HailstoneArgs* args,std::size_t i,HailstoneValue* out){if(i>=args->values.size())return 0;*out=args->values[i];return 1;};
        api.out_begin_table=[](void*,HailstoneOut* out){out->stack.push_back(&next(*out));};
        api.out_begin_array=[](void*,HailstoneOut* out){auto& node=next(*out);node.is_array=true;out->stack.push_back(&node);};
        api.out_key=[](void*,HailstoneOut* out,const char* key){out->key=key;};
        api.out_value=[](void*,HailstoneOut* out,const HailstoneValue* value){auto& node=next(*out);node.kind=value->kind;node.integer=value->i;if(value->kind==HAILSTONE_STRING)node.text=value->s;};
        api.out_end=[](void*,HailstoneOut* out){out->stack.pop_back();};
        api.character_config_dir=[](void* h,char* out,std::size_t size){auto& fixture=*static_cast<Host*>(h);++fixture.directory_reads;if(!fixture.directory_available)return 0;const auto p=fixture.path.u8string();if(p.size()>=size)return 0;std::memcpy(out,p.c_str(),p.size()+1);return static_cast<int>(p.size());};
        api.server_info=[](void* h,HailstoneServer* out){if(!static_cast<Host*>(h)->server_available)return 0;*out={};out->size=sizeof(*out);return 1;};
        api.get_map_policy=[](void* h,HailstoneMapPolicy* out){*out={};out->size=sizeof(*out);out->context=static_cast<Host*>(h)->context;return 1;};
    }
    ~Host(){std::error_code error;std::filesystem::remove_all(cleanup_root,error);}
    Node call(std::initializer_list<HailstoneValue> values){HailstoneArgs args{values};HailstoneOut out;check(function&&function(user,&args,&out)==1,"missing UI result");return out.root;}
    std::int64_t flags(bool panel=false){HailstoneArgs args;HailstoneOut out;
        if(panel)args.values.push_back(boolean(true));
        check(flags_function&&flags_function(flags_user,&args,&out)==1&&out.root.kind==HAILSTONE_INT,"missing scalar raid flags");return out.root.integer;}
    Node stock(const char* action,const char* phase,const char* name="",const char* review_token="",const char* window="RaidWindow"){
        const auto id="bastion.manager."+std::string(action);HailstoneArgs args{{text(window),text(id.c_str()),text(phase),text(name),text(review_token)}};
        HailstoneOut out;check(stock_function&&stock_function(stock_user,&args,&out)==1,"missing stock action result");return out.root;
    }
};
std::string contents(const std::filesystem::path& file){
    std::ifstream input(file);
    return {std::istreambuf_iterator<char>(input),std::istreambuf_iterator<char>()};
}
void settings_directory_lifetime(){
    Host fixture;fixture.path=fixture.cleanup_root/"profile-a";
    bastion::raidbars::Adapter adapter;
    adapter.set_host(&fixture.api);adapter.initialize();adapter.peer(true);adapter.game_state(GAMESTATE_INGAME);
    const auto set=[&](std::int64_t threshold){return fixture.call({text("set"),text("threshold"),number(threshold)}).fields.at("ok").integer==1;};
    check(set(47),"profile A settings could not be primed");
    const auto first_file=fixture.path/"raidbars.cfg";
    const auto first=contents(first_file);
    check(!first.empty()&&first.find("threshold=47\n")!=std::string::npos,"profile A settings fixture missing");
    // All public names and actor/zone fields stay identical; only the opaque host context changes.
    fixture.path=fixture.cleanup_root/"profile-b";++fixture.context;
    fixture.directory_available=false;
    check(!set(52)&&contents(first_file)==first&&!std::filesystem::exists(fixture.path/"raidbars.cfg"),
          "failed profile B path resolution wrote profile A settings");
    fixture.directory_available=true;fixture.server_available=false;
    check(!set(53)&&contents(first_file)==first,"missing server scope reused profile A's writable path");
    fixture.server_available=true;
    check(set(62)&&contents(first_file)==first&&contents(fixture.path/"raidbars.cfg").find("threshold=62\n")!=std::string::npos,
          "profile B did not recover its own settings path");
    const auto second=contents(fixture.path/"raidbars.cfg");
    fixture.context=0;
    check(!set(64)&&contents(first_file)==first&&contents(fixture.path/"raidbars.cfg")==second,
          "zero host context reused a previously writable raid settings path");
    fixture.context=73;
    check(fixture.call({text("state")}).fields.at("settings").fields.at("threshold").integer==62,
          "restored context did not reload profile B settings");
    auto reads=fixture.directory_reads;
    adapter.begin_zone();adapter.game_state(GAMESTATE_INGAME);fixture.call({text("status")});
    check(fixture.directory_reads==reads+1,"zone lifecycle reused an old cached path without querying the host");
    reads=fixture.directory_reads;adapter.peer(false);adapter.peer(true);adapter.game_state(GAMESTATE_INGAME);
    check(fixture.call({text("state")}).fields.at("settings").fields.at("threshold").integer==62&&fixture.directory_reads==reads+1,
          "peer lifecycle did not retire the path and reload current settings");
    reads=fixture.directory_reads;adapter.game_state(GAMESTATE_CHARSELECT);adapter.game_state(GAMESTATE_INGAME);
    fixture.call({text("status")});
    check(fixture.directory_reads==reads+1,"game-state lifecycle retained the previous path cache");
    reads=fixture.directory_reads;adapter.set_host(&fixture.api);adapter.initialize();adapter.peer(true);adapter.game_state(GAMESTATE_INGAME);
    fixture.call({text("status")});
    check(fixture.directory_reads==reads+1,"same-pointer host rebinding retained the previous path cache");
    // Removal of this test-owned directory must not turn a valid cached path into a permanent write failure.
    std::filesystem::remove_all(fixture.path);
    check(set(63)&&contents(first_file)==first&&contents(fixture.path/"raidbars.cfg").find("threshold=63\n")!=std::string::npos,
          "explicit save did not recreate a removed profile directory");
    adapter.shutdown();
}
void overlay_commands(){
    Host fixture;bastion::raidbars::Adapter adapter;
    adapter.set_host(&fixture.api);adapter.initialize();adapter.peer(true);adapter.game_state(GAMESTATE_INGAME);
    check((fixture.flags()&7)==3,"raid bars started enabled");
    check(adapter.command("on") && fixture.message=="Raid bars on." && (fixture.flags()&7)==7,
          "/raidbars on did not enable the live overlay");
    check(adapter.command("status") && fixture.message.starts_with("Raid bars on, 3 raid members, 3 rows"),
          "status did not report enabled raid bars and the roster");
    check(adapter.command("manage on") && adapter.command("off") && (fixture.flags()&7)==7 &&
          fixture.message=="Raid bars will turn off when raid management ends.","management override was not explained");
    check(adapter.command("manage off") && (fixture.flags()&7)==3,"management did not restore the saved switch");
    check(adapter.command("on") && adapter.command("off") && fixture.message=="Raid bars off." &&
          (fixture.flags()&7)==3,"/raidbars off left the overlay enabled");
    fixture.player.in_raid=0;fixture.active=false;
    check(adapter.command("toggle") && fixture.message=="Raid bars on. You are not in a raid." &&
          (fixture.flags()&7)==1,"toggle showed raid bars outside a raid");
    fixture.message.clear();
    const auto reads=fixture.roster_reads;
    check(adapter.command("status") && fixture.message=="Raid bars on. You are not in a raid." && fixture.roster_reads==reads,
          "status did not explain why the enabled overlay was hidden");
    adapter.shutdown();adapter.initialize();adapter.peer(true);adapter.game_state(GAMESTATE_INGAME);
    fixture.player.in_raid=1;fixture.active=true;
    check((fixture.flags()&7)==7,"joining a raid did not honor the saved toggle");
    fixture.truncated_roster=true;
    check(!adapter.command("status") && fixture.message=="Raid roster unavailable.",
          "unreadable roster looked like a hidden frame");
    adapter.begin_zone();
    check(!adapter.command("off") && fixture.message=="Enter the world before using raid bar commands." &&
          (fixture.flags()&7)==0,"command changed settings while zoning");
    adapter.shutdown();
}
void status_polling(){
    Host fixture;bastion::raidbars::Adapter adapter;
    fixture.player.in_raid=1;
    adapter.set_host(&fixture.api);adapter.initialize();adapter.peer(true);adapter.game_state(GAMESTATE_INGAME);
    for(unsigned i=0;i<120;++i){
        const auto state=fixture.call({text("status")});
        check(state.fields.at("available").integer==1&&state.fields.at("in_raid").integer==1,"light status lost current raid eligibility");
        check(!state.fields.contains("rows")&&!state.fields.contains("roster_members"),"light status serialized a hidden raid snapshot");
    }
    check(fixture.roster_reads==0&&fixture.spawn_reads==0&&fixture.walk_reads==0,
          "hidden status sampled raid members, resources or pets");
    check(fixture.directory_reads==1&&fixture.commands.empty(),"unchanged hidden status repeated directory work or sent commands");
    const auto state=fixture.call({text("state")});
    check(state.fields.at("roster_members").array.size()==3&&fixture.roster_reads==1,"full state did not retrieve the current roster in one bulk read");
    fixture.player.in_zone=0;
    check(fixture.call({text("status")}).fields.at("available").integer==0,"zoning retained light status admission");
    adapter.peer(false);
    check(fixture.call({text("status")}).fields.at("available").integer==0,"peer retirement retained light status admission");
}
void display_polling(){
    Host fixture;bastion::raidbars::Adapter adapter;
    fixture.player.in_raid=0;fixture.active=false;
    adapter.set_host(&fixture.api);adapter.initialize();adapter.peer(true);adapter.game_state(GAMESTATE_INGAME);
    for(unsigned i=0;i<120;++i)check(fixture.flags()==1,"out-of-raid flags did not stay lightweight");
    check(fixture.directory_reads==0&&fixture.roster_reads==0&&fixture.spawn_reads==0&&fixture.walk_reads==0,
          "idle flags touched settings, roster or actors");
    fixture.player.in_raid=1;fixture.active=true;
    check((fixture.flags()&11)==11,"joining a raid was not visible to the next flags poll");
    const auto bulk=fixture.api.get_raid_data_bulk;
    fixture.api.get_raid_data_bulk=nullptr;
    check(fixture.flags()==2,"ready check lost actual raid membership without bulk raid bars support");
    fixture.api.get_raid_data_bulk=bulk;
    const auto first=fixture.call({text("state")});
    const auto version=first.fields.at("display_revision").integer;
    const auto reads=fixture.roster_reads;
    const auto unchanged=fixture.call({text("state"),number(version)});
    check(unchanged.kind==HAILSTONE_BOOL&&unchanged.integer==0&&unchanged.fields.empty(),"unchanged state emitted a Lua table");
    check(fixture.roster_reads==reads+1,"active raid display skipped a fresh roster observation");
    fixture.actors.at(2).hp_percent=34;
    const auto changed=fixture.call({text("state"),number(version)});
    check(changed.fields.at("display_revision").integer!=version&&
          changed.fields.at("roster_revision").text==first.fields.at("roster_revision").text,
          "fresh health did not refresh display or incorrectly retired raid actions");
    fixture.members[1].group=1;
    const auto moved=fixture.call({text("state"),number(changed.fields.at("display_revision").integer)});
    check(moved.fields.at("roster_revision").text!=changed.fields.at("roster_revision").text&&
          moved.fields.at("display_revision").integer!=changed.fields.at("display_revision").integer,
          "moving a member kept old rows or raid action authorization");
    check(fixture.call({text("select"),text(changed.fields.at("roster_revision").text.c_str()),number(2),text("20")})
          .fields.at("ok").integer==0,"an old presentation authorized a target request after moving a raid member");
    fixture.members.pop_back();
    const auto removed=fixture.call({text("state"),number(moved.fields.at("display_revision").integer)});
    check(removed.fields.at("roster_members").array.size()==2&&
          removed.fields.at("roster_revision").text!=moved.fields.at("roster_revision").text,
          "removing a member retained the old roster or its action authorization");
    fixture.capabilities=HAILSTONE_CAP_READ;
    check((fixture.flags()&8)==0,"revoked manager permissions remained in presentation flags");
    adapter.begin_zone();
    check(fixture.flags()==0,"begin-zone kept the active raid visible before player observation caught up");
    adapter.shutdown();check(!fixture.flags_function,"shutdown leaked the raid flags callback");
}
void vital_deltas(){
    Host fixture;bastion::raidbars::Adapter adapter;
    fixture.members[0].group=-1;
    HailstoneSpawn pet{};pet.size=sizeof(pet);pet.id=8;pet.incarnation=80;pet.owner_id=2;pet.is_npc=1;
    std::memcpy(pet.name,"Pet",4);fixture.actors.emplace(pet.id,pet);
    adapter.set_host(&fixture.api);adapter.initialize();adapter.peer(true);adapter.game_state(GAMESTATE_INGAME);
    for(const auto* setting : {"show_all","show_pets","combine_pets","clickable"})
        check(fixture.call({text("set"),text(setting),number(1)}).fields.at("ok").integer==1,"prepare nested pet delta fixture");
    check(fixture.call({text("set"),text("clickthrough"),number(0)}).fields.at("ok").integer==1,"enable target fixture");
    const auto first=fixture.call({text("state")});
    check(first.fields.at("raid_count").integer==3&&first.fields.at("local_group").integer==0,
          "full state omitted raw raid size or ungrouped local player");
    std::int64_t index=0, member_index=0, pet_index=0;
    for(const auto& row:first.fields.at("rows").array) {
        ++index;
        if(row.fields.at("spawn_id").integer==2)member_index=index;
        for(const auto& child:row.fields.at("pets").array){
            ++index;
            if(child.fields.at("spawn_id").integer==8)pet_index=index;
        }
    }
    check(member_index>0&&pet_index==member_index+1,"nested pet fixture did not produce depth-first rows");
    const auto previous=first.fields.at("display_revision").integer;
    auto& member=fixture.actors.at(2);member.hp_percent=45;member.mana_percent=100;
    member.observation_flags|=HAILSTONE_SPAWN_MANA_KNOWN;
    fixture.actors.at(8).observation_flags=HAILSTONE_SPAWN_HP_KNOWN;
    const auto delta=fixture.call({text("state"),number(previous),boolean(true)});
    const auto& updates=delta.fields.at("vitals").array;
    const auto current=delta.fields.at("display_revision").integer;
    check(current!=previous&&delta.fields.size()==2&&updates.size()==4&&
          updates[0].integer==member_index&&updates[1].integer==(45|(100<<7)|(127<<14))&&
          updates[2].integer==pet_index&&updates[3].integer==(0|(127<<7)|(127<<14)),
          "vital delta omitted DFS identity or confused known zero and unavailable values");
    check(fixture.call({text("state"),number(current),boolean(true)}).kind==HAILSTONE_BOOL,
          "an unchanged display did not reuse the client's revision");
    const auto stale=fixture.call({text("state"),number(previous),boolean(true)});
    check(stale.fields.contains("rows")&&stale.fields.at("display_revision").integer==current&&
          stale.fields.at("roster_revision").text==first.fields.at("roster_revision").text,
          "stale revision received an incompatible delta or vitals changed raid authorization");
    check(fixture.call({text("select"),text(first.fields.at("roster_revision").text.c_str()),number(2),text("20")})
          .fields.at("ok").integer==1,"unchanged actor identity became untargetable after a delta");
    fixture.members[0].group=2;
    fixture.actors.at(2).hp_percent=40;
    const auto moved=fixture.call({text("state"),number(current),boolean(true)});
    check(moved.fields.contains("rows")&&!moved.fields.contains("vitals")&&moved.fields.at("local_group").integer==3,
          "changed subgroup sent a vitals-only delta or stale local group");
    check(fixture.call({text("set"),text("mana"),number(1)}).fields.at("ok").integer==1,"prepare display settings change");
    fixture.actors.at(2).hp_percent=39;
    const auto changed=fixture.call({text("state"),number(moved.fields.at("display_revision").integer),boolean(true)});
    check(changed.fields.contains("rows")&&changed.fields.at("settings").fields.at("mana").integer==1,
          "a changed legacy setting was omitted from the state");
    fixture.actors.at(2).hp_percent=38;
    check(fixture.call({text("state"),number(changed.fields.at("display_revision").integer)})
          .fields.contains("rows"),"legacy consumer received an unsolicited delta");
}
void presentation_persistence(){
    Host fixture;bastion::raidbars::Adapter adapter;
    fixture.path=fixture.cleanup_root/"profile-a";
    fixture.player.in_raid=0;fixture.active=false;
    adapter.set_host(&fixture.api);adapter.initialize();adapter.peer(true);adapter.game_state(GAMESTATE_INGAME);
    check(fixture.flags()==1&&fixture.directory_reads==0,"hidden settings eagerly resolved a profile");
    const auto first_flags=fixture.flags(true);
    const auto first=first_flags>>4;
    check(first>0&&(first_flags&15)==1&&fixture.directory_reads==1&&
          fixture.call({text("presentation")}).text.empty()&&fixture.roster_reads==0,
          "visible settings did not load a signed-safe empty revision without a roster read");
    check(fixture.call({text("set"),text("threshold"),number(42)}).fields.at("ok").integer==1,"seed downgrade-safe legacy settings");
    const auto original_file=fixture.path/"raidbars.cfg";
    const auto original=contents(original_file);
    const auto layout_a=fixture.path/"raidbars-layout.cfg";
    const auto save=[&](const char* blob,std::int64_t expected){
        return fixture.call({text("presentation_set"),text(blob),number(expected)}).fields.at("ok").integer==1;
    };
    const char* profile_a="RP1|preset=ledger|t=#ABCDEF,d:6";
    check(!fixture.call({text("presentation_set"),text(profile_a)}).fields.at("ok").integer&&
          !save("RP1\nx",first)&&!save("RP1|x={}",first)&&
          !save(("RP1|"+std::string(4093,'A')).c_str(),first)&&!std::filesystem::exists(layout_a),
          "unversioned, unsafe or oversized data wrote a layout file");
    const auto edited=fixture.flags(true)>>4;
    check(edited>first && !save(profile_a,first),"a legacy edit left a stale revision writable");
    check(save(profile_a,edited)&&contents(layout_a)==profile_a&&contents(original_file)==original,
          "valid profile failed to persist independently of legacy Raid Bars settings");
    const auto saved=fixture.flags()>>4;
    check(saved>first&&fixture.call({text("presentation")}).text==profile_a&&!save("RP1|x=1",first)&&contents(layout_a)==profile_a,
          "saved presentation did not invalidate a stale edit");

    fixture.path=fixture.cleanup_root/"profile-b";++fixture.context;
    const auto layout_b=fixture.path/"raidbars-layout.cfg";
    check(!save("RP1|x=2",saved)&&!std::filesystem::exists(layout_b)&&contents(layout_a)==profile_a&&
          fixture.call({text("presentation")}).text.empty(),"a previous character revision wrote another profile");
    const auto other=fixture.flags(true)>>4;
    check(other>saved&&save("RP1|x=3",other),"the second profile could not write its own presentation");
    const auto saved_other=fixture.flags()>>4;
    auto backup=layout_b;backup+=".previous";
    std::filesystem::create_directory(backup);
    std::ofstream(backup/"fixture")<<"backup blocker";
    check(!save("RP1|x=4",saved_other)&&contents(layout_b)=="RP1|x=3"&&fixture.flags()>>4==saved_other&&
          fixture.call({text("presentation")}).text=="RP1|x=3","a failed replacement changed the active blob or version");
    fixture.path=fixture.cleanup_root/"profile-a";++fixture.context;
    check(fixture.call({text("presentation")}).text==profile_a,"returning to the original character did not reload its saved layout");
    check(save("",fixture.flags(true)>>4)&&contents(layout_a).empty()&&contents(original_file)==original,
          "reset to defaults changed legacy settings or left a nonempty layout");
}
#ifdef _WIN32
void long_presentation_paths(std::size_t target_length) {
    Host fixture;
    bastion::raidbars::Adapter adapter;
    const auto initial = (fixture.cleanup_root / "a" / "raidbars-layout.cfg").native().size();
    check(initial <= target_length, "Windows test TEMP cannot fit the target fixture");
    fixture.path = fixture.cleanup_root / std::string(target_length - initial + 1, 'a');
    const auto target = fixture.path / "raidbars-layout.cfg";
    check(target.native().size() == target_length &&
          (fixture.path / "raidbars-layout.cfg.pending.1").native().size() >= 260 &&
          (fixture.path / "raidbars-layout.cfg.previous").native().size() >= 260,
          "Windows fixture did not cross MAX_PATH for sibling files");
    const auto& native = target.native();
    const std::filesystem::path io_target = native.starts_with(L"\\\\")
        ? L"\\\\?\\UNC\\" + native.substr(2) : L"\\\\?\\" + native;
    auto backup = io_target;
    backup += ".previous";
    adapter.set_host(&fixture.api);adapter.initialize();adapter.peer(true);adapter.game_state(GAMESTATE_INGAME);
    const auto save = [&](const char* value) {
        const auto revision = fixture.flags(true) >> 4;
        return fixture.call({text("presentation_set"), text(value), number(revision)}).fields.at("ok").integer == 1;
    };
    check(save("RP1|x=1") && contents(io_target) == "RP1|x=1", "long Windows pending file could not be saved");
    check(save("RP1|x=2") && contents(io_target) == "RP1|x=2", "long Windows backup could not be replaced");
    const auto reload = [&] {
        adapter.game_state(GAMESTATE_CHARSELECT);
        adapter.game_state(GAMESTATE_INGAME);
        return fixture.call({text("presentation")}).text;
    };
    check(reload() == "RP1|x=2", "deep Windows layout could not be loaded after reconnect");
    // Moving the test-owned file to its backup simulates interruption between the two renames.
    std::filesystem::rename(io_target, backup);
    check(reload() == "RP1|x=2", "deep Windows backup could not be used for recovery");
    check(save("RP1|x=3") && contents(io_target) == "RP1|x=3" && !std::filesystem::exists(backup),
          "recovered long Windows layout could not complete a new transaction");
    check(adapter.command("threshold 54") && adapter.command("threshold 57"),"long Windows settings write failed");
    reload();
    check(fixture.call({text("state")}).fields.at("settings").fields.at("threshold").integer==57,
          "long Windows settings path lost its data");
    std::filesystem::remove(io_target.parent_path()/"raidbars.cfg");
    std::filesystem::remove(io_target);
}
#endif
void staged_preferences() {
    Host fixture;
    fixture.path=fixture.cleanup_root/u8"José-測試";
    bastion::raidbars::Adapter adapter;
    adapter.set_host(&fixture.api);adapter.initialize();adapter.peer(true);adapter.game_state(GAMESTATE_INGAME);
    const auto revision=[&]{return fixture.flags(true)>>4;};
    const auto config=fixture.path/"raidbars.cfg";
    const auto layout=fixture.path/"raidbars-layout.cfg";
    const auto backup=fixture.path/"raidbars.cfg.previous";
    const auto old_layout=fixture.path/"raidbars-layout.cfg.previous";
    const auto marker=fixture.path/"raidbars.apply-pending";
    const auto apply=[&](std::int64_t expected,const char* values,const char* profile){
        return fixture.call({text("apply"),number(expected),text(values),text(profile)});
    };
    const auto settings=[&]{return fixture.call({text("state")}).fields.at("settings").fields;};
    const auto baseline=revision();
    const auto committed=apply(baseline,
        "enabled=0\ngroup_sort=0\nshow_all=0\nfilter_groups=1\nclickable=0\nclickthrough=1\n"
        "bar_width=101\nshow_pets=1\nthreshold=41\npriority=CLR WAR","RP1|growth=left,mineFirst=1,stable=1");
    const auto first=revision();
    check(committed.fields.at("ok").integer && committed.fields.at("revision").integer==first &&
          first>baseline && fixture.roster_reads==0 && fixture.walk_reads==0,"batch sampled gameplay or lost revision");
    const auto original=contents(config),profile=contents(layout);
    check(original.find("bar_width=101\n")!=original.npos && original.find("priority=CLR WAR\n")!=original.npos &&
          profile=="RP1|growth=left,mineFirst=1,stable=1","batch did not commit both files");
    check(!apply(baseline,"threshold=12","").fields.at("ok").integer &&
          !apply(first,"threshold=42\nthreshold=99","").fields.at("ok").integer &&
          !apply(first,"threshold=42\nbad=1","").fields.at("ok").integer &&
          !apply(first,"threshold=42","wrong").fields.at("ok").integer &&
          !apply(first,"threshold=101","").fields.at("ok").integer &&
          revision()==first && contents(config)==original && contents(layout)==profile,
          "invalid, duplicate or stale edits partially committed");
    std::filesystem::create_directory(old_layout);
    check(!apply(first,"threshold=79","RP1|new=1").fields.at("ok").integer && revision()==first &&
          settings().at("threshold").integer==41 && contents(config)==original && contents(layout)==profile,
          "a blocked second file changed the active settings or the saved draft");
    std::filesystem::remove(old_layout);
    const auto reload=[&]{
        adapter.game_state(GAMESTATE_CHARSELECT);adapter.game_state(GAMESTATE_INGAME);
        return settings();
    };
    // A simulated process interruption after the first of two file replacements.
    std::ofstream(backup)<<original;
    std::ofstream(old_layout)<<profile;
    std::ofstream(marker)<<"R111";
    std::ofstream(config)<<"threshold=57\n";
    check(reload().at("threshold").integer==41 && !std::filesystem::exists(marker) &&
          contents(config)==original && contents(layout)==profile,"paired crash recovery kept a mixed profile");
    std::filesystem::remove(config);
    check(reload().at("threshold").integer==41 && contents(config)==original,"missing primary ignored its backup");
    std::ofstream(config)<<"threshold=bad\n";
    check(reload().at("threshold").integer==41 && contents(config)==original,"malformed primary ignored its backup");
    const auto before=settings();
    const auto saved_revision=revision();
    for (const auto* command : {"manage on","set manage 1"}) {
        check(adapter.command(command),"temporary management command refused");
        const auto during=fixture.call({text("state")});
        const auto& live=during.fields.at("settings").fields;
        check(live.at("enabled").integer && live.at("group_sort").integer && live.at("show_all").integer &&
              live.at("clickable").integer && !live.at("clickthrough").integer && !live.at("filter_groups").integer &&
              !during.fields.at("preferences").fields.at("enabled").integer,"management overrides were not temporary");
        check(fixture.call({text("set"),text("manage"),number(0)}).fields.at("ok").integer,
              "UI management disable failed");
        const auto after=settings();
        for (const auto& [key,value] : before)
            check(after.at(key).integer==value.integer && after.at(key).text==value.text,"management altered preferences");
        check(contents(config)==original && revision()==saved_revision,"temporary management changed the saved profile");
    }
    check(adapter.command("manage toggle") && revision()==saved_revision,"manage toggle changed the saved revision");
    fixture.player.in_raid=0;
    check((fixture.flags()&6)==0,"left raid retained temporary overlay");
    fixture.player.in_raid=1;
    check(!settings().at("manage").integer && revision()==saved_revision,"rapid rejoin inherited management");
    check(adapter.command("manage on"),"could not start management before zoning");
    adapter.begin_zone();
    check(!fixture.call({text("set"),text("threshold"),number(78)}).fields.at("ok").integer,
          "a stale player authorized a write during zoning");
    adapter.game_state(GAMESTATE_INGAME);
    check(!settings().at("manage").integer && !settings().at("enabled").integer && contents(config)==original,
          "temporary management crossed a zone change");
    const auto changed=fixture.call({text("apply"),number(revision()),text("threshold=63\n")});
    check(changed.fields.at("ok").integer && contents(layout)==profile && reload().at("threshold").integer==63,
          "settings-only apply changed the presentation or failed to persist");
    check(apply(revision(),"","").fields.at("ok").integer && contents(layout).empty() &&
          reload().at("threshold").integer==63,"explicit layout reset touched gameplay settings");
    const auto stale=revision();
    fixture.path=fixture.cleanup_root/"different-character";++fixture.context;
    check(!apply(stale,"threshold=80","RP1|other=1").fields.at("ok").integer &&
          !std::filesystem::exists(fixture.path/"raidbars.cfg"),"batch crossed character revision");
}

void observations_and_pet_targets() {
    Host f;
    f.api.monotonic_ms=[](void* h){return static_cast<Host*>(h)->now;};
    bastion::raidbars::Adapter adapter;
    adapter.set_host(&f.api);adapter.initialize();adapter.peer(true);adapter.game_state(GAMESTATE_INGAME);
    auto& self=f.members[0];
    self.flags|=HS_BULK_RAID_ME;self.pctHPs=85;self.pctMana=73;self.pctEndurance=61;
    f.actors.at(1).observation_flags=0;
    const auto observed=f.call({text("state")}).fields.at("rows").array;
    const auto& stats=observed.at(0).fields;
    check(stats.at("self").integer && stats.at("health_known").integer && stats.at("mana_known").integer &&
          stats.at("endurance_known").integer && stats.at("health").integer==85 && stats.at("mana").integer==73 &&
          stats.at("endurance").integer==61,"confirmed self pools were lost to generic unknown vitals");
    self.pctHPs=0;self.pctMana=-1;self.pctEndurance=101;
    const auto updated=f.call({text("state")}).fields.at("rows").array.at(0).fields;
    check(updated.at("health_known").integer && !updated.at("health").integer &&
          !updated.at("mana_known").integer && !updated.at("endurance_known").integer,
          "known zero or unavailable self pools were misclassified");
    const auto pet=[&](std::uint32_t id) {
        HailstoneSpawn actor{};actor.size=sizeof(actor);actor.id=id;actor.incarnation=id*10;
        actor.owner_id=2;actor.is_npc=1;
        std::memcpy(actor.name,"Pet",4);
        f.actors[id]=actor;
    };
    pet(4);f.actors.at(4).is_mercenary=1;
    pet(5);pet(8);
    f.members[1].petSpawnID=8;
    check(adapter.command("pets on") && adapter.command("combine on"),"could not enable pets");
    const auto display=f.call({text("state")});
    const auto pets=[](const Node& state) {
        for (const auto& row:state.fields.at("rows").array)
            if (row.fields.at("spawn_id").integer==2) return row.fields.at("pets").array;
        throw std::runtime_error("missing owner");
    };
    const auto shown=pets(display);
    check(shown.size()==2 && shown[0].fields.at("spawn_id").integer==8 && shown[1].fields.at("spawn_id").integer==5,
          "an incidental actor displaced the primary pet or hid an additional pet");
    const auto token=display.fields.at("display_revision").integer;
    f.walk_reads=0;
    for (unsigned i=0;i<100;++i)
        check(f.call({text("state"),number(token),boolean(true)}).kind==HAILSTONE_BOOL,"stable roster changed");
    check(!f.walk_reads,"unchanged roster repeated a full spawn walk");
    pet(9);f.now+=500;
    check(pets(f.call({text("state")})).size()==3 && f.walk_reads,"bounded reconciliation missed a new pet");
    pet(10);adapter.invalidate_pets();
    check(pets(f.call({text("state")})).size()==4,"spawn event did not refresh secondary pets");
    f.actors.at(5).owner_id=1;f.actors.erase(9);
    check(pets(f.call({text("state")})).size()==2,"despawned or transferred pet survived a fresh read");
    const auto rev=display.fields.at("roster_revision").text;
    const auto click=[&](const char* intent) {
        return f.call({text("select"),text(rev.c_str()),number(2),text("20"),text(intent),number(8),text("80")})
            .fields.at("ok").integer;
    };
    f.player.target_id=2;
    check(click("target") && f.selected_id==2,"explicit owner target cycled to a pet");
    check(click("cycle") && f.selected_id==8,"unchanged owner cycle failed");
    f.player.target_id=2;f.actors.at(8).incarnation=81;
    const auto count=f.selected;
    check(!click("cycle") && f.selected==count,"old click selected a reincarnated pet");
    pet(11);f.actors.erase(8);f.members[1].petSpawnID=11;
    check(!click("cycle") && f.selected==count && click("target") && f.selected_id==2,
          "pet replacement redirected an explicit or stale owner click");
    f.actors.erase(11);
    f.members[2].petSpawnID=12; // An unavailable owner's hint must not force a walk either.
    adapter.invalidate_pets();
    const auto remaining=pets(f.call({text("state")}));
    check(remaining.size()==1 && remaining.front().fields.at("spawn_id").integer==10,
          "stale primary stayed visible or displaced a valid secondary");
    f.walk_reads=0;
    for (unsigned i=0;i<20;++i) f.call({text("state")});
    check(!f.walk_reads,"a stale focused pet forced a full walk on every sample");
    pet(11);
    check(pets(f.call({text("state")})).size()==2 && !f.walk_reads,
          "focused pet did not recover through direct identity checks");
}

void manager_requests(){
    Host fixture;bastion::raidbars::Adapter adapter;
    adapter.set_host(&fixture.api);adapter.initialize();adapter.peer(true);adapter.game_state(GAMESTATE_INGAME);
    const auto request=[&](const char* action,const char* name=""){
        const auto revision=fixture.call({text("state")}).fields.at("roster_revision").text;
        return fixture.call({text("manager"),text(revision.c_str()),text(action),text(name)});
    };
    const auto review=[&]{return fixture.call({text("state")}).fields.at("manager_review");};
    auto state=fixture.call({text("state")});
    check(state.fields.at("manager_supported").integer==1&&state.fields.at("roster_members").array.size()==3,
          "delegation did not expose the full current roster and command capability");
    check(fixture.commands.empty()&&review().fields.at("active").integer==0,"opening delegation sent an unsolicited request");
    check(request("list").fields.at("ok").integer==1&&fixture.commands.back()=="/say #raidmanager list",
          "explicit list did not use the inspected server contract outside mutation mode");
    check(request("review_add","Healer").fields.at("ok").integer==0,"delegation reviewed while management was disabled");
    check(adapter.command("manage on"),"delegation management mode unavailable");
    auto sent=fixture.commands.size();
    check(request("confirm_add","Healer").fields.at("ok").integer==0&&fixture.commands.size()==sent,
          "grant reached the server without explicit review");
    check(request("review_add","hEaLeR").fields.at("ok").integer==1&&fixture.commands.size()==sent,
          "review sent a command or rejected a current case-folded character");
    auto pending=review();
    check(pending.fields.at("active").integer==1&&pending.fields.at("name").text=="Healer"&&
          pending.fields.at("action").text=="add"&&pending.fields.at("roster_revision").text==state.fields.at("roster_revision").text,
          "review lost the exact canonical character, action or roster revision");
    check(request("confirm_add","HEALER").fields.at("ok").integer==1&&fixture.commands.back()=="/say #raidmanager add Healer",
          "confirmed grant did not preserve the current roster's character case");
    sent=fixture.commands.size();
    check(review().fields.at("active").integer==0&&fixture.members[1].flags==0,"grant invented a local manager status");
    check(request("confirm_add","Healer").fields.at("ok").integer==0&&fixture.commands.size()==sent,"grant confirmation was replayable");
    check(request("review_remove","Healer").fields.at("ok").integer==1,"revoke review failed");
    check(request("confirm_add","Healer").fields.at("ok").integer==0&&fixture.commands.size()==sent,"revoke review authorized a different grant action");
    check(review().fields.at("active").integer==0,"mismatched confirmation retained a reusable review");
    request("review_remove","Healer");check(request("cancel").fields.at("ok").integer==1,"review cancellation failed");
    check(request("confirm_remove","Healer").fields.at("ok").integer==0&&fixture.commands.size()==sent,"cancelled review revoked a manager");
    request("review_remove","Healer");
    check(request("confirm_remove","healer").fields.at("ok").integer==1&&fixture.commands.back()=="/say #raidmanager remove Healer",
          "confirmed revoke did not use explicit remove syntax");
    sent=fixture.commands.size();
    check(request("review_add","Healer\n/say injected").fields.at("ok").integer==0&&
          request("review_add","Outsider").fields.at("ok").integer==0&&fixture.commands.size()==sent,
          "invalid or nonmember target reached a delegation command");
    check(adapter.command("groups off")&&adapter.command("never CLR PAL"),"delegation filter fixture unavailable");
    std::fill(std::begin(fixture.members[2].name),std::end(fixture.members[2].name),'\0');
    std::memcpy(fixture.members[2].name,"ReLaYn",7);
    state=fixture.call({text("state")});
    check(state.fields.at("rows").array.size()==3 && state.fields.at("roster_members").array.size()==3 &&
          state.fields.at("preferences").fields.at("group_sort").integer==0,
          "gameplay filters removed delegation targets during temporary management");
    check(request("review_add","relayn").fields.at("ok").integer==1&&
          request("confirm_add","ReLaYn").fields.at("ok").integer==1&&fixture.commands.back()=="/say #raidmanager add ReLaYn",
          "filtered off-zone member could not be explicitly delegated with preserved case");
    sent=fixture.commands.size();request("review_add","Healer");++fixture.members[1].group;
    check(request("confirm_add","Healer").fields.at("ok").integer==0&&fixture.commands.size()==sent,
          "a changed roster retained a grant review");
    request("review_remove","Healer");++fixture.actors.at(1).incarnation;
    check(request("confirm_remove","Healer").fields.at("ok").integer==0&&fixture.commands.size()==sent,
          "a replacement raid owner retained a delegation review");
    request("review_add","Healer");fixture.members.erase(fixture.members.begin()+1);
    check(request("confirm_add","Healer").fields.at("ok").integer==0&&fixture.commands.size()==sent,
          "a departed member retained a delegation review");
    request("review_add","ReLaYn");adapter.begin_zone();
    check(request("confirm_add","ReLaYn").fields.at("ok").integer==0&&fixture.commands.size()==sent,
          "zoning retained a delegation review");
    adapter.game_state(GAMESTATE_INGAME);
    check(adapter.command("manage on"),"management did not resume after zoning");
    request("review_add","ReLaYn");fixture.active=false;
    check(request("list").fields.at("ok").integer==0&&review().fields.at("active").integer==0&&fixture.commands.size()==sent,
          "leaving the raid retained delegation or sent a list request");
    fixture.active=true;fixture.members[0].flags=0;
    check(adapter.command("manage on"),"management did not resume after joining another raid");
    check(request("list").fields.at("ok").integer==1,
          "an unreliable client leader flag replaced the actual server permission check");
    sent=fixture.commands.size();request("review_remove","ReLaYn");
    const auto command=fixture.api.do_command;fixture.api.do_command=nullptr;
    check(request("confirm_remove","ReLaYn").fields.at("ok").integer==0&&
          fixture.call({text("state")}).fields.at("manager_supported").integer==0&&fixture.commands.size()==sent,
          "missing command capability admitted a delegation");
    fixture.api.do_command=command;
    request("review_add","ReLaYn");fixture.capabilities&=~HAILSTONE_CAP_CHAT;
    check(request("confirm_add","ReLaYn").fields.at("ok").integer==0&&
          fixture.call({text("state")}).fields.at("manager_supported").integer==0&&
          review().fields.at("active").integer==0&&fixture.commands.size()==sent,
          "revoked chat permission admitted or retained a delegation review");
    check(request("list").fields.at("ok").integer==0&&request("review_add","ReLaYn").fields.at("ok").integer==0&&
          fixture.commands.size()==sent,"revoked chat permission admitted list or review");
    fixture.capabilities|=HAILSTONE_CAP_CHAT;
    check(request("confirm_add","ReLaYn").fields.at("ok").integer==0&&fixture.commands.size()==sent,
          "restored chat permission revived a discarded review");
    request("review_remove","ReLaYn");const auto caps=fixture.api.caps;fixture.api.caps=nullptr;
    check(request("confirm_remove","ReLaYn").fields.at("ok").integer==0&&
          fixture.call({text("state")}).fields.at("manager_supported").integer==0&&
          review().fields.at("active").integer==0&&fixture.commands.size()==sent,
          "missing live capability API admitted or retained delegation");
    fixture.api.caps=caps;request("review_add","ReLaYn");adapter.command("manage off");
    check(request("confirm_add","ReLaYn").fields.at("ok").integer==0&&fixture.commands.size()==sent,
          "disabling management retained a delegation review");
}
void stock_manager_requests(){
    Host fixture;bastion::raidbars::Adapter adapter;adapter.set_host(&fixture.api);adapter.initialize();
    check(fixture.stock_function&&fixture.stock("list","invoke").fields.at("ok").integer==0&&fixture.commands.empty(),
          "stock delegation admitted a request before Bastion selection");
    adapter.peer(true);adapter.game_state(GAMESTATE_INGAME);
    const auto initial=fixture.call({text("state")}).fields.at("settings");
    check(fixture.stock("list","invoke").fields.at("ok").integer==1&&fixture.commands.back()=="/say #raidmanager list",
          "stock List required Raid Bars management or lost the server contract");
    auto reviewed=fixture.stock("grant","review","hEaLeR");
    check(reviewed.fields.at("ok").integer==1&&!reviewed.fields.at("review_token").text.empty()&&
          reviewed.fields.at("message").text.find("Grant raid management to Healer?")!=std::string::npos,
          "stock review lost canonical character, concrete confirmation or opaque token");
    auto review_token=reviewed.fields.at("review_token").text;auto sent=fixture.commands.size();
    const auto settings=fixture.call({text("state")}).fields.at("settings");
    check(settings.fields.at("enabled").integer==initial.fields.at("enabled").integer&&settings.fields.at("manage").integer==0,
          "stock delegation enabled or required the Raid Bars overlay");
    check(fixture.stock("grant","invoke","Healer").fields.at("ok").integer==0&&fixture.commands.size()==sent,
          "stock Grant bypassed the review phase");
    check(fixture.stock("grant","confirm","Healer","").fields.at("ok").integer==0&&fixture.commands.size()==sent,
          "stock Grant confirmed without its one-use review token");
    reviewed=fixture.stock("grant","review","Healer");review_token=reviewed.fields.at("review_token").text;
    check(fixture.stock("grant","confirm","Healer",review_token.c_str()).fields.at("ok").integer==1&&
          fixture.commands.back()=="/say #raidmanager add Healer","stock confirmation required Raid Bars management");
    const auto after_stock=fixture.call({text("state")}).fields.at("settings");
    check(after_stock.fields.at("manage").integer==0&&after_stock.fields.at("enabled").integer==initial.fields.at("enabled").integer,
          "stock confirmation changed Raid Bars management or overlay visibility");
    reviewed=fixture.stock("grant","review","Healer");review_token=reviewed.fields.at("review_token").text;
    check(adapter.command("manage on"),"independent review fixture unavailable");
    const auto revision=fixture.call({text("state")}).fields.at("roster_revision").text;
    sent=fixture.commands.size();
    check(fixture.call({text("manager"),text(revision.c_str()),text("confirm_add"),text("Healer")}).fields.at("ok").integer==0&&
          fixture.commands.size()==sent,"a stock review authorized Raid Bars confirmation");
    fixture.call({text("manager"),text(revision.c_str()),text("review_remove"),text("Healer")});
    check(fixture.stock("grant","confirm","HEALER",review_token.c_str()).fields.at("ok").integer==1&&
          fixture.commands.back()=="/say #raidmanager add Healer","stock confirmed grant lost canonical case");
    check(fixture.call({text("state")}).fields.at("manager_review").fields.at("active").integer==1,
          "stock confirmation consumed the Raid Bars review");
    check(fixture.call({text("manager"),text(revision.c_str()),text("confirm_remove"),text("Healer")}).fields.at("ok").integer==1&&
          fixture.commands.back()=="/say #raidmanager remove Healer","Raid Bars review was not independently confirmable");
    sent=fixture.commands.size();
    check(fixture.stock("grant","confirm","Healer",review_token.c_str()).fields.at("ok").integer==0&&fixture.commands.size()==sent,
          "stock confirmation token was replayable");
    reviewed=fixture.stock("revoke","review","Healer");review_token=reviewed.fields.at("review_token").text;
    check(fixture.stock("grant","confirm","Healer",review_token.c_str()).fields.at("ok").integer==0&&fixture.commands.size()==sent,
          "stock revoke review authorized a grant");
    check(fixture.stock("revoke","confirm","Healer",review_token.c_str()).fields.at("ok").integer==0,
          "mismatched stock confirmation retained a reusable review");
    reviewed=fixture.stock("revoke","review","Healer");review_token=reviewed.fields.at("review_token").text;
    check(fixture.stock("revoke","cancel","Healer",review_token.c_str()).fields.at("ok").integer==1&&
          fixture.stock("revoke","confirm","Healer",review_token.c_str()).fields.at("ok").integer==0&&fixture.commands.size()==sent,
          "cancelled stock review sent a revoke");
    reviewed=fixture.stock("grant","review","Healer");review_token=reviewed.fields.at("review_token").text;
    check(fixture.stock("grant","cancel","Healer","other-token").fields.at("ok").integer==0&&
          fixture.stock("grant","confirm","Healer",review_token.c_str()).fields.at("ok").integer==1,
          "a stale cancellation consumed another stock review");
    sent=fixture.commands.size();
    check(fixture.stock("grant","review","Healer\n/say injected").fields.at("ok").integer==0&&
          fixture.stock("grant","review","Outsider").fields.at("ok").integer==0&&
          fixture.stock("grant","review","Healer","","OtherWindow").fields.at("ok").integer==0&&fixture.commands.size()==sent,
          "stock delegation admitted injection, nonmember or wrong window");
    reviewed=fixture.stock("grant","review","Healer");review_token=reviewed.fields.at("review_token").text;++fixture.members[1].group;
    check(fixture.stock("grant","confirm","Healer",review_token.c_str()).fields.at("ok").integer==0&&fixture.commands.size()==sent,
          "stock confirmation crossed a changed raid revision");
    reviewed=fixture.stock("grant","review","Healer");review_token=reviewed.fields.at("review_token").text;++fixture.actors.at(1).incarnation;
    check(fixture.stock("grant","confirm","Healer",review_token.c_str()).fields.at("ok").integer==0&&fixture.commands.size()==sent,
          "stock confirmation crossed a changed raid owner");
    reviewed=fixture.stock("grant","review","Healer");review_token=reviewed.fields.at("review_token").text;fixture.capabilities&=~HAILSTONE_CAP_CHAT;
    check(fixture.stock("grant","confirm","Healer",review_token.c_str()).fields.at("ok").integer==0&&
          fixture.stock("list","invoke").fields.at("ok").integer==0&&fixture.commands.size()==sent,
          "stock action survived revoked chat permission");
    fixture.capabilities|=HAILSTONE_CAP_CHAT;
    check(fixture.stock("grant","confirm","Healer",review_token.c_str()).fields.at("ok").integer==0&&fixture.commands.size()==sent,
          "restoring chat revived a retired stock review");
    reviewed=fixture.stock("grant","review","Healer");review_token=reviewed.fields.at("review_token").text;adapter.begin_zone();
    check(fixture.stock("grant","confirm","Healer",review_token.c_str()).fields.at("ok").integer==0&&fixture.commands.size()==sent,
          "stock confirmation crossed zoning");
    check(fixture.call({text("state")}).fields.at("in_zone").integer==0,
          "stock frontend lifecycle retained an in-zone state after begin-zone");
    check(fixture.stock("grant","review","Healer").fields.at("ok").integer==0&&fixture.commands.size()==sent,
          "stock delegation reviewed against a stale player during zoning");adapter.game_state(GAMESTATE_INGAME);
    reviewed=fixture.stock("grant","review","Healer");review_token=reviewed.fields.at("review_token").text;adapter.peer(false);
    check(fixture.stock("list","invoke").fields.at("ok").integer==0&&fixture.commands.size()==sent,
          "peer retirement left stock actions active");
    adapter.peer(true);adapter.game_state(GAMESTATE_INGAME);check(fixture.stock("grant","confirm","Healer",review_token.c_str()).fields.at("ok").integer==0,
          "peer reactivation revived a stock review");
    adapter.shutdown();check(!fixture.function&&!fixture.stock_function,"unload left stock action callbacks");
    Host failed;failed.accept_stock_function=false;bastion::raidbars::Adapter partial;partial.set_host(&failed.api);partial.initialize();partial.peer(true);
    check(failed.function&&!failed.stock_function&&failed.commands.empty(),"failed stock callback registration replaced the Raid Bars service");partial.shutdown();
}
}
int main(){try{
    using namespace bastion::raidbars;
    Settings config;check(!config.set("threshold",101)&&!config.set("rows",0),"invalid settings admitted");
    check(config.set_priority("CLR WAR CLR")&&config.priority_text()=="CLR WAR","class priority did not preserve first unique order");
    check(!config.set_priority("CLR BAD")&&config.priority_text()=="CLR WAR","malformed class priority was partially published");
    std::vector<Row> rows(3);rows[0].name="Unknown";rows[0].class_id=2;rows[1].name="Zero";rows[1].class_id=2;rows[1].health={true,0};rows[2].name="Half";rows[2].class_id=2;rows[2].health={true,50};
    config.set("group_sort",0);config.set("show_all",0);config.set("filter",2);config.set("threshold",50);
    auto visible=visible_rows(rows,config);check(visible.size()==1&&visible[0].name=="Zero","unknown health or threshold boundary satisfied low-health filter");
    config.set("always",2);visible=visible_rows(rows,config);check(visible.size()==3,"always class did not include unknown roster members");
    config.set("show_all",1);config.set("never",2);check(visible_rows(rows,config).empty(),"never-class filter lost priority over show-all");
    config.set("group_sort",1);check(visible_rows(rows,config).size()==3,"default group mode did not preserve a complete roster");
    config.set("filter_groups",1);check(visible_rows(rows,config).empty(),"explicit group filters ignored");
    config=Settings{};rows[0].flags=HS_BULK_RAID_GROUP_LEADER;rows[0].class_id=16;rows[0].name="Leader";
    check(visible_rows(rows,config).front().name=="Leader","group leader was not placed first");
    Host fixture;Adapter adapter;adapter.set_host(&fixture.api);adapter.initialize();adapter.peer(true);adapter.game_state(GAMESTATE_INGAME);
    auto state=fixture.call({text("state")});auto& observed=state.fields["rows"].array;
    check(observed.size()==3,"complete group roster lost self or off-zone member");
    check(state.fields.contains("group_counts"),"group occupancy missing from the current raid state");
    const auto& occupancy=state.fields.at("group_counts").array;
    check(occupancy.size()==13,"group occupancy did not include all twelve groups and ungrouped");
    check(occupancy.at(1).integer==3,"actual group capacity did not include the whole roster");
    const auto known=std::find_if(observed.begin(),observed.end(),[](const Node& row){return row.fields.at("name").text=="Healer";});
    const auto unknown=std::find_if(observed.begin(),observed.end(),[](const Node& row){return row.fields.at("name").text=="Off-zone member";});
    check(known!=observed.end()&&known->fields.at("health_known").integer==1&&known->fields.at("health").integer==0,"known zero was lost");
    check(unknown!=observed.end()&&unknown->fields.at("health_known").integer==0&&unknown->fields.at("incarnation").text=="0","off-zone health became known zero");
    auto revision=state.fields["roster_revision"].text;
    fixture.extended_record=true;
    fixture.actors.at(2).hp_percent=50;
    check(fixture.call({text("state")}).fields.at("roster_revision").text==revision,
          "an extended record or health update unnecessarily changed the roster identity");
    adapter.pulse();check(fixture.selected==0,"pulse selected a raid actor");
    check(fixture.call({text("select"),text(revision.c_str()),number(2),text("20")}).fields["ok"].integer==1&&fixture.selected==1,"current explicit selection failed");
    HailstoneSpawn pet{};pet.size=sizeof(pet);pet.id=8;pet.owner_id=2;pet.incarnation=80;pet.is_npc=1;pet.hp_percent=75;pet.observation_flags=HAILSTONE_SPAWN_HP_KNOWN;std::memcpy(pet.name,"Companion",10);fixture.actors.emplace(8,pet);
    check(adapter.command("pets on")&&adapter.command("combine on"),"legacy pet commands failed");
    check(fixture.call({text("select"),text(revision.c_str()),number(2),text("20")}).fields["ok"].integer==1&&fixture.selected_id==8,"repeated owner click did not toggle to pet");
    check(adapter.command("combine off"),"separate pet command failed");
    const auto separate=fixture.call({text("state")}).fields["rows"].array;
    const auto owner=std::find_if(separate.begin(),separate.end(),[](const Node& row){return row.fields.at("name").text=="Healer";});
    check(owner!=separate.end()&&std::next(owner)!=separate.end()&&std::next(owner)->fields.at("pet").integer==1,"separate pet was not adjacent to owner");
    check(adapter.command("manage on"),"management compatibility command failed");
    check(fixture.call({text("action"),text(revision.c_str()),text("Healer"),number(1),number(2)}).fields["ok"].integer==1&&fixture.moved==1&&fixture.last_destination==1,"explicit native subgroup move failed or used the wrong zero-based group");
    check(fixture.call({text("action"),text(revision.c_str()),text("Healer"),number(2),number(1)}).fields["ok"].integer==1&&fixture.commands==std::vector<std::string>{"/say #raidpromote Healer"},"promotion request did not preserve validated Bastion command");
    fixture.members[0].flags=0;
    revision=fixture.call({text("state")}).fields.at("roster_revision").text;
    check(fixture.call({text("action"),text(revision.c_str()),text("Healer"),number(2),number(1)}).fields["ok"].integer==1&&fixture.commands.size()==2,"delegated promotion request was blocked by an invented local permission");
    fixture.native_moves=false;
    check(fixture.call({text("action"),text(revision.c_str()),text("Healer"),number(1),number(2)}).fields["ok"].integer==1&&fixture.commands.back()=="/say #raidmove Healer 2","delegated move did not fall back to Bastion's explicit server request");
    const auto requested=fixture.commands.size();
    check(fixture.call({text("action"),text(revision.c_str()),text("Healer\n/say injected"),number(1),number(2)}).fields["ok"].integer==0&&fixture.commands.size()==requested,"nonmember or command injection reached the server request");
    fixture.actors.at(2).incarnation=21;
    check(fixture.call({text("select"),text(revision.c_str()),number(2),text("20")}).fields["ok"].integer==0&&fixture.selected==2,"stale roster/actor selected replacement");
    check(fixture.call({text("action"),text(revision.c_str()),text("Healer"),number(1),number(2)}).fields["ok"].integer==0&&fixture.moved==1,"stale roster moved replacement");
    revision=fixture.call({text("state")}).fields.at("roster_revision").text;
    fixture.native_moves=true;
    check(fixture.call({text("action"),text(revision.c_str()),text("Healer"),number(1),number(0)}).fields.at("ok").integer==1&&
          fixture.last_destination== -1,"moving out of all groups used the wrong native destination");
    fixture.truncated_roster=true;
    check(fixture.call({text("state")}).fields.at("available").integer==0,"incomplete bulk roster was treated as complete");
    fixture.truncated_roster=false;
    check(fixture.call({text("state")}).fields.at("roster_revision").text!=revision,
          "a formerly incomplete roster revived an old revision");
    fixture.active=false;
    check(fixture.call({text("state")}).fields["available"].integer==1,"out-of-raid settings unavailable");
    check(fixture.call({text("state")}).fields["settings"].fields.at("hide_group").integer==0,"group hiding should default off for existing characters");
    check(fixture.call({text("set"),text("hide_group"),number(1)}).fields.at("ok").integer==1,"group hiding preference could not be enabled outside a raid");
    check(adapter.command("grid 6 3")&&adapter.command("position 40 60 800 600")&&adapter.command("always WAR CLR")&&adapter.command("threshold 45")&&adapter.command("clickthrough toggle"),"legacy layout/filter commands failed outside raid");
    const auto persisted=fixture.call({text("state")}).fields["settings"];
    check(persisted.fields.at("rows").integer==6&&persisted.fields.at("right").integer==800&&persisted.fields.at("always").integer==3,"settings command changed wrong values");
    check(!adapter.command("position 40 60 20 80")&&!adapter.command("grid 6 0"),"invalid compound layout admitted");
    check(fixture.call({text("state")}).fields["settings"].fields["right"].integer==800,"invalid command partially changed settings");
    adapter.shutdown();adapter.initialize();adapter.peer(false);adapter.peer(true);adapter.game_state(GAMESTATE_INGAME);
    const auto reloaded=fixture.call({text("state")}).fields["settings"];
    check(reloaded.fields.at("threshold").integer==45&&reloaded.fields.at("hide_group").integer==1,"character preferences did not reload");
    adapter.peer(false);check(fixture.call({text("state")}).fields["available"].integer==0,"peer retirement retained roster admission");
    adapter.shutdown();manager_requests();stock_manager_requests();overlay_commands();status_polling();display_polling();
    vital_deltas();presentation_persistence();settings_directory_lifetime();
    staged_preferences();observations_and_pet_targets();
#ifdef _WIN32
    long_presentation_paths(255);
    long_presentation_paths(263);
#endif
    std::cout<<"Raid bars: "<<checks<<" checks passed\n";return 0;
}catch(const std::exception& error){std::cerr<<error.what()<<'\n';return 1;}}
