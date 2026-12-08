-- The live raid display uses copied host observations. Drawing never targets or polls remote actors.
local Ready=dofile("lib/raid_ready_check.lua")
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
local layout,layoutState,layoutScale,layoutReady,layoutProfile,layoutManaged,layoutMatchedWidth
local styledIds={}
local metadata=setmetatable({},{__mode="k"})
local percent,percentSuffix={[127]="—"},{[127]="  unavailable"}
for hp=0,100 do percent[hp]=hp.."%";percentSuffix[hp]="  "..percent[hp] end
function M.clear()
 if M.managed and M.managed.clearAnchor then M.managed.clearAnchor() end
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
 M.message=r and r.ok==1 and "Request sent; waiting for the raid roster."or r and r.error or "Raid action is unavailable."
 M.pending=nil
end
local function byName(a,b)
 return paint(a).name<paint(b).name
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
function M.cards(state,appearance,profile,visibility)
 local s=state.settings or noRows;local list=state.rows or noRows;local cards={}
 local sort=appearance and appearance.sort
 local order=sort=="health" and byHealth or sort=="name" and byName or sort=="class" and byClass or sort=="roles" and byRole
 local grouped=appearance==nil and s.group_sort==1 or appearance and appearance.grouped
 local showEmpty=appearance==nil and s.show_empty==1 or appearance and appearance.empty
 if profile and M.profiles.filtersMembers(profile) then
  local filtered={}
  for _,row in ipairs(list) do
   local result=M.profiles.visibility(profile,row,state.local_group or 0)
   visibility[row]=result
   if result~="hide" then filtered[#filtered+1]=row end
  end
  list=filtered
 end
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
  if #groups[0]>0 then
   if order then table.sort(groups[0],order) end
   table.insert(cards,{group=0,label="Ungrouped",rows=groups[0]})
  end
 else
  if order then
   if list==state.rows then list={table.unpack(list)} end
   table.sort(list,order)
  end
  local per=appearance and (appearance.membersPerColumn or 6) or math.max(1,s.rows or 12)
  for i,row in ipairs(list)do
   local index=math.floor((i-1)/per)+1
    if not cards[index]then cards[index]={label="Class priority",rows={}}end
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
   local g=firstEmpty(state);if g then action(p,state,row.name,1,g)else M.message="All twelve raid groups are occupied."end
  else action(p,state,row.name,2,row.group or 0)end
  return true
 end
 if io.ctrl and not io.alt and not io.shift then
  if M.pending then action(p,state,M.pending.name,1,row.group or 0)
  else M.pending={name=row.name,revision=state.roster_revision};M.message="Selected "..row.name..". Choose a destination group."end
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
local function target(p,state,row)
 local r=p.raidbars("select",state.roster_revision,row.spawn_id,row.incarnation)
 M.message=r and r.ok==1 and ""or r and r.error or "That raid actor changed."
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

local function interact(p,state,row,data,hp,x,y,w,h,readiness,enabled,tooltips)
 if not (enabled or tooltips) then return false end
 ui.SetCursorScreenPos(x,y)
 if ui.InvisibleButton(data.button,w,h) and enabled then
  if not manageClick(p,state,row,ui.GetIO()) and data.online then target(p,state,row) end
 end
 local hovered=ui.IsItemHovered()
 if enabled then menu(p,state,row,data.menu)end
 if tooltips and hovered then ui.SetTooltip(data.label..(row.pet==1 and " (pet)"or " - group "..(row.group or 0))..
  (hp~=127 and ""or "\nNo current health observation").."\nMana/endurance are shown only when received."..
  (readiness and "\nReady Check: "..Ready.detail(readiness)or ""))end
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
  if ui.Button(row.button,w,h)and M.pending then action(p,state,M.pending.name,1,row.group)end
  return
 end
 local data=tile.paint
 local hp=health(row)
 local badge=readiness and math.max(0,math.min(16*scale,h-4*scale)) or 0
 if style then
  local hovered=interact(p,state,row,data,hp,x,y,w,h,readiness,enabled,tooltips)
  Style.draw(uf,tile,style,x,y,w,h,scale,hovered,data.online and data.name==targetName,badge>0 and badge+3*scale or 0)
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
 if appearance and appearance.compact then
  local font=math.min((appearance.font or 12)*scale,h-2*scale)
  local dy=y+(h-font)/2
  local readout=appearance.percent and percent[hp]
  local readoutWidth=readout and 2.8*font or 0
  if readout and available>readoutWidth then
   ui.DrawText(x+4*scale+available-readoutWidth,dy,.94,.94,.94,alpha,readout,font)
  else readoutWidth=0 end
  if appearance.showName~=false and available>readoutWidth then
   local label=compactCaption(data,row,available-readoutWidth,appearance,font)
   ui.DrawText(x+4*scale,dy,textColor[1],textColor[2],textColor[3],alpha,label,font)
  end
 else
  local caption=legacyCaption(data,hp,available)
  ui.DrawText(x+4*scale,y+math.max(0,(h-14*scale)/2),textColor[1],textColor[2],textColor[3],alpha,caption,14*scale)
 end
 readyBadge(x,y,w,h,scale,badge,readiness)
 interact(p,state,row,data,hp,x,y,w,h,readiness,enabled,tooltips)
end

local function tilesFor(row,profile,group,visibility)
 if row.empty then return {row=row, pets=noRows} end
 local tile={row=row,paint=paint(row),dim=visibility[row]=="dim",pets=noRows}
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

local function measure(state,s,scale,readiness,appearance,profile,uf,style,petStyle,matchedWidth)
 local visibility={}
 local cards=M.cards(state,appearance,profile,visibility)
 local columns=math.max(1,math.min(#cards,appearance and appearance.columns or s.columns or 6))
 local width=dimension(appearance,s,"width","bar_width",150)*scale
 local height=dimension(appearance,s,"height","bar_height",28)*scale
 local compact=appearance and appearance.compact
 local inset=(compact and 1 or 4)*scale
 local groupGap=(appearance and appearance.groupGap or 6)*scale
 local horizontalGap=appearance and groupGap or 4*scale
 -- Reserve room for the vertical scrollbar so a matched frame keeps its grid width while scrolling.
 local scrollbar=matchedWidth and 12*scale
 local fitWidth=matchedWidth and (matchedWidth-scrollbar) or appearance and appearance.fitWidth and appearance.fitWidth*scale
 local windowPadding=fitWidth and math.max(0,math.min((appearance and appearance.padding or 8)*scale,(fitWidth-42*scale)/2))
 if fitWidth then
  local interior=fitWidth-2*windowPadding
  if matchedWidth then
   -- A narrow attachment is usually a single-member Party frame. Wrap subgroups instead of clipping the card grid.
   local minCardWidth=100*scale+2*inset
   columns=math.min(columns,math.max(1,math.floor((interior+horizontalGap)/(minCardWidth+horizontalGap))))
  end
  width=math.max(42*scale,(interior-(columns-1)*horizontalGap)/columns-2*inset)
 end
 local petWidth=s.pet_width>0 and math.min(s.pet_width*scale,width) or width
 if not appearance and s.pet_width>0 then petWidth=s.pet_width*scale end
 local petHeight=dimension(nil,s,"height","pet_height",12)*scale
 local memberGap=(appearance and appearance.memberGap or 4)*scale
 local cardWidth=math.max(width,petWidth)+2*inset
 local headerHeight=(appearance and appearance.headings==false and s.manage~=1) and 0 or ((uf and 22 or compact and 15 or 30)*scale)
 local mana=s.mana==1
 local endurance=s.endurance==1
 if appearance then mana,endurance=appearance.mana,appearance.endurance end
 local title=appearance and appearance.title
 local hasMember=false
 local activeIds=style and {}
 local lineHeights,lineTop={},{}
 for i,card in ipairs(cards)do
  local counts=readiness and card.group and readiness.groups[card.group]
  card.heading=headerHeight
  card.header=headerHeight
  if counts and headerHeight>0 then card.header=card.header+14*scale end
  card.button=card.label.."##raidgroup:"..i
  local offset=card.header
  for j,row in ipairs(card.rows) do
   local tile=tilesFor(row,profile,state.local_group or 0,visibility)
   card.rows[j]=tile
   tile.offset=offset
   tile.mana=mana and not row.empty and row.pet~=1
   tile.endurance=endurance and not row.empty and row.pet~=1
   hasMember=hasMember or (not row.empty and row.pet~=1)
   if style then
    tile.height=Style.layout(uf,tile,style,width,height,scale)
    tile.extent=tile.height
    if tile.paint then activeIds[tile.paint.button]=true end
    for _,pet in ipairs(tile.pets) do
     pet.height=Style.layout(uf,pet,petStyle,petWidth,petHeight,scale)
     tile.extent=tile.extent+pet.height+2*scale
     activeIds[pet.paint.button]=true
    end
   else
    local resources=(tile.mana and 1 or 0)+(tile.endurance and 1 or 0)
    tile.extent=height+resources*5*scale+#tile.pets*(petHeight+2*scale)
   end
   offset=offset+tile.extent+memberGap
  end
  card.height=offset
  local line=math.floor((i-1)/columns)+1
  lineHeights[line]=math.max(lineHeights[line]or 0,offset)
  card.x=((i-1)%columns)*(cardWidth+horizontalGap)+inset
 end
 local contentHeight=(readiness and 20*scale or 0)+(title and 20*scale or 0)
 for line,h in ipairs(lineHeights)do lineTop[line]=contentHeight;contentHeight=contentHeight+h+groupGap end
 for i,card in ipairs(cards) do card.y=lineTop[math.floor((i-1)/columns)+1] end
 if uf then
  for id in pairs(styledIds) do if not activeIds[id] then uf.Reset(id) end end
  styledIds=activeIds
 end
 local contentWidth=columns*cardWidth+(columns-1)*horizontalGap
 return {cards=cards,width=width,height=height,petWidth=petWidth,petHeight=petHeight,cardWidth=cardWidth,
  visibility=visibility,contentWidth=contentWidth,contentHeight=contentHeight,
  naturalW=contentWidth+(windowPadding and 2*windowPadding or (compact and 18 or 22)*scale),
  naturalH=contentHeight+(windowPadding and 2*windowPadding or (compact and 16 or 44)*scale),
  windowPadding=windowPadding,scrollbar=scrollbar,appearance=appearance,title=title,
  hasMember=hasMember,style=style,petStyle=petStyle,
  sensitive=profile and M.profiles.vitalSensitive(profile),sortHealth=appearance and appearance.sort=="health",
  sortGrouped=appearance and appearance.grouped,healthStyle=appearance and appearance.healthStyle or profile and profile.healthStyle,
  countTitle=state.raid_count and "Raid  ·  "..state.raid_count.."/72" or "Raid"}
end

local function vitalsChanged(state,measured,profile,uf,scale)
 if measured.sensitive then
  for row,prior in pairs(measured.visibility) do
   if M.profiles.visibility(profile,row,state.local_group or 0)~=prior then return true end
  end
 end
 if measured.sortHealth then
  local previous
  for _,card in ipairs(measured.cards) do
   if measured.sortGrouped then previous=nil end
   for _,tile in ipairs(card.rows) do
    local row=tile.row
    if previous and not row.empty and byHealth(row,previous) then return true end
    if not row.empty then previous=row end
   end
  end
 end
 if measured.style then
  for _,card in ipairs(measured.cards) do
   for _,tile in ipairs(card.rows) do
    if Style.layout(uf,tile,measured.style,measured.width,measured.height,scale)~=tile.height then return true end
    for _,pet in ipairs(tile.pets) do
     if Style.layout(uf,pet,measured.petStyle,measured.petWidth,measured.petHeight,scale)~=pet.height then return true end
    end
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

local layoutRevision
local function appearanceFor(state,s,profile,managed)
 local count=state.raid_count or #(state.roster_members or state.rows or noRows)
 local preset=profile and M.profiles.preset(profile,count)
 local appearance
 if preset then
  appearance={}
  for key,value in pairs(preset) do appearance[key]=value end
 end
 if appearance then
  appearance.compact=true
  if appearance.id=="strip" then appearance.membersPerColumn=72 end
 end
 if managed and M.managed then appearance=M.managed.appearance(managed,appearance,s) end
 return appearance
end

function M.draw(p,state,scale,set,readiness,profile,managed)
 local s=state.settings or noRows
 if state.available~=1 or s.enabled~=1 or #(state.rows or noRows)==0 then M.clear();return end
 if s.manage~=1 or s.edit==1 then M.pending=nil end
 if M.pending and M.pending.revision~=state.roster_revision then
  M.pending=nil
  M.message="Raid roster changed; select the member again."
 end
 local io=ui.GetIO()
 scale=scale or io.uiScale or 1
 local groups=0
 if readiness then
  groups=1
  for group=0,12 do if readiness.groups[group] then groups=groups|(1<<(group+1)) end end
 end
 local revision=state.display_revision
 local uf=managed and Style.renderer()
 local edit=s.edit==1
 local ax,ay,aw,ah
 if managed then
  if edit then M.managed.clearAnchor()
  else ax,ay,aw,ah=M.managed.reference(managed,io,scale,s.hide_group==1) end
 end
 local matchedWidth=managed and managed.match and aw and math.min(io.width,math.max(100*scale,aw))
 local newAppearance=not revision or layoutState~=state or layoutProfile~=profile or layoutManaged~=managed
  or (uf~=nil)~=(layout and layout.style~=nil or false)
 if newAppearance or layoutScale~=scale or layoutReady~=groups or layoutMatchedWidth~=matchedWidth
  or (layoutRevision~=revision and vitalsChanged(state,layout,profile,uf,scale)) then
  local appearance=newAppearance and appearanceFor(state,s,profile,managed)
  if not newAppearance then appearance=layout.appearance end
  local style,petStyle
  if uf then style,petStyle=Style.config(uf,managed,appearance,s) end
  layout=measure(state,s,scale,readiness,appearance,profile,uf,style,petStyle,matchedWidth)
  layoutState,layoutScale,layoutReady,layoutProfile,layoutManaged=state,scale,groups,profile,managed
  layoutMatchedWidth=matchedWidth
 end
 layoutRevision=revision
 if #layout.cards==0 then return end

 local width,height,petWidth=layout.width,layout.height,layout.petWidth
 local contentHeight,naturalW,naturalH=layout.contentHeight,layout.naturalW,layout.naturalH
 local appearance=layout.appearance
 local w,h=naturalW,naturalH
 if not appearance or appearance.useLegacySize or s.edit==1 then
  if (s.right or 0)>(s.left or 0) then w=(s.right-s.left)*scale end
  if (s.bottom or 0)>(s.top or 0) then h=(s.bottom-s.top)*scale end
 end
 local x,y=(s.left or 0)*scale,(s.top or 0)*scale
 if managed and not edit then
  x,y,w,h=M.managed.place(managed,io,scale,x,y,w,h,ax,ay,aw,ah,matchedWidth)
 end
 w=math.min(io.width,math.max(100*scale,w));h=math.min(io.height,math.max((appearance and 20 or 100)*scale,h))
 x=math.max(0,math.min(x,io.width-w));y=math.max(0,math.min(y,io.height-h))
 ui.SetNextWindowPos(x,y,edit and ui.Cond.Appearing or ui.Cond.Always)
 ui.SetNextWindowSize(w,h,edit and ui.Cond.Appearing or ui.Cond.Always)
 local alpha=(s.background or 80)/100
 ui.SetNextWindowBgAlpha(managed and managed.opacity and managed.opacity/100 or alpha)

 local flags=ui.WindowFlags.NoSavedSettings|ui.WindowFlags.NoCollapse
 if not layout.scrollbar then flags=flags|(ui.WindowFlags.HorizontalScrollbar or 0) end
 local clickThrough=s.clickthrough==1 or managed and managed.clickThrough
 local enabled=not edit and s.clickable==1 and not clickThrough
 local tooltips=not managed or managed.tooltip~=false
 if not edit then
  flags=flags|ui.WindowFlags.NoResize|ui.WindowFlags.NoTitleBar|ui.WindowFlags.NoMove|ui.WindowFlags.NoFocusOnAppearing
  if uf then flags=flags|ui.WindowFlags.NoBackground end
  if clickThrough then flags=flags|ui.WindowFlags.NoInputs end
 end
 if layout.windowPadding then ui.PushStyleVar(ui.StyleVar.WindowPadding,layout.windowPadding,layout.windowPadding) end
 if layout.scrollbar then ui.PushStyleVar(ui.StyleVar.ScrollbarSize,layout.scrollbar) end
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
   if not layout.scrollbar then ui.TextWrapped("Raid extends beyond this area; scroll or enlarge in Edit mode.") end
  end
  if M.message~=""then ui.TextWrapped(M.message)end
  local ox,oy=ui.GetCursorScreenPos()
  if layout.title then ui.DrawText(ox+4*scale,oy+2*scale,.94,.9,.82,1,layout.countTitle,13*scale) end
  if readiness and w>110*scale then
   local ry=oy+(layout.title and 20*scale or 0)
   local label=readiness.phase=="active" and "Ready check" or "Ready results"
   ui.DrawText(ox+4*scale,ry+2*scale,.96,.77,.44,1,label,12*scale)
   Ready.compactCounts(readiness.totals,ox+81*scale,ry+2*scale,math.min(140*scale,w-96*scale),scale)
  end
  local character=hs and hs.UI and hs.UI.character
  local targetName=layout.style and layout.style.selection and character and character.Label and character.Label(28)
  for _,card in ipairs(layout.cards) do
   local bx,by=ox+card.x,oy+card.y
   local visibleColumn=not clip or (bx<right and bx+layout.cardWidth>left)
   if visibleColumn and card.header>0 and (not clip or (by<bottom and by+card.height>top)) then
    local compact=appearance and appearance.compact
    if uf then
     if enabled and M.pending and card.group~=nil then
      ui.SetCursorScreenPos(bx,by)
      if ui.InvisibleButton(card.button,width,card.heading) then action(p,state,M.pending.name,1,card.group) end
     end
     Style.heading(uf,layout.style,card.title or card.label,card.count,bx,by,width,card.heading,scale)
    else
     ui.DrawRectFilled(bx-2*scale,by,bx+layout.cardWidth-2*scale,by+card.height,.06,.07,.09,.65,4*scale)
     local buttonHeight=(compact and 14 or 22)*scale
     ui.SetCursorScreenPos(bx,by+(compact and 0 or 4)*scale)
     if ui.Button(card.button,width,buttonHeight)and M.pending and card.group~=nil then
      action(p,state,M.pending.name,1,card.group)
     end
    end
    local counts=readiness and card.group and readiness.groups[card.group]
    if counts then Ready.compactCounts(counts,bx,by+(uf and card.heading or (compact and 15 or 28)*scale),width,scale) end
   end
   if visibleColumn then
    for _,tile in ipairs(card.rows) do
     local yy=by+tile.offset
     if not clip or (yy<bottom and yy+tile.extent>top) then
      local actor=tile.paint
      local member=readiness and actor and tile.row.pet~=1 and actor.folded and readiness.members[actor.folded]
      local tileHeight=tile.height or height
      bar(p,state,tile,bx,yy,width,tileHeight,scale,member,appearance,layout.healthStyle,enabled,tooltips,uf,layout.style,targetName)
      local resourceY=yy+tileHeight
      if not uf then
       if tile.mana then resourceY=resource(tile,1,bx,resourceY,width,scale) end
       if tile.endurance then resourceY=resource(tile,2,bx,resourceY,width,scale) end
      end
      for _,pet in ipairs(tile.pets) do
       local petHeight=pet.height or layout.petHeight
       bar(p,state,pet,bx,resourceY,petWidth,petHeight,scale,nil,appearance,layout.healthStyle,enabled,tooltips,uf,layout.petStyle,targetName)
       resourceY=resourceY+petHeight+2*scale
      end
     end
    end
   end
  end
  ui.SetCursorScreenPos(ox,oy+contentHeight);ui.Dummy(layout.contentWidth,1)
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
 ui.End()
 if layout.scrollbar then ui.PopStyleVar() end
 if layout.windowPadding then ui.PopStyleVar() end
 return visible and layout.hasMember and not edit
end
return M
