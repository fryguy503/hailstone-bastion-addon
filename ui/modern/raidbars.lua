-- Citadel raid dashboard and the guarded live overlay.
local C=dofile("lib/citadel_style.lua")
local Panel=dofile("lib/raidbar_panel.lua")
local ManagerActions=dofile("lib/raid_manager_actions.lua")
local Frame=dofile("lib/raidbar_frame.lua")
local Profiles=Frame.profiles
local Managed=dofile("lib/raidbar_managed.lua")
local Party=dofile("lib/raidbar_party.lua")
BASTION_UI=BASTION_UI or {}
Panel.invalidate=Frame.invalidate
Panel.profiles=Profiles
local function set(p,key,value)
 local r=p.raidbars("set",key,value)
 Panel.message=r and r.ok==1 and ""or r and r.error or "Raid bar settings changed."
 Frame.invalidate()
end
local function settingsState()
 local p,flags=Frame.status(true)
 if flags&1==0 then return end
 local state=Frame.state(p)
 if state and state.available==1 and state.in_zone==1 then return p,state,flags end
end
local function drawSettings(p,state,flags,framed)
 local profile,revision=Frame.presentation(p,flags)
 Panel.draw(p,state,C.scale(),framed,profile,revision)
end
Managed.registerSettings(function()
 local p,state,flags=settingsState()
 if not state then
  C.note("Enter the world to configure Bastion raid bars.","muted")
  return
 end
 drawSettings(p,state,flags,true)
end)
ui.window("Bastion Raid Bar Settings",function()
 if not BASTION_UI.raidbars then return end
 if Managed.openSettings() then BASTION_UI.raidbars=false;return end
 local p,state,flags=settingsState()
 if not state then BASTION_UI.raidbars=false;return end
 local io=ui.GetIO();local scale=C.scale()
 local width=math.min(1100*scale,(io.width or 1280)-40*scale)
 local height=math.min(740*scale,(io.height or 720)-60*scale)
 ui.SetNextWindowPos(((io.width or 1280)-width)/2,((io.height or 720)-height)/2,ui.Cond.FirstUseEver)
 local visible,open=C.begin("Raid Bar Settings",true,1100,740);BASTION_UI.raidbars=open
 if visible then drawSettings(p,state,flags,false)end
 C.finish()
end)
local Overlay=dofile("lib/raidbar_overlay.lua")
Overlay.profiles=Profiles
Overlay.managed=Managed
local Ready=Overlay.ready
local managerStatus={available=1,in_zone=1,in_raid=1,manager_supported=1}
ui.window("Bastion Raid Bars",function()
 local p,flags,useLegacy=Frame.status()
 ManagerActions.sync(p,flags&11==11 and managerStatus or nil)
 local inRaid=flags&2~=0
 local ready=Ready.read((inRaid or useLegacy or BASTION_UI.raid_ready_check) and p)
 local showReady=Ready.visible(ready)
 local showBars=flags&7==7
 local profile,managed
 if showBars then
  profile=Frame.presentation(p,flags)
  managed=Managed.read()
  local presence=profile and Profiles.presence(profile)
  local filter=managed and managed.combat
  local combat
  if presence=="combat" or presence=="rest" or filter and filter~="Always" then combat=Frame.inCombat() end
  local allowed=not managed or (not managed.hidden and
   (not filter or filter=="Always" or (filter=="Only in combat")== (combat==true)))
  showBars=allowed and (not profile or Profiles.show(profile,combat))
 end
 local results=(showBars or showReady) and Ready.results(ready) or nil
 local hideGroup=false
 if showBars then
  local state=Frame.state(p)
  if state then
   local drawn=Overlay.draw(p,state,nil,set,results,profile,managed)
   hideGroup=drawn==true and state.settings.hide_group==1
  else Overlay.clear()end
 else Overlay.clear()end
 Party.update(hideGroup)
 if showReady then
  local io=ui.GetIO();local scale=C.scale()
  local width=math.min(550,math.max(1,(io.width or 1280)-16*scale)/scale)
  local height=math.min(410,math.max(1,(io.height or 720)-16*scale)/scale)
  local visible,open=C.begin("Raid Ready Check",true,width,height)
  if visible then Ready.draw(p,ready,results,C)end
  C.finish()
  if not open then Ready.close()end
 end
end)
Panel.groupHiding=Party.register("Group")
