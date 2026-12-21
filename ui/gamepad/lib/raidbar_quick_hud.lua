-- Shared by both packs. Coordinates are in UI units until the final paint.
local M={}
local layout,preview
function M.clear()layout=nil end
-- A manager draft can be edited in place without changing either table's
-- identity. Compare a snapshot so the preview and HUD move on the same edit.
local function changed(a,state,profile)
 if not a or a.state~=state or a.profile~=profile or a.appearance.quick~=profile.quick then return true end
 for key,value in pairs(a.snapshot) do if value~=profile.quick[key] then return true end end
 return false
end
local function measure(api,makeTile,state,profile)
 local q,group=profile.quick,state.local_group
 local visibility={}
 local appearance={quick=q,sort=q.sort,grouped=q.layout=="groups",membersPerColumn=1}
 local cards=api.cards(state,appearance,profile,visibility)
 local config=api.profiles.quickConfig
 local cols=config.columns(q,#cards)
 local a={state=state,profile=profile,snapshot=config.copy(q),revision=state.display_revision,cells={},labels={},appearance=appearance,
  width=0,height=0,count=state.raid_count or #state.rows,actors=0}
 local function add(row,x,y)
  local tile=makeTile(row,profile,group,visibility)
  tile.quick,tile.groupAnchor=q,q.anchor
  tile.mine=group and group>0 and row.group==group
  tile.x,tile.y=x,y
  a.cells[#a.cells+1]=tile
  a.width=math.max(a.width,x+q.width)
  a.height=math.max(a.height,y+q.height)
  if not row.empty and row.pet~=1 then a.actors=a.actors+1 end
 end
 local dx,dy=q.width+q.gap,q.height+q.gap
 local top,bottom=0,0
 for i,card in ipairs(cards) do
  if (i-1)%cols==0 then top=bottom end
  local x,y=(i-1)%cols*dx,top
  if appearance.grouped then
   a.labels[#a.labels+1]={x=x,y=y,text=card.group and card.group>0 and "Group "..card.group or card.label}
   y=y+21
  end
  local members=0
  for _,row in ipairs(card.rows) do
   add(row,x,y)
   y=y+dy
   if row.pet~=1 then members=members+1 end
   for _,pet in ipairs(row.pets or {}) do
    if api.profiles.visibility(profile,pet,group)~="hide" then add(pet,x,y);y=y+dy end
   end
  end
  if appearance.grouped and q.empty and card.group~=0 then
   for j=members+1,6 do add({empty=true,group=card.group},x,y);y=y+dy end
  end
  bottom=math.max(bottom,y)
 end
 if not appearance.grouped and q.empty and q.layout=="grid" then
  for i=#cards,math.ceil(#cards/6)*6-1 do
   if i%cols==0 then top=bottom end
   add({empty=true},i%cols*dx,top)
   bottom=math.max(bottom,top+dy)
  end
 end
 a.w=math.max(112,a.width)
 a.h=33+a.height
 a.title=(a.w<160 and "" or "Raid  ")..a.count.."/72"
 return a
end
local function header(api,p,a,x,y,w,scale,pack)
 local q=a.profile.quick
 local h=29*scale
 local low,away=0,0
 for _,tile in ipairs(a.cells) do
  local row=tile.row
  if not row.empty and row.pet~=1 then
   if row.health_known~=1 then away=away+1
   elseif q.alert and row.health<q.threshold then low=low+1 end
  end
 end
 if low~=a.low or away~=a.away then
  a.low,a.away=low,away
  a.detail=(low>0 and low.." low " or "")..(away>0 and away.." away" or "")
  a.summary=a.w<160 and (low>0 and low.." low" or away>0 and away.." away" or "") or a.detail
 end
 ui.DrawRectFilled(x,y,x+w,y+h,.06,.09,.13,.97,3*scale)
 local narrow=w<=235*scale and a.detail~=""
 ui.DrawText(x+5*scale,y+(narrow and 1 or 7)*scale,.90,.94,.99,1,a.title,12*scale)
 local sim=a.state.simulation
 local buttons=(1+(sim and 1 or 0)+(pack and 1 or 0))*23*scale
 if a.detail~="" then
  ui.DrawText(x+(narrow and 5 or 85)*scale,y+(narrow and 14 or 8)*scale,1,.77,.58,1,a.summary,a.w<160 and 10*scale or 11*scale)
 end
 if not p or w<=buttons then return end
 if pack or sim then
  ui.SetCursorScreenPos(x,y)
  ui.InvisibleButton("##rq:move",w-buttons,h)
  if ui.IsItemHovered() then
   ui.SetTooltip((a.detail~="" and a.detail.."\n" or "").."Drag an unlocked raid frame to move it")
  end
  if ui.IsItemActive and ui.IsItemActive() then
   if pack then pack.dragItem() else sim.dragItem() end
  end
 end
 local bx=x+w-buttons
 if sim then
  ui.SetCursorScreenPos(bx,y)
  if ui.InvisibleButton("##rq:stop",23*scale,h) then api.quick.stop() end
  if ui.IsItemHovered() then ui.SetTooltip("Stop simulation") end
  ui.DrawRectFilled(bx+7*scale,y+10*scale,bx+16*scale,y+19*scale,1,.65,.48,1,scale)
  bx=bx+23*scale
 end
 if pack then
  -- The pack owns its lock and position. The Arrange shortcut never writes
  -- a second, potentially conflicting position to Bastion preferences.
  ui.SetCursorScreenPos(bx,y)
  if ui.InvisibleButton("##rq:lock",23*scale,h) and not pack.openArrange() then BASTION_UI.raidbars=true end
  if ui.IsItemHovered() then ui.SetTooltip("Arrange raid bars in the Unit Frame Manager") end
  local cx,cy=bx+11*scale,y+14*scale
  ui.DrawLine(cx-6*scale,cy,cx+6*scale,cy,.8,.88,.95,1,scale)
  ui.DrawLine(cx,cy-6*scale,cx,cy+6*scale,.8,.88,.95,1,scale)
  for dir=-1,1,2 do
   local tip,base=dir*8*scale,dir*4*scale
   ui.DrawTriangleFilled(cx+tip,cy,cx+base,cy-3*scale,cx+base,cy+3*scale,.8,.88,.95,1)
   ui.DrawTriangleFilled(cx,cy+tip,cx-3*scale,cy+base,cx+3*scale,cy+base,.8,.88,.95,1)
  end
  bx=bx+23*scale
 end
 ui.SetCursorScreenPos(bx,y)
 if ui.InvisibleButton("##rq:gear",23*scale,h) then BASTION_UI.raidbars=true end
 if ui.IsItemHovered() then ui.SetTooltip(pack and "Unit Frame Manager" or "Raid bar settings") end
 for j=1,3 do
  local line=y+(4+j*5)*scale
  ui.DrawLine(bx+4*scale,line,bx+18*scale,line,.59,.83,1,1,scale)
  ui.DrawCircleFilled(bx+(j==2 and 14 or 8)*scale,line,2*scale,.59,.83,1,1)
 end
end
local function paint(bar,p,a,ready,x,y,scale,enabled,tooltip,hits)
 local q,state=a.profile.quick,a.state
 local w,h=q.width*scale,q.height*scale
 local character=p and not state.simulation and hs and hs.UI and hs.UI.character
 local target=character and character.Label and character.Label(28)
 for _,label in ipairs(a.labels) do
  local left,top=x+label.x*scale,y+label.y*scale
  ui.DrawRectFilled(left,top,left+w,top+18*scale,.06,.10,.15,.93,2*scale)
  ui.DrawText(left+4*scale,top+2*scale,.82,.90,.99,1,label.text,(q.width<72 and 10 or 12)*scale)
 end
 for _,tile in ipairs(a.cells) do
  local left,top=x+tile.x*scale,y+tile.y*scale
  local vote=ready and tile.paint and ready.members[tile.paint.folded]
  if hits and not tile.row.empty then hits[#hits+1]={x=left,y=top,w=w,h=h,row=tile.row} end
  bar(p,state,tile,left,top,w,h,scale,vote,a.appearance,nil,enabled,tooltip,nil,nil,target)
 end
end
function M.preview(api,style,bar,makeTile,state,profile,x,y,w,h,scale,ready)
 if changed(preview,state,profile) or preview.revision~=state.display_revision then
  preview=measure(api,makeTile,state,profile)
 end
 local a=preview
 local ratio=math.min(scale,w/a.w,h/a.h)
 local hits={}
 style.beginPaint()
 header(api,nil,a,x,y,a.w*ratio,ratio)
 paint(bar,nil,a,ready,x,y+33*ratio,ratio,false,false,hits)
 local q=profile.quick
 return a.w*scale,a.h*scale,hits,q.width*scale,q.height*scale,q.height*scale
end
-- The manager calls this inside its own HUD window. Keep the header and its
-- controls reachable even when a long strip needs to scroll in either axis.
local opts={}
local function drawHud(x,y,w,h,scale,editing)
 local a=layout
 local interactive=not editing and not opts.clickThrough and a.state.settings.edit~=1
 local p=interactive and opts.plugin or nil
 opts.live=interactive and not a.state.simulation and a.actors>0
 opts.style.beginPaint()
 header(opts.api,p,a,x,y,w,scale,opts.pack)
 y=y+33*scale
 h=h-33*scale
 if h<=0 then opts.live=false;return end
 local overflow=a.width*scale>w+.5 or a.height*scale>h+.5
 local visible=true
 if overflow then
  ui.SetCursorScreenPos(x,y)
  ui.PushStyleVar(ui.StyleVar.WindowPadding,0,0)
  ui.PushStyleVar(ui.StyleVar.ScrollbarSize,12*scale)
  ui.PushStyleVar(ui.StyleVar.ItemSpacing,0,0)
  visible=ui.BeginChild("##rq:scroll",w,h,false,ui.WindowFlags.HorizontalScrollbar or 0)
  x,y=ui.GetCursorScreenPos()
 end
 if visible then
  paint(opts.bar,p,a,opts.ready,x,y,scale,interactive and opts.enabled,interactive and opts.tooltip)
  if overflow then
   ui.SetCursorScreenPos(x,y)
   ui.Dummy(a.width*scale,a.height*scale)
  end
 end
 if overflow then ui.EndChild();ui.PopStyleVar(3) end
 opts.live=opts.live and visible
end

function M.draw(api,style,bar,makeTile,p,state,ready,profile,managed,scale,set,window)
 local s=state.settings
 if managed and managed.hidden or not state.simulation and s.enabled~=1 then M.clear();return false end
 local io=ui.GetIO()
 local pack=managed and api.managed
 local hosted=window and pack and pack.hasWindow and pack.hasWindow()
 scale=scale or hosted and pack.scale() or io.uiScale or 1
 local q=profile.quick
 if changed(layout,state,profile) or not state.display_revision
  or state.display_revision~=layout.revision and (q.sort=="health" or api.profiles.vitalSensitive(profile)) then
  layout=measure(api,makeTile,state,profile)
 end
 local a=layout
 if #a.cells==0 then return false end
 local w,h=a.w*scale,a.h*scale
 if h>io.height then w=w+12*scale end
 if w>io.width then h=h+12*scale end
 w,h=math.min(io.width,w),math.min(io.height,h)
 local x,y=(s.left or 0)*scale,(s.top or 0)*scale
 local through=not state.simulation and (s.clickthrough==1 or managed and managed.clickThrough)
 opts.width,opts.height,opts.scale=w,h,scale
 opts.placeX,opts.placeY=x,y
 opts.shown,opts.clickThrough,opts.enabled=true,through==true,s.clickable==1
 opts.hideParty=not state.simulation and s.hide_group==1 and a.actors>0 and not through
 opts.tooltip=state.simulation~=nil or not managed or managed.tooltip~=false
 opts.api,opts.style,opts.bar,opts.plugin,opts.ready,opts.live=api,style,bar,p,ready,false
 local ax,ay,aw,ah
 if pack and pack.reference then ax,ay,aw,ah=pack.reference(managed,io,scale,opts.hideParty) end
 if hosted then
  opts.pack=pack
  local visible,owner=window(opts,drawHud)
  opts.pack=nil
  if visible~=nil then
   opts.plugin,opts.ready=nil,nil
   return visible and opts.live,owner
  end
 end

 -- Older packs and Gamepad use the same persisted position and simulation
 -- controller as the standard raid window. There is no separate editor.
 if pack and pack.place then x,y=pack.place(managed,io,scale,x,y,w,h,ax,ay,aw,ah,nil,true) end
 x,y=math.max(0,math.min(io.width-w,x)),math.max(0,math.min(io.height-h,y))
 if state.simulation then x,y=state.simulation.place(p,set,x,y,w,h,io,scale) end
 local f=ui.WindowFlags
 local flags=f.NoSavedSettings|f.NoTitleBar|f.NoResize|f.NoMove|f.NoCollapse|f.NoBackground|f.NoFocusOnAppearing
  |f.NoScrollbar|f.NoScrollWithMouse
 if through then flags=flags|f.NoInputs end
 ui.SetNextWindowPos(x,y,ui.Cond.Always)
 ui.SetNextWindowSize(w,h,ui.Cond.Always)
 ui.PushStyleVar(ui.StyleVar.WindowPadding,0,0)
 ui.PushStyleVar(ui.StyleVar.ItemSpacing,0,0)
 local visible=ui.Begin("Bastion raid bars###bastionraidbars",nil,flags)
 if visible then
  local ox,oy=ui.GetCursorScreenPos()
  drawHud(ox,oy,w,h,scale,false)
  if pack then pack.publish() end
 end
 ui.End()
 ui.PopStyleVar(2)
 opts.plugin,opts.ready=nil,nil
 return visible and opts.live
end
return M
