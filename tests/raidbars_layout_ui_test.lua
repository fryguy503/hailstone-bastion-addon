local root=ADDON_ROOT or (arg and arg[1]) or "."
local count=0
local function check(value,why) count=count+1;assert(value,why) end
local Host=dofile(root.."/tests/raidbars_ui_host.lua")

for _,pack in ipairs({"modern","gamepad"}) do
 local roster={}
 for i=1,72 do
  roster[i]={name=string.format("Raider%02d",i),class_id=2,group=(i-1)//6+1,spawn_id=i,
   incarnation=tostring(i),health=80,health_known=1,pet=0,self=i==1 and 1 or 0}
 end
 local snapshot={available=1,in_raid=1,in_zone=1,error="",roster_revision="18446744073709551615",
  display_revision=51,raid_count=72,local_group=1,rows=roster,roster_members=roster,settings={
   enabled=1,group_sort=1,mana=1,endurance=0,manage=0,edit=0,clickable=1,clickthrough=0,
   class_colors=1,show_empty=0,bar_width=150,bar_height=28,pet_width=0,pet_height=12,left=20,top=30,
   background=80,columns=6,rows=12}}
 local profileRev,profileReads,stateReads=12,0,0
 local delta
 local blob="RP1|l=0|a=1|p=default|s=small,compact,wide,super|h=class|v=all,raid,show"
 local readyMode
 local selected
 local p={
  raidbar_flags=function()return (profileRev<<4)|7 end,
  readycheck=function(op,mode)check(op=="state","Idle paint issued a Ready Check action");readyMode=mode end,
  raidbars=function(op,revision,id,incarnation)
   if op=="presentation" then profileReads=profileReads+1;return blob end
   if op=="state" then
    stateReads=stateReads+1
    check(id==true,"Frame did not opt into the sparse protocol")
    if delta and revision==delta.display_revision-1 then return delta end
    if revision~=0 then return false end
    return snapshot
   end
   check(op=="select","Live frame unexpectedly wrote raid settings or issued a roster action")
   selected={revision,id,incarnation}
   return {ok=1}
  end,
 }
 local h=Host.new(root,pack,check,p)
 local managerRev,managerReads,published=0,0,0
 local managerRaw={}
 local fighting=false
 local function childArt(window,child,kind)
  check(window=="PlayerWindow" and child=="PW_CombatStateAnim" and kind=="decal","Unexpected combat observation")
  return fighting and "A_PWCSInCombat" or ""
 end
 local host=hs
 hs=setmetatable({UI=setmetatable({windows={ChildArt=childArt},hotbars={SettingsRevision=function()return managerRev end}},
  {__index=host.UI})},{__index=host})
 ui.managed_frame_register=function(id,descriptor)
  check(pack=="modern" and id=="raid-roster" and descriptor.kind=="raid" and
   descriptor.title=="Bastion Raid Bars" and descriptor.follow_presets==false,"Incorrect Unit Frame Manager registration")
  return true
 end
 ui.managed_frame_settings=function(id)
  check(id=="raid-roster","Incorrect managed profile ID")
  managerReads=managerReads+1
  return managerRaw
 end
 ui.managed_frame_publish_rect=function(id,x,y,w,height)
  check(id=="raid-roster" and x>=0 and y>=0 and w>0 and height>0,"Invalid managed frame rectangle")
  published=published+1
 end
 h.load("raidbars.lua")
 h.frame("Bastion Raid Bars")
 local expectedScale=pack=="gamepad" and 2/3 or 1
 check(#h.bars==72 and math.abs(h.bars[1].height-20*expectedScale)<.01,"72-player auto tier did not use Super compact")
 check(h.texts["Raid  ·  72/72"] and h.texts["Raider72"],"Full raid title or last member missing")
 check(profileReads==1 and readyMode=="visible","Closed Ready Check or profile used the wrong bridge path")
 delta={display_revision=52,vitals={2,47|(127<<7)|(127<<14)}}
 h.frame("Bastion Raid Bars")
 check(#h.bars==72 and h.bars[2].value==.47,"Sparse vitals did not update the right actor")
 check(profileReads==1 and stateReads==2,"Stable presentation was re-read")
 h.buttons["##raidactor:2:2"]=true;h.frame("Bastion Raid Bars")
 check(selected and selected[1]==snapshot.roster_revision and selected[2]==2 and selected[3]=="2","Live delta changed actor identity")

 profileRev=13
 blob="RP1|l=0|p=notitles|h=subdued|v=critical,raid,hide|r=dead,show|r=low-health,show,40"
 h.frame("Bastion Raid Bars")
 check(#h.bars==0,"Critical preset showed actors above its threshold")
 delta={display_revision=53,vitals={2,31|(127<<7)|(127<<14),6,(127<<14)|(127<<7)}}
 h.frame("Bastion Raid Bars")
 check(#h.bars==2 and h.bars[1].value==.31 and h.bars[2].value==0,"Critical view did not update from live delta or lost known zero")
 check(not h.texts["Raid  ·  72/72"] and not h.rendered["Group 1  6/6##raidgroup:1"],"No titles kept a raid or subgroup heading")

 profileRev=14
 blob="RP1|l=0|p=super|v=combat,combat,show"
 local before=stateReads
 h.frame("Bastion Raid Bars")
 check(stateReads==before and #h.bars==0,"Out of combat still requested raid state")
 fighting=true;h.frame("Bastion Raid Bars")
 check(stateReads==before+1 and #h.bars==72,"Entering combat did not resume the raid frame")

 if pack=="modern" then
  check(managerReads==1 and published>=5,"Manager settings polled or visible frame was not published")
  managerRev=1;managerRaw={hidden=true};before=stateReads
  h.frame("Bastion Raid Bars")
  check(managerReads==2 and stateReads==before and #h.bars==0,"Manager visibility did not skip the raid snapshot")
  managerRev=2;managerRaw={["extra.geometry"]=true,["extra.member-height"]=24,columns=6,width=1000,height=450,
   showHeader=false,showSubgroup=false,clickThrough=true}
  h.frame("Bastion Raid Bars")
  check(managerReads==3 and #h.bars==72 and h.bars[1].height==24,"Managed geometry did not override the current profile")
  check(not h.texts["Raid  ·  72/72"] and h.windowFlags["Bastion raid bars###bastionraidbars"]&ui.WindowFlags.NoInputs==ui.WindowFlags.NoInputs,
   "Managed heading or click-through was ignored")
 else
  check(managerReads==0 and published==0,"Gamepad tried to use the Modern manager")
 end

 profileRev=15;managerRev=3;managerRaw={}
 blob="RP1|l=0|p=strip|v=all,raid,show"
 ui.GetWindowSize=function()return 230,320 end
 h.frame("Bastion Raid Bars")
 check(#h.bars>0 and #h.bars<40 and not h.texts["Raider72"],"Roster strip painted actors outside the viewport")
 ui.GetCursorScreenPos=function()return 20,-1450*expectedScale end
 h.frame("Bastion Raid Bars")
 check(#h.bars>0 and #h.bars<40 and h.texts["Raider72"],"Scrolling did not bring the last raider into view")
 h.restore()
end
print("Raid layout and delta UI: "..count.." checks passed")
