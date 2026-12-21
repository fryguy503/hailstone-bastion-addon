-- Exercise the registered Unit Frame Manager callbacks and the real overlay
-- with one revisioned plugin and a managed frame shell.
local root,pack,Host,check=...
local hud,settings="Bastion Raid Bars","Bastion Raid Bar Settings"
local prefs={enabled=0,edit=0,manage=0,clickable=1,clickthrough=0,hide_group=0,show_all=1,show_self=1,
 group_sort=1,show_empty=0,pet_width=0,pet_height=12,left=20,top=30,right=0,bottom=0}
local state={available=1,in_zone=1,in_raid=0,settings=prefs,rows={},raid_count=0,display_revision=1,roster_revision="47"}
local blob="RP1|l=0|p=compact|o=compact,width:142|g=tr|sort=class"
local revision,reject,writes,targets=10,false,{},0
local h=Host.new(root,pack,check,{
 raidbar_flags=function()
  if state.in_zone~=1 then return 0 end
  return (revision<<4)|1|(state.in_raid==1 and (prefs.enabled==1 and 6 or 2) or 0)
 end,
 raidbars=function(op,key,fields,layout,kind)
  if op=="state" then
   if key==state.display_revision then return false end
   return state
  end
  if op=="presentation" then return blob end
  if pack=="gamepad" and op=="presentation_set" then
   check(fields==revision,"Gamepad applied a stale profile")
   writes[#writes+1]={layout=key}
   revision,blob=revision+1,key
   return {ok=1,revision=revision}
  end
  if op=="select" then
   check(state.in_raid==1 and key==state.roster_revision and fields==99 and layout=="2" and kind=="target",
    "Quick Setup sent an unexpected target")
   targets=targets+1
   return {ok=1}
  end
  check(op=="apply" and key==revision,"Unexpected Quick Setup write or stale revision")
  writes[#writes+1]={fields=fields,layout=layout}
  if reject then return {ok=0,error="Fixture save failed."} end
  if fields=="enabled=1" then prefs.enabled=1
  elseif fields=="enabled=0" then prefs.enabled=0
  else check(fields=="","Quick Setup changed unrelated raid settings") end
  revision,blob=revision+1,layout
  state.display_revision=state.display_revision+1
  return {ok=1,revision=revision}
 end,
})
local profiles=dofile("lib/raidbar_profiles.lua")
local config=profiles.quickConfig
-- Six columns of twelve cards with one-pixel gaps. No other grid can fit
-- all 72 members in this space at the minimum supported dimensions.
local fitted=config.copy()
config.fit(fitted,72,341,251)
check(fitted.columns==6 and fitted.width==56 and fitted.height==20 and fitted.gap==1,
 "Fit to screen did not use the smallest Quick layout dimensions")
local function invalid(token)
 local decoded=profiles.decode(blob.."|q="..token)
 check(not decoded.quick and decoded.selected=="compact" and decoded.layouts.compact.width==142,
  "Invalid Quick Setup field was accepted or erased the existing layout")
end
local defaults=config.encode(config.copy())
invalid(defaults..",1")
invalid(defaults:match("^(.*),"))
for key,value in pairs(config.copy()) do
 local q=config.copy()
 if type(value)=="number" then
  local bounds=config.bounds[key]
  for _,bad in ipairs({bounds[1]-1,bounds[2]+1,value+.5,"invalid"}) do
   q[key]=bad
   invalid(config.encode(q))
  end
 else
  q[key]=type(value)=="boolean" and 2 or "invalid"
  invalid(config.encode(q))
 end
end
if pack=="gamepad" then
 -- Gamepad has no Unit Frame Manager. Keep Quick layout in its existing
 -- profile editor, using that editor's Apply and Discard actions.
 h.load("raidbars.lua")
 local function page(action)
  if action then h.buttons[action]=true end
  h.frame(settings)
  check(not h.windowFlags["Bastion Raid Bars###bastion-quick"],"Gamepad opened a second layout window")
 end
 BASTION_UI.raidbars=true
 h.boxes["Use Quick layout##rq:active"]=true
 page("Presets & visibility##rb-page")
 check(h.rendered["Use Quick layout##rq:active"],"Gamepad raid profile omitted Quick layout")
 h.sliders["##rq:width"]=108
 page("Layout & text##raidprofiles-page")
 check(h.rendered["##rq:width"] and #writes==0,"Gamepad did not stage the Quick layout")
 page("Apply draft##rbprof")
 check(#writes==1 and profiles.decode(blob).quick.width==108,"Gamepad profile lost the staged width")
 h.sliders["##rq:width"]=130
 page()
 page("Discard draft##rbprof")
 page("Apply draft##rbprof")
 check(#writes==1 and profiles.decode(blob).quick.width==108,"Gamepad discard saved a pending width")
 page("Overview##rb-page")
 h.combos["##rq:scenario"]=true
 h.selects["Ready check##rq:scenario"]=true
 page("Simulate##rb-simulate")
 h.frame(hud)
 check(h.texts.Ready and h.texts.Declined and h.texts.Waiting and not h.windowFlags["Raid simulation###rb-simulation"],
  "Gamepad Overview did not simulate its selected Quick layout scenario")
 page("Stop simulation##rb-simulate")
 h.frame(hud)
 check(not h.rendered["##rq:stop"] and #writes==1,"Stopping Gamepad simulation retained cards or saved edits")
 page("Presets & visibility##rb-page")
 h.sliders["##rq:width"],h.sliders["##rq:height"]=56,20
 page("Layout & text##raidprofiles-page")
 page("Apply draft##rbprof")
 local small=profiles.decode(blob).quick
 check(#writes==2 and small and small.width==56 and small.height==20,"Gamepad lost the smallest card sizes")
 h.restore()
 return
end

local sections,opens={},{}
local context={frame="addon:bastion/raid-roster",element="Frame",tab="Layout",serial=1,
 scale=h.io.uiScale,settings={},sample="Full party",saved=false}
hs={UI=setmetatable({extensions={
 RegisterSection=function(window,slot,placement,id,draw)
  check(window=="UnitFrameManager" and placement=="after" and id=="raid-roster","Unexpected settings surface")
  sections[slot]=draw
  return slot
 end,
 IsRegistered=function(slot)return sections[slot]~=nil end,
}},{__index=hs.UI})}
local x,y,cards,lastItem,held,frame,previewWidth,previewHeight
local scale,drags=h.io.uiScale,0
local raised=0
ui.WindowUp=function(name)return name=="Unit Frame Manager##hailstone" end
ui.SetWindowFocus=function(name)
 check(ui.WindowUp(name),"Simulation took focus from the manager")
 raised=raised+1
end
local button=ui.InvisibleButton
ui.SetCursorScreenPos=function(a,b)x,y=a,b end
ui.IsMouseHoveringRect=function()return false end
ui.IsItemActive=function()return held and lastItem=="##rq:move" end
ui.IsMouseDown=function()return held end
ui.InvisibleButton=function(id,w,ht)
 lastItem=id
 if id:match("^##raidactor:") then cards[#cards+1]={id=id,x=x,y=y,w=w,h=ht} end
 return button(id,w,ht)
end
ui.CollapsingHeader=function()return true end
ui.managed_frame_register=function(id)return id=="raid-roster" end
ui.managed_frame_settings=function()return context.settings end
ui.managed_frame_open=function(id,page)
 check(id=="raid-roster","HUD opened the wrong add-on frame")
 opens[#opens+1]=page or "Design"
 return true
end
ui.managed_frame_hud=function(id,op,body,w,ht,left,top,through)
 check(id=="raid-roster","HUD requested the wrong add-on frame")
 if op=="scale" then return scale end
 if op=="drag" then
  if held and lastItem=="##rq:move" then drags=drags+1 end
  return held
 end
 if op=="window" then
  frame={width=w,height=ht,left=left,top=top,through=through}
  body(40,50,w,ht,scale,false)
  return true,"Managed raid HUD"
 end
end
h.load("raidbars.lua")
check(sections["addon.design"] and sections["addon.draft"] and sections["addon.preview"],
 "Quick layout did not use the manager's design, draft and preview callbacks")
h.windows.Design=function()sections["addon.design"](nil,nil,nil,context)end
h.windows.Preview=function()
 previewWidth,previewHeight=sections["addon.preview"](nil,nil,nil,context)
end
local function draw(window,action)
 if action then h.buttons[action]=true end
 cards,frame={},nil
 h.frame(window)
 check(not h.windowFlags["Bastion Raid Bars###bastion-quick"] and not h.rendered["Apply draft##rq"]
  and not h.rendered["Discard##rq"] and not h.rendered["Quick setup##rb-design"],
  "A separate raid settings window or duplicate draft controls survived")
end
local function request(action)
 context.action=action
 return sections["addon.draft"](nil,nil,nil,context)
end
local function design(tab)
 context.tab=tab
 draw("Design")
end
local function preview(saved,action)
 context.saved=saved==true
 draw("Preview",action)
end
local function choose(key,value)
 local id="##rq:"..key
 h.combos[id]=true
 h.selects[value..id]=true
 if key=="scenario" then preview() else design("Layout") end
 h.combos={}
 check(h.rendered[value..id],"Missing manager choice "..value)
end
local function members(n)
 h.combos["Members##rb-live-preview"]=true
 h.sliders["Exact size##rb-preview"]=n
 preview()
 h.combos={}
end
local function near(a,b)return math.abs(a-b)<.01 end
local function grid(n,w,ht,cols,gap)
 draw(hud)
 local first,second,nextRow=cards[1],cards[2],cards[cols+1]
 check(#cards==n and frame and first and second and nextRow and not h.windowFlags["Raid simulation###rb-simulation"],
  "Simulation did not use just the managed HUD")
 check(near(first.w,w*scale) and near(first.h,ht*scale),"Managed HUD rendered the wrong Quick layout member size")
 check(near(second.x-first.x,(w+gap)*scale) and near(second.y,first.y) and near(nextRow.x,first.x)
  and near(nextRow.y-first.y,(ht+gap)*scale),"Managed HUD rendered the wrong grid or gap")
 check(near(frame.width,previewWidth) and near(frame.height,previewHeight),"Design and HUD sizes disagree")
 check(near(frame.left,prefs.left*scale) and near(frame.top,prefs.top*scale),"Quick layout replaced the manager's placement")
end

BASTION_UI.raidbars=true
draw(settings)
check(#opens==1 and opens[1]=="Design" and not BASTION_UI.raidbars,"Raid settings did not open Design")
design("Layout")
check(not request("status"),"Opening Design dirtied the draft")
h.boxes["Use Quick layout##rq:active"]=true
design("Layout")
check(request("status") and #writes==0 and h.rendered["##rq:width"],"Quick layout did not stage inside Design")
h.boxes["Show raid bars##rb:enabled"]=true
design("Visibility")
preview(false,"Simulate##rb-simulate")
grid(32,84,30,2,1)
check(h.texts["34%"] and h.texts["21%"] and h.texts["100%"],"Missing health values in sample")
context.sample="Low health"
preview()
check(h.texts["2%"] and not h.texts["100%"] and not h.rendered["##rq:scenario"],"Manager health sample was ignored")
draw(hud)
check(h.texts["2%"] and not h.texts["100%"],"HUD ignored the manager health sample")
context.sample="Server data unavailable"
preview()
draw(hud)
check(not h.texts["34%"] and not h.texts["100%"],"Unknown health retained the previous sample")
context.sample="Full party"
preview()
grid(32,84,30,2,1)
check(raised==1 and h.texts["34%"],"Changing sample interfered with manager focus or retained the override")
h.popups["##raidmenu:Alwyn:1"]=true
h.selects["Target##raidmenu:Alwyn"]=true
h.io.ctrl=true
draw(hud,"##raidactor:1:sample1")
check(not h.rendered["Target##raidmenu:Alwyn"] and targets==0 and #writes==0,"Sample activated a real member")
h.io.ctrl=false
-- Compare against the original manager preset before the first Quick
-- layout is saved. Sample controls must stay in the manager on both views.
preview(true)
check(h.rendered["Stop simulation##rb-simulate"],"Saved manager layout lost the simulation controls")
draw(hud)
check(not h.windowFlags["Raid simulation###rb-simulation"] and not h.rendered["##rq:stop"] and #writes==0,
 "Saved preset retained the Quick layout or spawned another settings tray")
check(raised==2,"Saved layout could cover the manager controls")
preview()
grid(32,84,30,2,1)
choose("scenario","Ready check")
check(h.texts.Ready and h.texts.Declined and h.texts.Waiting,"Design omitted sample votes")
draw(hud)
check(h.texts.Ready and h.texts.Declined and h.texts.Waiting and not h.windowFlags["Raid Ready Check"],
 "Simulated votes did not reach the HUD or triggered a real prompt")
choose("scenario","All healthy")
draw(hud)
check(h.texts["100%"] and not h.texts.Ready and not h.texts["34%"],"Sample retained stale ready or health data")
h.sliders["##rq:width"],h.sliders["##rq:height"]=56,20
design("Layout")
preview()
grid(32,56,20,2,1)
check(near(frame.width,113*scale),"The header kept the old frame width beside two narrow cards")
check(h.texts["100%"] and #writes==0,"Smallest cards lost the health readout or saved before Apply")
members(17)
h.sliders["##rq:columns"]=3
h.sliders["##rq:width"]=108
h.sliders["##rq:height"]=36
h.sliders["##rq:gap"]=4
design("Layout")
choose("sort","Role")
choose("anchor","Bottom right")
h.boxes["Class-colored names##rq:classes"]=false
h.sliders["##rq:threshold"]=57
design("Appearance")
preview()
grid(17,108,36,3,4)
held=true
draw(hud)
held=false
check(drags>0 and #writes==0,"Header drag bypassed the managed shell")
draw(hud,"##rq:lock")
check(opens[#opens]=="Arrange" and #writes==0,"Position control did not open manager Arrange")
draw(hud,"##rq:gear")
draw(settings)
check(#opens==3 and opens[3]=="Design" and #writes==0 and prefs.enabled==0,"Settings control bypassed the manager")

local original=blob
reject=true
local ok,reason=request("apply")
check(not ok and reason=="Fixture save failed." and request("status") and prefs.enabled==0 and #writes==1,
 "Failed Apply lost the draft or changed preferences")
reject=false
check(request("apply"),"Manager could not retry a failed Apply")
local saved=profiles.decode(blob)
local q=saved.quick
check(#writes==2 and writes[2].fields=="enabled=1" and prefs.enabled==1 and q and q.columns==3 and q.width==108
 and q.height==36 and q.gap==4 and q.sort=="roles" and q.anchor=="br" and q.threshold==57 and not q.classes,
 "Manager did not save layout, indicators and visibility in one Apply")
check(saved.selected=="compact" and saved.layouts.compact.width==142 and saved.groupAnchor=="tr" and saved.customSort=="class",
 "Quick layout overwrote the underlying preset")
check(request("rollback") and #writes==3 and blob==original and prefs.enabled==0,"Rollback did not restore layout and visibility")
check(request("apply") and #writes==4 and blob==writes[2].layout and prefs.enabled==1,"Rollback lost the draft")
context.serial=2
design("Layout")
check(not request("status"),"New manager draft retained changes from Apply")
h.sliders["##rq:width"]=130
design("Layout")
preview()
if h.rendered["Simulate##rb-simulate"] then preview(false,"Simulate##rb-simulate") end
local changedWidth=previewWidth
grid(17,130,36,3,4)
preview(true)
check(previewWidth<changedWidth and #writes==4,"Show saved layout ignored a staged width or saved an edit")
grid(17,108,36,3,4)
preview()
check(near(previewWidth,changedWidth),"Returning to the draft lost the staged width")
grid(17,130,36,3,4)
check(request("status") and request("discard") and #writes==4,"Discard wrote settings or failed")
draw(hud)
check(not frame and #cards==0,"Discard left a draft simulation on screen")
context.serial=3
design("Layout")
check(not request("status"),"Discard left pending edits")
members(17)
if h.rendered["Simulate##rb-simulate"] then preview(false,"Simulate##rb-simulate") end
grid(17,108,36,3,4)
h.boxes["Use Quick layout##rq:active"]=false
design("Layout")
preview()
draw(hud)
check(not h.windowFlags["Raid simulation###rb-simulation"] and not h.rendered["##rq:stop"] and #cards==17,
 "Disabling Quick layout kept the saved Quick roster or reopened the standalone tray")
preview(true)
grid(17,108,36,3,4)
check(request("discard") and #writes==4,"Comparing against the saved Quick layout wrote preferences")
context.serial=4
design("Layout")
members(17)
if h.rendered["Simulate##rb-simulate"] then preview(false,"Simulate##rb-simulate") end
choose("layout","Group blocks")
h.boxes["Reserve empty group slots##rq:empty"]=true
design("Layout")
preview()
draw(hud)
check(h.texts["Group 3"] and h.texts.Empty and not h.texts["Group 4"],"Reserve did not fill only a partial subgroup")
choose("layout","Flat grid")
members(72)
h.buttons["Fit to screen##rq"]=true
design("Layout")
preview()
draw(hud)
check(#cards==72 and frame and frame.width<=h.io.width and frame.height<=h.io.height and not h.childHeights["##rq:scroll"],
 "Fitting a full raid left cards outside the managed frame")
draw(hud,"##rq:stop")
draw(hud)
check(#cards==0 and not frame and #writes==4,"Header stop retained a synthetic roster or saved a setting")
check(request("discard"),"Manager could not discard layout changes after stopping")
context.serial=5
design("Layout")
members(17)
preview(false,"Simulate##rb-simulate")
grid(17,108,36,3,4)

-- Joining a raid supersedes the sample immediately. The real card remains
-- targetable, with the actual roster revision and incarnation.
state.in_raid,state.raid_count,state.local_group=1,1,1
state.display_revision=state.display_revision+1
state.rows={{name="Real",group=1,class_id=2,spawn_id=99,incarnation="2",health_known=1,health=55,self=1}}
draw(hud)
check(#cards==1 and cards[1].id=="##raidactor:99:2" and h.texts["55%"],"Live roster did not replace the sample")
draw(hud,"##raidactor:99:2")
check(targets==1 and #writes==4,"Quick layout broke live targeting")
preview(false,"Simulate##rb-simulate")
draw(hud)
check(#cards==1 and not h.rendered["##rq:stop"],"Simulation replaced a live raid")
state.in_zone=0
draw(hud)
check(#cards==0,"Quick layout survived zoning")
state.in_zone,state.in_raid,state.rows,state.raid_count=1,0,{},0
state.display_revision=state.display_revision+1
draw(hud)
check(#cards==0 and #writes==4,"Sample or pending writes returned after zoning")
h.restore()
