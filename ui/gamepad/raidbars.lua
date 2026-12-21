-- Citadel raid dashboard and the guarded live overlay.
local C=dofile("lib/citadel_style.lua")
local Panel=dofile("lib/raidbar_panel.lua")
local ManagerActions=dofile("lib/raid_manager_actions.lua")
local Frame=dofile("lib/raidbar_frame.lua")
local Party=dofile("lib/raidbar_party.lua")
local Profiles=Frame.profiles
local W=dofile("lib/window.lua")
local T=W.T
local function overlayScale()T.frame();return T.S end
BASTION_UI=BASTION_UI or {}
Panel.invalidate=Frame.invalidate
Panel.profiles=Profiles
local Preview=dofile("lib/raidbar_preview.lua")
local Simulation=Preview.simulation
Panel.simulation=Simulation
local function set(p,key,value)
 local r=p.raidbars("set",key,value)
 Panel.message=r and r.ok==1 and ""or r and r.error or "Raid bar settings changed."
 Frame.invalidate()
end
ui.window("Bastion Raid Bar Settings",function()
 if not BASTION_UI.raidbars then return end
 local p,flags=Frame.status()
 if flags&1==0 then BASTION_UI.raidbars=false;return end
 local state=Frame.state(p)
 if not state or state.available~=1 or state.in_zone~=1 then BASTION_UI.raidbars=false;return end
 T.frame();local scale=T.S;local io=ui.GetIO();C.push()
 if W.begin("Raid Bar Settings",{w=math.min(1460,((io.width or 1280)-32*scale)/scale),h=math.min(1000,((io.height or 720)-32*scale)/scale),
     title="Raid bars",subtitle="Citadel raid overview",hints={{"a","Choose"},{"b","Close"}}})then
  local x,y,_,_,width,height=W.area();ui.SetCursorScreenPos(x,y)
  if ui.BeginChild("##raidbar-shell",width,height,false)then
   local profile,revision=Frame.presentation(p,flags)
   Panel.draw(p,state,C.scale(),true,profile,revision)
  end
  ui.EndChild()
 end
 if W.finish()then BASTION_UI.raidbars=false end
 C.pop()
end)
local Overlay=dofile("lib/raidbar_overlay.lua")
Overlay.profiles=Profiles
Overlay.quick=Simulation
local Ready=Overlay.ready
local managerStatus={available=1,in_zone=1,in_raid=1,manager_supported=1}
ui.window("Bastion Raid Bars",function()
 local p,flags,useLegacy=Frame.status(Simulation.active)
 local sample,sampleProfile,votes=Preview.frame(Frame,p,flags)
 ManagerActions.sync(p,flags&11==11 and managerStatus or nil)
 local inRaid=flags&2~=0
 local ready=Ready.read((inRaid or useLegacy or BASTION_UI.raid_ready_check) and p)
 local showReady=Ready.visible(ready)
 local showBars=flags&7==7
 local profile
 if showBars then
  profile=Frame.presentation(p,flags)
  local presence=profile and Profiles.presence(profile)
  local combat
  if presence=="combat" or presence=="rest" then combat=Frame.inCombat() end
  showBars=not profile or Profiles.show(profile,combat)
 end
 local results=(showBars or showReady) and Ready.results(ready) or nil
 local hideGroup=false
 if sample then
  profile=sampleProfile or Frame.presentation(p,flags)
  Overlay.draw(p,sample,overlayScale(),set,votes,profile)
 elseif showBars then
  local state=Frame.state(p)
  if state then
   local drawn=Overlay.draw(p,state,overlayScale(),set,results,profile)
   hideGroup=drawn==true and state.settings.hide_group==1
  end
 else Overlay.clear()end
 Party.update(hideGroup)
 if showReady then
  T.frame();local scale=T.S;local io=ui.GetIO();C.push()
  local width,height=io.width or 1280,io.height or 720
  local short=height<420*scale
  if W.begin("Raid Ready Check",{w=math.min(960,math.max(1,width-32*scale)/scale),
    h=math.min(results and 695 or 295,math.max(1,height-32*scale)/scale),
    title="Raid Ready Check",alwaysFocus=true,padding=short and 14 or nil,
    hints=not short and {{"a","Choose"},{"b","Close"}} or nil})then
   local x,y,_,_,width,height=W.area();ui.SetCursorScreenPos(x,y)
   if ui.BeginChild("##raid-ready-shell",width,height,false)then Ready.draw(p,ready,results,C)end
   ui.EndChild()
  end
  if W.finish()then Ready.close()end
  C.pop()
 end
end)
Panel.groupHiding=Party.register("HUD Group")
