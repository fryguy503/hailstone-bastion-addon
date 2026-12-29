-- The live raid display uses copied host observations. Drawing never targets or polls remote actors.
local Ready=dofile("lib/raid_ready_check.lua")
local QuickStyle=dofile("lib/raidbar_quick_style.lua")
local QuickHud=dofile("lib/raidbar_quick_hud.lua")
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
local layout,layoutState,layoutScale,layoutReady,layoutProfile,layoutManaged
local metadata=setmetatable({},{__mode="k"})
local percent,percentSuffix={[127]="—"},{[127]="  unavailable"}
for hp=0,100 do percent[hp]=hp.."%";percentSuffix[hp]="  "..percent[hp] end
local press,feedbackRevision,managing,deadline

local function feedback(message)
 M.message=message or ""
 deadline=message and ((ui.Clock or ui.GetTime)()+5) or nil
 if deadline and ui.RedrawIn then ui.RedrawIn(5) end
end

local function cancel()
 M.pending,press=nil,nil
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
 if not enabled then return false end
 local active=ui.IsItemActive and ui.IsItemActive()
 if active and ui.IsItemClicked and ui.IsItemClicked(ui.Mouse.Left) then
  local io=ui.GetIO()
  press={id=id,ctrl=io.ctrl,alt=io.alt,shift=io.shift,pet=pet and pet.paint.button}
 end
 if press and press.id==id then
  press.seen=true
  if active and ui.IsMouseDragging and ui.IsMouseDragging(ui.Mouse.Left) then press.cancelled=true end
 end
 if not hit then return false end
 -- Keyboard/controller activation has no preceding mouse press.
 if not press then return not (ui.IsMouseReleased and ui.IsMouseReleased(ui.Mouse.Left)) end
 local io=ui.GetIO()
 return press.id==id and not press.cancelled and press.alt==io.alt and press.ctrl==io.ctrl and press.shift==io.shift
  and press.pet==(pet and pet.paint.button)
end

function M.clear()
 QuickHud.clear()
 cancel()
 if layoutState or M.pending then
  layout,layoutState,layoutScale,layoutReady,layoutProfile,layoutManaged,M.pending=nil,nil,nil,nil,nil,nil,nil
  metadata=setmetatable({},{__mode="k"})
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
    table.insert(cards,{group=g,label="Group "..g.."  "..occupied.."/6",rows=rows})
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
  sim.dragItem()
  if clicked(data.button,hit,true) and data.online then
   if sim.selected==data.name then sim.selected=nil else sim.selected=data.name end
   if ui.Invalidate then ui.Invalidate() end
  end
  local hovered=ui.IsItemHovered()
  if tooltips and hovered then ui.SetTooltip(data.label.."  ·  "..(data.classTag or "")..
   ((row.group or 0)>0 and "  ·  Group "..row.group or "  ·  Ungrouped")) end
  return hovered
 end
 if state.simulation then state.simulation.dragItem();return false end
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
 if enabled and not used then menu(p,state,row,data.menu) end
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
 ui.SetCursorScreenPos(x,y)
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
  if clicked(row.button,ui.Button(row.button,w,h),enabled) and M.pending then action(p,state,M.pending.name,1,row.group)end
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
 local badge=readiness and math.max(0,math.min(16*scale,h-4*scale)) or 0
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

local function measure(state,s,scale,readiness,appearance,profile,io)
 local visibility={}
 local cards=M.cards(state,appearance,profile,visibility)
 local columns=math.max(1,math.min(#cards,appearance and appearance.columns or s.columns or 6))
 local width=dimension(appearance,s,"width","bar_width",150)*scale
 if appearance and appearance.fitWidth then
  width=math.max(42*scale,(appearance.fitWidth-(appearance.padding or 8)*2-(columns-1)*(appearance.groupGap or 4)-2*columns)*scale/columns)
 end
 local height=dimension(appearance,s,"height","bar_height",28)*scale
 local petWidth=(s.pet_width or 0)>0 and math.min(s.pet_width*scale,width) or width
 if not appearance and (s.pet_width or 0)>0 then petWidth=s.pet_width*scale end
 local petHeight=dimension(nil,s,"height","pet_height",12)*scale
 local compact=appearance and appearance.compact
 local inset=(compact and 1 or 4)*scale
 local groupGap=(appearance and appearance.groupGap or 6)*scale
 local horizontalGap=appearance and groupGap or 4*scale
 local memberGap=(appearance and appearance.memberGap or 4)*scale
 local cardWidth=math.max(width,petWidth)+2*inset
 if appearance then
  local available=math.max(1,io.width-18*scale)
  columns=math.min(columns,math.max(1,math.floor((available+horizontalGap)/(cardWidth+horizontalGap))))
 end
 local memberGrid=appearance and appearance.id and not appearance.grouped
 local headerHeight=(memberGrid or appearance and appearance.headings==false and s.manage~=1) and 0 or ((compact and 15 or 30)*scale)
 local mana=s.mana==1
 local endurance=s.endurance==1
 if appearance then mana,endurance=appearance.mana,appearance.endurance end
 local title=appearance and appearance.title
 local hasMember=false
 for i,card in ipairs(cards)do
  local counts=readiness and card.group and readiness.groups[card.group]
  card.header=headerHeight
  if counts and headerHeight>0 then card.header=card.header+14*scale end
  if headerHeight>0 then card.button=card.label.."##raidgroup:"..i end
  local offset=card.header
  for j,row in ipairs(card.rows) do
   local tile=tilesFor(row,profile,state.local_group or 0,visibility)
   hasMember=hasMember or (not row.empty and row.pet~=1)
   card.rows[j]=tile
   tile.offset=offset
   tile.mana=mana and not row.empty and row.pet~=1
   tile.endurance=endurance and not row.empty and row.pet~=1
   local resources=(tile.mana and 1 or 0)+(tile.endurance and 1 or 0)
   tile.extent=(row.pet==1 and petHeight or height)+resources*5*scale+#tile.pets*(petHeight+2*scale)
   offset=offset+tile.extent+memberGap
  end
  card.height=offset
 end
 local contentHeight=(readiness and 20*scale or 0)+(title and 20*scale or 0)+(s.manage==1 and 20*scale or 0)
 contentHeight=positionCards(cards,columns,cardWidth,horizontalGap,inset,contentHeight,memberGrid and 0 or groupGap,appearance and appearance.growth)
 return {cards=cards,width=width,height=height,petWidth=petWidth,petHeight=petHeight,cardWidth=cardWidth,
  visibility=visibility,tiles=indexTiles(cards,s.manage==1 or appearance and appearance.grouped),hasMember=hasMember,contentHeight=contentHeight,naturalW=columns*cardWidth+(columns-1)*horizontalGap+(compact and 18 or 22)*scale,
  naturalH=contentHeight+(compact and 16 or 44)*scale,appearance=appearance,title=title,
  sensitive=profile and M.profiles.vitalSensitive(profile),sortHealth=memberOrder(appearance,profile)==byHealth,
  sortGrouped=appearance and appearance.grouped,healthStyle=appearance and appearance.healthStyle or profile and profile.healthStyle,
  countTitle=state.raid_count and "Raid  ·  "..state.raid_count.."/72" or "Raid"}
end

-- Check only rows reported by the delta. A hidden or skipped paint may
-- leave the grid older than the delta's base, requiring a full remeasure.
local function vitalsChanged(state,measured,profile)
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

function M.draw(p,state,scale,set,readiness,profile,managed)
 local s=state.settings or noRows
 if profile and profile.quick and s.manage~=1 and s.edit~=1 and state.available==1 then
  beginInput(state,false)
  local drawn=QuickHud.draw(M,QuickStyle,bar,tilesFor,p,state,readiness,profile,managed,scale,set)
  endInput()
  return drawn
 end
 QuickHud.clear()
 if state.available~=1 or s.enabled~=1 or #(state.rows or noRows)==0 then M.clear();return end
 beginInput(state,s.edit==1)
 local io=ui.GetIO()
 scale=scale or io.uiScale or 1
 local groups=0
 if readiness then
  groups=1
  for group=0,12 do if readiness.groups[group] then groups=groups|(1<<(group+1)) end end
 end
 local revision=state.display_revision
 local newAppearance=not revision or layoutState~=state or layoutProfile~=profile or layoutManaged~=managed
 if newAppearance or layout.screenWidth~=io.width or layoutScale~=scale or layoutReady~=groups
  or (layoutRevision~=revision and vitalsChanged(state,layout,profile)) then
  local appearance=newAppearance and appearanceFor(state,s,profile,managed)
  if not newAppearance then appearance=layout.appearance end
  layout=measure(state,s,scale,readiness,appearance,profile,io)
  layout.screenWidth=io.width
  layoutState,layoutScale,layoutReady,layoutProfile,layoutManaged=state,scale,groups,profile,managed
 end
 layoutRevision=revision
 if #layout.cards==0 then cancel();return end

 local width,height,petWidth=layout.width,layout.height,layout.petWidth
 local contentHeight,naturalW,naturalH=layout.contentHeight,layout.naturalW,layout.naturalH
 local appearance=layout.appearance
 local w,h=naturalW,naturalH
 if not appearance or s.edit==1 then
  if (s.right or 0)>(s.left or 0) then w=(s.right-s.left)*scale end
  if (s.bottom or 0)>(s.top or 0) then h=(s.bottom-s.top)*scale end
 end
 local x,y=(s.left or 0)*scale,(s.top or 0)*scale
 local edit=s.edit==1
 if managed then
  x,y,w,h=M.managed.place(managed,io,scale,x,y,w,h,edit)
 end
 w=math.min(io.width,math.max(100*scale,w));h=math.min(io.height,math.max((appearance and 20 or 100)*scale,h))
 x=math.max(0,math.min(x,io.width-w));y=math.max(0,math.min(y,io.height-h))
 if state.simulation then x,y=state.simulation.place(p,set,x,y,w,h,io,scale) end
 ui.SetNextWindowPos(x,y,edit and ui.Cond.Appearing or ui.Cond.Always)
 ui.SetNextWindowSize(w,h,edit and ui.Cond.Appearing or ui.Cond.Always)
 local alpha=(s.background or 80)/100
 ui.SetNextWindowBgAlpha(managed and managed.opacity and managed.opacity/100 or alpha)

 local flags=ui.WindowFlags.NoSavedSettings|ui.WindowFlags.NoCollapse|(ui.WindowFlags.HorizontalScrollbar or 0)
 local clickThrough=s.clickthrough==1 or managed and managed.clickThrough
 local enabled=not edit and s.clickable==1 and not clickThrough
 if not enabled then cancel() end
 local tooltips=not edit and (not managed or managed.tooltip~=false)
 if not edit then
  flags=flags|ui.WindowFlags.NoResize|ui.WindowFlags.NoTitleBar|ui.WindowFlags.NoMove|ui.WindowFlags.NoFocusOnAppearing
  if clickThrough then flags=flags|ui.WindowFlags.NoInputs end
 end
 local visible=ui.Begin("Bastion raid bars###bastionraidbars",nil,flags)
 if visible then
  if M.managed then M.managed.publish() end
  local clip=naturalW>w or naturalH>h
  local left,top,right,bottom
  if clip then
   left,top=ui.GetWindowPos()
   local ww,hh=ui.GetWindowSize()
   right,bottom=left+ww,top+hh
  end
  local ox,oy=ui.GetCursorScreenPos()
  if s.manage==1 then
   local message=M.message~="" and M.message or "Raid management"
   ui.DrawText(ox+4*scale,oy+2*scale,.96,.77,.44,1,fit(message,math.max(1,w-10*scale)),12*scale)
  end
  local headingY=oy+(s.manage==1 and 20*scale or 0)
  if layout.title then ui.DrawText(ox+4*scale,headingY+2*scale,.94,.9,.82,1,layout.countTitle,13*scale) end
  if readiness and w>110*scale then
   local ry=headingY+(layout.title and 20*scale or 0)
   local label=readiness.phase=="active" and "Ready check" or "Ready results"
   ui.DrawText(ox+4*scale,ry+2*scale,.96,.77,.44,1,label,12*scale)
   Ready.compactCounts(readiness.totals,ox+81*scale,ry+2*scale,math.min(140*scale,w-96*scale),scale)
  end
  for _,card in ipairs(layout.cards) do
   local bx,by=ox+card.x,oy+card.y
   local visibleColumn=not clip or (bx<right and bx+layout.cardWidth>left)
   if visibleColumn and card.header>0 and (not clip or (by<bottom and by+card.height>top)) then
    ui.DrawRectFilled(bx-2*scale,by,bx+layout.cardWidth-2*scale,by+card.height,.06,.07,.09,.65,4*scale)
    local compact=appearance and appearance.compact
    local buttonHeight=(compact and 14 or 22)*scale
    ui.SetCursorScreenPos(bx,by+(compact and 0 or 4)*scale)
    if clicked(card.button,ui.Button(card.button,width,buttonHeight),enabled) and M.pending and card.group~=nil then
     action(p,state,M.pending.name,1,card.group)
    end
    local counts=readiness and card.group and readiness.groups[card.group]
    if counts then Ready.compactCounts(counts,bx,by+(compact and 15 or 28)*scale,width,scale) end
   end
   if visibleColumn then
    for _,tile in ipairs(card.rows) do
     local yy=by+tile.offset
     if not clip or (yy<bottom and yy+tile.extent>top) then
      local actor=tile.paint
      local member=readiness and actor and tile.row.pet~=1 and actor.folded and readiness.members[actor.folded]
      local isPet=tile.row.pet==1
      local tileHeight=isPet and layout.petHeight or height
      bar(p,state,tile,bx,yy,isPet and petWidth or width,tileHeight,scale,member,appearance,layout.healthStyle,enabled,tooltips)
      local resourceY=yy+tileHeight
      if tile.mana then resourceY=resource(tile,1,bx,resourceY,width,scale) end
      if tile.endurance then resourceY=resource(tile,2,bx,resourceY,width,scale) end
      for _,pet in ipairs(tile.pets) do
       bar(p,state,pet,bx,resourceY,petWidth,layout.petHeight,scale,nil,appearance,layout.healthStyle,enabled,tooltips)
       resourceY=resourceY+layout.petHeight+2*scale
      end
     end
    end
   end
  end
  ui.SetCursorScreenPos(ox,oy+contentHeight);ui.Dummy(naturalW-18*scale,1)
  if edit and not ui.IsMouseDown(ui.Mouse.Left)then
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
 return visible and layout.hasMember and not edit and not clickThrough
end
return M
