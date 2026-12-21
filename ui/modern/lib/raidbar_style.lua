-- Use the Modern pack's unit frame renderer for live raid member cards.
local M = {}
local resources = {"health", "mana", "endurance"}
local categories = {"Layout", "Appearance", "Shared", "Bars"}
local linkedColors = {"background", "border", "nameTint", "textColor", "track", "selectionColor", "lowColor"}
local defaultBarHeight = {mana = 4, endurance = 4}
local fontSizes = {Small = 10, Default = 12, Large = 14}
local settings = hs and hs.UI and hs.UI.settings
local readClassColor = settings and settings.ClassColor
local classColors, classRead, paintRevision = {}, {}, 0
local fontRevision
-- Modern hosts without a configurable class palette use one color per class role.
local roleColor = {
  tank = {.45, .70, 1, 1}, healer = {.42, .88, .55, 1},
  melee = {1, .66, .36, 1}, caster = {.78, .60, 1, 1},
}
local classRole = {"tank", "healer", "tank", "melee", "tank", "healer", "melee", "melee", "melee",
  "healer", "caster", "caster", "caster", "caster", "melee", "melee"}

function M.renderer()
  local uf = modern and modern.unitFrames
  if uf and type(uf.Fields) == "function" and type(uf.LiveLayout) == "function" and type(uf.Draw) == "function" then
    return uf
  end
end

function M.beginPaint()
  paintRevision = paintRevision + 1
  fontRevision = ui.GetIO().fontRevision
end

local function classColor(id, fallback)
  if not id then return fallback end
  local default = roleColor[classRole[id]] or fallback
  if not readClassColor then return default end
  if classRead[id] ~= paintRevision then
    classRead[id] = paintRevision
    local r, g, b = readClassColor(id)
    if r then
      local color = classColors[id] or {0, 0, 0, 1}
      color[1], color[2], color[3] = r, g, b
      classColors[id] = color
    else classColors[id] = nil end
  end
  return classColors[id] or default
end

local function copyFields(uf, destination, fields, saved, prefix)
  for _, field in ipairs(fields) do
    local key = field.key
    local value = saved[prefix .. key]
    if value == nil then value = field.value end
    if field.kind == "color" then value = uf.Color(value) end
    destination[key] = value
  end
end

local function copy(source)
  local result = {}
  for key, value in pairs(source) do result[key] = value end
  return result
end

function M.config(uf, saved, appearance, settings)
  local c = {bars = {}}
  for _, category in ipairs(categories) do
    if category == "Bars" then
      for _, id in ipairs(resources) do
        local bar = {}
        copyFields(uf, bar, uf.Fields("Party", category, id), saved, id .. ".")
        bar.height = saved[id .. ".height"] or defaultBarHeight[id] or bar.height
        if not saved[id .. ".place"] then bar.place = "Main stack" end
        c.bars[id] = bar
      end
    else
      copyFields(uf, c, uf.Fields("Party", category), saved, "")
    end
  end
  local linked = c.linkColors ~= "Independent" and uf.Get(c.linkColors, true)
  if linked then
    for _, key in ipairs(linkedColors) do c[key] = linked[key] or c[key] end
  end
  if saved.nameColor == nil and settings.class_colors == 1 then c.nameColor = "Class" end
  c.backgroundAlpha = (settings.background or 80) / 100
  if not saved.padding then c.padding = 2 end
  if not saved.barGap then c.barGap = 1 end
  if not saved.nameSlot then c.nameSlot = "Health bar" end
  if not saved.statusSlot then c.statusSlot = "Health bar" end
  if not saved["health.readoutPlace"] then c.bars.health.readoutPlace = "Inside bar" end
  if not saved["health.height"] then
    local height = appearance and appearance.height or settings.bar_height
    if not height or height <= 0 then height = 28 end
    local lower = 0
    if appearance and appearance.mana and c.bars.mana.show ~= "Never" then lower = lower + c.bars.mana.height + c.barGap end
    if appearance and appearance.endurance and c.bars.endurance.show ~= "Never" then lower = lower + c.bars.endurance.height + c.barGap end
    c.bars.health.height = math.max(4, height - c.padding * 2 - lower)
  end
  local health = c.bars.health
  if appearance and appearance.percent == false then health.readout = "Hidden" end
  local extraStyle = saved["extra.health-style"]
  local override = extraStyle and extraStyle ~= "From Bastion"
  local stockPaint = not saved["health.paint"] or saved["health.paint"] == "Custom" and saved["health.color"] == "#e63d4d"
  if appearance and (override or stockPaint) then
    if appearance.healthStyle == "class" then health.paint = "Class"
    elseif appearance.healthStyle == "subdued" then health.paint, health.color = "Custom", c.border
    elseif override then health.paint, health.color = "Custom", uf.Color("#e63d4d") end
  end
  c.showRoles = saved.showRoles == nil and (not appearance or appearance.roles ~= false) or saved.showRoles == true
  c.showClass = saved.showClass == nil and appearance and appearance.classTags == true or saved.showClass == true

  local pet = copy(c)
  pet.padding = 2
  pet.nameInside, pet.nameSlot, pet.statusSlot = true, "Health bar", "Health bar"
  pet.showRoles, pet.showLevel, pet.showClass = false, false, false
  pet.bars = {health = copy(c.bars.health)}
  pet.bars.health.height = math.max(4, ((settings.pet_height or 0) > 0 and settings.pet_height or 12) - 2 * pet.padding)
  pet.bars.health.readoutPlace = "Inside bar"
  return c, pet
end

local function fraction(row, id)
  if row[id .. "_known"] == 1 then return math.max(0, math.min(100, row[id] or 0)) / 100 end
end

function M.layout(uf, tile, c, width, minimum, scale)
  if tile.row.empty then return minimum end
  local row, data = tile.row, tile.paint
  local entries = tile.styleEntries
  if not entries then
    entries = {{id = "health"}}
    if tile.mana then entries[#entries + 1] = {id = "mana"} end
    if tile.endurance then entries[#entries + 1] = {id = "endurance"} end
    tile.styleEntries = entries
  end
  local hp, mana, endurance = fraction(row, "health"), fraction(row, "mana"), fraction(row, "endurance")
  if tile.styleLayout and tile.styleHP == hp and tile.styleMP == mana and tile.styleEN == endurance then
    return tile.styleHeight
  end
  local parts = tile.parts or {}
  for i = 1, #parts do parts[i] = nil end
  tile.parts = parts
  for _, entry in ipairs(entries) do
    entry.fraction = entry.id == "health" and hp or entry.id == "mana" and mana or entry.id == "endurance" and endurance or nil
    local readout = uf.HeaderText(c, entry)
    if readout then parts[#parts + 1] = readout end
  end
  -- Reserve the same lane for all members until the check closes. The native
  -- unit renderer places its percent inside the bar, independently of the header.
  local font = fontSizes[c.textSize] or fontSizes.Default
  local inner = math.max(1, width / scale - c.padding * 2 - (tile.readyLane or 0))
  -- Keep the number outside every text slot, including inside-bar readouts.
  tile.groupLane = tile.groupText and math.min(font * 1.5 + 2, inner / 2) or 0
  inner = math.max(1, inner - tile.groupLane)
  local layout = uf.LiveLayout(c, entries, inner, tile.styleLayout)
  local status = hp == 0 and "Dead" or hp == nil and (inner < 135 and "N/A" or "Unavailable") or nil
  local name = data.name
  local headerName = uf.NameText(c, name, layout.rects.health)
  local headerStatus = uf.HeaderStatus(c, status, layout.rects.health)
  local nameInside = c.showName and not headerName and c.nameSlot ~= "Hidden"
  if c.showRoles and data.tag then
    if headerName then headerName = data.tag .. " " .. headerName
    elseif nameInside then name = data.tag .. " " .. name
    else parts[#parts + 1] = data.tag end
  end
  if c.showClass and data.classTag and inner >= 100 and not status then
    if nameInside then name = name .. " " .. data.classTag else parts[#parts + 1] = data.classTag end
  end
  if c.showLevel and (row.level or 0) > 0 and inner >= 100 and not status then
    if nameInside then name = name .. " " .. row.level else parts[#parts + 1] = tostring(row.level) end
  end
  if headerStatus then table.insert(parts, 1, headerStatus) end
  local details = #parts > 0 and table.concat(parts, "  ") or nil
  tile.styleHeader = (headerName or details) and font + 3 or 0
  tile.styleLayout, tile.styleFont = layout, font
  tile.styleName, tile.styleStatus = name, status
  tile.styleHeaderName, tile.styleHeaderText = headerName, details
  tile.styleHP, tile.styleMP, tile.styleEN = hp, mana, endurance
  tile.styleHeight = math.max(minimum, (tile.styleHeader + layout.height + 2 * c.padding) * scale)
  return tile.styleHeight
end

local function cardText(uf, anchor, x, y, width, alpha, font, value, color, owner, key)
  if not value or width < font then return end
  local tx, align = uf.TextAnchor(anchor, x, width)
  local cached = owner and owner[key]
  local revision = fontRevision
  if cached and cached.value == value and cached.width == width and cached.font == font and cached.align == align
      and cached.revision == revision then
    ui.DrawText(tx - cached.offset, y, color[1], color[2], color[3], alpha * (color[4] or 1), cached.fitted, font)
    return
  end
  local raw, origin = value, tx
  local tw, th = ui.CalcTextSize(value)
  if th and th > 0 then
    if tw * font / th > width then
      -- CalcTextSize uses the current ImGui font. Clip at UTF-8 boundaries before drawing at the card's size.
      local maxWidth = width * th / font
      local at = #value
      repeat
        at = at - 1
        while at > 0 and (value:byte(at + 1) & 0xc0) == 0x80 do at = at - 1 end
        value = value:sub(1, at) .. "..."
      until at <= 0 or ui.CalcTextSize(value) <= maxWidth
      tw = ui.CalcTextSize(value)
    end
    local offset = align == "right" and tw or align == "center" and tw / 2 or 0
    tx = tx - offset * font / th
  end
  if owner then
    local record = cached or {}
    record.value, record.width, record.font, record.align = raw, width, font, align
    record.fitted, record.offset, record.revision = value, origin - tx, revision
    owner[key] = record
  end
  ui.DrawText(tx, y, color[1], color[2], color[3], alpha * (color[4] or 1), value, font)
end

function M.heading(uf, c, title, count, x, y, width, height, scale, cache)
  local theme = modern_colors or {}
  local font, padding = 12 * scale, 5 * scale
  local countWidth = count and width >= 90 * scale and 30 * scale or 0
  local textY = y + (height - font) / 2
  local alpha = c.opacity / 100
  cardText(uf, "Left", x + padding, textY, width - 2 * padding - countWidth, alpha, font, title, theme.muted or c.textColor, cache, "titleFit")
  if countWidth > 0 then
    cardText(uf, "Right", x + width - padding - countWidth, textY, countWidth, alpha, font, count, theme.faint or c.textColor, cache, "countFit")
  end
  local ink = theme.ink or c.border
  ui.DrawLine(x + padding, y + height - scale, x + width - padding, y + height - scale, ink[1], ink[2], ink[3], .09 * alpha, 1)
end

function M.empty(uf, c, x, y, width, height, scale, hovered)
  local theme = modern_colors or {}
  local ink = theme.ink or c.border
  ui.DrawRectFilled(x, y, x + width, y + height, ink[1], ink[2], ink[3], hovered and .12 or .04, c.radius * scale)
  cardText(uf, "Center", x, y + (height - 11 * scale) / 2, width, c.opacity / 100, 11 * scale,
    "Empty", theme.faint or c.textColor)
end

function M.editor(uf, c, x, y, width, scale)
  local theme = modern_colors or {}
  local height, font, padding = 24 * scale, 12 * scale, 6 * scale
  local doneWidth = math.min(width / 2, 52 * scale)
  local moveWidth = width - doneWidth
  local bg, accent = c.background, theme.accent or c.border
  ui.DrawRectFilled(x, y, x + width, y + height, bg[1], bg[2], bg[3], .95, c.radius * scale)
  ui.DrawRect(x, y, x + width, y + height, accent[1], accent[2], accent[3], .85, c.radius * scale, math.max(1, scale))
  ui.SetCursorScreenPos(x, y)
  ui.InvisibleButton("##raid-edit-drag", moveWidth, height)
  local moving = ui.IsItemActive and ui.IsItemActive()
  cardText(uf, "Left", x + padding, y + (height - font) / 2, moveWidth - padding, 1, font, "Move raid frames", c.textColor)
  local splitX = x + moveWidth
  ui.DrawLine(splitX, y + scale, splitX, y + height - scale, accent[1], accent[2], accent[3], .55, 1)
  ui.SetCursorScreenPos(splitX, y)
  local done = ui.InvisibleButton("##raid-edit-done", doneWidth, height)
  cardText(uf, "Center", splitX, y + (height - font) / 2, doneWidth, 1, font, "Done", c.textColor)
  return moving, done
end

function M.draw(uf, tile, c, x, y, width, height, scale, hovered, selected, reserved)
  local data = tile.paint
  local alpha = (tile.dim and .35 or 1) * c.opacity / 100
  local radius = c.radius * scale
  local bg = c.background
  ui.DrawRectFilled(x, y, x + width, y + height, bg[1], bg[2], bg[3], alpha * c.backgroundAlpha * (bg[4] or 1), radius)
  local low = uf.LowAlert(c, tile.styleHP)
  local highlight = c.selection and selected and c.selectionColor or low
  local border = highlight or hovered and (modern_colors and modern_colors.accent) or c.border
  local thickness = (highlight and math.max(2, c.borderWidth) or hovered and math.max(1, c.borderWidth) or c.borderWidth) * scale
  if thickness > 0 then
    ui.DrawRect(x, y, x + width, y + height, border[1], border[2], border[3], alpha * (border[4] or 1), radius, thickness)
  end
  local unit = tile.styleUnit
  if not unit then unit = {}; tile.styleUnit = unit end
  unit.name, unit.status = tile.styleName, tile.styleStatus
  unit.classColor = classColor(tile.row.pet~=1 and tile.row.class_id or nil, data.class)
  unit.alpha = tile.dim and .35 or 1
  local padding = c.padding * scale
  local left, inner = x + padding, math.max(1, width - 2 * padding)
  local name, header = tile.styleHeaderName, tile.styleHeaderText
  local font = tile.styleFont * scale
  if tile.groupText then
    local lane = tile.groupLane * scale
    local size = math.min(font, lane / 1.5, height - 2 * scale)
    local gx = tile.groupRight and left + inner - reserved - lane or left
    local inset = math.min(padding, (height - size) / 2)
    local gy = y + inset + (height - size - 2 * inset) * tile.groupY
    cardText(uf, "Center", gx, gy, lane, alpha, size, tile.groupText, c.textColor, tile, "groupFit")
    if not tile.groupRight then left = left + lane end
    inner = inner - lane
  end
  if tile.styleHeader > 0 then
    local usable = math.max(1, inner - reserved)
    local nameWidth = header and usable * (tile.styleStatus and .32 or .54) or usable
    local headerWidth = name and usable - nameWidth or usable
    local nameColor = uf.NameColor(c, unit) or c.textColor
    cardText(uf, c.nameAnchor, left, y + padding, nameWidth, alpha, font, name, nameColor, tile, "nameFit")
    cardText(uf, c.statusAnchor, left + (name and nameWidth or 0), y + padding, headerWidth, alpha, font, header, c.textColor, tile, "headerFit")
  end
  uf.Draw(c, tile.styleLayout, left, y + padding + tile.styleHeader * scale, scale, tile.drawId or data.button, unit)
  if low and selected and c.selection then
    -- Selection retains its outline. A separate left marker keeps the warning visible.
    ui.DrawLine(x + scale, y + 2 * scale, x + scale, y + height - 2 * scale,
      low[1], low[2], low[3], alpha * (low[4] or 1), 3 * scale)
  end
end

return M
