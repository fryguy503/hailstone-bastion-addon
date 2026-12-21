-- A synthetic roster uses the live grid and its filters. No preview interaction issues a raid command.
local Simulation=dofile("lib/raidbar_simulation.lua")
local M={simulation=Simulation}
local scene={}
local function roster(count,s,mode,quick)
 local ready={phase="active",groups={},members={},totals={ready=0,no_response=0,not_ready=0,legacy=0}}
 local votes={"ready","ready","not_ready","no_response","legacy"}
 local build=quick and Simulation.quickRoster or Simulation.roster
 local state=build(count,s,mode,function(i,name,g)
  local vote
  if quick then vote=i%9==3 and "not_ready" or i%6==2 and "no_response" or "ready"
  else vote=votes[(i-1)%#votes+1] end
  ready.members[name:lower()]={status=vote}
  ready.totals[vote]=ready.totals[vote]+1
  local group=ready.groups[g] or {ready=0,no_response=0,not_ready=0,legacy=0}
  group[vote]=group[vote]+1
  ready.groups[g]=group
 end)
 return state,ready
end
M.roster=roster

local function same(a,b)
 if not a then return false end
 for k,v in pairs(a) do if b[k]~=v then return false end end
 for k,v in pairs(b) do if a[k]~=v then return false end end
 return true
end

-- Both draft and saved settings may be edited in place. Compare a snapshot
-- before applying the simulation's safety overrides to a separate copy.
local quickScene,view,savedSample
function M.clearQuick()
 quickScene=nil
end
function M.release()
 view,savedSample=nil,nil
 M.clearQuick()
end
Simulation.onStop=M.release

function M.quick(count,settings,scenario)
 count=math.max(1,math.min(72,math.floor(count or 32)))
 scenario=scenario or "mixed"
 if not quickScene or quickScene.size~=count or quickScene.mode~=scenario or not same(quickScene.settings,settings) then
  local selected=quickScene and quickScene.state.simulation.selected
  local s={}
  for k,v in pairs(settings) do s[k]=v end
  quickScene={size=count,mode=scenario,settings=s}
  if scenario=="check" then quickScene.state,quickScene.ready=roster(count,s,scenario,true)
  else quickScene.state=Simulation.quickRoster(count,s,scenario) end
  if selected then
   for _,row in ipairs(quickScene.state.rows) do
    if row.name==selected and row.in_zone==1 then
     quickScene.state.simulation.selected=selected
     break
    end
   end
  end
 end
 return quickScene.state,quickScene.ready
end

-- Design owns the sample selection. Retain the displayed snapshot when the
-- manager closes, and invalidate it when its character or revision changes.
function M.frame(Frame,p,flags)
 if not Simulation.active or flags&3~=1 then
  if view or savedSample then M.release() end
  return Simulation.frame(Frame,p,flags)
 end
 local revision=flags>>4
 if view and (view.revision~=revision or view.owner~=p.owner) then M.release() end
 local profile=view and view.layout or Frame.presentation(p,flags)
 if not profile or not profile.quick then
  return Simulation.frame(Frame,p,flags,view),profile,nil,view and view.managed
 end
 local settings
 if view then settings=view.settings
 else
  if not savedSample or savedSample.revision~=revision or savedSample.owner~=p.owner then
   local state=Frame.state(p)
   if not state or state.available~=1 or state.in_zone~=1 or state.in_raid==1 then Simulation.stop();return end
   savedSample={settings=state.preferences or state.settings,revision=revision,owner=p.owner}
  end
  settings=savedSample.settings
 end
 Simulation.quickSize()
 local sample,ready=M.quick(Simulation.size,settings,view and view.mode or Simulation.scenario)
 Simulation.useSample(sample,revision)
 return sample,profile,ready,view and view.managed
end

function M.draw(context,settings,profile,Profiles,Overlay,scale,encoded,inRaid,live,revision,owner)
 local scenario=Simulation.controls(context.scale,inRaid,live,profile.quick and Profiles.quickConfig,context.sample)
 local size=Simulation.previewSize(live)
 local id=Profiles.preset(profile,size)
 local mode=scenario or context.sample
 if scene.size~=size or scene.mode~=mode or not same(scene.settings,settings)
  or scene.profile~=profile or scene.encoded~=encoded then
  local s={}
  for k,v in pairs(settings) do s[k]=v end
  scene={size=size,mode=mode,settings=s,profile=profile,encoded=encoded,
   layout=encoded and Profiles.decode(encoded) or profile}
  if not profile.quick then scene.state,scene.ready=roster(size,s,context.sample) end
 end
 if not same(scene.managed,context.settings) then scene.managed=context.settings end
 if profile.quick then scene.state,scene.ready=M.quick(size,settings,mode) end
 if Simulation.active and not inRaid then
  scene.revision,scene.owner=revision,owner
  view=scene
  if context.settings and context.settings.hidden then ui.TextDisabled("Hide frame is on under Visibility.")
  elseif settings.enabled==0 then ui.TextDisabled("Simulating only. Show raid bars is off.") end
 elseif view then M.release() end
 local x,y=ui.GetCursorScreenPos()
 local w,h=ui.GetContentRegionAvail()
 h=math.max(1,h-28*context.scale)
 local width,height,hits,cardWidth,low,high=Overlay.preview(scene.state,scene.layout,scene.managed,x,y,w,h,scale,scene.ready)
 for _,hit in ipairs(hits) do
  if hit.row and hit.row.name and ui.IsMouseHoveringRect(hit.x,hit.y,hit.x+hit.w,hit.y+hit.h) then
   ui.SetTooltip(hit.row.name)
   break
  end
 end
 ui.SetCursorScreenPos(x,y)
 ui.Dummy(w,h)
 local label=string.format("%s   %.0f x %.0f px",profile.quick and Profiles.quickConfig.labels[profile.quick.layout] or id and id.label or "Custom grid",width,height)
 if low then
  local cardHeight=low==high and string.format("%.0f",low) or string.format("%.0f–%.0f",low,high)
  label=label..string.format("   Cards %.0f x %s px",cardWidth,cardHeight)
 end
 ui.TextDisabled(label)
 return width,height
end
return M
