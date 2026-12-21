-- The Quick layout card has fixed dimensions. Keep the same lanes for real
-- and sample members, including unavailable actors and two-digit groups.
local M = {}
local settings = hs and hs.UI and hs.UI.settings
local readClassColor = settings and settings.ClassColor
local revision, fontRevision, palette, seen = 0, nil, {}, {}
local classes = {
  {.95,.73,.51}, {.97,.85,.63}, {.73,.69,1}, {.73,.86,.64},
  {.84,.62,.94}, {.69,.86,.62}, {.52,.87,.73}, {.94,.66,.85},
  {.96,.69,.48}, {.55,.87,.92}, {.89,.65,.87}, {.65,.74,1},
  {.65,.77,1}, {.77,.68,1}, {.98,.73,.53}, {1,.62,.56},
}
local badges = {
  {.15,.24,.33, .74,.87,1}, {.15,.27,.25, .76,.91,.86}, {.29,.24,.18, .93,.83,.67},
  {.25,.20,.35, .85,.78,1}, {.15,.32,.46, .72,.91,1}, {.33,.22,.19, 1,.79,.73},
}
local ungrouped = {.23,.25,.29, .79,.82,.85}
local groupText, groupY = {}, {tl=0, tr=0, cl=.5, cr=.5, bl=1, br=1}
for g = 1, 12 do groupText[g] = tostring(g) end
local background, ownBackground, lowBackground = {.07,.10,.13}, {.09,.15,.19}, {.20,.11,.13}
local border, ownBorder, lowBorder = {.24,.31,.35}, {.41,.62,.77}, {.88,.48,.41}
local hoverBorder, targetBorder = {.70,.84,.93}, {1,.87,.53}
local plain, muted, white = {.91,.94,.96}, {.70,.76,.81}, {1,1,1}
local good, hurt, critical = {.38,.54,.52}, {.71,.48,.21}, {.81,.31,.25}
local votes = {
  ready = {.23,.50,.41,"Ready"}, not_ready = {.55,.25,.25,"Declined"},
  no_response = {.41,.34,.19,"Waiting"}, legacy = {.27,.33,.39,"Legacy"},
}

function M.beginPaint()
  revision, fontRevision = revision + 1, ui.GetIO().fontRevision
end

local function classColor(id)
  if not classes[id] then return plain end
  if not readClassColor then return classes[id] end
  if seen[id] ~= revision then
    seen[id] = revision
    local r, g, b = readClassColor(id)
    if r then
      local color = palette[id] or {}
      color[1], color[2], color[3] = r, g, b
      palette[id] = color
    else palette[id] = nil end
  end
  return palette[id] or classes[id]
end

-- CalcTextSize measures at the current ImGui font. Cache each fitted string
-- so a health delta does not remeasure the name or group number.
local function fitted(tile, key, value, size, width)
  local record = tile[key]
  if record and record.value == value and record.size == size and record.width == width
      and record.font == fontRevision then return record.text, record.pixels end
  if not record then record = {}; tile[key] = record end
  record.value, record.size, record.width, record.font = value, size, width, fontRevision
  local w, h = ui.CalcTextSize(value)
  local factor = size / math.max(1, h)
  if w * factor > width then
    local at = #value
    repeat
      at = at - 1
      while at > 0 and (value:byte(at + 1) & 0xc0) == 0x80 do at = at - 1 end
      record.text = value:sub(1, at) .. "..."
      w = ui.CalcTextSize(record.text)
    until at <= 0 or w * factor <= width
    if w * factor > width then record.text, w = "", 0 end
  else record.text = value end
  record.pixels = w * factor
  return record.text, record.pixels
end

-- Use draw primitives since the player's font need not have icon glyphs.
local function marker(kind, x, y, d, alpha)
  if kind == 1 then
    ui.DrawRectFilled(x+.09*d,y+.12*d,x+.91*d,y+.60*d,.56,.83,1,alpha,.10*d)
    ui.DrawTriangleFilled(x+.09*d,y+.54*d,x+.91*d,y+.54*d,x+.5*d,y+d,.56,.83,1,alpha)
    ui.DrawTriangleFilled(x+.5*d,y+.25*d,x+.79*d,y+.25*d,x+.5*d,y+.82*d,.12,.27,.39,alpha)
  elseif kind == 2 then
    ui.DrawRectFilled(x+.35*d,y,x+.65*d,y+d,.57,.90,.73,alpha)
    ui.DrawRectFilled(x,y+.35*d,x+d,y+.65*d,.57,.90,.73,alpha)
  else
    ui.DrawTriangleFilled(x,y+.17*d,x+.43*d,y+.60*d,x+.12*d,y+.73*d,1,.84,.53,alpha)
    ui.DrawTriangleFilled(x+.5*d,y,x+.84*d,y+.73*d,x+.16*d,y+.73*d,1,.84,.53,alpha)
    ui.DrawTriangleFilled(x+d,y+.17*d,x+.88*d,y+.73*d,x+.57*d,y+.60*d,1,.84,.53,alpha)
    ui.DrawRectFilled(x+.12*d,y+.56*d,x+.88*d,y+.72*d,1,.84,.53,alpha)
    ui.DrawRectFilled(x+.14*d,y+.81*d,x+.86*d,y+.95*d,1,.84,.53,alpha)
  end
end

local function groupNumber(tile, x, y, h, scale, alpha, anchor)
  local g = tile.row.group or 0
  local ink = g > 0 and badges[(g - 1) % 6 + 1] or ungrouped
  local narrow = tile.quick.width < 72
  local size, width = (narrow and 10 or 11)*scale, (narrow and 13 or 15)*scale
  local height = math.min(16*scale, h*.6)
  local pad = math.min(3*scale, h*.1)
  local top = y + pad + (h - height - 2*pad) * groupY[anchor]
  ui.DrawRectFilled(x,top,x+width,top+height,ink[1],ink[2],ink[3],alpha,2*scale)
  local text, pixels = fitted(tile,"quickDigit",groupText[g] or "-",size,width)
  ui.DrawText(x+(width-pixels)/2,top+(height-size)/2,ink[4],ink[5],ink[6],alpha,text,size)
end

function M.empty(tile, x, y, w, h, scale, hovered)
  local size = 11 * scale
  ui.DrawRectFilled(x,y,x+w,y+h,.07,.10,.13,hovered and .97 or .72,3*scale)
  local text, pixels = fitted(tile,"quickName","Empty",size,w)
  ui.DrawText(x+(w-pixels)/2,y+(h-size)/2,muted[1],muted[2],muted[3],1,text,size)
end

function M.draw(tile, x, y, w, h, scale, hp, percent, role, hovered, selected, reserved, vote)
  local row, q = tile.row, tile.quick
  -- The adapter assigns a pet its owner's group and class for filtering.
  -- The pet is not another tank, healer or numbered raid member.
  local member = row.pet ~= 1
  local alpha = tile.dim and .35 or 1
  local low = q.alert and hp < q.threshold
  local mine = q.mine and tile.mine
  local bg = low and lowBackground or mine and ownBackground or background
  local rim = selected and targetBorder or hovered and hoverBorder or low and lowBorder or mine and ownBorder or border
  ui.DrawRectFilled(x,y,x+w,y+h,bg[1],bg[2],bg[3],.94*alpha,3*scale)
  ui.DrawRect(x,y,x+w,y+h,rim[1],rim[2],rim[3],alpha,3*scale,math.max(1,scale))

  local narrow = q.width < 72
  local pad = (narrow and 2 or 4)*scale
  local left, right = x + pad, x + w - pad - reserved
  local anchor = tile.groupAnchor or q.anchor
  if member and groupY[anchor] then
    local rightSide = anchor == "tr" or anchor == "cr" or anchor == "br"
    local lane = (narrow and 15 or 17)*scale
    groupNumber(tile,rightSide and right-lane+3*scale or left-scale,y,h,scale,alpha,anchor)
    if rightSide then right = right - lane else left = left + lane end
  end
  local width = right - left
  -- Below the default height, give both lines room by shrinking the bottom
  -- margin and the gauge together. All dimensions follow the preview scale.
  local height = math.min(h*.45, math.max(12*scale,(h-6*scale)*.43))
  local bottom = y + h - math.max(scale,math.min(3*scale,(h-15*scale)*.2))
  local top = bottom - height
  local icon = member and (q.leader and (row.flags or 0) & 1 ~= 0 and 3 or q.roles and role ~= 3 and role)
  local iconSize = math.min((narrow and 8 or 10)*scale,top-y-2*scale)
  local iconWidth = icon and iconSize + (narrow and 1 or 3)*scale or 0
  if width-iconWidth < 22*scale then icon,iconWidth=nil,0 end
  local size = math.min((narrow and 10 or 12)*scale,top-y-(q.height<26 and 1 or 2)*scale)
  local name, pixels = fitted(tile,"quickName",tile.paint.name,size,width-iconWidth)
  local start = left + (width - pixels - iconWidth) / 2
  local center = (top + y + scale) / 2
  if icon then marker(icon,start,center-iconSize/2,iconSize,alpha) end
  local ink = hp == 127 and muted or member and q.classes and classColor(row.class_id) or plain
  ui.DrawText(start+iconWidth,center-size/2,ink[1],ink[2],ink[3],alpha,name,size)

  local status = votes[vote]
  local fill = status or low and critical or q.alert and hp < 75 and hurt or good
  local label = status and status[4] or percent
  if hp == 127 and not status then
    label = row.in_zone == 0 and width >= 56*scale and "Out of zone" or "N/A"
  end
  ui.DrawRectFilled(left,top,right,bottom,.19,.24,.27,alpha,scale)
  if hp ~= 127 or status then
    if hp > 0 or status then
      ui.DrawRectFilled(left,top,status and right or left+width*hp/100,bottom,fill[1],fill[2],fill[3],alpha,scale)
    end
    if not status then
      for segment = 1, 4 do
        local xx = left + width * segment / 5
        ui.DrawLine(xx,top,xx,bottom,.05,.13,.16,.45*alpha,math.max(1,scale))
      end
    end
  end
  size = math.min(11*scale,height,width/(label=="Out of zone" and 5.6 or 2.7))
  label, pixels = fitted(tile,"quickHealth",label,size,width)
  ink = hp == 127 and muted or white
  local tx, ty = left + (width - pixels) / 2, top + (height - size) / 2
  ui.DrawText(tx,ty+scale,.02,.05,.07,.8*alpha,label,size)
  ui.DrawText(tx,ty,ink[1],ink[2],ink[3],alpha,label,size)
end

return M
