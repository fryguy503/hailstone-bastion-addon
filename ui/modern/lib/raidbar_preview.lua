-- A synthetic roster uses the live grid and its filters. No preview interaction issues a raid command.
local Simulation=dofile("lib/raidbar_simulation.lua")
local M={simulation=Simulation}
local scene={}
local function roster(count,s,mode)
 local ready={phase="active",groups={},members={},totals={ready=0,no_response=0,not_ready=0,legacy=0}}
 local votes={"ready","ready","not_ready","no_response","legacy"}
 local state=Simulation.roster(count,s,mode,function(i,name,g)
  local vote=votes[(i-1)%#votes+1]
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
function M.draw(context,settings,profile,Profiles,Overlay,scale,encoded,inRaid,live)
 Simulation.controls(context.scale,inRaid,live)
 local size=Simulation.previewSize(live)
 local id=Profiles.preset(profile,size)
 if scene.size~=size or scene.mode~=context.sample or not same(scene.settings,settings)
  or scene.profile~=profile or scene.encoded~=encoded then
  local s={}
  for k,v in pairs(settings) do s[k]=v end
  scene={size=size,mode=context.sample,settings=s,profile=profile,encoded=encoded}
  scene.state,scene.ready=roster(size,s,context.sample)
 end
 if not same(scene.managed,context.settings) then scene.managed=context.settings end
 local x,y=ui.GetCursorScreenPos()
 local w,h=ui.GetContentRegionAvail()
 h=math.max(1,h-28*context.scale)
 local width,height,hits,cardWidth,low,high=Overlay.preview(scene.state,profile,scene.managed,x,y,w,h,scale,scene.ready)
 for _,hit in ipairs(hits) do
  if hit.row and hit.row.name and ui.IsMouseHoveringRect(hit.x,hit.y,hit.x+hit.w,hit.y+hit.h) then
   ui.SetTooltip(hit.row.name)
   break
  end
 end
 ui.SetCursorScreenPos(x,y)
 ui.Dummy(w,h)
 local label=string.format("%s   %.0f x %.0f px",id and id.label or "Custom grid",width,height)
 if low then
  local cardHeight=low==high and string.format("%.0f",low) or string.format("%.0f–%.0f",low,high)
  label=label..string.format("   Cards %.0f x %s px",cardWidth,cardHeight)
 end
 ui.TextDisabled(label)
 return width,height
end
return M
