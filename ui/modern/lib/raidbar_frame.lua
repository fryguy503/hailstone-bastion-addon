local Host=dofile("lib/bastion_host.lua")
local Profiles=dofile("lib/raidbar_profiles.lua")
local M={profiles=Profiles}
local statusFrame,statusPanel,stateFrame,plugin,state,useLegacy
local flags=0
local profile,profileRevision
local deltaRows={}
local changedRows={}
local deltaState
local function releaseState()
 state,stateFrame,deltaState=nil,nil,nil
 if #deltaRows>0 then deltaRows={} end
 if #changedRows>0 then changedRows={} end
end
local function indexRows(rows)
 for _,row in ipairs(rows) do
  deltaRows[#deltaRows+1]=row
  if row.pets then indexRows(row.pets) end
 end
end
local function applyVitals(current)
 if not state or type(current.vitals)~="table" or #current.vitals%2~=0 then return false end
 if deltaState~=state then
  indexRows(state.rows or {})
  deltaState=state
 end
 for i=1,#current.vitals,2 do
  if not deltaRows[current.vitals[i]] or math.type(current.vitals[i+1])~="integer" then return false end
 end
 local count=0
 for i=1,#current.vitals,2 do
  local row=deltaRows[current.vitals[i]]
  count=count+1
  changedRows[count]=row
  local packed=current.vitals[i+1]
  local hp,mana,endurance=packed&127,(packed>>7)&127,(packed>>14)&127
  row.health_known,row.health=hp<=100 and 1 or 0,hp<=100 and hp or 0
  row.mana_known,row.mana=mana<=100 and 1 or 0,mana<=100 and mana or 0
  row.endurance_known,row.endurance=endurance<=100 and 1 or 0,endurance<=100 and endurance or 0
 end
 -- Keep the base revision: the editor may consume another delta before the next HUD paint.
 for i=count+1,#changedRows do changedRows[i]=nil end
 state.changedRows,state.changedFrom=changedRows,state.display_revision
 state.display_revision=current.display_revision
 return true
end

function M.invalidate()
 statusFrame,stateFrame=nil,nil
end

function M.status(settingsOpen)
 local frame=ui.GetFrameCount and ui.GetFrameCount()
 local panel=settingsOpen or BASTION_UI.raidbars
 -- The overlay may have read flags before the manager draws the settings this frame.
 if not frame or statusFrame~=frame or (panel and not statusPanel) then
  statusFrame=frame
  statusPanel=panel
  plugin=Host.FramePlugin()
  local read=plugin and plugin.raidbar_flags
  flags=nil
  if type(read)=="function" then
   if panel then flags=read(true) else flags=read() end
  end
  useLegacy=math.type(flags)~="integer"
  if useLegacy then
   -- Loose UI files can be paired with a pre-optimization Bastion DLL.
   local readLegacy=plugin and plugin.raidbars
   local legacy=type(readLegacy)=="function" and readLegacy("status")
   flags=0
   if legacy and legacy.available==1 and legacy.in_zone==1 then
    flags=1
    if legacy.in_raid==1 then
     flags=flags|2
     if legacy.settings and legacy.settings.enabled==1 then flags=flags|4 end
     if legacy.manager_supported==1 then flags=flags|8 end
    end
   end
  end
  if flags&1==0 or (flags&7~=7 and not panel) then releaseState() end
 end
 return plugin,flags,useLegacy
end

function M.inCombat()
 local windows=hs and hs.UI and hs.UI.windows
 return windows and windows.ChildArt and windows.ChildArt("PlayerWindow","PW_CombatStateAnim","decal")=="A_PWCSInCombat"
end

function M.presentation(p,flags)
 local revision=flags>>4
 if revision==0 then return end
 if profileRevision~=revision then
  profile=Profiles.decode(p.raidbars("presentation"))
  profileRevision=revision
 end
 return profile,revision
end

function M.state(p)
 local frame=statusFrame
 if not frame or stateFrame~=frame then
  local read=p and p.raidbars
  if type(read)~="function" then return end
  local revision=state and state.display_revision
  local current=read("state",revision or 0,true)
  if type(current)=="table" and current.vitals then
   if applyVitals(current) then stateFrame=frame;return state end
   current=read("state",0,true)
  end
  if current~=false or not revision then
   releaseState()
   state=current or nil
  end
  stateFrame=frame
 end
 return state
end

return M
