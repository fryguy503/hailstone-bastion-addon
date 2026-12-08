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

local client=CLIENT_ROOT or os.getenv("HAILSTONE_CLIENT_UI_ROOT")
local unitFrameFile=client and client.."/ui/modern/lib/unit_frames.lua"
if unitFrameFile and loadfile(unitFrameFile) then
 local row={name="Raider",class_id=1,group=1,spawn_id=17,incarnation="3",health=75,health_known=1,mana=45,mana_known=1,
  endurance=62,endurance_known=1}
 local snapshot={available=1,in_zone=1,display_revision=1,roster_revision="7",raid_count=1,rows={row},settings={
  enabled=1,group_sort=1,mana=1,endurance=0,manage=0,edit=0,clickable=1,clickthrough=0,
  class_colors=1,show_empty=0,bar_width=150,bar_height=28,pet_width=0,pet_height=12,left=20,top=30,
  background=80,columns=6,rows=12}}
 local chosen,opened,delta,revision,settings=0,0,nil,1,{}
 local classTint,classReads=.31,0
 local plugin={raidbar_flags=function()return (1<<4)|7 end,raidbars=function(op,previous,spawn,incarnation)
  if op=="presentation" then return "RP1|l=0|p=super|v=all,raid,show" end
  if op=="state" then return previous==0 and snapshot or delta or false end
  if op=="select" and previous=="7" and spawn==17 and incarnation=="3" then chosen=chosen+1;return {ok=1} end
  error("Unexpected managed raid operation "..op)
 end}
 local h=Host.new(root,"modern",check,plugin)
 local paint,cards,textRed={},{},{}
 ui.PushClipRect=function()end
 ui.PopClipRect=function()end
 local theme={font={normal="normal",small="small",tiny="tiny"},color={},Setting=function()end,BarReset=function()end,
  Text=function(_,_,value,color)h.texts[value]=true;textRed[value]=color and color[1] end,
  TextSize=function(value)return #value*7,14 end,
  Fit=function(value)return value end,
  Bar=function(_,x,y,right,bottom,_,fraction,color)
   h.bars[#h.bars+1]={value=fraction,width=right-x,height=bottom-y,red=color[1]}
  end}
 local loaded=assert(loadfile(unitFrameFile,"t",setmetatable({modern={},dofile=function(path)
  check(path=="lib/theme.lua","Unexpected core renderer dependency")
  return theme
 end},{__index=_G})))()
 local previousModern=modern
 modern={unitFrames=loaded}
 local filled=ui.DrawRectFilled
 ui.DrawRectFilled=function(x,y,right,bottom,r,g,b,a,...)
  if r==171/255 and g==205/255 and b==239/255 then paint[#paint+1]={x=x,width=right-x,height=bottom-y} end
  if r==27/255 and g==34/255 and b==45/255 then cards[#cards+1]={x=x,y=y,height=bottom-y,width=right-x} end
  filled(x,y,right,bottom,r,g,b,a,...)
 end
 ui.managed_frame_register=function()return true end
 ui.managed_frame_revision=function()return 1,revision end
 ui.managed_frame_settings=function()return settings end
 ui.managed_frame_open=function(id)
  check(id=="raid-roster","Raid context menu opened the wrong managed frame")
  opened=opened+1
  return true
 end
 local host=hs
 local extensions={RegisterSection=function()return "raid-settings-section" end}
 local hostSettings={ClassColor=function(id)
  classReads=classReads+1
  return id==1 and classTint or .25,.5,.75
 end}
 hs=setmetatable({UI=setmetatable({extensions=extensions,settings=hostSettings},{__index=host.UI})},{__index=host})
 h.load("raidbars.lua")
 h.frame("Bastion Raid Bars")
 check(#h.bars==1 and h.bars[1].value==.75 and h.texts.Raider and cards[1].height==20,
  "Managed Compact frame did not retain its density and visible actor health")
 check(textRed.Raider==.31,"Untouched managed layout discarded the legacy class-colored name preference")
 check(h.texts["Group 1"] and h.texts["1 / 6"] and not h.rendered["Group 1  1/6##raidgroup:1"],
  "Managed subgroup heading used the cramped legacy button instead of drawing both labels")
 h.buttons["##raidactor:17:3"]=true
 h.frame("Bastion Raid Bars")
 check(chosen==1,"Managed card did not retain actor targeting")
 h.popups["##raidmenu:Raider:17"]=true
 h.selects["Raid frame settings##raidmenu:Raider"]=true
 h.frame("Bastion Raid Bars")
 check(opened==1 and h.rendered["Target##raidmenu:Raider"],"Raid context menu lost targeting or its managed settings entry")
 h.popups["##raidmenu:Raider:17"]=nil

 revision=2
 settings={showName=false,showRoles=false,["health.width"]=80,["health.height"]=14,["health.fill"]="Right to left",
  ["health.texture"]="Flat",["health.color"]="#abcdef",["health.readout"]="Hidden"}
 h.frame("Bastion Raid Bars")
 check(#h.bars==0 and #paint==1 and math.abs(paint[1].width-63.75)<.01 and paint[1].height==14 and not h.texts.Raider,
  "Managed frame did not use custom slot width, height, texture, color or name visibility")
 delta={display_revision=2,vitals={1,50|(45<<7)|(127<<14)}}
 h.frame("Bastion Raid Bars")
 check(#paint==2 and math.abs(paint[2].width-42.5)<.01 and paint[2].x>paint[1].x,
  "Right-to-left managed health did not update after a sparse vitals change")

 revision=3
 settings={["mana.show"]="Below full"}
 h.frame("Bastion Raid Bars")
 check(#h.bars==2 and h.bars[2].value==.45,"Manager Below full did not show observed mana in a preset that normally hides it")
 delta={display_revision=3,vitals={1,50|(100<<7)|(62<<14)}}
 h.frame("Bastion Raid Bars")
 check(#h.bars==1,"Manager Below full kept a full mana bar")
 revision=4
 settings={["extra.resource-visibility"]=true,["mana.show"]="When available",["endurance.show"]="Never"}
 h.frame("Bastion Raid Bars")
 check(#h.bars==2 and h.bars[2].value==1,"Manager resource visibility did not show full mana and hide endurance")

 revision=5
 snapshot.rows[2]={name="Cleric",class_id=2,group=2,spawn_id=18,incarnation="1",health=90,health_known=1}
 snapshot.rows[3]={name="Wizard",class_id=12,group=3,spawn_id=19,incarnation="1",health=45,health_known=1}
 settings={attach="Party",anchor="Bottom left",match=true,width=860}
 local partyWidth,windowWidth=210
 ui.WindowFlags.HorizontalScrollbar=2048
 ui.managed_frame_rect=function(id)
  check(id=="Party","Raid did not read the selected Party attachment")
  return 35,100,partyWidth,60
 end
 local size=ui.SetNextWindowSize
 ui.SetNextWindowSize=function(w,...)
  windowWidth=w
  size(w,...)
 end
 cards={}
 h.frame("Bastion Raid Bars")
 check(windowWidth==210 and #cards==3 and cards[1].width==180 and cards[1].x==cards[2].x and cards[1].y<cards[2].y,
  "Matching a single-card Party frame did not resize and wrap raid subgroups")
 check(h.windowFlags["Bastion raid bars###bastionraidbars"]&ui.WindowFlags.HorizontalScrollbar==0,
  "Width-matched raid frames enabled horizontal scrolling")
 partyWidth=432
 cards={}
 h.frame("Bastion Raid Bars")
 check(windowWidth==432 and #cards==3 and cards[1].y==cards[2].y and cards[1].x<cards[2].x and cards[2].x<cards[3].x,
  "Raid subgroups did not reflow when the attachment grew without a settings revision")

 revision=6
 settings={["health.paint"]="Class",nameColor="Default"}
 h.frame("Bastion Raid Bars")
 check(#h.bars==3 and h.bars[1].red==.31 and h.bars[2].red==.25,"Managed raid health did not use the native unit-frame class palette")
 check(textRed.Raider==241/255,"Legacy name preference overrode the saved manager Default color")
 classTint=.63
 local reads=classReads
 h.frame("Bastion Raid Bars")
 check(h.bars[1].red==.63 and classReads==reads+3,"Live Raid class colors did not track edits at one palette read per visible class")
 hostSettings.ClassColor=nil
 h.load("raidbars.lua")
 h.frame("Bastion Raid Bars")
 check(h.bars[1].red==.45 and h.bars[2].red==.42,"Raid did not use the stock role palette without the class color API")
 modern=previousModern
 h.restore()
end
print("Raid layout and delta UI: "..count.." checks passed")
