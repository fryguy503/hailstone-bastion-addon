-- Optional integration with the Modern pack's Unit Frame Manager.
local M={}
local id="raid-roster"
local settingsRevision=hs and hs.UI and hs.UI.hotbars and hs.UI.hotbars.SettingsRevision
local registered=ui.managed_frame_register and ui.managed_frame_settings and ui.managed_frame_register(id,{
 title="Bastion Raid Bars",kind="raid",resources={"health","mana","endurance"},follow_presets=false,
 options={
  {key="geometry",label="Use manager geometry",kind="toggle",value=false},
  {key="resource-visibility",label="Use manager resource visibility",kind="toggle",value=false},
  {key="member-height",label="Minimum member height (manager)",kind="integer",value=28,low=16,high=80},
  {key="health-style",label="Health style",kind="choice",value="From Bastion",
   options={"From Bastion","Hailstone Default","Class Health","Subdued"}},
 },
})
local frameRevision=ui.managed_frame_revision
local cached,previousRegistration,previousRevision,nextRead
local settingsSection
local partyRect
local styles={["Hailstone Default"]="hailstone",["Class Health"]="class",Subdued="subdued"}
local fonts={Small=10,Default=12,Large=14}

function M.registerSettings(drawDesign,drawLegacy,draft,preview)
 if not registered or type(ui.managed_frame_open)~="function" then return end
 local extensions=hs and hs.UI and hs.UI.extensions
 local register=extensions and extensions.RegisterSection
 if type(register)~="function" then return end
 local ok,handle=pcall(register,"UnitFrameManager","addon.design","after",id,drawDesign)
 if not ok or type(handle)~="string" then
  ok,handle=pcall(register,"UnitFrameManager","addon.settings","after",id,drawLegacy)
 end
 if ok and type(handle)=="string" then settingsSection=handle end
 if settingsSection and ui.managed_frame_hud and draft and preview then
  local registeredDraft=register("UnitFrameManager","addon.draft","after",id,draft)
  if registeredDraft then
   M.staged=true
   register("UnitFrameManager","addon.preview","after",id,preview)
  end
 end
end

local shell=ui.managed_frame_hud
function M.hasWindow() return registered and type(shell)=="function" end
function M.scale() if M.hasWindow() then return shell(id,"scale") end end
function M.dragItem() if M.hasWindow() then return shell(id,"drag") end end
function M.frameMenu() if M.hasWindow() then return shell(id,"menu") end end
function M.openArrange()
 return M.hasWindow() and settingsSection and ui.managed_frame_open(id,"Arrange")==true
end
function M.window(opts,body)
 if not M.hasWindow() then return end
 local r=opts.hideParty and partyRect or nil
 return shell(id,"window",body,opts.width,opts.height,opts.placeX,opts.placeY,opts.clickThrough==true,
  r and r.x,r and r.y,r and r.w,r and r.h)
end

function M.openSettings()
 if not settingsSection then return false end
 local open=ui.managed_frame_open
 if type(open)~="function" then return false end
 local extensions=hs and hs.UI and hs.UI.extensions
 local isRegistered=extensions and extensions.IsRegistered
 if type(isRegistered)=="function" and not isRegistered(settingsSection) then
  settingsSection=nil
  return false
 end
 return open(id)==true
end

function M.hasSettings()
 return settingsSection~=nil
end

function M.read()
 if not registered then return end
 local registration,revision
 if frameRevision then
  local generation
  registration,revision,generation=frameRevision(id)
  if generation~=M.generation then M.generation=generation;partyRect=nil;cached=nil end
  if not registration then cached,previousRegistration,previousRevision=nil,nil,nil;return end
 elseif settingsRevision then
  revision=settingsRevision()
 end
 local now=not revision and ui.GetTime()
 if registration~=previousRegistration or revision~=previousRevision or not cached or (now and now>=nextRead) then
  previousRegistration,previousRevision=registration,revision
  nextRead=now and now+.25
  cached=ui.managed_frame_settings(id) or {}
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

local function showResource(frame,id,legacy)
 local mode=frame[id..".show"]
 if mode=="Never" then return false end
 if mode=="Below full" or frame["extra.resource-visibility"]==true then return true end
 return legacy
end

function M.appearance(frame,profile,s)
 local geometry=frame["extra.geometry"]==true
 local style=styles[frame["extra.health-style"]]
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
  layout.useLegacySize=true
 end
 if geometry then
  layout.useLegacySize=false
  layout.columns=frame.columns or layout.columns
  layout.groupGap=frame.gap or layout.groupGap or 4
  layout.memberGap=frame.gap or layout.memberGap
  if frame.width then
   layout.fitWidth=frame.width
   layout.padding=frame.padding or 8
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
 if frame["health.readout"]=="Hidden" then layout.percent=false end
 layout.mana=showResource(frame,"mana",layout.mana)
 layout.endurance=showResource(frame,"endurance",layout.endurance)
 if frame.sort and frame.sort~="roster" then layout.sort=frame.sort end
 if frame.nameColor=="Custom" then layout.nameColor=rgb(frame.nameTint) end
 if frame.nameColor=="Class" then layout.classColors=true end
 layout.font=fonts[frame.textSize]
 layout.healthStyle=style or layout.healthStyle
 layout.compact=true
 return layout
end

function M.clearAnchor()
 partyRect=nil
end

local function finite(value)
 return type(value)=="number" and math.abs(value)<math.huge
end

local function livePackRect(id)
 local rects=modern and modern.managedRects
 local rect=rects and rects[id]
 if not (rect and ui.WindowUp and type(rect.name)=="string") then return end
 local x,y,w,h=rect.x,rect.y,rect.w,rect.h
 if finite(x) and finite(y) and finite(w) and finite(h) and w>0 and h>0 and ui.WindowUp(rect.name,1) then
  return x,y,w,h
 end
end

function M.reference(frame,io,scale,hidingParty)
 local attach=frame.attach
 local ax,ay,aw,ah
 if attach and attach~="Screen" then
  if ui.managed_frame_rect then ax,ay,aw,ah=ui.managed_frame_rect(attach) end
  -- A stock HUD called through the add-on's base window still records its position in the Modern pack.
  if ax==nil then ax,ay,aw,ah=livePackRect(attach) end
 end
 if attach=="Party" and ax then
  partyRect=partyRect or {}
  partyRect.x,partyRect.y,partyRect.w,partyRect.h=ax,ay,aw,ah
  partyRect.screenWidth,partyRect.screenHeight,partyRect.scale=io.width,io.height,scale
 elseif attach=="Party" and hidingParty and partyRect and partyRect.screenWidth==io.width
  and partyRect.screenHeight==io.height and partyRect.scale==scale then
  ax,ay,aw,ah=partyRect.x,partyRect.y,partyRect.w,partyRect.h
 else
  M.clearAnchor()
 end
 return ax,ay,aw,ah
end

function M.place(frame,io,scale,x,y,w,h,ax,ay,aw,ah,matchedWidth,fixedSize)
 local anchor=frame.anchor or "Default layout"
 local fx,fy=frame.x or 0,frame.y or 0
 if not fixedSize and frame["extra.geometry"] then
  w,h=(frame.width or w/scale)*scale,(frame.height or h/scale)*scale
 end
 if ax or anchor~="Default layout" or fx~=0 or fy~=0 then
  local attached=ax~=nil
  ax,ay,aw,ah=ax or 0,ay or 0,aw or io.width,ah or io.height
  if attached and matchedWidth then w=matchedWidth end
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
