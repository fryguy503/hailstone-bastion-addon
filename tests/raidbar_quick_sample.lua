-- The sample generator must be safe to use with a mutable draft and no game host.
local root,pack=...
local env=setmetatable({ui={}},{__index=_G})
function env.dofile(path)
 return assert(loadfile(root.."/ui/"..pack.."/"..path,"t",env))()
end
local preview=env.dofile("lib/raidbar_preview.lua")
local s={group_sort=1,show_all=1,show_self=1,enabled=0,hide_group=1,manage=1,clickable=1,edit=1,clickthrough=1}
for _,scenario in ipairs({"mixed","healthy","split","solo","check"}) do
 for n=1,72 do
  local state,ready=preview.quick(n,s,scenario)
  local again,results=preview.quick(n,s,scenario)
  assert(state==again and ready==results,"A stable sample rebuilt on every draw")
  assert(state.raid_count==n and #state.rows==n,"Wrong sample size")
  assert((ready~=nil)==(scenario=="check"),"Ready results leaked between scenarios")
  local names,groups,own,low,away={},{},0,0,0
  for i,row in ipairs(state.rows) do
   local name=row.name:lower()
   assert(not names[name],"Duplicate simulated name")
   names[name]=true
   local group=scenario=="solo" and i>n-2 and 0 or (i-1)//6+1
   assert(row.group==group,"Wrong sample subgroup")
   groups[group+1]=(groups[group+1] or 0)+1
   if row.self==1 then
    own=own+1
    assert(state.local_group==group and row.in_zone==1,"Local character is not in the correct group")
   end
   if row.in_zone==0 then
    away=away+1
    assert(row.spawn_id==0 and row.incarnation=="0" and row.health_known==0,"Away member remained targetable")
   elseif row.health<40 then low=low+1 end
   if scenario=="healthy" or ready then
    assert(row.health_known==1 and row.health==100,"Healthy sample contained damage")
   end
   if ready then assert(ready.members[name] and ready.groups[group],"Missing ready status") end
  end
  for key,value in pairs(groups) do assert(state.group_counts[key]==value,"Wrong subgroup occupancy") end
  assert(own==1 and state.rows[1].flags&1~=0,"Sample must have a local character and a raid leader")
  if scenario=="mixed" and n==32 then
   assert(low==3 and away==2 and state.local_group==5,"Unexpected default damage or subgroup")
  end
  if scenario=="split" and n>1 then assert(away>0,"No out-of-zone members") end
  if ready then
   local totals=ready.totals
   assert(totals.ready+totals.not_ready+totals.no_response==n,"Wrong ready totals")
   if n>2 then assert(totals.ready>0 and totals.not_ready>0 and totals.no_response>0,"Incomplete votes") end
  end
 end
end

local sample=preview.quick(nil,s)
local prefs=sample.settings
assert(prefs.enabled==1 and prefs.edit==0 and prefs.hide_group==0 and prefs.clickable==0 and prefs.manage==0 and prefs.clickthrough==0,
 "Simulation inherited live interaction settings")
assert(s.enabled==0 and s.edit==1 and s.hide_group==1 and s.clickable==1 and s.manage==1 and s.clickthrough==1,
 "Simulation changed the draft")
local x,y=sample.simulation.place(nil,nil,12,37)
assert(x==12 and y==37,"Sample attempted to save a live position")
sample.simulation.dragItem()
sample.simulation.selected=sample.rows[2].name
s.show_self=0
local filtered=preview.quick(32,s,"mixed")
assert(filtered~=sample and #filtered.rows==31 and filtered.group_counts[6]==6,"In-place draft filter did not refresh")
assert(filtered.simulation.selected==sample.rows[2].name,"Editing a draft cleared the simulated target")
preview.clearQuick()
assert(not preview.quick(32,s).simulation.selected,"Restarting retained a simulated target")
assert(preview.quick(0,s).raid_count==1 and preview.quick(73,s).raid_count==72,"Sample bounds failed")

local ui=env.ui
local exact=32
ui.SetNextItemWidth=function()end
ui.BeginCombo=function()return true end
ui.Selectable=function()return false end
ui.SliderInt=function(_,_,min,max)assert(min==1 and max==72)return exact,true end
ui.EndCombo=function()end
ui.GetContentRegionAvail=function()return 220 end
ui.BeginDisabled=function()end
ui.Button=function()return false end
ui.EndDisabled=function()end
ui.TextDisabled=function()end
ui.IsItemHovered=function()return false end
local sim=preview.simulation
sim.controls(1,false)
assert(sim.previewSize()==32,"Exact picker did not update the simulation")
exact=17
sim.controls(1,true,43)
assert(sim.previewSize(43)==17 and sim.previewSize()==32,"Live preview replaced the out-of-raid size")
