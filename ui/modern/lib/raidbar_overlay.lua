-- The live raid display uses copied host observations. Drawing never targets or polls remote actors.
local Ready=dofile("lib/raid_ready_check.lua")
local QuickStyle=dofile("lib/raidbar_quick_style.lua")
local QuickHud=dofile("lib/raidbar_quick_hud.lua")
local Style=dofile("lib/raidbar_style.lua")
local M={message="",pending=nil,ready=Ready}
local palette={{.12,.56,1},{1,1,.94},{.25,.4,.9},{.13,.7,.3},{.55,.25,.85},{.68,1,.18},{.65,.42,.2},{1,.18,.58},{.86,.08,.24},{1,.55,0},{.7,.2,.7},{1,.2,.2},{.3,.45,1},{0,1,1},{.85,.65,.13},{.65,.3,.3}}
local classes={"WAR","CLR","PAL","RNG","SHD","DRU","MNK","BRD","ROG","SHM","NEC","WIZ","MAG","ENC","BST","BER"}
local noRows={}
local resourceColors={{"mana","mana_known",.22,.45,.9},{"endurance","endurance_known",.85,.63,.13}}
local healthUnknown,healthCritical,healthLow,healthGood={.3,.32,.36},{.85,.18,.23},{.84,.53,.12},{.14,.5,.29}
local nameLive,nameUnavailable={.96,.96,.96},{.62,.64,.68}
local roleOrder={1,2,1,3,1,2,3,3,3,2}
local roleLabels={"T","+","D"}
local layoutRevision
local layout,layoutState,layoutScale,layoutReady,layoutProfile,layoutManaged,layoutMatchedWidth
local layoutScreenWidth,layoutScreenHeight,layoutEditorHeight
local nativeDrag,nativeEditing
local styledIds={}
local metadata=setmetatable({},{__mode="k"})
local percent,percentSuffix={[127]="—"},{[127]="  unavailable"}
for hp=0,100 do percent[hp]=hp.."%";percentSuffix[hp]="  "..percent[hp] end
local press,feedbackRevision,managing,deadline
local inHud,frameMenu,checkedDrag=false,false,false

local function feedback(message)
 M.message=message or ""
 deadline=message and ((ui.Clock or ui.GetTime)()+5) or nil
 if deadline and ui.RedrawIn then ui.RedrawIn(5) end
end

local function cancel()
 M.pending,press=nil,nil
 frameMenu=false
 feedback()
end

local function beginInput(state,edit)
 local manage=state.settings.manage==1
 if feedbackRevision~=state.roster_revision or managing~=manage or edit then cancel() end
 feedbackRevision,managing=state.roster_revision,manage
 if (press or M.pending) and ui.IsKeyPressed and ui.Key and ui.Key.Escape and ui.IsKeyPressed(ui.Key.Escape) then
  cancel()
 end
 if deadline then
  local left=deadline-(ui.Clock or ui.GetTime)()
  if left<=0 then feedback() elseif ui.RedrawIn then ui.RedrawIn(left) end
 end
 if press then press.seen=false end
end

local function endInput()
 if press and (not press.seen or not ui.IsMouseDown(ui.Mouse.Left)) then press=nil end
end

-- Only commit a mouse release to its original actor and intent. A new row
-- can occupy the same screen location during a health reorder or regroup.
local function clicked(id,hit,enabled,pet)
 local active=ui.IsItemActive and ui.IsItemActive()
 local moved=false
 -- One idle probe clears the shared HUD's previous drag. Only the active
 -- item and its release need to cross the pack bridge after that.
 if inHud and (active or hit or not checkedDrag) and M.managed.dragItem then
  moved=M.managed.dragItem()
  checkedDrag=true
 end
 if not enabled then return false end
 if active and ui.IsItemClicked and ui.IsItemClicked(ui.Mouse.Left) then
  local io=ui.GetIO()
  press={id=id,ctrl=io.ctrl,alt=io.alt,shift=io.shift,pet=pet and pet.paint.button}
 end
 if press and press.id==id then
  press.seen=true
  if moved or (active and ui.IsMouseDragging and ui.IsMouseDragging(ui.Mouse.Left)) then press.cancelled=true end
 end
 if not hit or moved then return false end
 -- Keyboard/controller activation has no preceding mouse press.
 if not press then return not (ui.IsMouseReleased and ui.IsMouseReleased(ui.Mouse.Left)) end
 local io=ui.GetIO()
 return press.id==id and not press.cancelled and press.alt==io.alt and press.ctrl==io.ctrl and press.shift==io.shift
  and press.pet==(pet and pet.paint.button)
end

function M.clear()
 QuickHud.clear()
 cancel()
 if M.managed and M.managed.clearAnchor then M.managed.clearAnchor() end
 nativeDrag,nativeEditing=nil,nil
 if layoutState or M.pending then
  layout,layoutState,layoutScale,layoutReady,layoutProfile,layoutManaged,M.pending=nil,nil,nil,nil,nil,nil,nil
  layoutMatchedWidth=nil
  metadata=setmetatable({},{__mode="k"})
 end
 if next(styledIds) then
  local uf=Style.renderer()
  if uf then for id in pairs(styledIds) do uf.Reset(id) end end
  styledIds={}
 end
end
local function health(row)return row.health_known==1 and math.max(0,math.min(100,row.health or 0)) or 127 end
local function live(row)return (row.spawn_id or 0)>0 and row.incarnation and row.incarnation~="0"end
local function paint(row)
 local data=metadata[row]
 if data then return data end
 local pet=row.pet==1
 local label=row.name or "Unknown member"
 local flags=row.flags or 0
 local tag
 if not pet then
  if flags&1~=0 then label="[RL] "..label;tag="RL" elseif flags&2~=0 then label="[GL] "..label;tag="GL" end
  if flags&4~=0 then label=label.." [A]";tag=tag or "A" end
  if flags&8~=0 then label=label.." [M]";tag=tag or "M" end
 end
 local online=live(row)
 local button="##raidactor:"..(row.spawn_id or 0)..":"..(row.incarnation or "0")
 if not online then button=button..":"..(row.name or "") end
 local classId=row.class_id or 0
 data={label=label,name=row.name or "Unknown member",folded=row.name and row.name:lower(),
  button=button,menu="##raidmenu:"..(row.name or "")..":"..(row.spawn_id or 0),
  online=online,class=not pet and palette[classId] or nil,
  classTag=not pet and classes[classId] or nil,
  tag=tag or (not pet and classes[classId] and roleLabels[roleOrder[classId] or 3])}
 metadata[row]=data
 return data
end
local function action(p,state,name,kind,group)
 local r=p.raidbars("action",state.roster_revision,name,kind,group)
 feedback(r and r.ok==1 and "Request sent. Waiting for the raid roster." or r and r.error or "Raid action is unavailable.")
 M.pending=nil
end
local function byName(a,b)
 local left,right=paint(a),paint(b)
 if left.folded==right.folded then return left.name<right.name end
 return (left.folded or left.name)<(right.folded or right.name)
end
local function byGroup(a,b)
 local ag,bg=a.group or 0,b.group or 0
 if ag==bg then return byName(a,b) end
 return bg==0 or ag~=0 and ag<bg
end
local function byHealth(a,b)
 local ah,bh=health(a),health(b)
 return ah==bh and byName(a,b) or ah<bh
end
local function byClass(a,b)
 local ac,bc=a.class_id or 0,b.class_id or 0
 return ac==bc and byName(a,b) or ac<bc
end
local function byRole(a,b)
 local ar,br=roleOrder[a.class_id or 0] or 3,roleOrder[b.class_id or 0] or 3
 return ar==br and byName(a,b) or ar<br
end
local orders={group=byGroup,class=byClass,roles=byRole,name=byName,health=byHealth}
local function memberOrder(appearance,profile)
 local sort=appearance and appearance.sort or profile and profile.customSort
 if sort=="health" and appearance and appearance.stable then return nil end
 return orders[sort]
end
function M.cards(state,appearance,profile,visibility)
 local s=state.settings or noRows;local list=state.rows or noRows;local cards={}
 local order=memberOrder(appearance,profile)
 local grouped=s.manage==1 or appearance==nil and s.group_sort==1 or appearance and appearance.grouped
 local showEmpty=appearance==nil and s.show_empty==1 or appearance and appearance.empty
 if profile and s.manage~=1 and M.profiles.filtersMembers(profile) then
  local filtered={}
  for _,row in ipairs(list) do
   local result=M.profiles.visibility(profile,row,state.local_group or 0)
   visibility[row]=result
   if result~="hide" then filtered[#filtered+1]=row end
  end
  list=filtered
 end
 if state.simulation then state.emptySlots,state.filtered=grouped and showEmpty,#list==0 end
 if grouped then
  local groups={};for g=0,12 do groups[g]={}end
  for _,row in ipairs(list)do local g=row.group or 0;if groups[g]then table.insert(groups[g],row)end end
  for g=1,12 do
   local rows=groups[g];local members=0;for _,row in ipairs(rows)do if row.pet~=1 then members=members+1 end end
   local occupied=state.group_counts and state.group_counts[g+1]or members
   if #rows>0 or showEmpty or s.manage==1 then
    if order then table.sort(rows,order) end
    if showEmpty or s.manage==1 then
     for slot=occupied+1,6 do table.insert(rows,{empty=true,group=g,slot=slot,button="Empty##raidempty:"..g..":"..slot})end
    end
    local title="Group "..g
    table.insert(cards,{group=g,title=title,count=occupied.." / 6",label=title.."  "..occupied.."/6",rows=rows})
   end
  end
  if appearance and appearance.mineFirst and (state.local_group or 0)>0 then
   for i,card in ipairs(cards) do
    if card.group==state.local_group then
     if i>1 then table.insert(cards,1,table.remove(cards,i)) end
     break
    end
   end
  end
  if #groups[0]>0 then
   if order then table.sort(groups[0],order) end
   table.insert(cards,{group=0,label="Ungrouped",rows=groups[0]})
  end
 else
  if order then
   if list==state.rows then list={table.unpack(list)} end
   table.sort(list,order)
  end
  -- Ungrouped profiles place individual members. Keep one stack for a
  -- scrolling strip and preserve the custom grid's rows-per-column setting.
  local per=appearance and appearance.membersPerColumn or math.max(1,s.rows or 12)
  if appearance and appearance.id then
   per=appearance.columns==1 and appearance.growth~="up" and math.max(1,#list) or 1
  end
  for i,row in ipairs(list)do
   local index=math.floor((i-1)/per)+1
    if not cards[index]then cards[index]={label=order and "Raid members" or "Class priority",rows={}}end
   table.insert(cards[index].rows,row)
  end
 end
 return cards
end
local function firstEmpty(state)
 local used={};for _,row in ipairs(state.rows or {})do if row.pet~=1 then used[row.group or 0]=true end end
 for g=1,12 do if state.group_counts and state.group_counts[g+1]==0 or not state.group_counts and not used[g]then return g end end
end
local function manageClick(p,state,row,io)
 if row.pet==1 or state.settings.manage~=1 then return false end
 if io.alt and not io.ctrl and not io.shift then action(p,state,row.name,1,0);return true end
 if io.shift and not io.ctrl and not io.alt then
  if (row.group or 0)==0 then
   local g=firstEmpty(state);if g then action(p,state,row.name,1,g)else feedback("All twelve raid groups are occupied.")end
  else action(p,state,row.name,2,row.group or 0)end
  return true
 end
 if io.ctrl and not io.alt and not io.shift then
  if M.pending then action(p,state,M.pending.name,1,row.group or 0)
  else M.pending={name=row.name,revision=state.roster_revision};M.message="Selected "..row.name..". Choose a destination group.";deadline=nil end
  return true
 end
 return false
end
local function fit(text,width)
 if ui.CalcTextSize(text)<=width then return text end
 local at=#text
 while at>0 and ui.CalcTextSize(text:sub(1,at).."...")>width do
  at=at-1;while at>0 and (text:byte(at+1)&0xc0)==0x80 do at=at-1 end
 end
 return text:sub(1,at).."..."
end
local function target(p,state,row,pet)
 local r
 if pet and live(pet) then
  r=p.raidbars("select",state.roster_revision,row.spawn_id,row.incarnation,"cycle",pet.spawn_id,pet.incarnation)
 else
  r=p.raidbars("select",state.roster_revision,row.spawn_id,row.incarnation,"target")
 end
 if not (r and r.ok==1) then feedback(r and r.error or "That raid actor changed.")
 elseif not M.pending then feedback() end
end
local function menu(p,state,row,id)
 if not ui.BeginPopupContextItem(id)then return end
 ui.Text(row.name)
 if live(row)and ui.Selectable("Target##raidmenu:"..row.name)then target(p,state,row)end
 if row.pet~=1 and state.settings.manage==1 then
  if ui.Selectable("Move to ungrouped##raidmenu:"..row.name)then action(p,state,row.name,1,0)end
  if ui.Selectable("Promote group leader##raidmenu:"..row.name)then action(p,state,row.name,2,row.group or 0)end
  for g=1,12 do if ui.Selectable("Move to group "..g.."##raidmenu:"..row.name)then action(p,state,row.name,1,g)end end
 end
 if M.managed and M.managed.hasSettings() and ui.Selectable("Raid frame settings##raidmenu:"..row.name) then
  if not M.managed.openSettings() then BASTION_UI.raidbars=true end
 end
 ui.EndPopup()
end
local function legacyCaption(data,hp,available)
 if data.captionHP~=hp or data.captionWidth~=available then
  local suffix=percentSuffix[hp]
  local suffixWidth=ui.CalcTextSize(suffix)
  data.caption=suffixWidth>=available and fit(suffix,available)or fit(data.label,available-suffixWidth)..suffix
  data.captionHP,data.captionWidth=hp,available
 end
 return data.caption
end

local function compactCaption(data,row,available,appearance,font)
 if data.compactWidth~=available or data.compactFont~=font or data.compactStyle~=appearance then
  local name=appearance.roles and data.tag and data.tag.." "..data.name or data.name
  local class=appearance.classTags and row.pet~=1 and classes[row.class_id or 0]
  if class then name=name.." "..class end
  local _,currentFont=ui.CalcTextSize(name)
  data.compact=fit(name,available*(currentFont or font)/font)
  data.compactWidth,data.compactFont,data.compactStyle=available,font,appearance
 end
 return data.compact
end

local spells=hs and hs.UI and hs.UI.spells
local castFrame=spells and spells.ClickCastFrame
local preview={}
local buttons={[0]="Left","Right","Middle","Mouse 4","Mouse 5"}

-- Management owns single-modifier left clicks through release, even if
-- a modifier changes. Other buttons still use the character's bindings.
local function reserved(io)
 return (io.ctrl and 1 or 0)+(io.alt and 1 or 0)+(io.shift and 1 or 0)==1
end
local function clickCast(row,id,manage)
 if manage and press and press.id==id and reserved(press) then
  local io=ui.GetIO()
  if press.ctrl~=io.ctrl or press.alt~=io.alt or press.shift~=io.shift then press.cancelled=true end
  return
 end
 local used,info=castFrame(true,row.name,row.spawn_id,row.incarnation,preview)
 if used and press and press.id==id then press.cancelled=true end
 if manage and info and info.button==ui.Mouse.Left and reserved(ui.GetIO()) then info=nil end
 return used,info
end
local function castTip(info)
 local mods=info.mods
 local key=(mods&1~=0 and "Shift + " or "")..(mods&2~=0 and "Ctrl + " or "")..
  (mods&4~=0 and "Alt + " or "")..buttons[info.button]
 local stats=string.format("%g s  ·  %d mana",info.cast/1000,info.mana)
 if info.distance>=0 then stats=stats..string.format("  ·  %.0f units",info.distance) end
 ui.SetTooltip(info.name.."  →  "..info.member.."\n"..key.."\n"..stats..(info.reason~="" and "\n"..info.reason or ""))
end

local function interact(p,state,tile,hp,x,y,w,h,readiness,enabled,tooltips)
 if not (enabled or tooltips) then return false end
 local row,data=tile.row,tile.paint
 local pet=tile.pets and tile.pets[1]
 ui.SetCursorScreenPos(x,y)
 local hit=ui.InvisibleButton(data.button,w,h)
 if state.simulation and tile.quick then
  -- A sample press changes its own selection only. Never pass it to the
  -- real target, pet, context menu or raid-management paths below.
  local sim=state.simulation
  if not inHud then sim.dragItem() end
  if clicked(data.button,hit,true) and data.online then
   if sim.selected==data.name then sim.selected=nil else sim.selected=data.name end
   if ui.Invalidate then ui.Invalidate() end
  end
  local hovered=ui.IsItemHovered()
  if tooltips and hovered then ui.SetTooltip(data.label.."  ·  "..(data.classTag or "")..
   ((row.group or 0)>0 and "  ·  Group "..row.group or "  ·  Ungrouped")) end
  return hovered
 end
 if state.simulation then
  if inHud then clicked(data.button,hit,false) else state.simulation.dragItem() end
  return false
 end
 local selected=clicked(data.button,hit,enabled,pet)
 local hovered=ui.IsItemHovered()
 local used,info
 if castFrame and enabled and row.pet~=1 and data.online and row.name and live(row)
  and (hovered or ui.IsItemActive()) then
  used,info=clickCast(row,data.button,state.settings.manage==1)
 end
 if selected and not used and not manageClick(p,state,row,ui.GetIO()) and data.online then
  target(p,state,row,pet and pet.row)
 end
 if enabled and not used and hovered and inHud and M.managed.frameMenu and ui.IsItemClicked and ui.Mouse.Right
  and ui.IsItemClicked(ui.Mouse.Right) then
  frameMenu=M.managed.frameMenu()
 end
 if enabled and not used and not frameMenu then menu(p,state,row,data.menu) end
 if tooltips and hovered and info then castTip(info);return enabled end
 if tooltips and hovered then ui.SetTooltip(data.label..(row.pet==1 and " (pet)"or " - group "..(row.group or 0))..
  (hp~=127 and ""or "\nNo current health observation").."\nMana/endurance are shown only when received."..
  (readiness and "\nReady Check: "..Ready.detail(readiness)or "")..
  (M.message~="" and "\n"..M.message or ""))end
 return enabled and hovered
end

local function readyBadge(x,y,w,h,scale,badge,readiness)
 if badge<=0 then return end
 local bx,by=x+w-badge-3*scale,y+(h-badge)/2
 ui.DrawRectFilled(bx,by,bx+badge,by+badge,.055,.08,.11,.95,2*scale)
 local padding=badge*.18
 Ready.mark(bx+padding,by+padding,badge-padding*2,readiness.status)
end

local function bar(p,state,tile,x,y,w,h,scale,readiness,appearance,healthStyle,enabled,tooltips,uf,style,targetName)
 local row=tile.row
 if p then ui.SetCursorScreenPos(x,y) end
 if row.empty then
  if tile.quick then
   local hovered=false
   if enabled and not state.simulation and M.pending then
    if clicked(row.button,ui.InvisibleButton(row.button,w,h),enabled) then action(p,state,M.pending.name,1,row.group) end
    hovered=ui.IsItemHovered()
   end
   QuickStyle.empty(tile,x,y,w,h,scale,hovered)
   return
  end
  if style then
   local hovered=false
   if enabled and M.pending then
    if clicked(row.button,ui.InvisibleButton(row.button,w,h),enabled) then action(p,state,M.pending.name,1,row.group) end
    hovered=ui.IsItemHovered()
   end
   Style.empty(uf,style,x,y,w,h,scale,hovered)
  elseif clicked(row.button,ui.Button(row.button,w,h),enabled) and M.pending then action(p,state,M.pending.name,1,row.group)end
  return
 end
 local data=tile.paint
 local hp=health(row)
 if tile.quick then
  local hovered=interact(p,state,tile,hp,x,y,w,h,readiness,enabled,tooltips)
  local selected=state.simulation and state.simulation.selected or targetName
  -- A practice check can use the entire readout. In a real raid preserve
  -- the HP bar and reserve a separate lane for the vote.
  local badge=readiness and not state.simulation and (tile.quick.width<72 and 10 or 16)*scale or 0
  QuickStyle.draw(tile,x,y,w,h,scale,hp,percent[hp],roleOrder[row.class_id],hovered,
   data.online and selected==data.name,badge>0 and badge+3*scale or 0,state.simulation and readiness and readiness.status)
  readyBadge(x,y,w,h,scale,badge,readiness)
  return
 end
 local badge=readiness and math.max(0,math.min(16*scale,h-4*scale)) or 0
 if style then
  local hovered=interact(p,state,tile,hp,x,y,w,h,readiness,enabled,tooltips)
  Style.draw(uf,tile,style,x,y,w,h,scale,hovered,data.online and data.name==targetName,(tile.readyLane or 0)*scale)
  readyBadge(x,y,w,h,scale,badge,readiness)
  return
 end
 local alpha=tile.dim and .35 or 1
 local fill=hp==127 and healthUnknown or hp<=25 and healthCritical or hp<=50 and healthLow or healthGood
 local style=healthStyle
 if hp~=127 and style=="class" then fill=data.class or fill
 elseif hp>50 and hp~=127 and style=="subdued" then fill=healthUnknown end
 local fillAlpha=style=="class" and .46 or .9
 ui.PushStyleColor(ui.Col.PlotHistogram,fill[1],fill[2],fill[3],fillAlpha*alpha)
 ui.ProgressBar(hp==127 and 0 or hp/100,w,h,"")
 ui.PopStyleColor()
 local textColor=appearance and appearance.nameColor or ((state.settings.class_colors==1 or appearance and appearance.classColors) and data.online and data.class)
 if not textColor then textColor=data.online and nameLive or nameUnavailable end
 local available=w-8*scale-(badge>0 and badge+3*scale or 0)
 local textX=x+4*scale
 if tile.groupText then
  local font=math.min(12*scale,h-2*scale,available/3)
  if font>0 then
   local lane=font*1.5
   local gx=tile.groupRight and textX+available-lane or textX
   local gy=y+scale+(h-font-2*scale)*tile.groupY
   ui.DrawRectFilled(gx,gy,gx+lane,gy+font,.04,.06,.08,.8*alpha,2*scale)
   ui.DrawText(gx+(lane-font*.6*#tile.groupText)/2,gy,1,1,1,alpha,tile.groupText,font)
   available=available-lane-2*scale
   if not tile.groupRight then textX=textX+lane+2*scale end
  end
 end
 if appearance and appearance.compact then
  local font=math.min((appearance.font or 12)*scale,h-2*scale)
  local dy=y+(h-font)/2
  local readout=appearance.percent and percent[hp]
  local readoutWidth=readout and 2.8*font or 0
  if readout and available>readoutWidth then
   ui.DrawText(textX+available-readoutWidth,dy,.94,.94,.94,alpha,readout,font)
  else readoutWidth=0 end
  if appearance.showName~=false and available>readoutWidth then
   local label=compactCaption(data,row,available-readoutWidth,appearance,font)
   ui.DrawText(textX,dy,textColor[1],textColor[2],textColor[3],alpha,label,font)
  end
 else
  local caption=legacyCaption(data,hp,available)
  ui.DrawText(textX,y+math.max(0,(h-14*scale)/2),textColor[1],textColor[2],textColor[3],alpha,caption,14*scale)
 end
 readyBadge(x,y,w,h,scale,badge,readiness)
 interact(p,state,tile,hp,x,y,w,h,readiness,enabled,tooltips)
end

local function tilesFor(row,profile,group,visibility)
 if row.empty then return {row=row, pets=noRows} end
 local tile={row=row,paint=paint(row),dim=visibility[row]=="dim",pets=noRows}
 -- Roster order can change independently of subgroup membership.
 local anchor=profile and profile.groupAnchor
 if anchor and anchor~="off" and row.pet~=1 and (row.group or 0)>=1 and row.group<=12 then
  tile.groupText=tostring(row.group)
  tile.groupRight=anchor:sub(2)=="r"
  tile.groupY=anchor:sub(1,1)=="t" and 0 or anchor:sub(1,1)=="b" and 1 or .5
 end
 if row.pets and #row.pets>0 then
  local pets={}
  for _,pet in ipairs(row.pets) do
   local mode=profile and M.profiles.visibility(profile,pet,group) or "show"
   visibility[pet]=mode
   if mode~="hide" then pets[#pets+1]={row=pet,paint=paint(pet),dim=mode=="dim"} end
  end
  tile.pets=pets
 end
 return tile
end

local function dimension(appearance,s,key,legacy,default)
 local value=appearance and appearance[key] or s[legacy]
 return value and value>0 and value or default
end

local function stackHeight(cards,columns,gap)
 local height,line=0,0
 for i,card in ipairs(cards) do
  line=math.max(line,card.height)
  if i%columns==0 or i==#cards then height,line=height+line+gap,0 end
 end
 return height
end

local function wrapFlat(cards,maxHeight,memberGap)
 local wrapped={}
 for _,card in ipairs(cards) do
  if card.height<=maxHeight or #card.rows<=1 then
   wrapped[#wrapped+1]=card
  else
   local column
   for _,tile in ipairs(card.rows) do
    local extent=tile.extent+memberGap
    if not column or (column.height+extent>maxHeight and #column.rows>0) then
     column={label=card.label,heading=card.heading,header=card.header,height=card.header,rows={}}
     wrapped[#wrapped+1]=column
    end
    tile.offset=column.height
    column.rows[#column.rows+1]=tile
    column.height=column.height+extent
   end
  end
 end
 return wrapped
end

-- Keep subgroup identity separate from its visual slot. Empty groups collapse
-- before positioning, and an incomplete last row stays on the growth edge.
local function positionCards(cards,columns,cardWidth,horizontalGap,inset,contentHeight,groupGap,growth)
 local vertical=growth=="up" or growth=="down"
 local rows=math.ceil(#cards/columns)
 local heights,tops={},{}
 local column,line=0,0
 for i,card in ipairs(cards) do
  local col=vertical and column or (i-1)%columns
  local row=vertical and line or math.floor((i-1)/columns)
  if vertical then
   -- Distribute an incomplete last row across the requested columns.
   line=line+1
   if line>=(#cards+columns-1-column)//columns then column,line=column+1,0 end
  end
  if growth=="left" then col=columns-1-col end
  if growth=="up" then row=rows-1-row end
  card.line=row+1
  heights[card.line]=math.max(heights[card.line] or 0,card.height)
  card.x=math.floor(col*(cardWidth+horizontalGap)+inset+.5)
 end
 for line,h in ipairs(heights) do
  tops[line]=contentHeight
  contentHeight=contentHeight+h+groupGap
 end
 for _,card in ipairs(cards) do
  card.y=math.floor(tops[card.line]+(growth=="up" and heights[card.line]-card.height or 0)+.5)
 end
 return contentHeight
end

local function indexTiles(cards,grouped)
 local tiles,previous={},nil
 for _,card in ipairs(cards) do
  if grouped then previous=nil end
  for _,tile in ipairs(card.rows) do
   if not tile.row.empty then
    tiles[tile.row]=tile
    tile.previous=previous
    if previous then tiles[previous].following=tile.row end
    previous=tile.row
    for _,pet in ipairs(tile.pets) do tiles[pet.row]=pet;pet.nested=true end
   end
  end
 end
 return tiles
end

local function measure(state,s,scale,readiness,appearance,profile,uf,style,petStyle,matchedWidth,io,editorHeight,preview)
 local visibility={}
 local cards=M.cards(state,appearance,profile,visibility)
 local columns=math.max(1,math.min(#cards,appearance and appearance.columns or s.columns or 6))
 local width=dimension(appearance,s,"width","bar_width",150)*scale
 local height=dimension(appearance,s,"height","bar_height",28)*scale
 local compact=appearance and appearance.compact
 local inset=(compact and 1 or 4)*scale
 local groupGap=(appearance and appearance.groupGap or 6)*scale
 local horizontalGap=appearance and groupGap or 4*scale
 -- A fixed-width frame reserves its gutter before measuring cards so they stay fully visible while scrolling.
 local frameWidth=matchedWidth or appearance and appearance.fitWidth and appearance.fitWidth*scale
 if frameWidth then frameWidth=math.max(1,math.min(io.width,frameWidth)) end
 local scrollbar=(matchedWidth or uf and frameWidth) and 12*scale
 local fitWidth=frameWidth and frameWidth-(scrollbar or 0)
 local windowPadding=fitWidth and math.max(0,math.min((appearance and appearance.padding or 8)*scale,(fitWidth-42*scale)/2))
 if fitWidth then
  local interior=fitWidth-2*windowPadding
  if uf or matchedWidth then
   -- A narrow attachment is usually a single-member Party frame. Wrap subgroups instead of clipping the card grid.
   local minCardWidth=100*scale+2*inset
   columns=math.min(columns,math.max(1,math.floor((interior+horizontalGap)/(minCardWidth+horizontalGap))))
  end
  width=math.max(42*scale,(interior-(columns-1)*horizontalGap)/columns-2*inset)
 elseif uf then
  windowPadding=math.min(8*scale,math.max(0,(io.width-42*scale)/2))
  width=math.min(width,math.max(1,io.width-2*windowPadding-2*inset))
 end
 local petWidth=(s.pet_width or 0)>0 and math.min(s.pet_width*scale,width) or width
 if not appearance and (s.pet_width or 0)>0 then petWidth=s.pet_width*scale end
 local petHeight=dimension(nil,s,"height","pet_height",12)*scale
 local memberGap=(appearance and appearance.memberGap or 4)*scale
 local cardWidth=math.max(width,petWidth)+2*inset
 local memberGrid=appearance and appearance.id and not appearance.grouped
 local headerHeight=(memberGrid or appearance and appearance.headings==false and s.manage~=1) and 0 or ((uf and 22 or compact and 15 or 30)*scale)
 local mana=s.mana==1
 local endurance=s.endurance==1
 if appearance then mana,endurance=appearance.mana,appearance.endurance end
 local title=appearance and appearance.title
 local hasMember=false
 local minHeight,maxHeight
 local activeIds=style and {}
 for i,card in ipairs(cards)do
  local counts=readiness and card.group and readiness.groups[card.group]
  card.heading=headerHeight
  card.header=headerHeight
  if counts and headerHeight>0 then card.header=card.header+14*scale end
  if headerHeight>0 then card.button=card.label.."##raidgroup:"..i end
  local offset=card.header
  for j,row in ipairs(card.rows) do
   local tile=tilesFor(row,profile,state.local_group or 0,visibility)
   card.rows[j]=tile
   tile.offset=offset
   tile.mana=mana and not row.empty and row.pet~=1
   tile.endurance=endurance and not row.empty and row.pet~=1
   hasMember=hasMember or (not row.empty and row.pet~=1)
   if style then
    if readiness and not row.empty and row.pet~=1 then tile.readyLane=19 end
    if preview then tile.drawId="##raidpreview:"..i..":"..j end
    if row.pet==1 then tile.height=Style.layout(uf,tile,petStyle,petWidth,petHeight,scale)
    else tile.height=Style.layout(uf,tile,style,width,height,scale) end
    if preview and not row.empty and row.pet~=1 then
     minHeight=math.min(minHeight or tile.height,tile.height)
     maxHeight=math.max(maxHeight or tile.height,tile.height)
    end
    tile.extent=tile.height
    if tile.paint then activeIds[tile.paint.button]=true end
    for k,pet in ipairs(tile.pets) do
     if preview then pet.drawId=tile.drawId..":pet"..k end
     pet.height=Style.layout(uf,pet,petStyle,petWidth,petHeight,scale)
     tile.extent=tile.extent+pet.height+2*scale
     activeIds[pet.paint.button]=true
    end
   else
    local resources=(tile.mana and 1 or 0)+(tile.endurance and 1 or 0)
    tile.extent=(row.pet==1 and petHeight or height)+resources*5*scale+#tile.pets*(petHeight+2*scale)
   end
   offset=offset+tile.extent+memberGap
  end
  card.height=offset
 end
 local contentHeight=(readiness and 20*scale or 0)+(title and 20*scale or 0)+(s.manage==1 and 20*scale or 0)
 if uf and appearance then
  local available=io.width-2*windowPadding
  local availableHeight=io.height-contentHeight-2*windowPadding-editorHeight
  local autoWrap=not appearance.id and not fitWidth
  if autoWrap and not appearance.grouped then cards=wrapFlat(cards,availableHeight-groupGap,memberGap) end
  local maximum=fitWidth and columns or math.max(1,math.min(#cards,math.floor((available+horizontalGap)/(cardWidth+horizontalGap))))
  columns=math.min(columns,maximum)
  while autoWrap and columns<maximum and stackHeight(cards,columns,groupGap)>availableHeight do columns=columns+1 end
 end
 contentHeight=positionCards(cards,columns,cardWidth,horizontalGap,inset,contentHeight,memberGrid and 0 or groupGap,appearance and appearance.growth)
 if uf and not preview then
  for id in pairs(styledIds) do if not activeIds[id] then uf.Reset(id) end end
  styledIds=activeIds
 end
 local contentWidth=columns*cardWidth+(columns-1)*horizontalGap
 return {cards=cards,width=width,height=height,petWidth=petWidth,petHeight=petHeight,cardWidth=cardWidth,
  visibility=visibility,tiles=indexTiles(cards,s.manage==1 or appearance and appearance.grouped),contentWidth=contentWidth,contentHeight=contentHeight,
  naturalW=contentWidth+(windowPadding and 2*windowPadding or (compact and 18 or 22)*scale),
  naturalH=contentHeight+1+(windowPadding and 2*windowPadding or (compact and 16 or 44)*scale),
  windowPadding=windowPadding,scrollbar=scrollbar,appearance=appearance,title=title,
  hasMember=hasMember,style=style,petStyle=petStyle,minHeight=minHeight,maxHeight=maxHeight,
  sensitive=profile and M.profiles.vitalSensitive(profile),sortHealth=memberOrder(appearance,profile)==byHealth,
  sortGrouped=appearance and appearance.grouped,healthStyle=appearance and appearance.healthStyle or profile and profile.healthStyle,
  countTitle=state.raid_count and "Raid  ·  "..state.raid_count.."/72" or "Raid"}
end

-- Check only rows reported by the delta. A hidden or skipped paint may
-- leave the grid older than the delta's base, requiring a full remeasure.
local function vitalsChanged(state,measured,profile,uf,scale)
 if not state.changedRows or state.changedFrom~=layoutRevision then return true end
 for _,row in ipairs(state.changedRows) do
  local tile=measured.tiles[row]
  local prior=measured.visibility[row]
  if measured.sensitive and prior then
   local mode=M.profiles.visibility(profile,row,state.local_group or 0)
   if mode~=prior then
    if prior=="hide" or mode=="hide" then return true end
    measured.visibility[row]=mode
    if tile then tile.dim=mode=="dim" end
   end
  end
  if tile then
   if measured.sortHealth and (tile.previous and byHealth(row,tile.previous)
    or tile.following and byHealth(tile.following,row)) then return true end
   if measured.style then
    local height
    if tile.nested or row.pet==1 then
     height=Style.layout(uf,tile,measured.petStyle,measured.petWidth,measured.petHeight,scale)
    else
     height=Style.layout(uf,tile,measured.style,measured.width,measured.height,scale)
    end
    if height~=tile.height then return true end
   end
  end
 end
 return false
end
local function resource(tile,index,x,y,w,scale)
 local row=tile.row
 local color=resourceColors[index]
 if row[color[2]]==1 then
  ui.SetCursorScreenPos(x,y)
  ui.PushStyleColor(ui.Col.PlotHistogram,color[3],color[4],color[5],tile.dim and .35 or 1)
  ui.ProgressBar(math.max(0,math.min(100,row[color[1]] or 0))/100,w,4*scale,"")
  ui.PopStyleColor()
 end
 return y+5*scale
end

local function appearanceFor(state,s,profile,managed)
 local count=state.raid_count or #(state.roster_members or state.rows or noRows)
 local preset=profile and M.profiles.preset(profile,count)
 local appearance
 if preset then
  appearance={}
  for key,value in pairs(preset) do appearance[key]=value end
 end
 if appearance then appearance.compact=true end
 if managed and M.managed then appearance=M.managed.appearance(managed,appearance,s) end
 if appearance and s.manage==1 then appearance.grouped=true end
 return appearance
end

local function editPosition(uf,style,p,s,set,io,scale,x,y,w,h,left,top,width)
 local moving,done=Style.editor(uf,style,left,top,width,scale)
 if done then
  nativeDrag=nil
  set(p,"edit",0)
 elseif moving and ui.GetMousePos and ui.IsMouseDown(ui.Mouse.Left) then
  local mouseX,mouseY=ui.GetMousePos()
  if not nativeDrag then nativeDrag={startX=x,startY=y,mouseX=mouseX,mouseY=mouseY} end
  local move=nativeDrag
  move.x=math.max(0,math.min(move.startX+mouseX-move.mouseX,io.width-w))
  move.y=math.max(0,math.min(move.startY+mouseY-move.mouseY,io.height-h))
 elseif nativeDrag then
  local move=nativeDrag
  nativeDrag=nil
  if move.x~=move.startX then
   local leftValue=math.floor(move.x/scale+.5)
   if leftValue~=(s.left or 0) then set(p,"left",leftValue) end
  end
  if move.y~=move.startY then
   local topValue=math.floor(move.y/scale+.5)
   if topValue~=(s.top or 0) then set(p,"top",topValue) end
  end
 end
end

-- The same measured positions drive the live window, Arrange and Design.
-- The preview has a separate identity namespace and never registers buttons.
local function addHit(hits,tile,x,y,w,h)
 if y>=hits.bottom then return end
 h=math.min(h,hits.bottom-y)
 local i=hits.count+1
 local hit=hits[i] or {}
 hit.x,hit.y,hit.w,hit.h,hit.row=x,y,w,h,tile.row
 hits[i],hits.count=hit,i
end

local function drawCards(measured,p,state,uf,readiness,scale,ox,oy,w,enabled,tooltips,left,top,right,bottom,ratio,hits)
 ratio=ratio or 1
 local s,appearance,clip=state.settings,measured.appearance,left~=nil
 local width,petWidth=measured.width*ratio,measured.petWidth*ratio
 if s.manage==1 then
  local message=p and M.message~="" and M.message or "Raid management"
  ui.DrawText(ox+4*scale,oy+2*scale,.96,.77,.44,1,fit(message,math.max(1,w-10*scale)),12*scale)
 end
 local headingY=oy+(s.manage==1 and 20*scale or 0)
 if measured.title then
  if uf then Style.heading(uf,measured.style,measured.countTitle,nil,ox,headingY,measured.contentWidth*ratio,19*scale,scale,measured)
  else ui.DrawText(ox+4*scale,headingY+2*scale,.94,.9,.82,1,measured.countTitle,13*scale) end
 end
 if readiness and w>110*scale then
  local ry=headingY+(measured.title and 20*scale or 0)
  local label=readiness.phase=="active" and "Ready check" or "Ready results"
  ui.DrawText(ox+4*scale,ry+2*scale,.96,.77,.44,1,label,12*scale)
  Ready.compactCounts(readiness.totals,ox+81*scale,ry+2*scale,math.min(140*scale,w-96*scale),scale)
 end
 local character=p and not state.simulation and hs and hs.UI and hs.UI.character
 local targetName=measured.style and measured.style.selection and character and character.Label and character.Label(28)
 for _,card in ipairs(measured.cards) do
  local bx,by=ox+card.x*ratio,oy+card.y*ratio
  local visibleColumn=not clip or (bx<right and bx+measured.cardWidth*ratio>left)
  if visibleColumn and card.header>0 and (not clip or (by<bottom and by+card.height*ratio>top)) then
   local compact=appearance and appearance.compact
   if uf then
    if enabled and M.pending and card.group~=nil then
     ui.SetCursorScreenPos(bx,by)
     if clicked(card.button,ui.InvisibleButton(card.button,width,card.heading),enabled) then action(p,state,M.pending.name,1,card.group) end
    end
    Style.heading(uf,measured.style,card.title or card.label,card.count,bx,by,width,card.heading*ratio,scale,card)
   else
    ui.DrawRectFilled(bx-2*scale,by,bx+measured.cardWidth-2*scale,by+card.height,.06,.07,.09,.65,4*scale)
    local buttonHeight=(compact and 14 or 22)*scale
    ui.SetCursorScreenPos(bx,by+(compact and 0 or 4)*scale)
    if clicked(card.button,ui.Button(card.button,width,buttonHeight),enabled) and M.pending and card.group~=nil then
     action(p,state,M.pending.name,1,card.group)
    end
   end
   local counts=readiness and card.group and readiness.groups[card.group]
   if counts then Ready.compactCounts(counts,bx,by+(uf and card.heading*ratio or (compact and 15 or 28)*scale),width,scale) end
  end
  if visibleColumn then
   for _,tile in ipairs(card.rows) do
    local yy=by+tile.offset*ratio
    if not clip or (yy<bottom and yy+tile.extent*ratio>top) then
     local actor=tile.paint
     local member=readiness and actor and tile.row.pet~=1 and actor.folded and readiness.members[actor.folded]
     local isPet=tile.row.pet==1
     local tileWidth=isPet and petWidth or width
     local tileHeight=(tile.height or isPet and measured.petHeight or measured.height)*ratio
     if hits and not tile.row.empty then addHit(hits,tile,bx,yy,tileWidth,tileHeight) end
     bar(p,state,tile,bx,yy,tileWidth,tileHeight,scale,member,appearance,measured.healthStyle,enabled,tooltips,uf,
      isPet and measured.petStyle or measured.style,targetName)
     local resourceY=yy+tileHeight
     if not uf then
      if tile.mana then resourceY=resource(tile,1,bx,resourceY,width,scale) end
      if tile.endurance then resourceY=resource(tile,2,bx,resourceY,width,scale) end
     end
     for _,pet in ipairs(tile.pets) do
      local petHeight=(pet.height or measured.petHeight)*ratio
      if hits then addHit(hits,pet,bx,resourceY,petWidth,petHeight) end
      bar(p,state,pet,bx,resourceY,petWidth,petHeight,scale,nil,appearance,measured.healthStyle,enabled,tooltips,uf,measured.petStyle,targetName)
      resourceY=resourceY+petHeight+2*scale
     end
    end
   end
  end
 end
 if p then ui.SetCursorScreenPos(ox,oy+measured.contentHeight);ui.Dummy(measured.contentWidth,1) end
end

local previewHits,previewCache={},{}
function M.preview(state,profile,managed,x,y,w,h,scale,readiness)
 if profile and profile.quick and state and state.settings and w>0 and h>0 then
  return QuickHud.preview(M,QuickStyle,bar,tilesFor,state,profile,x,y,w,h,scale or 1,readiness)
 end
 local uf=Style.renderer()
 if not uf or not state or not state.settings or w<=0 or h<=0 then return 0,0,noRows end
 local io=ui.GetIO()
 scale=scale or io.uiScale or 1
 managed=managed or noRows
 local s=state.settings
 local aw
 if managed.match and managed.attach and ui.managed_frame_rect then
  local _,_,width=ui.managed_frame_rect(managed.attach)
  if width then aw=math.min(io.width,math.max(100*scale,width)) end
 end
 local cache=previewCache
 if cache.state~=state or cache.settings~=s or cache.revision~=state.display_revision or cache.uf~=uf
  or cache.managed~=managed or cache.profile~=profile or cache.readiness~=readiness or cache.scale~=scale
  or cache.width~=io.width or cache.height~=io.height or cache.attachment~=aw or cache.font~=io.fontRevision then
  local appearance=appearanceFor(state,s,profile,managed)
  local style,petStyle=Style.config(uf,managed,appearance,s)
  cache.layout=measure(state,s,scale,readiness,appearance,profile,uf,style,petStyle,aw,io,0,true)
  cache.state,cache.settings,cache.revision,cache.uf=state,s,state.display_revision,uf
  cache.managed,cache.profile,cache.readiness,cache.scale=managed,profile,readiness,scale
  cache.width,cache.height,cache.attachment,cache.font=io.width,io.height,aw,io.fontRevision
 end
 local sample=cache.layout
 local frameW=math.min(io.width,math.max(100*scale,sample.naturalW+(sample.scrollbar or 0)))
 -- Fixed frames scroll on the HUD. Show the same viewport in Design while
 -- retaining the full roster preview for automatically sized presets.
 local fixed=managed["extra.geometry"] and managed.height
 local frameH=fixed and math.min(io.height,math.max(20,fixed)*scale) or sample.naturalH
 local ratio=math.min(1,w/math.max(1,frameW),h/math.max(1,frameH))
 local padding=(sample.windowPadding or 0)*ratio
 local right,bottom=x+frameW*ratio,y+frameH*ratio
 previewHits.count,previewHits.bottom=0,bottom
 Style.beginPaint()
 ui.PushClipRect(x,y,right,bottom,true)
 if ui.SetWindowFontScale then ui.SetWindowFontScale(scale*ratio/(io.uiScale or 1)) end
 drawCards(sample,nil,state,uf,readiness,scale*ratio,x+padding,y+padding,frameW*ratio,false,false,x,y,right,bottom,ratio,previewHits)
 if ui.SetWindowFontScale then ui.SetWindowFontScale(1) end
 ui.PopClipRect()
 if fixed then
  ui.DrawRect(x,y,right,bottom,.42,.61,.76,.65,2,1)
  if sample.naturalH>frameH+.5 then
   ui.DrawRectFilled(right-6*scale*ratio,y,right,y+frameH*ratio*frameH/sample.naturalH,.42,.61,.76,.65,2)
  end
 end
 for i=previewHits.count+1,#previewHits do previewHits[i]=nil end
 return frameW,frameH,previewHits,sample.width,sample.minHeight,sample.maxHeight
end

local hudOptions={}
local function drawHud(x,y,w,h,scale,editing)
 local opts=hudOptions
 checkedDrag=false
 if editing then cancel() end
 opts.live=not editing and opts.state.settings.edit~=1
 local pad=layout.windowPadding or 0
 local overflow=layout.naturalH>h+.5
 local ox,oy=x+pad,y+pad
 local visible=true
 if overflow then
  ui.SetCursorScreenPos(x,y)
  ui.PushStyleVar(ui.StyleVar.WindowPadding,0,0)
  ui.PushStyleVar(ui.StyleVar.ScrollbarSize,opts.scrollbar or 12*scale)
  visible=ui.BeginChild("##raid-scroll",w,h,false)
  local cx,cy=ui.GetCursorScreenPos()
  ox,oy=cx+pad,cy+pad
 end
 if visible then
  Style.beginPaint()
  drawCards(layout,opts.plugin,opts.state,opts.uf,opts.ready,scale,ox,oy,w,
   not editing and opts.enabled,not editing and opts.tooltip,x,y,x+w,y+h)
 end
 if overflow then ui.EndChild();ui.PopStyleVar(2) end
 opts.live=opts.live and visible
end

local function quickWindow(opts,body)
 inHud,checkedDrag=true,false
 local visible,owner=M.managed.window(opts,body)
 inHud=false
 return visible,owner
end

function M.draw(p,state,scale,set,readiness,profile,managed)
 local s=state.settings or noRows
 if profile and profile.quick and s.manage~=1 and s.edit~=1 and state.available==1 then
  beginInput(state,false)
  local drawn,owner=QuickHud.draw(M,QuickStyle,bar,tilesFor,p,state,readiness,profile,managed,scale,set,quickWindow)
  endInput()
  if not drawn and not state.simulation then cancel() end
  return drawn,owner
 end
 QuickHud.clear()
 if state.available~=1 or s.enabled~=1 or #(state.rows or noRows)==0 then M.clear();return end
 beginInput(state,s.edit==1)
 local io=ui.GetIO()
 local pack=managed and M.managed
 local hosted=pack and pack.hasWindow and pack.hasWindow()
 scale=scale or hosted and pack.scale and pack.scale() or io.uiScale or 1
 local groups=0
 if readiness then
  groups=1
  for group=0,12 do if readiness.groups[group] then groups=groups|(1<<(group+1)) end end
 end
 local revision=state.display_revision
 local uf=managed and Style.renderer()
 local edit=s.edit==1
 -- A managed offset would override a legacy drag as soon as Edit closed.
 -- The pack alone can commit a managed position.
 if edit and pack and (hosted or (managed.anchor and managed.anchor~="Default layout")
   or (managed.attach and managed.attach~="Screen") or (managed.x or 0)~=0 or (managed.y or 0)~=0) then
  if (pack.openArrange and pack.openArrange()) or pack.openSettings() then set(p,"edit",0) end
  edit=false
 end
 local editorHeight=uf and edit and 27*scale or 0
 if editorHeight==0 then nativeDrag,nativeEditing=nil,nil end
 local ax,ay,aw,ah
 if managed then
  if edit then M.managed.clearAnchor()
  else ax,ay,aw,ah=M.managed.reference(managed,io,scale,s.hide_group==1) end
 end
 local matchedWidth=managed and managed.match and aw and math.min(io.width,math.max(100*scale,aw))
 local newAppearance=not revision or layoutState~=state or layoutProfile~=profile or layoutManaged~=managed
  or (uf~=nil)~=(layout and layout.style~=nil or false)
 if newAppearance or layoutScale~=scale or layoutReady~=groups or layoutMatchedWidth~=matchedWidth
  or layoutEditorHeight~=editorHeight or uf and (layoutScreenWidth~=io.width or layoutScreenHeight~=io.height)
  or (layoutRevision~=revision and vitalsChanged(state,layout,profile,uf,scale)) then
  local appearance=newAppearance and appearanceFor(state,s,profile,managed)
  if not newAppearance then appearance=layout.appearance end
  local style,petStyle
  if uf then style,petStyle=Style.config(uf,managed,appearance,s) end
  layout=measure(state,s,scale,readiness,appearance,profile,uf,style,petStyle,matchedWidth,io,editorHeight)
  layoutState,layoutScale,layoutReady,layoutProfile,layoutManaged=state,scale,groups,profile,managed
  layoutMatchedWidth=matchedWidth
  layoutScreenWidth,layoutScreenHeight,layoutEditorHeight=io.width,io.height,editorHeight
 end
 layoutRevision=revision
 if #layout.cards==0 then cancel();return end

 local naturalW,naturalH=layout.naturalW,layout.naturalH
 naturalH=naturalH+editorHeight
 local appearance=layout.appearance
 local w,h=naturalW,naturalH
 if not uf and (not appearance or appearance.useLegacySize or edit) then
  if (s.right or 0)>(s.left or 0) then w=(s.right-s.left)*scale end
  if (s.bottom or 0)>(s.top or 0) then h=(s.bottom-s.top)*scale end
 end
 local x,y=(s.left or 0)*scale,(s.top or 0)*scale
 if nativeDrag then x,y=nativeDrag.x,nativeDrag.y end
 if managed and not edit then
  x,y,w,h=M.managed.place(managed,io,scale,x,y,w,h,ax,ay,aw,ah,matchedWidth)
 end
 w=math.min(io.width,math.max(100*scale,w));h=math.min(io.height,math.max((appearance and 20 or 100)*scale,h))
 local scrollbar=layout.scrollbar
 if uf and not edit and naturalH>h+.5 and not scrollbar then
  scrollbar=12*scale
  w=math.min(io.width,w+scrollbar)
 end
 x=math.max(0,math.min(x,io.width-w));y=math.max(0,math.min(y,io.height-h))
 local clickThrough=not state.simulation and (s.clickthrough==1 or managed and managed.clickThrough or false)
 local enabled=not edit and s.edit~=1 and s.clickable==1 and not clickThrough
 local tooltips=not edit and (state.simulation~=nil or not managed or managed.tooltip~=false)
 if not enabled then cancel() end
 if hosted and uf then
  local opts=hudOptions
  opts.width,opts.height,opts.scale,opts.scrollbar=w,h,scale,scrollbar
  opts.placeX,opts.placeY=(s.left or 0)*scale,(s.top or 0)*scale
  opts.shown,opts.hideParty=true,s.hide_group==1 and layout.hasMember and not clickThrough
  opts.enabled,opts.clickThrough,opts.tooltip=enabled,clickThrough,tooltips
  opts.plugin,opts.state,opts.ready,opts.uf,opts.live=p,state,readiness,uf,false
  inHud=true
  local visible,owner=pack.window(opts,drawHud)
  inHud=false
  opts.plugin,opts.state,opts.ready=nil,nil,nil
  if visible~=nil then
   endInput()
   if not visible then cancel() end
   return visible and opts.live and layout.hasMember and not clickThrough,owner
  end
 end
 local legacyEdit=edit and not uf
 if state.simulation then x,y=state.simulation.place(p,set,x,y,w,h,io,scale) end
 ui.SetNextWindowPos(x,y,legacyEdit and ui.Cond.Appearing or ui.Cond.Always)
 ui.SetNextWindowSize(w,h,legacyEdit and ui.Cond.Appearing or ui.Cond.Always)
 local alpha=(s.background or 80)/100
 ui.SetNextWindowBgAlpha(managed and managed.opacity and managed.opacity/100 or alpha)

 local flags=ui.WindowFlags.NoSavedSettings|ui.WindowFlags.NoCollapse
 if editorHeight==0 and (not uf and not scrollbar or naturalW>w+.5) then flags=flags|(ui.WindowFlags.HorizontalScrollbar or 0) end
 if not legacyEdit then
  flags=flags|ui.WindowFlags.NoResize|ui.WindowFlags.NoTitleBar|ui.WindowFlags.NoMove|ui.WindowFlags.NoFocusOnAppearing
  if uf then flags=flags|ui.WindowFlags.NoBackground end
  if clickThrough and not edit then flags=flags|ui.WindowFlags.NoInputs end
 end
 if editorHeight>0 and naturalH<=h+.5 then flags=flags|ui.WindowFlags.NoScrollbar|ui.WindowFlags.NoScrollWithMouse end
 if layout.windowPadding then ui.PushStyleVar(ui.StyleVar.WindowPadding,layout.windowPadding,layout.windowPadding) end
 if scrollbar then ui.PushStyleVar(ui.StyleVar.ScrollbarSize,scrollbar) end
 local visible=ui.Begin("Bastion raid bars###bastionraidbars",nil,flags)
 if visible then
  if uf then Style.beginPaint() end
  if M.managed then M.managed.publish() end
  local clip=naturalW>w+.5 or naturalH>h+.5
  local left,top,right,bottom
  if clip then
   left,top=ui.GetWindowPos()
   local ww,hh=ui.GetWindowSize()
   right,bottom=left+ww,top+hh
  end
  local ox,oy=ui.GetCursorScreenPos()
  if editorHeight>0 then
   if not nativeEditing and ui.SetScrollY then ui.SetScrollY(0) end
   nativeEditing=true
   local wx,wy=ui.GetWindowPos()
   local padding=layout.windowPadding or 0
   editPosition(uf,layout.style,p,s,set,io,scale,x,y,w,h,wx+padding,wy+padding,math.max(1,w-2*padding))
   oy=oy+editorHeight
  end
  drawCards(layout,p,state,uf,readiness,scale,ox,oy,w,enabled,tooltips,left,top,right,bottom)
  if legacyEdit and not ui.IsMouseDown(ui.Mouse.Left)then
   local px,py=ui.GetWindowPos();local ww,hh=ui.GetWindowSize()
   local left,top=math.floor(px/scale+.5),math.floor(py/scale+.5)
   local right,bottom=left+math.floor(ww/scale+.5),top+math.floor(hh/scale+.5)
   if math.abs(left-(s.left or 0))>1 then set(p,"left",left) end
   if math.abs(top-(s.top or 0))>1 then set(p,"top",top) end
   if math.abs(right-(s.right or 0))>1 then set(p,"right",right) end
   if math.abs(bottom-(s.bottom or 0))>1 then set(p,"bottom",bottom) end
  end
 end
 endInput()
 ui.End()
 if scrollbar then ui.PopStyleVar() end
 if layout.windowPadding then ui.PopStyleVar() end
 return visible and layout.hasMember and not edit and not clickThrough
end
return M
