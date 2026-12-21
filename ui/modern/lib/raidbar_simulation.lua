-- One session-only sample for the settings picker and the full-size HUD.
local M={size=24,active=false}
local sizes={6,12,13,24,30,31,36,43,48,49,54,60,72}
local names={"Ash","Bryn","Cora","Dax","Eli","Fae","Glen","Hope","Iris","Jade","Kip","Lyn"}
local sample,revision,drag,saveError

local function visible(row,s)
 if row.self==1 and (s.show_self==0 or s.group_sort==0) then return false end
 if s.group_sort==1 and s.filter_groups~=1 then return true end
 local bit=1<<(row.class_id-1)
 if (s.never or 0)&bit~=0 then return false end
 if s.show_all~=0 or (s.always or 0)&bit~=0 then return true end
 return row.health_known==1 and row.health<(((s.filter or 0)&bit~=0 and s.threshold) or 99)
end

-- Design includes an ungrouped member and sample votes. The HUD fills groups of six.
function M.roster(count,s,mode,visit)
 local rows,counts={},{}
 local state={rows=rows,settings=s,raid_count=count,group_counts=counts,local_group=count>6 and 2 or 1,
  display_revision=1,available=1,in_raid=1,in_zone=1}
 for i=1,count do
  local g=visit and i==count and count>6 and 0 or (i-1)//6+1
  counts[g+1]=(counts[g+1] or 0)+1
  local unknown=mode=="Server data unavailable" or i%13==0
  local hp=mode=="Low health" and i%23 or i%5==0 and 100 or (i*29)%101
  local name=i==1 and "Longhealername" or names[(i-1)%#names+1]..tostring((i-1)//#names+1)
  local row={name=name,group=g,class_id=(i-1)%16+1,health=hp,health_known=unknown and 0 or 1,
   spawn_id=i,incarnation="sample"..i,mana=100-i,mana_known=1,endurance=i,endurance_known=1,
   self=i==(count>6 and 7 or 1) and 1 or 0,in_zone=(unknown or mode=="Out of range") and 0 or 1,
   flags=i==1 and 3 or i%6==1 and 2 or 0}
  if visit then visit(i,name,g) end
  if visible(row,s) then
   rows[#rows+1]=row
   if s.show_pets==1 and i%4==2 and mode~="No pet" then
    local pet={name="Companion"..i,pet=1,group=g,class_id=1,spawn_id=100+i,incarnation="pet"..i,
     health=70,health_known=1}
    if s.combine_pets==1 then row.pets={pet} else rows[#rows+1]=pet end
   end
  end
 end
 return state
end

local function reset(active)
 M.active=active
 sample,revision,drag,saveError=nil,nil,nil,nil
 if ui.Invalidate then ui.Invalidate() end
end

-- Design and its preview must edit the same size tier. Follow the raid until
-- the player chooses a sample, without changing the out-of-raid simulation.
local previewOverride
function M.previewSize(live)
 if live and live>0 then return previewOverride or live end
 return M.size
end

local function members(scale,live)
 local size=M.previewSize(live)
 ui.SetNextItemWidth((live and 135 or 70)*scale)
 local label=live and not previewOverride and "Live size ("..live..")" or tostring(size)
 if ui.BeginCombo("Members##rb-live-preview",label) then
  if live and ui.Selectable("Live size ("..live..")##rb-preview",not previewOverride) then
   previewOverride=nil
   reset(false)
  end
  for _,n in ipairs(sizes) do
   if ui.Selectable(tostring(n).."##rb-preview",n==size and (not live or previewOverride~=nil)) then
    if live then previewOverride=n else M.size=n end
    reset(M.active)
   end
  end
  ui.EndCombo()
 end
end

function M.controls(scale,inRaid,live)
 members(scale,live)
 if ui.GetContentRegionAvail()>270*scale then ui.SameLine() end
 ui.BeginDisabled(inRaid)
 if ui.Button(M.active and "Stop simulation##rb-simulate" or "Simulate##rb-simulate") then reset(not M.active) end
 ui.EndDisabled()
 if inRaid then ui.TextDisabled("Available outside a raid.")
 elseif ui.IsItemHovered() then ui.SetTooltip("Show the saved layout at full size on your HUD.") end
end

function M.frame(Frame,p,flags)
 if previewOverride and flags&3~=3 then previewOverride=nil end
 if not M.active then return end
 if flags&3~=1 then reset(false);return end
 local io=ui.GetIO()
 local scale=io.uiScale or 1
 ui.SetNextWindowPos(math.max(0,io.width/2-120*scale),16*scale,ui.Cond.Appearing)
 local visible=ui.Begin("Raid simulation###rb-simulation",nil,
  ui.WindowFlags.NoSavedSettings|ui.WindowFlags.NoCollapse|ui.WindowFlags.AlwaysAutoResize)
 if visible then
  members(scale)
  ui.SameLine()
  if ui.Button("Stop##rb-sim-stop") then reset(false) end
  if saveError then ui.Text(saveError)
  elseif sample and (#sample.rows==0 or sample.filtered) then ui.Text("Filters hide all sample members.")
  else
   ui.TextDisabled("Drag an unlocked card to move the frame.")
   if sample and sample.emptySlots and M.size<72 then ui.TextDisabled("Empty slots reserve space for all 12 groups.") end
  end
 end
 ui.End()
 if not M.active then return end
 -- Settings saves advance the presentation revision, including outside a raid.
 local current=flags>>4
 if not sample or revision~=current or current==0 then
  local state=Frame.state(p)
  if not state or state.available~=1 or state.in_zone~=1 or state.in_raid==1 then reset(false);return end
  local s={}
  for key,value in pairs(state.preferences or state.settings) do s[key]=value end
  s.enabled,s.edit,s.manage,s.hide_group,s.clickable,s.clickthrough=1,0,0,0,0,0
  sample=M.roster(M.size,s)
  sample.simulation=M
  revision=current
 end
 return sample
end

-- Managed frames use the host's drag handling. Standalone frames move only on
-- a deliberate drag, without switching on the saved Edit or Show preferences.
function M.dragItem()
 if not drag and ui.IsItemActive and ui.IsItemActive() and ui.GetMousePos and ui.IsMouseDragging and ui.IsMouseDown(ui.Mouse.Left) then
  local mx,my=ui.GetMousePos()
  drag={mx=mx,my=my}
 end
end

function M.place(p,set,x,y,w,h,io,scale)
 if not drag then return x,y end
 local mx,my=ui.GetMousePos()
 if ui.IsMouseDown(ui.Mouse.Left) then
  if ui.IsMouseDragging(ui.Mouse.Left) then
   drag.x=math.max(0,math.min(x+mx-drag.mx,io.width-w))
   drag.y=math.max(0,math.min(y+my-drag.my,io.height-h))
  end
  return drag.x or x,drag.y or y
 end
 local move=drag
 drag=nil
 if not move.x then return x,y end
 local s=sample.settings
 local left,top=math.floor(move.x/scale+.5),math.floor(move.y/scale+.5)
 if left==s.left and top==s.top then return x,y end
 local right=s.right and s.right>s.left and left+s.right-s.left
 local bottom=s.bottom and s.bottom>s.top and top+s.bottom-s.top
 if revision~=0 then
  local fields="left="..left.."\ntop="..top
  if right then fields=fields.."\nright="..right end
  if bottom then fields=fields.."\nbottom="..bottom end
  local result=p.raidbars("apply",revision,fields)
  if not result or result.ok~=1 then
   saveError=result and result.error or "Could not save the position."
   return x,y
  end
  saveError=nil
 else
  -- Old plugin versions only support individual settings.
  if right then set(p,"right",right) end
  if bottom then set(p,"bottom",bottom) end
  set(p,"left",left)
  set(p,"top",top)
 end
 return move.x,move.y
end
return M
