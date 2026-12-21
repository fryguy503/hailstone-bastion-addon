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
 assert(loadfile(root.."/tests/raidbar_quick_style_test.lua"))()(check)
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
  local profiles=dofile("lib/raidbar_profiles.lua")
  local overlay=dofile("lib/raidbar_overlay.lua")
  local healer=profiles.decode("RP1|l=0|p=healer|v=all,raid,show|o=healer,growth:up,mineFirst:1,stable:1")
  local appearance=profiles.preset(profiles.decode(profiles.encode(healer)),72)
  snapshot.local_group,roster[8].health=2,1
  local cards=overlay.cards(snapshot,appearance)
  check(appearance.growth=="up" and cards[1].group==2 and cards[1].rows[1]==roster[7],
   "Profile round trip lost upward growth, own group first or stable healer ordering")
  local party=dofile("lib/raidbar_party.lua")
  local invite,owned,baseCalls,claims=false,true,0,0
  hs.UI.windows={Shown=function()claims=claims+1 end,ChildShown=function()return invite end}
  ui.base_window=function()baseCalls=baseCalls+1 end
  ui.WindowUp=function(name,age)return owned and name=="Hosted raid" and age==0 end
  check(party.register("Party test"),"Party fallback did not register")
  party.update(true,"Hosted raid")
  h.frame("Party test")
  invite=true;h.frame("Party test")
  invite=false;owned=false;h.frame("Party test")
  check(claims==1 and baseCalls==2,"Party suppression ignored hosted owner, invite or missing HUD")
 h.restore()
end

-- Measure the positions of the clickable members on the HUD.
for _,pack in ipairs({"modern","gamepad"}) do
 local state={available=1,in_raid=1,in_zone=1,raid_count=24,display_revision=1,rows={},
  settings={enabled=1,clickable=1,group_sort=1,pet_width=0,pet_height=12}}
 for i=1,24 do
  state.rows[i]={name=string.format("Member%02d",25-i),group=(i-1)//6+1,class_id=2,
   health_known=1,health=i==8 and 1 or 80,spawn_id=i,incarnation=tostring(i)}
 end
 local revision,profile,managed=0,"",{}
 local h=Host.new(root,pack,check,{
  raidbar_flags=function()return (revision<<4)|7 end,
  raidbars=function(op,previous)
   if op=="presentation" then return profile end
   check(op=="state","Drawing the member grid issued an action")
   return previous==0 and state or false
  end,
 })
 ui.managed_frame_register=function()return true end
 ui.managed_frame_revision=function()return 1,revision end
 ui.managed_frame_settings=function()return managed end
 local x,y,cells
 ui.SetCursorScreenPos=function(a,b)x,y=a,b end
 ui.InvisibleButton=function(id)
  local i=tonumber(id:match("^##raidactor:(%d+):"))
  if i then cells[i]={x=x,y=y} end
 end
 h.load("raidbars.lua")
 local function draw(layout,columns)
  revision,profile,cells=revision+1,"RP1|l=0|p="..layout,{}
  h.frame("Bastion Raid Bars")
  local seen,n={},0
  for i=1,24 do
   check(cells[i],pack.." missing member "..i.." in "..layout)
   if not seen[cells[i].x] then seen[cells[i].x]=true;n=n+1 end
  end
  check(n==columns,pack.." "..layout.." expected "..columns.." columns, drew "..n)
 end
 draw("strip",1)
 check(cells[1].y<cells[24].y,"Default strip lost roster order")
 local four="strip|o=strip,columns:4,growth:"
 draw(four.."right",4)
 local first=cells[1]
 check(cells[1].x<cells[2].x and cells[1].y==cells[4].y and cells[5].y>cells[1].y,"Strip did not fill right")
 draw(four.."left",4)
 check(cells[1].x>cells[2].x and cells[1].x==cells[5].x,"Strip did not fill left")
 draw(four.."down",4)
 check(cells[1].y<cells[2].y and cells[1].x==cells[6].x and cells[7].x>cells[1].x,"Strip did not fill down")
 draw(four.."up",4)
 check(cells[1].y>cells[2].y and cells[1].y==cells[7].y,"Strip did not fill up")
 draw("strip|o=strip,growth:up",1)
 check(cells[1].y>cells[24].y,"One-column strip did not reverse vertically")
 draw("flat|o=flat,columns:7,growth:down",7)
 check(cells[1].x==cells[4].x and cells[1].y==cells[5].y and cells[1].y==cells[22].y
  and cells[22].x==cells[24].x,"Vertical fill did not balance the last four columns")
 draw("flat|o=flat,columns:8,sort:name",8)
 check(cells[24].x<cells[23].x and cells[24].y==cells[17].y and cells[24].y<cells[16].y,"Flat grid lost name order")
 draw(four.."right,sort:health",4)
 check(cells[8].x==first.x and cells[8].y==first.y,"Health sorting did not move the injured member first")
 draw(four.."right,sort:health,stable:1",4)
 check(cells[1].x==first.x and cells[1].y==first.y,"Stable health sorting did not restore roster order")
 if pack=="modern" then
  managed={["extra.geometry"]=true,columns=5,width=1080,height=460}
  draw(four.."right",5)
  check(cells[1].y==cells[5].y and cells[1].y<cells[6].y,"Manager geometry did not set the strip width")
 end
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
 local profileRevision,blob=1,"RP1|l=0|p=super|v=all,raid,show"
 local writes={}
 local plugin={raidbar_flags=function()return (profileRevision<<4)|7 end,raidbars=function(op,previous,spawn,incarnation)
  if op=="presentation" then return blob end
  if op=="state" then return previous==0 and snapshot or delta or false end
  if op=="select" and previous=="7" and spawn==17 and incarnation=="3" then chosen=chosen+1;return {ok=1} end
  if op=="set" then snapshot.settings[previous]=spawn;writes[#writes+1]={previous,spawn};return {ok=1} end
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
  Bar=function(id,x,y,right,bottom,_,fraction,color)
   h.bars[#h.bars+1]={id=id,value=fraction,x=x,width=right-x,height=bottom-y,red=color[1]}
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
 local partyWidth,windowWidth,windowHeight=210
 ui.WindowFlags.HorizontalScrollbar=2048
 ui.managed_frame_rect=function(id)
  check(id=="Party","Raid did not read the selected Party attachment")
  return 35,100,partyWidth,60
 end
 local size=ui.SetNextWindowSize
 ui.SetNextWindowSize=function(w,hh,...)
  windowWidth,windowHeight=w,hh
  size(w,hh,...)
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

 local overlay="Bastion raid bars###bastionraidbars"
 local function noChrome()
  local flags=h.windowFlags[overlay]
  local required=ui.WindowFlags.NoTitleBar|ui.WindowFlags.NoBackground|ui.WindowFlags.NoResize|ui.WindowFlags.NoMove
  return flags and flags&required==required and not h.texts["Raid extends beyond this area; scroll or enlarge in Edit mode."]
 end
 local left,top
 ui.SetNextWindowPos=function(x,y) left,top=x,y end
 ui.GetWindowPos=function()return left,top end
 ui.GetWindowSize=function()return windowWidth,windowHeight end
 ui.GetCursorScreenPos=function()return left+8,top+8 end
 revision,profileRevision,blob,settings,delta=7,2,"RP1|l=1|v=all,raid,show",{showRoles=false},nil
 snapshot.rows={row}
 local old=snapshot.settings
 old.columns,old.right,old.bottom,old.mana=1,1090,690,0
 local function addRows(first,last)
  for i=first,last do
   snapshot.rows[i]={name="Raider"..i,class_id=2,group=(i-1)//6+1,spawn_id=i+100,incarnation="5",health=90,health_known=1}
  end
  snapshot.raid_count=last
 end
 addRows(2,43)
 cards={}
 h.frame("Bastion Raid Bars")
 check(#h.bars==43 and h.texts.Raider43 and #cards==43 and cards[1].x<cards[7].x and windowWidth<old.right-old.left and noChrome(),
  "An inherited one-column raid layout clipped a 43-member roster or retained its old oversized window")
 old.group_sort,old.rows=0,72
 revision,settings=8,{showRoles=false,sort="class"}
 cards={}
 h.frame("Bastion Raid Bars")
 check(#h.bars==43 and #cards==43 and cards[1].x<cards[43].x and windowWidth<old.right-old.left and noChrome(),
  "An inherited flat roster with 72 rows did not wrap all 43 members into the viewport")
 local sorted={table.unpack(snapshot.rows)}
 table.sort(sorted,function(a,b)return a.class_id==b.class_id and a.name<b.name or a.class_id<b.class_id end)
 for i,member in ipairs(sorted) do
  check(h.bars[i].id=="##raidactor:"..member.spawn_id..":"..member.incarnation..".health","Flat wrap changed the saved class order")
 end
 old.group_sort,old.rows=1,12
 addRows(44,72)
 revision,settings=9,{showRoles=false}
 cards={}
 h.frame("Bastion Raid Bars")
 check(#h.bars==72 and h.texts.Raider72 and #cards==72 and cards[1].x<cards[7].x and windowWidth<old.right-old.left and noChrome(),
  "A full raid did not reflow into the available viewport")

 revision,profileRevision,blob=10,3,"RP1|l=0|p=strip|v=all,raid,show"
 cards={}
 h.frame("Bastion Raid Bars")
 check(#h.bars<72 and #h.bars>0 and windowWidth<245 and cards[1].x==cards[2].x and noChrome()
  and h.windowFlags[overlay]&ui.WindowFlags.HorizontalScrollbar==0,
  "An intentional Roster Strip widened or lost access to vertical scrolling")
 ui.GetCursorScreenPos=function()return left+8,top+8-1150 end
 h.frame("Bastion Raid Bars")
 check(h.texts.Raider72,"The end of a native Roster Strip could not be scrolled into view")
 ui.GetCursorScreenPos=function()return left+8,top+8 end

 -- The same strip must respond to an applied change even when the roster
 -- and the manager's settings revision did not change.
 profileRevision,blob=4,"RP1|l=0|p=strip|o=strip,columns:4,growth:left"
 cards={}
 h.frame("Bastion Raid Bars")
 check(#cards==72 and cards[1].x>cards[2].x and cards[1].y==cards[4].y and
  cards[5].x==cards[1].x and cards[5].y>cards[1].y,"Modern kept the old strip after a profile-only change")
 profileRevision,blob=5,"RP1|l=0|p=strip|o=strip,columns:12,growth:down"
 cards={}
 h.frame("Bastion Raid Bars")
 check(#cards==72 and cards[1].x==cards[12].x and cards[13].x>cards[1].x and
  cards[72].x+cards[72].width<=h.io.width,"Width-limited strip hid members or lost its vertical fill")

 revision,profileRevision,blob=11,6,"RP1|l=1|v=all,raid,show"
 old.edit=1
 h.buttons["##raidactor:17:3"]=true
 h.frame("Bastion Raid Bars")
 check(noChrome() and h.texts["Move raid frames"] and h.texts.Done and windowWidth<old.right-old.left and chosen==1,
  "An inherited Edit setting showed a full window, hid its controls, or targeted a raid member")
 h.buttons["##raidactor:17:3"]=nil
 local active,mouseX,mouseY=true,100,100
 ui.IsItemActive=function()return active end
 ui.IsMouseDown=function()return active end
 ui.GetMousePos=function()return mouseX,mouseY end
 h.frame("Bastion Raid Bars")
 active=false
 h.frame("Bastion Raid Bars")
 check(#writes==0,"Clicking without a drag rewrote the inherited raid position")
 active=true
 h.frame("Bastion Raid Bars")
 local originalX=left
 mouseX=130
 h.frame("Bastion Raid Bars")
 check(#writes==0,"Dragging saved its position before release")
 active=false
 h.frame("Bastion Raid Bars")
 check(left==originalX+30 and #writes==1 and writes[1][1]=="left" and old.top==30 and old.right==1090 and old.bottom==690,
  "The native move handle did not save only the chosen offset")
 local moveWrites=#writes
 h.buttons["##raid-edit-done"]=true
 h.frame("Bastion Raid Bars")
 check(old.edit==0 and #writes==moveWrites+1 and writes[#writes][1]=="edit","Done did not exit inherited edit mode")
 h.buttons["##raidactor:17:3"]=true
 h.frame("Bastion Raid Bars")
 check(noChrome() and not h.texts.Done and chosen==2,"Leaving edited layout did not restore live targeting")
 -- Exercise the pack-owned shell with real unit-frame rendering and synthetic mouse gestures.
 local overlayModule=dofile("lib/raidbar_overlay.lua")
 local managed=dofile("lib/raidbar_managed.lua")
 local profiles=dofile("lib/raidbar_profiles.lua")
 overlayModule.managed,overlayModule.profiles=managed,profiles
 local moving,editing,lastItem,held,started,released,escape,arranged,menu=false,false,nil,false,false,false,false,0,false
 local button="##raidactor:17:3"
 local record={}
 local bridge={raidbars=function(...)record[#record+1]={...};return {ok=1} end}
 local config={anchor="Top right",x=-10,y=20,showRoles=false,["health.readoutPlace"]="Inside bar"}
 local baseline=profiles.decode("RP1|l=1|v=all,raid,show")
 local data={available=1,settings=old,rows={row},local_group=1,raid_count=1,roster_revision="20",display_revision=4}
 old.bar_width,old.bar_height,old.manage,old.edit,old.mana,old.hide_group=110,28,0,0,0,1
 row.health,row.health_known=100,1
 row.pets={{name="Spirit",pet=1,spawn_id=567,incarnation="97",health=48,health_known=1}}
 local nextOptions
 managed.hasWindow=function()return true end
 managed.scale=function()return 1 end
 managed.window=function(opts,body)
  nextOptions=opts
  check(opts.placeX==old.left and opts.placeY==old.top,"Pack received already anchored coordinates")
  body(0,0,opts.width,opts.height,opts.scale,editing)
  return true,"Raid test window"
 end
 managed.openArrange=function()arranged=arranged+1;return true end
  local dragCalls=0
  managed.dragItem=function()dragCalls=dragCalls+1;return moving end
 managed.frameMenu=function()return menu end
 local hit=ui.InvisibleButton
 ui.InvisibleButton=function(id,w,hgt)lastItem=id;return hit(id,w,hgt) end
 ui.Mouse.Right=1
 ui.Key={Escape=1}
 ui.IsItemActive=function()return lastItem==button and held end
 ui.IsItemClicked=function(key)return lastItem==button and (key==ui.Mouse.Left and started or key==ui.Mouse.Right and menu) end
 ui.IsMouseDown=function()return held end
 ui.IsMouseReleased=function()return released end
 ui.IsKeyPressed=function()return escape end
 ui.IsMouseDragging=function()return moving end
 local function paint(checkState)
  return overlayModule.draw(bridge,data,nil,function(_,key,value)
   check(key=="edit" and value==0,"Arrange overwrote legacy bounds");old.edit=value
  end,checkState,baseline,config)
 end
 local function click(modify)
  held,started,released=true,true,false
  paint()
  started=false
  if modify then modify();paint() end
  held,released=false,true
  h.buttons[button]=true
  paint()
  released,moving,escape=false,false,false
  h.buttons[button]=nil
 end
 local drawn,owner=paint()
 check(drawn and owner=="Raid test window" and nextOptions.hideParty,"Hosted HUD did not return its ownership name")
 old.edit=1
 paint()
 check(arranged==1 and old.edit==0,"Managed edit did not transfer to Arrange")
 old.clickthrough=1
 check(not paint() and not nextOptions.hideParty,"Click-through concealed Party")
 old.clickthrough=0
 click(function()moving=true end)
 click(function()escape=true end)
 click(function()data.roster_revision="21" end)
 click(function()h.io.shift=true end)
 h.io.shift=false
 click(function()editing=true end)
 editing=false
 check(#record==0,"A dragged, escaped, stale, changed-modifier or layout-only gesture sent an action")
 click()
 check(#record==1 and record[1][5]=="cycle" and record[1][6]==567 and record[1][7]=="97",
  "Repeat-click lost the observed pet's identity")
 h.popups["##raidmenu:Raider:17"]=true
 h.selects["Target##raidmenu:Raider"]=true
 paint()
 check(#record==2 and record[2][5]=="target","Explicit owner target requested pet cycling")
 h.popups={}
 old.manage=1
 h.io.ctrl=true
 click()
 h.io.ctrl=false
 check(overlayModule.pending and overlayModule.message:find("Selected Raider",1,true),"Move prompt missing")
 old.manage=0
 paint()
 check(not overlayModule.pending and overlayModule.message=="","Manage-off kept an old actor or prompt")
 old.manage=1
 h.io.ctrl=true
 click()
 old.manage=0
 h.io.ctrl=false
 overlayModule.clear()
 data.roster_revision="22"
 paint()
 check(not overlayModule.pending and overlayModule.message=="","Selection crossed a raid transition")

 -- Narrow cards keep the percentage clear of the right-hand ready badge.
 local result=overlayModule.ready.results({available=1,in_raid=1,phase="active",
   members={{name=row.name,group=1,status="ready"}}})
 local textRight,badgeLeft
 local textFn,rectFn=theme.Text,ui.DrawRectFilled
 theme.Text=function(x,y,value,color,font,align)
  if value=="100%" and align=="right" then textRight=x end
  textFn(x,y,value,color,font,align)
 end
 ui.DrawRectFilled=function(x,y,r,b,red,green,blue,alpha,...)
  if red==.055 and green==.08 and blue==.11 and alpha==.95 then badgeLeft=x end
  rectFn(x,y,r,b,red,green,blue,alpha,...)
 end
 for _,width in ipairs({80,110,150}) do
  for _,fill in ipairs({"Right to left","Left to right"}) do
   old.bar_width=width
   config={showRoles=false,["health.fill"]=fill,["health.readoutPlace"]="Inside bar"}
   textRight,badgeLeft=nil,nil
   paint(result)
   check(textRight and badgeLeft and textRight<badgeLeft,"Ready badge covered the native health readout")
  end
 end
 theme.Text,ui.DrawRectFilled=textFn,rectFn

 -- Preview uses live card geometry independently of the HUD cache and input.
 local sample={available=1,settings=old,local_group=2,rows={},raid_count=72}
 for i=1,72 do sample.rows[i]=snapshot.rows[i] end
 local liveLayout,layouts=loaded.LiveLayout,0
 loaded.LiveLayout=function(...)layouts=layouts+1;return liveLayout(...) end
 local compact=profiles.decode("RP1|l=0|p=super|v=all,raid,show")
 local preset=profiles.preset(compact,72)
 preset.growth,preset.mineFirst,preset.sort,preset.stable="left",true,"health",true
 sample.rows[8].health=2
 local function preview()
  return overlayModule.preview(sample,compact,config,0,0,640,360,1,result)
 end
 h.buttons[button]=true
  local fontScale,scaled=1,false
  ui.SetWindowFontScale=function(n)fontScale=n;scaled=scaled or n<1 end
  local w,hgt,hits=preview()
  check(fontScale==1 and scaled,"Preview did not scale and restore unit-frame fonts")
 check(w>0 and hgt>0 and #hits==73 and hits[1].row==sample.rows[7] and hits[1].x>hits[7].x,
  "Preview lost the pet, current group first, left growth or stable healer order")
 for _,rect in ipairs(hits) do
  check(rect.x>=0 and rect.y>=0 and rect.x+rect.w<=641 and rect.y+rect.h<=361,"Preview exceeded its content region")
 end
 check(h.buttons[button] and #record==2,"Preview consumed an actor action")
 h.buttons[button]=nil
 local prepared=layouts
 preview()
 check(layouts==prepared,"Unchanged preview remeasured the roster")
 local strip=profiles.decode("RP1|l=0|p=strip|o=strip,columns:4,growth:left")
 local _,_,grid=overlayModule.preview(sample,strip,config,0,0,640,360,1,nil)
 check(#grid==73 and grid[1].x>grid[3].x and grid[1].x==grid[6].x and grid[6].y>grid[1].y,
  "The scaled preview did not follow the strip grid or attach a pet to its owner")
 sample.display_revision=1
 data,baseline=sample,compact
  dragCalls=0
 paint()
  check(dragCalls==1,"Idle HUD crossed the drag bridge for every actor")
 local baselineLayouts=layouts
 sample.changedRows,sample.changedFrom,sample.display_revision={sample.rows[8]},1,2
 sample.rows[8].health=89
 paint()
 check(layouts==baselineLayouts+1,"One HP delta remeasured unrelated actors")
 sample.changedRows,sample.changedFrom,sample.display_revision={row.pets[1]},2,3
 row.pets[1].health=17
 paint()
 check(layouts==baselineLayouts+2,"One pet delta remeasured unrelated actors")
 loaded.LiveLayout=liveLayout

 -- A three-column flat grid with a header and an inside health readout.
 -- Compare the pack's actual card and bar rectangles with the Design preview.
 do
  data={available=1,settings=old,local_group=1,rows={},raid_count=32,display_revision=1}
  for i=1,32 do
   data.rows[i]={name=i==1 and row.name or "Ally"..i,spawn_id=i,incarnation="1",class_id=1,
    group=i==1 and 12 or (i-1)//6+1,health_known=1,health=100}
  end
  local function settingsFor(width,height,minimum,barHeight,percent)
   return {["extra.geometry"]=true,width=width,height=height,columns=3,["extra.member-height"]=minimum,
    gap=4,barGap=1,padding=4,textSize="Small",nameSlot="Header",showHeader=false,showRoles=false,
    ["health.height"]=barHeight,["health.width"]=percent,["health.readoutPlace"]="Inside bar"}
  end
  local function render()
   cards,h.bars={},{}
   paint()
   local w,hgt,visible,cw,low,high=overlayModule.preview(data,baseline,config,0,0,1000,700,1,nil)
   check(math.abs(w-nextOptions.width)<.01 and hgt==nextOptions.height,"Design size differs from the live raid frame")
   check(math.abs(cw-cards[1].width)<.01 and low==cards[1].height and high==low,"Wrong card size in preview footer")
   for _,rect in ipairs(visible) do check(rect.y+rect.h<=hgt+.01,"Preview tooltip crossed the frame edge") end
   return #visible
  end
  baseline=profiles.decode("RP1|l=0|p=flat|o=flat,columns:3,width:104,height:22,title:0")
  config=settingsFor(390,300,22,13,100)
  local visible=render()
  check(nextOptions.width==390 and nextOptions.height==300 and visible<32 and visible>0,
   "Short manager frame did not clip the preview")
  local narrow=cards[1].width
  check(cards[1].height==34 and cards[4].y-cards[1].y==38 and h.bars[1].height==13,
   "Card did not fit the header, bar, padding and member spacing")
  config=settingsFor(690,500,22,8,50)
  check(render()==32 and nextOptions.height==500 and nextOptions.width==690 and math.abs(cards[1].width-narrow-100)<.01,
   "Manager frame size did not update three columns or show all members")
  check(h.bars[1].height==13 and math.abs(h.bars[1].width-(cards[1].width-8)*.5)<1,
   "Manager ignored bar width or the minimum height for an inside readout")
  config=settingsFor(690,500,54,23,75)
  render()
  check(cards[1].height==54 and h.bars[1].height==23 and math.abs(h.bars[1].width-(cards[1].width-8)*.75)<1,
   "Minimum card height and gauge dimensions did not apply independently")
  config=settingsFor(690,500,54,13,100)
  config["extra.geometry"]=false
  render()
  check(cards[1].width==104 and cards[1].height==34,"Manager sizes overrode the preset with geometry off")
  baseline=profiles.decode("RP1|l=0|p=flat|o=flat,columns:3,width:134,height:44,memberGap:6,groupGap:5,title:0")
  render()
  check(cards[1].width==134 and cards[1].height==44 and cards[4].y-cards[1].y==50 and cards[2].x-cards[1].x==141,
   "Preset width, height or member and column spacing did not update")

  local drawText=ui.DrawText
  local digit
  ui.DrawText=function(x,y,r,g,b,a,value,font)
   if value=="12" then digit={x=x,y=y,size=font} end
   drawText(x,y,r,g,b,a,value,font)
  end
  for _,anchor in ipairs({"tl","cl","bl","tr","cr","br","off"}) do
   baseline=profiles.decode("RP1|l=0|p=flat|o=flat,columns:3,width:104,height:44,title:0|g="..anchor)
   cards,h.bars,digit={},{},nil
   paint(result)
   local first,bar=cards[1],h.bars[1]
   check((digit~=nil)==(anchor~="off"),"Managed HUD did not honor the number option")
   if digit then
    local center=digit.y+digit.size/2-first.y
    local level=center<first.height*.4 and "t" or center>first.height*.6 and "b" or "c"
    local isLeft=digit.x<bar.x
    check(level..(isLeft and "l" or "r")==anchor,"Managed HUD number in wrong position")
    check(digit.x>=first.x and digit.x+digit.size<=first.x+first.width-19 and
     (isLeft and digit.x+digit.size<=bar.x or digit.x>=bar.x+bar.width),
     "Subgroup 12 overlapped the health bar or ready marker")
    local live=digit
    digit=nil
    local _,_,rects=overlayModule.preview(data,baseline,config,0,0,240,160,1,result)
    local k=rects[1].w/first.width
    check(digit and k<1 and math.abs((digit.x-rects[1].x)-(live.x-first.x)*k)<.01
     and math.abs((digit.y-rects[1].y)-(live.y-first.y)*k)<.01,"Scaled preview moved the group number")
   end
  end
  ui.DrawText=drawText
  old.pet_width,old.pet_height=68,25
  data.rows[1].pets={{name="Nested",group=12,pet=1,spawn_id=90,incarnation="7",health=50,health_known=1}}
  data.rows[2]={name="Separate",group=12,pet=1,spawn_id=91,incarnation="8",health=60,health_known=1}
  data.display_revision=2
  config=settingsFor(390,500,34,13,100)
  cards={}
  paint()
  local _,_,withPets=overlayModule.preview(data,baseline,config,0,0,1000,700,1,nil)
  for i=2,3 do
   check(cards[i].width==68 and cards[i].height==25 and withPets[i].w==68 and withPets[i].h==25,
    "Managed HUD and preview did not both use the pet dimensions")
  end
 end
 modern=previousModern
 h.restore()
end
print("Raid layout and delta UI: "..count.." checks passed")
