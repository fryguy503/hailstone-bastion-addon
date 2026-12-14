-- A synthetic roster uses the live grid and its filters. No preview interaction issues a raid command.
local M={}
local size,scene=43,{}
local names={"Ash","Bryn","Cora","Dax","Eli","Fae","Glen","Hope","Iris","Jade","Kip","Lyn"}
local sizes={6,12,13,24,30,31,43,48,49,72}
local function visible(row,s)
 if row.self==1 and (s.show_self==0 or s.group_sort==0) then return false end
 if s.group_sort==1 and s.filter_groups~=1 then return true end
 local bit=1<<(row.class_id-1)
 if (s.never or 0)&bit~=0 then return false end
 if s.show_all~=0 or (s.always or 0)&bit~=0 then return true end
 return row.health_known==1 and row.health<(((s.filter or 0)&bit~=0 and s.threshold) or 99)
end
local function roster(count,s,mode)
 local rows,counts={},{}
 local state={rows=rows,settings=s,raid_count=count,group_counts=counts,local_group=count>6 and 2 or 1,
  display_revision=1,available=1,in_raid=1,in_zone=1}
 local ready={phase="active",groups={},members={},totals={ready=0,no_response=0,not_ready=0,legacy=0}}
 local votes={"ready","ready","not_ready","no_response","legacy"}
 for i=1,count do
  local g=i==count and count>6 and 0 or (i-1)//6+1
  counts[g+1]=(counts[g+1] or 0)+1
  local unknown=mode=="Server data unavailable" or i%13==0
  local hp=mode=="Low health" and i%23 or i%5==0 and 100 or (i*29)%101
  local name=i==1 and "Longhealername" or names[(i-1)%#names+1]..tostring((i-1)//#names+1)
  local row={name=name,group=g,class_id=(i-1)%16+1,health=hp,health_known=unknown and 0 or 1,
   spawn_id=i,incarnation=tostring(i),mana=100-i,mana_known=1,endurance=i,endurance_known=1,
   self=i==(count>6 and 7 or 1) and 1 or 0,in_zone=(unknown or mode=="Out of range") and 0 or 1,
   group_leader=i%6==1 and 1 or 0,raid_leader=i==1 and 1 or 0}
  local vote=votes[(i-1)%#votes+1]
  ready.members[name:lower()]={status=vote}
  ready.totals[vote]=ready.totals[vote]+1
  local group=ready.groups[g] or {ready=0,no_response=0,not_ready=0,legacy=0}
  group[vote]=group[vote]+1
  ready.groups[g]=group
  if visible(row,s) then
   rows[#rows+1]=row
   if s.show_pets==1 and i%4==2 and mode~="No pet" then
    local pet={name="Companion"..i,pet=1,group=g,class_id=1,spawn_id=100+i,incarnation="pet"..i,
     health=70,health_known=1}
    if s.combine_pets==1 then row.pets={pet} else rows[#rows+1]=pet end
   end
  end
 end
 return state,ready
end
M.roster=roster

local function same(a,b)
 if not a then return false end
 for k,v in pairs(a) do if b[k]~=v then return false end end
 for k,v in pairs(b) do if a[k]~=v then return false end end
 return true
end
function M.draw(context,settings,profile,Profiles,Overlay,scale,encoded)
 if ui.BeginCombo("Members##rb-live-preview",tostring(size)) then
  for _,n in ipairs(sizes) do if ui.Selectable(tostring(n).."##rb-preview",size==n) then size=n end end
  ui.EndCombo()
 end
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
 local width,height,hits=Overlay.preview(scene.state,profile,scene.managed,x,y,w,h,scale,scene.ready)
 for _,hit in ipairs(hits) do
  if hit.row and hit.row.name and ui.IsMouseHoveringRect(hit.x,hit.y,hit.x+hit.w,hit.y+hit.h) then
   ui.SetTooltip(hit.row.name)
   break
  end
 end
 ui.SetCursorScreenPos(x,y)
 ui.Dummy(w,h)
 ui.TextDisabled(string.format("%s   %.0f x %.0f px",id and id.label or "Custom grid",width,height))
 return width,height
end
return M
