-- Optional integration with the Modern pack's Unit Frame Manager.
local M={}
local id="raid-roster"
local settingsRevision=hs and hs.UI and hs.UI.hotbars and hs.UI.hotbars.SettingsRevision
local registered=ui.managed_frame_register and ui.managed_frame_settings and ui.managed_frame_register(id,{
 title="Bastion Raid Bars",kind="raid",resources={"health","mana","endurance"},follow_presets=false,
 options={
  {key="geometry",label="Use manager geometry",kind="toggle",value=false},
  {key="member-height",label="Member height",kind="integer",value=28,low=16,high=80},
  {key="health-style",label="Health style",kind="choice",value="From Bastion",
   options={"From Bastion","Hailstone Default","Class Health","Subdued"}},
 },
})
local cached,previousRevision,nextRead
local styles={["Hailstone Default"]="hailstone",["Class Health"]="class",Subdued="subdued"}
local fonts={Small=10,Default=12,Large=14}

function M.read()
 if not registered then return end
 local revision=settingsRevision and settingsRevision()
 local now
 if not revision then now=ui.GetTime() end
 if (revision and revision~=previousRevision) or (now and (not nextRead or now>=nextRead)) then
  previousRevision=revision
  nextRead=now and now+.25
  local raw=ui.managed_frame_settings(id)
  cached=raw and next(raw) and raw or nil
 end
 return cached
end

function M.publish()
 if not registered or not ui.managed_frame_publish_rect then return end
 local x,y=ui.GetWindowPos()
 local w,h=ui.GetWindowSize()
 ui.managed_frame_publish_rect(id,x,y,w,h)
end

local function rgb(hex)
 if type(hex)~="string" then return end
 local value=tonumber(hex:sub(2,7),16)
 if value then return {((value>>16)&255)/255,((value>>8)&255)/255,(value&255)/255} end
end

function M.appearance(frame,profile,s)
 local geometry=frame["extra.geometry"]==true
 local style=styles[frame["extra.health-style"]]
 if not (geometry or style or frame.showHeader==false or frame.showSubgroup==false or frame.showName==false
  or frame.showRoles==false or frame.showStatus==false or frame.showClass or frame.sort and frame.sort~="roster"
  or frame.nameColor=="Custom" or frame.nameColor=="Class" or frame["health.readout"]=="Hidden"
  or frame["mana.show"]=="Never" or frame["endurance.show"]=="Never") then return profile end
 local layout={}
 if profile then
  for key,value in pairs(profile) do layout[key]=value end
 else
  layout.grouped=s.group_sort==1
  layout.columns=s.columns or 6
  layout.headings=true
  layout.empty=s.show_empty==1
  layout.mana=s.mana==1
  layout.endurance=s.endurance==1
  layout.percent=true
  layout.roles=true
  layout.membersPerColumn=s.rows or 12
 end
 if geometry then
  layout.columns=frame.columns or layout.columns
  layout.groupGap=frame.gap or layout.groupGap or 4
  layout.memberGap=frame.barGap or layout.memberGap
  if frame.width then
   layout.fitWidth=frame.width
   layout.padding=math.max(9,frame.padding or 8)
  end
  layout.height=frame["extra.member-height"] or layout.height or 28
  layout.empty=frame.showEmpty==true
  layout.title=frame.showHeader~=false
  layout.headings=frame.showSubgroup~=false
 end
 if frame.showHeader==false then layout.title=false end
 if frame.showSubgroup==false then layout.headings=false end
 if frame.showRoles==false then layout.roles=false end
 if frame.showName==false then layout.showName=false end
 if frame.showClass then layout.classTags=true end
 if frame.showStatus==false or frame["health.readout"]=="Hidden" then layout.percent=false end
 if frame["mana.show"]=="Never" then layout.mana=false end
 if frame["endurance.show"]=="Never" then layout.endurance=false end
 if frame.sort and frame.sort~="roster" then layout.sort=frame.sort end
 if frame.nameColor=="Custom" then layout.nameColor=rgb(frame.nameTint) end
 if frame.nameColor=="Class" then layout.classColors=true end
 layout.font=fonts[frame.textSize]
 layout.healthStyle=style or layout.healthStyle
 layout.compact=true
 return layout
end

function M.place(frame,io,scale,x,y,w,h,edit)
 if edit then return x,y,w,h end
 local attach=frame.attach
 local anchor=frame.anchor or "Default layout"
 local fx,fy=frame.x or 0,frame.y or 0
 local geometry=frame["extra.geometry"]
 if geometry then
  w,h=(frame.width or w/scale)*scale,(frame.height or h/scale)*scale
 end
 local ax,ay,aw,ah
 if attach and attach~="Screen" and ui.managed_frame_rect then
  ax,ay,aw,ah=ui.managed_frame_rect(attach)
 end
 if ax or anchor~="Default layout" or fx~=0 or fy~=0 then
  local attached=ax~=nil
  ax,ay,aw,ah=ax or 0,ay or 0,aw or io.width,ah or io.height
  if attached and frame.match then w=aw end
  if attached and anchor=="Default layout" then anchor="Bottom left" end
  x=ax+(anchor:find("left",1,true) and 0 or anchor:find("right",1,true) and aw-w or (aw-w)/2)
  y=ay+(anchor:find("Top",1,true) and (attached and -h or 0)
   or anchor:find("Bottom",1,true) and (attached and ah or ah-h) or (ah-h)/2)
  if attached and anchor=="Center left" then x=ax-w elseif attached and anchor=="Center right" then x=ax+aw end
  if anchor=="Default layout" then x,y=0,0 end
  x,y=x+fx*scale,y+fy*scale
 end
 return x,y,w,h
end

return M
