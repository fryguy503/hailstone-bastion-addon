local root=ADDON_ROOT or(arg and arg[1])or"."
local count=0;local function check(v,why)count=count+1;assert(v,why)end
local Host=dofile(root.."/tests/raidbars_ui_host.lua")
do
 local module=dofile(root.."/ui/modern/lib/raidbar_draft.lua")
 local panel,settings,profile={}, {show_pets=0,threshold=33}, {}
 local rev,fail,commands=4,false,{}
 local plugin={owner="plugin:bastion",raidbars=function(op,revision,fields,rp)
  if op=="presentation" then return "RP1|l=1" end
  commands[#commands+1]={op,revision,fields,rp}
  if fail then return {ok=0,error="fixture failure"} end
  rev=rev+1
  return {ok=1,revision=rev}
 end}
 local edited,current,available=nil,plugin,1
 local read,action=module.create({resetDesign=function()edited=nil end,
  designProfile=function()return profile,edited end},panel,
  {status=function()return current,(rev<<4)|available end,invalidate=function()end})
 local function request(verb,serial)return action(nil,nil,nil,{action=verb,serial=serial or 1})end
 local function edit()
  local d=read(1,plugin,{settings=settings},profile,rev,1)
  d.raidbars("set","show_pets",1)
  d.raidbars("set","threshold",60)
  edited="RP1|l=0"
 end
 edit()
 check(request("status") and #commands==0 and settings.threshold==33,"inline preferences leaked before Apply")
 check(request("discard") and not request("status") and not edited,"discard retained profile changes")
 edit()
 current=nil
 check(not request("apply") and #commands==0,"Missing plugin accepted a draft")
 current={owner="script:bastion",raidbars=plugin.raidbars}
 check(not request("apply") and #commands==0,"A different owner accepted the draft")
 current,available=plugin,0
 check(not request("apply") and #commands==0,"Unavailable raid settings accepted a draft")
 available,rev=1,rev+1
 check(not request("apply") and #commands==0,"A stale draft overwrote newer preferences")
 request("discard")
 edit()
 fail=true
 check(not request("apply") and request("status"),"failed Apply discarded the draft")
 fail=false
 check(request("apply") and commands[2][3]=="show_pets=1\nthreshold=60" and commands[2][4]==edited,
  "combined draft did not batch changed values")
 check(request("rollback") and commands[3][3]=="show_pets=0\nthreshold=33" and commands[3][4]=="RP1|l=1",
  "failed sibling commit could not restore the old preferences")
 check(not request("status",2) and not edited,"character or profile change kept an old draft")
 local function loadHelper(path)return dofile(root.."/ui/modern/"..path)end
 local samples=assert(loadfile(root.."/ui/modern/lib/raidbar_preview.lua","t",
  setmetatable({dofile=loadHelper},{__index=_G})))()
 for _,n in ipairs({6,12,13,30,31,43,48,49,72}) do
  local sample,votes=samples.roster(n,{show_pets=1,combine_pets=1,show_all=1,group_sort=1},"Full party")
  check(#sample.rows==n and sample.rows[2].pets and votes.members.bryn1 and (n==6 or sample.rows[n].group==0),
   "incomplete preview at "..n)
 end
end
for _,pack in ipairs({"modern","gamepad"})do
 local calls={};local state={available=1,error="",in_zone=1,in_raid=1,can_manage=0,manager_supported=1,manager_review={active=0},
  roster_members={{name="MiRa",self=0},{name="ReLaYn",self=0},{name="Pet",pet=1}},roster_revision="18446744073709551615",settings={enabled=1,edit=0,clickable=1,clickthrough=0,show_all=1,group_sort=1,mana=0,
  background=80,bar_width=150,bar_height=28,pet_width=0,pet_height=12,left=20,top=30,right=0,bottom=0,rows=12,columns=6,always=0,never=0,filter=0,priority="CLR WAR",show_empty=0,manage=0,class_colors=1,show_self=1,filter_groups=0},manage_supported=1,rows={
   {name="Known zero",spawn_id=2,incarnation="9007199254740993",class_id=2,group=1,health_known=1,health=0,mana_known=0,
    pets={{name="Observed pet",spawn_id=8,incarnation="80",pet=1,health_known=0}}},
   {name="Off-zone member",spawn_id=0,incarnation="0",group=2,health_known=0,pets={}}}}
 local fullReads,statusReads=0,0
 local p={raidbars=function(op,...)
  if op=="state"then fullReads=fullReads+1;return state end
  if op=="status"then statusReads=statusReads+1;return state end
  calls[#calls+1]={op,...};if op=="set"then state.settings[select(1,...)]=select(2,...)end;return{ok=1,error=""}
 end}
 local h=Host.new(root,pack,check,p);h.load("raidbars.lua")
 state.settings.enabled=0;BASTION_UI.raidbars=false
 for _=1,120 do h.frame("Bastion Raid Bars")end
 check(fullReads==0 and statusReads==120 and #calls==0,"Disabled overlay requested full snapshots or emitted actions")
 state.settings.enabled=1;state.in_zone=0;h.frame("Bastion Raid Bars")
 check(fullReads==0 and #h.bars==0 and #calls==0,"Locally zoning overlay sampled or rendered a stale InGame raid snapshot")
 state.in_zone=1
 state.settings.enabled=1;BASTION_UI.raidbars=true
 h.frame("Bastion Raid Bar Settings");check(#calls==0 and h.texts["Raid preview"],"Preview emitted action or missing")
 h.boxes["Show raid bars##rb:enabled"]=false;h.frame("Bastion Raid Bar Settings")
 check(calls[#calls][2]=="enabled"and calls[#calls][3]==0,"Overlay toggle bound wrong setting")
 h.buttons["Layout##rb-page"]=true;local before=#calls;h.frame("Bastion Raid Bar Settings")
 check(#calls==before and h.rendered["##rb:bar_width"]and h.rendered["##rb:pet_height"],"Layout page lost dimensions or auto-saved on navigation")
 h.sliders["##rb:rows"]=6;h.frame("Bastion Raid Bar Settings");check(calls[#calls][2]=="rows"and calls[#calls][3]==6,"Grid rows field not wired")
 h.buttons["Class rules##rb-page"]=true;h.frame("Bastion Raid Bar Settings")
 h.buttons["Never show##rb-rule"]=true;h.frame("Bastion Raid Bar Settings")
 h.boxes["CLR##rbclass:never:2"]=true;h.frame("Bastion Raid Bar Settings")
 check(calls[#calls][2]=="never"and calls[#calls][3]==2,"Class rule did not preserve exact bitmask")
 h.combos["##rb-priority-preset"]=true;h.selects["Healers first##rbpreset"]=true;h.frame("Bastion Raid Bar Settings");h.combos={}
 check(calls[#calls][2]=="priority"and calls[#calls][3]=="CLR DRU SHM","Controller priority preset not wired")
 state.settings.enabled=1;before=#calls;h.frame("Bastion Raid Bars")
 check(#calls==before and #h.bars==3 and h.bars[1].value==0,"Overlay auto-targeted or known zero lost")
 local overlayWindow="Bastion raid bars###bastionraidbars"
 local baseFlags=ui.WindowFlags.NoSavedSettings|ui.WindowFlags.NoCollapse|ui.WindowFlags.NoResize|
  ui.WindowFlags.NoTitleBar|ui.WindowFlags.NoMove|ui.WindowFlags.NoFocusOnAppearing
 check(ui.WindowFlags.HorizontalScrollbar==nil and ui.WindowFlags.UnknownFlag==nil,"WindowFlags fixture invented unsupported exports")
 check(h.windowFlags[overlayWindow]==baseFlags,"Overlay did not draw with the current host's missing optional scrollbar flag")
 ui.WindowFlags.HorizontalScrollbar=1<<11
 h.frame("Bastion Raid Bars")
 check(h.windowFlags[overlayWindow]==(baseFlags|ui.WindowFlags.HorizontalScrollbar)and #h.bars==3 and #calls==before,
  "Available named horizontal scrollbar was not preserved or drawing emitted an action")
 ui.WindowFlags.HorizontalScrollbar=nil
 h.frame("Bastion Raid Bars")
 check(h.windowFlags[overlayWindow]==baseFlags and #h.bars==3 and #calls==before,
  "Overlay failed to draw when the optional host flag was absent again")
 local unavailable=false;for _,text in ipairs(h.drawtexts)do if text:find("unavailable",1,true)then unavailable=true end end
 check(unavailable,"Unknown health did not render unavailable")
 h.buttons["##raidactor:2:9007199254740993"]=true;h.frame("Bastion Raid Bars");local c=calls[#calls]
 check(c[1]=="select"and c[2]==state.roster_revision and c[3]==2 and c[4]=="9007199254740993","Manual target lost revision/identity")
 before=#calls;h.buttons["##raidactor:0:0:Off-zone member"]=true;h.frame("Bastion Raid Bars");check(#calls==before,"Unknown actor targetable")
 state.settings.show_empty=1
 local Overlay=dofile("lib/raidbar_overlay.lua");local cards=Overlay.cards(state)
 check(#cards==12 and #cards[1].rows==6 and cards[1].rows[6].empty and cards[12].label=="Group 12  0/6","Group cards lost headings or six-slot placeholders")
 state.settings.manage=1;h.io.ctrl=true;h.buttons["##raidactor:2:9007199254740993"]=true;before=#calls;h.frame("Bastion Raid Bars")
 check(#calls==before,"Ctrl selection sent a target or move before destination")
 h.buttons["Group 2  1/6##raidgroup:2"]=true;h.frame("Bastion Raid Bars");local move=calls[#calls]
 check(move[1]=="action"and move[2]==state.roster_revision and move[3]=="Known zero"and move[4]==1 and move[5]==2,"Ctrl destination lost exact member/revision/group")
 h.io.ctrl=false;h.io.alt=true;h.buttons["##raidactor:2:9007199254740993"]=true;h.frame("Bastion Raid Bars");check(calls[#calls][1]=="action"and calls[#calls][5]==0,"Alt-click did not ungroup")
 h.io.alt=false;h.io.shift=true;h.buttons["##raidactor:2:9007199254740993"]=true;h.frame("Bastion Raid Bars");check(calls[#calls][4]==2,"Shift-click did not request subgroup promotion")
 h.io.shift=false
 h.buttons["Manage##rb-page"]=true;h.frame("Bastion Raid Bar Settings")
 before=#calls;h.frame("Bastion Raid Bar Settings")
 check(#calls==before,"Opening the manager controls sent a request")
 state.settings.manage=0;h.buttons["List raid managers##rb-manager-list"]=true;h.frame("Bastion Raid Bar Settings")
 check(calls[#calls][1]=="manager"and calls[#calls][2]==state.roster_revision and calls[#calls][3]=="list",
  "List managers lost the exact roster revision or required mutation mode")
 check(h.texts["Manager list requested. Read the server reply in chat."],"List did not explain where the server reply appears")
 before=#calls;h.buttons["Review grant##rb-manager-grant"]=true;h.frame("Bastion Raid Bar Settings")
 check(#calls==before,"Disabled raid management reviewed a grant")
 state.settings.manage=1;h.buttons["Review grant##rb-manager-grant"]=true;h.frame("Bastion Raid Bar Settings")
 check(calls[#calls][3]=="review_add"and calls[#calls][4]=="MiRa"and not h.rendered["Confirm grant##rb-manager-confirm"],
  "Grant skipped the separate review step or lost canonical character case")
 state.manager_review={active=1,name="MiRa",action="add",roster_revision=state.roster_revision}
 before=#calls;h.frame("Bastion Raid Bar Settings")
 check(#calls==before and h.texts["Grant raid management to MiRa?"],"Grant review auto-submitted or hid the exact character")
 h.buttons["Confirm grant##rb-manager-confirm"]=true;h.frame("Bastion Raid Bar Settings")
 check(calls[#calls][1]=="manager"and calls[#calls][3]=="confirm_add"and calls[#calls][4]=="MiRa"and state.manager_review==nil,
  "Explicit grant confirmation did not consume the current review")
 check(h.texts["Request sent. Check server chat for confirmation."]and state.can_manage==0,"Grant invented a local permission or claimed server acceptance")
 state.manager_review={active=1,name="MiRa",action="remove",roster_revision=state.roster_revision}
 h.buttons["Cancel##rb-manager-cancel"]=true;h.frame("Bastion Raid Bar Settings")
 check(calls[#calls][3]=="cancel"and state.manager_review==nil,"Cancel sent a revoke instead of clearing review")
 state.manager_review={active=1,name="MiRa",action="add",roster_revision=state.roster_revision}
 h.combos["##rb-manager-member"]=true;h.selects["ReLaYn##rb-manager-member"]=true;h.frame("Bastion Raid Bar Settings");h.combos={}
 check(calls[#calls][3]=="cancel"and state.manager_review==nil,"Changing the delegation target retained an old confirmation")
 h.buttons["Review revoke##rb-manager-revoke"]=true;h.frame("Bastion Raid Bar Settings")
 check(calls[#calls][3]=="review_remove"and calls[#calls][4]=="ReLaYn","Unfiltered off-zone delegation target was unavailable")
 state.manager_review={active=1,name="ReLaYn",action="remove",roster_revision=state.roster_revision}
 h.buttons["Confirm revoke##rb-manager-confirm"]=true;h.frame("Bastion Raid Bar Settings")
 check(calls[#calls][3]=="confirm_remove"and calls[#calls][4]=="ReLaYn","Explicit revoke was not wired with preserved case")
 local revision=state.roster_revision
 state.manager_review={active=1,name="ReLaYn",action="add",roster_revision=revision};state.roster_revision="18446744073709551614"
 before=#calls;h.buttons["Confirm grant##rb-manager-confirm"]=true;h.frame("Bastion Raid Bar Settings")
 check(#calls==before and not h.rendered["Confirm grant##rb-manager-confirm"],"Stale roster review remained confirmable")
 h.buttons={};state.roster_revision=revision;state.manager_review={active=1,name="ReLaYn",action="add",roster_revision=revision};state.manager_supported=0
 before=#calls;h.buttons["List raid managers##rb-manager-list"]=true;h.buttons["Review grant##rb-manager-grant"]=true
 h.buttons["Confirm grant##rb-manager-confirm"]=true;h.frame("Bastion Raid Bar Settings")
 check(#calls==before and not h.rendered["Confirm grant##rb-manager-confirm"],"Revoked chat permission left delegation or a pending confirmation interactive")
 h.buttons={};state.manager_supported=1;state.manager_review=nil
 local roster,shown=state.roster_members,state.rows;state.roster_members={};state.rows={};state.in_raid=0
 before=#calls;h.buttons["List raid managers##rb-manager-list"]=true;h.frame("Bastion Raid Bar Settings")
 check(#calls==before and h.texts["Join a raid to delegate management."],"Out-of-raid delegation remained interactive")
 h.buttons={};state.roster_members=roster;state.rows=shown;state.in_raid=1
 h.combos["##rb-manage-member"]=true;h.selects["Off-zone member##rb-member"]=true;h.frame("Bastion Raid Bar Settings");h.combos={}
 h.buttons["Group 3##rb-move"]=true;h.frame("Bastion Raid Bar Settings")
 check(calls[#calls][1]=="action"and calls[#calls][3]=="Off-zone member"and calls[#calls][5]==3,"Controller-friendly management lost off-zone member")
 state.settings.edit=1;h.frame("Bastion Raid Bars")
 check(calls[#calls][1]=="set"and(state.settings.right or 0)>0 and(state.settings.bottom or 0)>0,"Edit did not persist resized bounds")
 state.settings.edit=0
 before=#calls
 state.settings.clickthrough=1;h.buttons["##raidactor:2:9007199254740993"]=true;h.frame("Bastion Raid Bars");check(#calls==before,"Clickthrough targeted")
 state.available=0;h.frame("Bastion Raid Bars");check(#calls==before and #h.bars==0,"Retired roster interactive")
 local reads=fullReads;h.frame("Bastion Raid Bar Settings")
 check(not BASTION_UI.raidbars and fullReads==reads,"Retired raid settings fetched a full roster or retained its open flag")
 for _=1,120 do h.frame("Bastion Raid Bar Settings")end
 check(fullReads==reads,"Invisible retired raid settings kept polling snapshots")
 state.available=1;state.in_raid=0;h.frame("Bastion Raid Bar Settings")
 check(fullReads==reads,"Raid settings reopened implicitly after peer restoration")
 BASTION_UI.raidbars=true;h.frame("Bastion Raid Bar Settings")
 check(fullReads==reads+1 and BASTION_UI.raidbars,"In-zone out-of-raid settings were hidden or failed to fetch current data")
 state.in_zone=0;reads=fullReads;h.frame("Bastion Raid Bar Settings")
 check(not BASTION_UI.raidbars and fullReads==reads,"Zoning raid settings sampled a full roster")
 state.in_zone=1;BASTION_UI.raidbars=true
 if pack=="gamepad"then h.close=true;h.frame("Bastion Raid Bar Settings");check(not BASTION_UI.raidbars,"Controller B-close failed")end

 local readyReads=0
 local checkId="18446744073709551612"
 local ready={available=1,in_raid=1,can_start=1,can_respond=0,phase="idle",check_id="0",remaining_seconds=0,self_status="no_response",members={}}
 p.readycheck=function(op,...)
  if op=="state" then readyReads=readyReads+1;return ready end
  calls[#calls+1]={"readycheck",op,...}
  return {ok=1}
 end
 state.in_raid=1;state.settings.enabled=0
 BASTION_UI.raid_ready_check=true
 reads=fullReads;before=#calls
 h.buttons["Start ready check##raid-ready-start"]=true;h.frame("Bastion Raid Bars")
 check(readyReads==1 and fullReads==reads and #calls==before+1 and calls[#calls][2]=="start",
  "Leader could not start from the independent tool with the overlay disabled")
 check(h.texts["Request sent. Waiting for the server."],"Queued start was not shown as pending")
 BASTION_UI.raid_ready_check=false
 ready.phase="active";ready.can_start=0;ready.can_respond=1;ready.check_id=checkId;ready.remaining_seconds=28
 ready.members={
  {name="KNOWN ZERO",group=1,status="ready",capability="ready_check"},
  {name="Off-zone member",group=2,status="no_response",capability="unknown"},
  {name="Other zone",group=2,status="not_ready",capability="ready_check"},
  {name="Hidden role",group=3,status="no_response",capability="modern"},
  {name="Legacy client",group=0,status="legacy",capability="legacy"},
 }
 h.buttons["Ready##raid-ready-vote"]=true;h.frame("Bastion Raid Bars")
 check(readyReads==2 and fullReads==reads and #h.bars==0 and calls[#calls][2]=="respond" and calls[#calls][3]==checkId and calls[#calls][4]=="ready",
  "Active check did not open independently or the vote lost the server check identity")
 check(h.texts["Your response: No Response"] and not h.rendered["End check##raid-ready-end"],
  "An outgoing vote claimed server confirmation or exposed leader controls")
 check(h.texts["Group 3"] and h.texts["Ungrouped"] and h.texts["Not on modern client"],
  "Independent window omitted subgroup rows outside the visible overlay")
 h.time=4.9;h.frame("Bastion Raid Bars")
 check(h.texts["Request sent. Waiting for the server."],"Pending vote timed out before five seconds")
 h.time=5;h.frame("Bastion Raid Bars")
 check(not h.texts["Request sent. Waiting for the server."] and h.texts["No server confirmation yet. You can try again."]
  and h.rendered["Ready##raid-ready-vote"],"Unacknowledged request did not time out or left voting unavailable")
 ready.self_status="ready";state.settings.enabled=1;h.hover=true
 local readsBefore=readyReads
 h.frame("Bastion Raid Bars")
 check(readyReads==readsBefore+1 and fullReads==reads+1 and h.readyBadges==2 and #h.bars==3 and h.bars[1].value==0 and h.texts["Ready check"],
  "Overlay lost HP, duplicated snapshots, or added badges to pets or empty slots")
 local tooltip=table.concat(h.tooltips,"\n")
 check(tooltip:find("Ready Check: No Response (client capability unconfirmed)",1,true) and tooltip:find("Ready Check: Ready",1,true),
  "Two-pack overlay lost capability precision or case-insensitive roster matching")
 local indexed=dofile("lib/raid_ready_check.lua").results(ready)
 check(indexed.totals.legacy==1 and indexed.totals.no_response==2 and indexed.groups[2].not_ready==1,
  "Subgroup totals did not come from the full server roster")
 check(h.texts["Your response: Ready"] and not h.texts["No server confirmation yet. You can try again."],
  "Late server-confirmed vote did not clear the retry message")
 state.settings.group_sort=0;h.frame("Bastion Raid Bars")
 check(h.readyBadges==2 and h.texts["Group 3"],"Class-priority bars lost ready badges or independent subgroup totals")
 state.settings.group_sort=1
 local regular=h.io;h.io={width=540,height=235,uiScale=2};h.contentHeight=25
 h.frame("Bastion Raid Bars")
 check(h.rendered["Ready##raid-ready-vote"] and h.rendered["Not Ready##raid-ready-vote"]
  and not h.childHeights["##raid-ready-report"],"Short high-DPI layout did not prioritize the response buttons")
 h.io=regular;h.contentHeight=nil
 ready.available=0;state.in_zone=0;h.frame("Bastion Raid Bars")
 check(not h.rendered["Ready##raid-ready-vote"] and #h.bars==0,"Zoning left the old check interactive")
 ready.available=1;state.in_zone=1;state.settings.clickthrough=1
 local savedRows=state.rows;state.rows={}
 h.buttons["Not Ready##raid-ready-vote"]=true;h.frame("Bastion Raid Bars")
 check(#h.bars==0 and calls[#calls][4]=="not_ready","Zoning, clickthrough or hidden rows blocked the independent response")
 state.rows=savedRows;h.hover=false
 ready.can_respond=0;ready.remaining_seconds=0;before=#calls
 h.frame("Bastion Raid Bars")
 check(not h.rendered["Ready##raid-ready-vote"] and h.texts["Waiting for ready-check results."] and #calls==before,
  "A locally elapsed check accepted further votes")
 ready.can_respond=1;ready.remaining_seconds=15
 h.close=true;h.frame("Bastion Raid Bars");h.frame("Bastion Raid Bars")
 check(not h.rendered["Not Ready##raid-ready-vote"] and h.readyBadges==2,"Dismissing an active check reopened it or removed its passive badges")
 ready.can_start=1;ready.check_id="18446744073709551613"
 h.buttons["End check##raid-ready-end"]=true;h.frame("Bastion Raid Bars")
 check(calls[#calls][2]=="end" and calls[#calls][3]==ready.check_id,"New check did not reopen or the leader could not end it with clickthrough enabled")
 ready.phase="ended";ready.can_respond=0;h.frame("Bastion Raid Bars")
 check(h.texts["Check ended."] and h.texts["Ready results"] and not h.rendered["Ready##raid-ready-vote"],
  "Authoritative end did not preserve results and retire voting controls")
 h.restore()

 local scalarReads,reports,raidReads=0,0,0
 local mask=1
 state.display_revision=71
 state.in_zone=1;state.available=1;state.settings.enabled=1
 local live={
  raidbar_flags=function()scalarReads=scalarReads+1;return mask end,
  readycheck=function()reports=reports+1;return ready end,
  raidbars=function(op,revision)
   check(op=="state","Scalar path requested the old status or emitted an action")
   raidReads=raidReads+1
   if revision==state.display_revision then return false end
   return state
  end,
 }
 h=Host.new(root,pack,check,live);h.load("raidbars.lua")
 for _=1,30 do h.frame("Bastion Raid Bars")end
 check(scalarReads==30 and reports==0 and raidReads==0,"Out-of-raid frames fetched a hidden raid or ready-check report")
 mask=7;state.settings.clickthrough=0
 BASTION_UI.raidbars=true
 h.frame("Bastion Raid Bar Settings");h.frame("Bastion Raid Bars",true)
 check(scalarReads==31 and raidReads==1 and reports==1 and #h.bars==3,"Active settings and overlay did not share one current frame's raid snapshot")
 h.frame("Bastion Raid Bars")
 check(raidReads==2 and #h.bars==3,"An unchanged scalar response discarded the live overlay")
 mask=2;h.frame("Bastion Raid Bars")
 check(raidReads==2 and reports==3 and #h.bars==0,"Ready Check was tied to the bulk raid bars capability")
 mask=0;h.frame("Bastion Raid Bars")
 check(raidReads==2 and #h.bars==0,"Zoning retained the shared live overlay")
 h.restore()
end

do
 local state={available=1,in_zone=1,in_raid=0,error="",settings={enabled=0}}
 local statusReads,writes={},{}
 local stateReads=0
 local inWorld=true
 local p={
  raidbar_flags=function(panel)
   statusReads[#statusReads+1]=panel==true
   return inWorld and (panel and (137<<4)|1 or 1) or 0
  end,
  raidbars=function(op,...)
   if op=="state"then stateReads=stateReads+1;return state end
   if op=="presentation"then return ""end
   writes[#writes+1]={op,...};return{ok=1}
  end,
 }
 local h=Host.new(root,"modern",check,p)
 local api=hs.UI
 local acceptOpen,sectionLive,requests=true,true,0
 hs={UI=setmetatable({windows={Shown=function()return true end,ChildShown=function()return false end},extensions={
  RegisterSection=function(window,section,placement,id,draw)
   if section=="addon.design" then return nil end
   check(window=="UnitFrameManager"and section=="addon.settings"and placement=="after"and id=="raid-roster",
    "Raid settings registered outside the owned manager workspace")
   h.windows["Unit Frame Manager"]=draw
   return "extension:raid-settings"
  end,
  IsRegistered=function(handle)
   check(handle=="extension:raid-settings","Wrong settings callback handle checked")
   return sectionLive
  end,
 }},{__index=api})}
 ui.managed_frame_register=function(id,desc)return id=="raid-roster"and desc.title=="Bastion Raid Bars"end
 ui.managed_frame_settings=function()return{}end
 ui.base_window=function()end
 ui.managed_frame_open=function(id)
  check(id=="raid-roster","Raid shortcut opened a different managed frame")
  requests=requests+1
  return acceptOpen
 end
 h.load("raidbars.lua")

 h.frame("Bastion Raid Bars")
 check(stateReads==0 and #statusReads==1 and not statusReads[1],"Idle disabled overlay fetched settings")
 h.io={width=540,height=350,uiScale=1.5}
 h.contentHeight=235
 h.frame("Unit Frame Manager",true)
 check(#statusReads==2 and statusReads[2] and stateReads==1 and h.texts["Raid preview"] and h.childHeights["##rb-dashboard"],
  "Manager navigation did not refresh panel flags after the overlay drew first outside a raid")
 for _,page in ipairs({{"Layout","##rb:bar_height"},{"Class rules","##rb:threshold"},
     {"Manage","Enable raid management##rb:manage"},{"Presets & visibility","Auto-select by raid size"}})do
  h.buttons[page[1].."##rb-page"]=true;h.frame("Unit Frame Manager")
  check(h.rendered[page[2]],"Manager workspace lost the "..page[1].." page")
 end
 check(#writes==0,"Opening or navigating raid settings wrote to the addon")
 h.boxes["Auto-select by raid size"]=true;h.buttons["Apply draft##rbprof"]=true
 h.frame("Unit Frame Manager")
 check(#writes==1 and writes[1][1]=="presentation_set"and writes[1][2]:find("|a=1",1,true)and writes[1][3]==137,
  "Manager profile editor failed to save through the existing revisioned storage")

 BASTION_UI.raidbars=true;h.frame("Bastion Raid Bar Settings")
 check(requests==1 and not BASTION_UI.raidbars and not h.windowFlags["Raid Bar Settings"],
  "Compatible client also opened standalone raid settings")
 acceptOpen=false;BASTION_UI.raidbars=true;h.frame("Bastion Raid Bar Settings")
 check(requests==2 and BASTION_UI.raidbars and h.rendered["Auto-select by raid size"],
  "Unavailable manager workspace swallowed the standalone fallback")
 acceptOpen=true;sectionLive=false;BASTION_UI.raidbars=true;h.frame("Bastion Raid Bar Settings")
 check(requests==2 and BASTION_UI.raidbars and h.rendered["Auto-select by raid size"],
  "A retired callback intercepted the fallback route")
 inWorld=false;h.frame("Unit Frame Manager")
 check(not h.rendered["Auto-select by raid size"] and #writes==1,
  "Zoning left stale managed raid settings interactive")
 inWorld=true
 h.buttons["Overview##rb-page"]=true
 h.boxes["Hide group frames while raid frames are active##rb:hide_group"]=true
 h.frame("Unit Frame Manager")
 check(#writes==2 and writes[2][1]=="set" and writes[2][2]=="hide_group" and writes[2][3]==1,
  "Managed raid settings did not save the group visibility preference")

 local Managed=dofile("lib/raidbar_managed.lua")
 local frame={attach="Party",match=true}
 local rectVisible,packVisible=true,true
 local previousModern=modern
 local packRect={name="Group###modern.GroupWindow",x=55,y=12,w=250,h=79}
 modern={managedRects={Party=packRect}}
 ui.managed_frame_rect=function(id)
  check(id=="Party","Raid frame looked up the wrong attachment")
  if rectVisible then return 50,30,220,100 end
 end
 ui.WindowUp=function(name,frames)
  check(name==packRect.name and frames==1,"Raid did not check whether Modern's Party frame was up")
  return packVisible
 end
 local function placed(hiding)
  local ax,ay,aw,ah=Managed.reference(frame,h.io,1,hiding)
  return Managed.place(frame,h.io,1,24,160,200,200,ax,ay,aw,ah,aw)
 end
 local x,y,w=placed(false)
 check(x==50 and y==130 and w==220,"Raid frame did not prefer the registered Party anchor")
 rectVisible=false
 x,y,w=placed(false)
 check(x==55 and y==91 and w==250,"Raid frame did not use the live Modern Party anchor when it could not publish")
 packVisible=false
 x,y,w=placed(true)
 check(x==55 and y==91 and w==250,"Temporarily hiding the Party frame moved its attached raid frame")
 x,y,w=placed(false)
 check(x==24 and y==160 and w==200,"Ending suppression retained a stale Party attachment")
 packVisible,packRect.w=true,0
 x,y,w=placed(false)
 check(x==24 and y==160 and w==200,"Raid frame attached to a zero-width Party frame")
 modern=previousModern
 h.restore()
end

do
 local state={available=1,in_zone=1,in_raid=0,error="",settings={enabled=1,group_sort=1}}
 local writes={}
 local p={raidbar_flags=function()return (91<<4)|1 end,raidbars=function(op,...)
  if op=="state" then return state end
  if op=="presentation" then return "" end
  writes[#writes+1]={op,...};return{ok=1}
 end}
 local h=Host.new(root,"modern",check,p)
 local api=hs.UI
 local section,openRequests=0,0
 local context={frame="addon:bastion/raid-roster",element="Frame",tab="Layout"}
 local expanded={}
 hs={UI=setmetatable({windows={Shown=function()return true end,ChildShown=function()return false end},extensions={
  RegisterSection=function(window,slot,placement,id,draw)
   section=section+1
   check(window=="UnitFrameManager" and slot=="addon.design" and placement=="after" and id=="raid-roster",
    "Modern registered a separate raid settings workspace when inline Design was available")
   h.windows.Design=function()draw(window,slot,placement,context)end
   return "design:raid-roster"
  end,
  IsRegistered=function(handle)return handle=="design:raid-roster"end,
 }},{__index=api})}
 ui.managed_frame_register=function()return true end
 ui.managed_frame_settings=function()return{}end
 ui.managed_frame_open=function(id)openRequests=openRequests+1;return id=="raid-roster"end
 ui.base_window=function()end
 ui.CollapsingHeader=function(label)h.rendered[label]=true;return expanded[label]==true end
 h.load("raidbars.lua")
 BASTION_UI.raidbars=true;h.frame("Bastion Raid Bar Settings")
 check(section==1 and openRequests==1 and not BASTION_UI.raidbars and not h.windowFlags["Raid Bar Settings"],
  "Raid shortcut did not open Design directly on the new client")

 expanded["Raid layout profiles##rb-design"]=true
 h.boxes["Auto-select by raid size"]=true;h.buttons["Apply raid profile##rbprof"]=true
 h.frame("Design")
 check(h.rendered["Group raid members by subgroup##rb:group_sort"] and not h.childHeights["##rbprofiles-body"]
  and #writes==1 and writes[1][1]=="presentation_set" and writes[1][2]:find("|a=1",1,true) and writes[1][3]==91,
  "Raid layout profiles did not edit and save inside the native Design inspector")

 context.tab="Visibility"
 expanded["Class and health filters##rb-design"]=true
 expanded["Raid visibility rules##rb-design"]=true
 expanded["Roster management##rb-design"]=true
 h.boxes["Hide group frames while raid frames are active##rb:hide_group"]=true
 h.frame("Design")
 check(h.rendered["##rb:threshold"] and h.rendered["Enable raid management##rb:manage"] and h.rendered["Add rule##rbprof"],
  "Design visibility lost class rules, roster actions or profile visibility rules")
 check(#writes==2 and writes[2][1]=="set" and writes[2][2]=="hide_group" and writes[2][3]==1,
  "Group visibility did not save from Design")
 context.element="mana";h.frame("Design")
 check(h.rendered["Show observed raid mana##rb:mana"] and not h.rendered["Add rule##rbprof"],
  "Mana visibility included unrelated raid controls or lost its observation switch")
 context.element="health";h.frame("Design")
 check(not next(h.rendered) and #writes==2,"Health design ran unrelated native raid setting actions")
 h.restore()
end

do
 local state={available=1,in_zone=1,in_raid=0,settings={enabled=0}}
 local revision,writes=91,{}
 local presentation=""
 local h=Host.new(root,"modern",check,{
  raidbar_flags=function()return (revision<<4)|(state.in_raid==1 and 7 or 1) end,
  raidbars=function(op,expected,fields,layout)
   if op=="state" then return state end
   if op=="presentation" then return presentation end
   check(op=="apply" and expected==revision,"Unexpected raid settings write")
   writes[#writes+1]={fields=fields,layout=layout}
   revision=revision+1
   return {ok=1,revision=revision}
  end,
 })
 local context={element="Frame",tab="Visibility",serial=1,settings={}}
 local sections={}
 hs={UI=setmetatable({extensions={RegisterSection=function(_,slot,_,_,draw)
  sections[slot]=draw
  return slot
 end}},{__index=hs.UI})}
 ui.managed_frame_register=function()return true end
 ui.managed_frame_settings=function()return{}end
 ui.managed_frame_open=function()return true end
 ui.managed_frame_hud=function()end
 h.load("raidbars.lua")
 h.windows.Design=function()sections["addon.design"](nil,nil,nil,context)end
 local function request(action)
  context.action=action
  return sections["addon.draft"](nil,nil,nil,context)
 end
 h.frame("Design")
 h.boxes["Show raid bars##rb:enabled"]=true
 h.frame("Design")
 check(request("status") and #writes==0,"Visibility checkbox did not stage the change")
 h.frame("Design")
 local ok,reason=request("apply")
 check(ok,reason)
 check(#writes==1 and writes[1].fields=="enabled=1" and not writes[1].layout,
  "Apply did not save Show raid bars alone across frames")
 state.settings.enabled=1
 context.serial=2
 h.frame("Design")
 check(not request("status"),"A new draft kept the previous visibility change")
 h.boxes["Show raid bars##rb:enabled"]=false
 h.frame("Design")
 context.tab="Layout"
 ui.CollapsingHeader=function(label)return label=="Raid layout profiles##rb-design"end
 h.boxes["Auto-select by raid size"]=true
 h.frame("Design")
 check(request("status") and request("apply") and writes[2].fields=="enabled=0"
  and writes[2].layout:find("|a=1",1,true),"Visibility and layout did not apply together")
 check(request("rollback") and writes[3].fields=="enabled=1" and writes[3].layout=="",
  "Failed manager save did not restore both visibility and layout")
 h.frame("Design")
 check(request("status") and request("apply") and writes[4].layout==writes[2].layout,
  "Retry after rollback lost the staged layout")

 -- The editor follows the live roster or the selected sample, including
 -- when the active profile differs from the manual preset.
 context.serial,context.scale,context.sample=3,1,"Full party"
 state.in_raid,state.raid_count=1,43
 presentation="RP1|l=0|a=1|p=small|s=small,compact,strip,super"
 revision=revision+1
 h.windows.Preview=function()sections["addon.preview"](nil,nil,nil,context)end
 ui.CollapsingHeader=function()return true end
 h.frame("Preview");h.frame("Design")
 check(h.texts["Roster strip"] and h.rendered["Members per row##rbprof-columns"] and
  not h.rendered["##rb:columns"] and not h.rendered["Group raid members by subgroup##rb:group_sort"],
  "Design did not follow the 43-member live tier or exposed ignored grid controls")
 h.sliders["Members per row##rbprof-columns"]=4
 h.combos["Grow members##rbprof"]=true
 h.selects["Left##Grow members##rbprofleft"]=true
 h.frame("Design")
 local function sample(label)
  h.combos={["Members##rb-live-preview"]=true}
  h.selects[label.."##rb-preview"]=true
  h.frame("Preview")
  h.combos={}
 end
 sample("72")
 h.sliders["Subgroups per row##rbprof-columns"]=5
 h.frame("Design")
 check(h.texts["Super compact"] and not h.rendered["Members per row##rbprof-columns"],
  "The preview size did not select the same preset for editing")
 sample("Live size (43)")
 context.settings={sort="class",["extra.geometry"]=true}
 h.combos["Member order##rbprof"]=true
 h.frame("Design")
 check(h.texts["Roster strip"] and not h.rendered["Members per row##rbprof-columns"] and
  not h.rendered["Member width##rbprof-width"] and not h.rendered["Alphabetical##Member order##rbprofname"],
  "Manager-owned dimensions or sorting had competing preset controls")
 context.settings={sort="roster"}
 h.selects["Alphabetical##Member order##rbprofname"]=true
 h.frame("Design")
 check(request("status") and request("apply") and #writes==5 and writes[5].fields=="",
  "Profile changes leaked into legacy settings or did not apply")
 local profiles=dofile("lib/raidbar_profiles.lua")
 local saved=profiles.decode(writes[5].layout)
 local active=profiles.preset(saved,43)
 check(active.columns==4 and active.sort=="name" and active.growth=="left"
  and profiles.preset(saved,72).columns==5 and not saved.layouts.compact,
  "Apply wrote layout changes to the wrong raid size")

 context.serial,context.tab,presentation=4,"Text slots",writes[5].layout
 local function number(label,id)
  h.combos={["Raid group number##rbprof"]=true}
  h.selects={[label.."##Raid group number##rbprof"..id]=true}
  h.frame("Design")
  check(request("status"),"The raid group number did not stage in Text slots")
 end
 number("Top left","tl")
 check(request("discard") and #writes==5,"Discard saved the raid group number")
 h.frame("Design")
 check(not request("status"),"Discard retained a number in the draft")
 number("Center right","cr")
 check(request("apply") and #writes==6 and writes[6].fields=="","Number selection wrote unrelated raid settings")
 local numbered=profiles.decode(writes[6].layout)
 check(numbered.groupAnchor=="cr" and profiles.preset(numbered,43).columns==4 and profiles.preset(numbered,72).columns==5,
  "Changing the raid group number lost the selected anchor or another layout")
 h.restore()
end

-- Reorder a single column without changing the roster between profile edits.
for _,pack in ipairs({"modern","gamepad"}) do
 local state={available=1,in_raid=1,in_zone=1,display_revision=1,raid_count=8,
  settings={enabled=1,clickable=1,group_sort=0,pet_width=0,pet_height=12,columns=1,rows=12},
  rows={{name="Zulu",group=2,class_id=2},{name="echo",group=0,class_id=1},
   {name="Bravo",group=12,class_id=12},{name="alpha",group=2,class_id=3},
   {name="Delta",group=1,class_id=2},{name="charlie",group=1,class_id=4},
   {name="Foxtrot",group=0,class_id=6},{name="baker",group=12,class_id=1}}}
 for i,row in ipairs(state.rows) do row.spawn_id,row.incarnation=i,"1" end
 local revision,profile=0,""
 local h=Host.new(root,pack,check,{
  raidbar_flags=function()return (revision<<4)|7 end,
  raidbars=function(op)if op=="state" then return state elseif op=="presentation" then return profile end end,
 })
 local y,positions
 ui.SetCursorScreenPos=function(_,top)y=top end
 ui.InvisibleButton=function(id)
  local i=tonumber(id:match("^##raidactor:(%d+):"))
  if i then positions[i]=y end
 end
 h.load("raidbars.lua")
 local function order(layout,expected)
  revision,profile,positions=revision+1,"RP1|"..layout,{}
  h.frame("Bastion Raid Bars")
  local last=-1
  for _,i in ipairs(expected) do
   check(positions[i] and positions[i]>last,pack.." misplaced member "..i.." for "..layout)
   last=positions[i]
  end
 end
 local strip="l=0|p=strip|o=strip,sort:"
 order(strip.."name",{4,8,3,6,5,2,7,1})
 order(strip.."group",{6,5,4,1,8,3,2,7})
 order(strip.."class",{8,2,5,1,4,6,7,3})
 local byType={4,8,2,5,7,1,3,6}
 order(strip.."roles",byType)
 order("l=1|sort=roles",byType)
 order("l=0|p=default|o=default,columns:1,sort:roles",{5,6,4,1,8,3,2,7})
 order(strip.."roster",{1,2,3,4,5,6,7,8})
 h.restore()
end

-- A three-column grid can mix subgroups. Numbers follow the server's group
-- assignment, independently of the member's position in the grid.
for _,pack in ipairs({"modern","gamepad"}) do
 local state={available=1,in_zone=1,in_raid=1,raid_count=13,display_revision=1,rows={},
  settings={enabled=1,clickable=1,group_sort=1,pet_width=72,pet_height=21}}
 for i=1,13 do
  state.rows[i]={name="Member"..i,group=13-i,spawn_id=i,incarnation="1",health_known=1,health=90}
 end
 state.rows[1].pets={{name="Pet",group=12,pet=1,spawn_id=14,incarnation="1"}}
 state.rows[14]={name="Other pet",group=3,pet=1,spawn_id=15,incarnation="1"}
 local profile,revision
 local h=Host.new(root,pack,check,{
  raidbar_flags=function()return (revision<<4)|7 end,
  raidbars=function(op)if op=="state" then return state elseif op=="presentation" then return profile end end,
 })
 local x,y,cards,digits,total
 ui.SetCursorScreenPos=function(a,b)x,y=a,b end
 ui.InvisibleButton=function(id,w,hh)
  local i=tonumber(id:match("^##raidactor:(%d+):"))
  if i then cards[i]={x=x,y=y,w=w,h=hh} end
 end
 ui.DrawText=function(tx,ty,_,_,_,_,value,font)
  local n=tonumber(value)
  if n then digits[n]={x=tx,y=ty,font=font};total=total+1 end
 end
 h.load("raidbars.lua")
 for i,anchor in ipairs({"off","tl","cl","bl","tr","cr","br","off"}) do
  revision,profile=i,"RP1|l=0|p=flat|o=flat,columns:3,height:40"..(anchor=="off" and "" or "|g="..anchor)
  cards,digits,total={},{},0
  h.frame("Bastion Raid Bars")
  check(#cards==15 and total==(anchor=="off" and 0 or 12),pack.." wrong number of labels at "..anchor)
  local scale=pack=="gamepad" and 2/3 or 1
  check(math.abs(cards[1].w-104*scale)<.01 and math.abs(cards[1].h-40*scale)<.01
   and math.abs(cards[14].w-72*scale)<.01 and math.abs(cards[14].h-21*scale)<.01
   and cards[15].w==cards[14].w and cards[15].h==cards[14].h,pack.." ignored the separate or nested pet dimensions")
  if anchor~="off" then
   for group=1,12 do
    local card,digit=cards[13-group],digits[group]
    check(digit and digit.x>=card.x and digit.x<card.x+card.w and digit.y>=card.y and digit.y+digit.font<=card.y+card.h+1,
     pack.." group "..group.." was missing or drawn on another card")
    local vertical=(digit.y+digit.font/2-card.y)/card.h
    local level=vertical<.4 and "t" or vertical>.6 and "b" or "c"
    local side=digit.x<card.x+card.w/2 and "l" or "r"
    check(level..side==anchor,pack.." misplaced raid number at "..anchor)
   end
  end
 end
 h.restore()
end

for _,pack in ipairs({"modern","gamepad"})do
 local state={available=1,in_zone=1,in_raid=1,roster_revision="1",local_group=1,
  settings={enabled=1,edit=0,clickable=1,clickthrough=0,hide_group=0,group_sort=1,
   background=80,bar_width=150,bar_height=28,pet_width=0,pet_height=12,columns=6,rows=12},
  rows={{name="Raid member",spawn_id=2,incarnation="3",class_id=2,group=1,health_known=1,health=70}}}
 local ready={available=0}
 local profile,revision="RP1|v=all,raid,show",1
 local p={
  raidbar_flags=function()return (revision<<4)|3|(state.settings.enabled==1 and 4 or 0)end,
  raidbars=function(op)return op=="state" and state or op=="presentation" and profile end,
  readycheck=function()return ready end,
 }
 local h=Host.new(root,pack,check,p)
 local group=pack=="modern" and "Group" or "HUD Group"
 local overlay="Bastion raid bars###bastionraidbars"
 local baseDraws,claims,invalidations=0,0,0
 local invited,stockOpen,failedBegin=false,true,false
 local painted
 local api=hs.UI
 hs={UI=setmetatable({windows={
  ChildShown=function(window,child)
   check(window=="GroupWindow" and child=="FollowButton","Wrong stock invitation read")
   return invited
  end,
  Shown=function(window)
   check(window=="GroupWindow","Suppressed the wrong stock fallback")
   claims=claims+1;return stockOpen
  end,
  Show=function()error("Party suppression changed the stock window preference")end,
 }},{__index=api})}
 ui.base_window=function()baseDraws=baseDraws+1;return true end
 ui.Invalidate=function()invalidations=invalidations+1 end
 ui.WindowUp=function(name,age)
  check(name==overlay and age==0,"A stale or different window could suppress Group")
  return painted==h.frameNumber
 end
 local begin=ui.Begin
 ui.Begin=function(name,...)
  if name==overlay then
   if failedBegin then return false end
   painted=h.frameNumber
  end
  return begin(name,...)
 end
 h.load("raidbars.lua")
 local function groupFrame(hidden,message,sameFrame)
  local baseBefore,claimsBefore=baseDraws,claims
  h.frame(group,sameFrame)
  check(hidden and claims==claimsBefore+1 and baseDraws==baseBefore or
   not hidden and claims==claimsBefore and baseDraws==baseBefore+1,pack.." "..message)
 end
 local function paint(hidden,message)
  h.frame("Bastion Raid Bars")
  groupFrame(hidden,message,true)
 end
 paint(false,"disabled preference covered the underlying Group window")
 state.settings.hide_group=1
 paint(true,"visible raid roster did not suppress Group in the same paint")
 check(invalidations==1,"Preference activation did not invalidate cached HUD drawing")
 invited=true;paint(false,"incoming group invitation was suppressed")
 invited=false;stockOpen=false;paint(true,"closed Group preference blocked the fallback claim")
 state.settings.edit=1;paint(false,"raid frame editing suppressed Group")
 state.settings.edit=0;paint(true,"exiting raid frame editing did not resume suppression")
 failedBegin=true;paint(false,"an undrawn raid window suppressed Group")
 failedBegin=false;paint(true,"recovering raid frame failed to suppress Group")
 groupFrame(false,"cached suppression survived a paint with no raid window")
 state.settings.show_empty=1;profile="RP1|v=custom,raid,hide";revision=revision+1
 paint(false,"an all-hidden roster with empty slots suppressed Group")
 state.settings.enabled=0
 ready={available=1,in_raid=1,phase="active",check_id="1",can_respond=1,remaining_seconds=20,self_status="no_response",members={}}
 h.frame("Bastion Raid Bars")
 check(h.rendered["Ready##raid-ready-vote"],"Ready-only case did not open a ready check")
 groupFrame(false,"an independent Ready Check suppressed Group",true)
 ready.available=0;state.settings.enabled=1;profile="RP1|v=all,raid,show";revision=revision+1
 ui.WindowUp=nil -- Older Gamepad and Modern hosts use the current paint's stamp.
 paint(true,"legacy host could not suppress Group")
 groupFrame(false,"legacy suppression survived a paint with no raid window")
 state.settings.hide_group=0
 paint(false,"turning the preference off did not pass through to Group")
 check(stockOpen==false,"Suppression forced the stock Group window open")
 h.restore()
end

-- Run the actual overlay against separate press, hold and release frames. The
-- client decides whether a binding exists and whether this gesture belongs to it.
local function castInput(pack,hud)
 local s={enabled=1,clickable=1,edit=0,clickthrough=0,group_sort=1,show_all=1,
  pet_width=0,pet_height=12,manage=0,rows=12,columns=6}
 local member={name="Cleric",group=1,spawn_id=2,incarnation="9007199254740993",health_known=1,health=82,
  pets={{name="Pet",pet=1,spawn_id=8,incarnation="80"}}}
 local state={available=1,in_zone=1,in_raid=1,roster_revision="4",settings=s,
  rows={member,{name="Away",group=2,spawn_id=0,incarnation="0"}}}
 local calls={}
 local h=Host.new(root,pack,check,{raidbars=function(op,...)
  if op=="state" or op=="status" then return state end
  if op=="presentation" then return "" end
  if op=="set" then return {ok=1} end -- Edit mode saves window geometry.
  calls[#calls+1]={op,...};return {ok=1}
 end})
 local id="##raidactor:2:9007199254740993"
 local current,over,edge,button,mask,reply,scratch
 local routed,popups=0,0
 local function cast(raid,name,spawn,incarnation,into)
  check(current==id and raid==true and name==member.name and spawn==member.spawn_id
   and incarnation==member.incarnation,"Cast input lost the live member, button or exact incarnation")
  check(type(into)=="table" and (not scratch or into==scratch),"Cast preview table was not reused")
  scratch=into
  routed=routed+1
  if not reply then return end -- no capability or no matching shortcut
  if reply=="release" then return true end
  into.button,into.mods,into.name,into.member=button,mask,"Ward",name
  into.cast,into.mana,into.distance,into.range,into.icon=1750,36,24,100,12
  into.reason=reply=="blocked" and "Out of range" or ""
  return reply~="hover",into
 end
 hs={UI=setmetatable({spells={ClickCastFrame=cast}},{__index=hs.UI})}
 ui.Mouse.Right,ui.Mouse.Middle=1,2
 local hit=ui.InvisibleButton
 ui.InvisibleButton=function(item,...)
  current=item
  return hit(item,...) or item==over and edge=="up" and button==0
 end
 ui.IsItemHovered=function()return current==over end
 ui.IsItemActive=function()return current==id and button==0 and (edge=="down" or edge=="hold") end
 ui.IsItemClicked=function(b)return current==over and edge=="down" and button==b end
 ui.IsMouseClicked=function(b)return button==b and edge=="down" end
 ui.IsMouseDown=function(b)return button==b and (edge=="down" or edge=="hold") end
 ui.IsMouseReleased=function(b)return button==b and edge=="up" end
 ui.BeginPopupContextItem=function()
  if current==over and ui.IsMouseReleased(ui.Mouse.Right) then popups=popups+1 end
  return false
 end
 h.load("raidbars.lua")
 local function paint(event,b,mods,response,row)
  current,over,edge,button,mask,reply=nil,row or id,event,b,mods,response
  h.io.shift,h.io.ctrl,h.io.alt=mods&1~=0,mods&2~=0,mods&4~=0
  h.frame(hud)
  return table.concat(h.tooltips," ")
 end
 local tip=paint("hover",0,1,"hover")
 check(tip:find("Ward",1,true) and tip:find(member.name,1,true) and #calls==0,"Missing cast preview or hover acted")
 paint("down",0,1,"taken");paint("hold",0,1,"release","");paint("up",0,1,"release")
 tip=paint("down",1,2,"blocked")
 check(tip:find("Out of range",1,true),"Rejected cast hid the reason")
 paint("up",1,0,"release")
 check(routed==6 and #calls==0 and popups==0,"A consumed cast also targeted or opened a popup")
 paint("down",0,1);paint("up",0,1)
 paint("down",1,0);paint("up",1,0)
 check(#calls==1 and calls[1][1]=="select" and popups==1,"Unavailable casting broke targeting or the menu")
 local before=routed
 for _,key in ipairs({"edit","clickable","clickthrough"}) do
  s[key]=1-s[key]
  paint("hover",0,1,"hover")
  s[key]=1-s[key]
 end
 paint("hover",0,1,"hover","##raidactor:8:80")
 check(h.rendered["##raidactor:8:80"],"Missing pet hit region")
 paint("hover",0,1,"hover","##raidactor:0:0:Away")
 check(h.rendered["##raidactor:0:0:Away"],"Missing offline member hit region")
 check(routed==before,"Disabled frame, pet or offline member reached cast input")
 s.manage=1
 paint("down",0,1,"taken");paint("hold",0,1,"taken");paint("up",0,1,"release")
 check(#calls==2 and calls[2][1]=="action" and calls[2][4]==2,"Shift+Left no longer promotes")
 paint("down",0,2,"taken");paint("up",0,0,"release")
 paint("down",0,1,"taken");paint("hold",0,0,"taken");paint("up",0,1,"release")
 check(routed==before and #calls==2,"A canceled management shortcut cast or targeted")
 paint("down",0,3,"taken");paint("up",0,1,"release")
 paint("down",1,1,"taken");paint("up",1,1,"release")
 paint("down",3,4,"taken");paint("up",3,4,"release")
 check(routed==before+6 and #calls==2 and popups==1,"Management stole a cast or its release")
 h.buttons[id]=true
 paint("pad",0,0,nil,"")
 check(routed==before+6 and #calls==3 and calls[3][1]=="select","Keyboard or controller activation entered mouse casting")
 h.restore()
end

for _,pack in ipairs({"modern","gamepad"}) do
 local hud,settings="Bastion Raid Bars","Bastion Raid Bar Settings"
 local tray,overlay="Raid simulation###rb-simulation","Bastion raid bars###bastionraidbars"
 local s={enabled=0,edit=0,clickable=1,clickthrough=1,hide_group=1,show_all=1,show_self=1,
  group_sort=1,show_empty=0,pet_width=0,pet_height=12,left=24,top=30,right=0,bottom=0}
 local real={available=1,in_zone=1,in_raid=0,settings=s,error="",rows={}}
 local flags,revision,reads,writes=1,10,0,{}
 local profile="RP1|l=0|a=1|s=small,compact,wide,super"
 local h=Host.new(root,pack,check,{
  raidbar_flags=function()return (revision<<4)|flags end,
  raidbars=function(op,key,value)
   if op=="state" then reads=reads+1;return real end
   if op=="presentation" then return profile end
   check(op=="apply" and key==revision and value=="left=84\ntop=60","Simulation issued an unexpected raid action or save")
   writes[#writes+1]=value;s.left,s.top=84,60;revision=revision+1
   return {ok=1}
  end,
 })
 if pack=="modern" then
  local sections={}
  hs={UI=setmetatable({extensions={RegisterSection=function(_,slot,_,_,draw)
   sections[slot]=draw;return slot
  end}},{__index=hs.UI})}
  ui.managed_frame_register=function()return true end
  ui.managed_frame_revision=function()return 1,flags end
  ui.managed_frame_settings=function()
   if flags==7 then return {} end
   return {hidden=true,clickThrough=true,tooltip=false}
  end
  ui.managed_frame_open=function()return true end
  ui.managed_frame_hud=function()end
  settings="Preview"
  h.windows.Preview=function()
   sections["addon.preview"](nil,nil,nil,{serial=1,sample="Full party",scale=1,settings={}})
  end
 end
 hs={UI=setmetatable({spells={ClickCastFrame=function()error("Simulation forwarded a cast")end}},{__index=hs.UI})}
 h.load("raidbars.lua")
 local function start()
  BASTION_UI.raidbars=true
  h.buttons["Simulate##rb-simulate"]=true
  h.frame(settings)
  BASTION_UI.raidbars=false
  h.frame(hud)
 end
 local function expect(n,width)
  local count=0
  for label in pairs(h.rendered) do if label:match("^##raidactor:") then count=count+1 end end
  local scale=pack=="gamepad" and 2/3 or 1
  check((h.windowFlags[tray]~=nil)==(pack=="gamepad") and h.windowFlags[overlay] and count==n and h.readyBadges==0,
   pack.." did not draw "..n.." members on the actual HUD")
  check(math.abs(h.bars[1].width-width*scale)<.01,"Simulation used the wrong automatic size profile")
 end
 start()
 expect(24,138)
 local before=reads
 h.buttons["##raidactor:1:sample1"]=true
 h.popups["##raidmenu:Longhealername:1"]=true
 h.selects["Target##raidmenu:Longhealername"]=true
 h.io.ctrl,h.hover=true,true
 h.frame(hud)
 check(not next(writes) and reads==before and not h.rendered["Target##raidmenu:Longhealername"],
  "Idle simulation polled the roster or let a fake member receive an action")
 h.io.ctrl,h.hover=false,false
 h.combos["Members##rb-live-preview"]=true
 for _,choice in ipairs({{12,172},{36,126},{72,110},{24,138}}) do
  h.selects[choice[1].."##rb-preview"]=true
  if pack=="modern" then h.frame(settings) end
  h.frame(hud)
  expect(choice[1],choice[2])
 end
 h.combos={}
 check(not next(writes) and s.enabled==0 and s.clickthrough==1 and s.hide_group==1,
  "Simulating modified the saved settings")
 local saved=profile
 profile=saved.."|v=all,raid,hide";revision=revision+1
 h.frame(hud);h.frame(hud)
 check(not h.windowFlags[overlay],"Filtered roster still occupies the HUD")
 if pack=="modern" then h.frame(settings) end
 check(h.texts["Filters hide all sample members."] and (h.windowFlags[tray] or h.rendered["Stop simulation##rb-simulate"]),
  "Filtering every member left no explanation or way to stop")
 profile=saved.."|o=compact,empty:1";revision=revision+1
 h.frame(hud);h.frame(hud)
 expect(24,138)
 if pack=="modern" then h.frame(settings) end
 check(h.texts["Empty slots reserve space for all 12 groups."],"Missing full grid explanation")
 profile=saved;revision=revision+1
 if pack=="gamepad" then
  local down,mx,my=true,50,60
  ui.IsItemActive=function()return down end
  ui.IsMouseDown=function()return down end
  ui.IsMouseDragging=function()return down end
  ui.GetMousePos=function()return mx,my end
  h.frame(hud)
  mx,my=90,80
  h.frame(hud)
  check(not next(writes),"Position saved before releasing the sample")
  down=false
  h.frame(hud)
  check(#writes==1 and s.enabled==0,"Sample drag did not save just the scaled position")
 end
 if pack=="modern" then
  h.buttons["Stop simulation##rb-simulate"]=true
  h.frame(settings)
 else h.buttons["Stop##rb-sim-stop"]=true end
 h.frame(hud);h.frame(hud)
 check(not h.windowFlags[tray] and not h.windowFlags[overlay],"Stop left the simulated HUD up")
 start()
 flags=0
 h.frame(hud)
 flags=1
 h.frame(hud)
 check(not h.windowFlags[tray] and not h.windowFlags[overlay],"Simulation survived zoning")
 start()
 flags=3;real.in_raid=1
 h.frame(hud)
 check(not h.windowFlags[tray] and not h.windowFlags[overlay],"A disabled real raid retained the simulated HUD")
 start()
 check(not h.windowFlags[tray] and not h.windowFlags[overlay],"Simulation was started while raiding")
 flags=1;real.in_raid=0
 start()
 real.in_raid=1;s.enabled=1;s.clickthrough=0;flags=7
 real.rows={{name="Real",group=1,class_id=2,spawn_id=99,incarnation="2",health_known=1,health=55}}
 h.frame(hud)
 check(not h.windowFlags[tray] and h.rendered["##raidactor:99:2"] and not h.rendered["##raidactor:1:sample1"],
  "The real raid did not replace the sample immediately")
 flags=1;real.in_raid=0
 h.frame(hud)
 check(not h.windowFlags[tray] and not h.windowFlags[overlay],"Sample came back after leaving the raid")
 h.restore()
 castInput(pack,hud)
end

for _,pack in ipairs({"modern","gamepad"}) do
 assert(loadfile(root.."/tests/raidbar_quick_sample.lua"))(root,pack)
 assert(loadfile(root.."/tests/raidbar_quick_ui_test.lua"))(root,pack,Host,check)
end

print("Raid rich two-pack UI: "..count.." checks passed")
