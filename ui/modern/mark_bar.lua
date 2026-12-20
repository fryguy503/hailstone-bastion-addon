-- SPDX-License-Identifier: MIT
local Host = dofile("lib/bastion_host.lua")
local personal = {window = "##BastionPersonalMarks"}
local shared = {window = "##BastionSharedMarks"}
local flags = ui.WindowFlags.NoDecoration | ui.WindowFlags.NoBackground | ui.WindowFlags.NoMove
            | ui.WindowFlags.NoScrollWithMouse | ui.WindowFlags.NoFocusOnAppearing
local icons

local function artwork(plugin)
  local data = plugin.mark_bar("icons")
  if not data or not data.icons or #data.icons == 0 then return end
  for _, icon in ipairs(data.icons) do
    icon.personal = "/pmark " .. icon.name .. "\nMark privately. Drag to move the bar."
    icon.group = "/smark " .. icon.name .. "\nShare with your group. Drag to move the bar."
    icon.raid = "/smark " .. icon.name .. "\nShare with your raid. Drag to move the bar."
    for _, shape in ipairs(icon.shapes) do
      local rgb = shape.color
      shape.r, shape.g, shape.b = (rgb >> 16) / 255, ((rgb >> 8) & 255) / 255, (rgb & 255) / 255
    end
  end
  return data.icons
end

local function paint(icon, x, y, scale)
  for _, s in ipairs(icon.shapes) do
    local x0, y0 = x + s.x * scale, y + s.y * scale
    if s.radius then
      ui.DrawCircleFilled(x0, y0, s.radius * scale, s.r, s.g, s.b, 1)
    elseif s.thickness then
      ui.DrawLine(x0, y0, x + s.x1 * scale, y + s.y1 * scale, s.r, s.g, s.b, 1, s.thickness * scale)
    elseif s.x2 then
      ui.DrawTriangleFilled(x0, y0, x + s.x1 * scale, y + s.y1 * scale,
                            x + s.x2 * scale, y + s.y2 * scale, s.r, s.g, s.b, 1)
    else
      ui.DrawRectFilled(x0, y0, x + s.x1 * scale, y + s.y1 * scale, s.r, s.g, s.b, 1)
    end
  end
end

local function place(bar, io, w, h)
  local x, y = ui.FindWindowRect(bar.window)
  if bar.pressX then
    local mx, my = ui.GetMousePos()
    local dx, dy = mx - bar.pressX, my - bar.pressY
    -- A quick drag may first cross the threshold on the release frame.
    bar.dragging = bar.dragging or ui.IsMouseDragging(ui.Mouse.Left) or dx * dx + dy * dy >= 36
    if bar.dragging then x, y = bar.startX + dx, bar.startY + dy end
  end
  if not x then
    ui.SetNextWindowPos((io.width - w) / 2, io.height * 0.18 + (bar == shared and h + 4 or 0), ui.Cond.FirstUseEver)
  elseif bar.dragging or x < 0 or y < 0 or x + w > io.width or y + h > io.height then
    ui.SetNextWindowPos(math.max(0, math.min(x, io.width - w)),
                        math.max(0, math.min(y, io.height - h)), ui.Cond.Always)
  end
  ui.SetNextWindowSize(w, h, ui.Cond.Always)
end

local function draw(bar, scope, plugin, io, size)
  place(bar, io, size * #icons, size)
  ui.PushStyleVar(ui.StyleVar.WindowPadding, 0, 0)
  ui.PushStyleVar(ui.StyleVar.WindowMinSize, 1, 1)
  local visible = ui.Begin(bar.window, nil, flags)
  ui.PopStyleVar(2)
  local mark
  if visible then
    local x, y = ui.GetWindowPos()
    for i, icon in ipairs(icons) do
      local left = (i - 1) * size
      ui.SetCursorPos(left, 0)
      local clicked = ui.InvisibleButton(icon.name, size, size, ui.ButtonFlags.EnableNav)
      if ui.IsItemActive() and ui.IsMouseClicked(ui.Mouse.Left) then
        bar.pressX, bar.pressY = ui.GetMousePos()
        bar.startX, bar.startY, bar.dragging = x, y, false
        bar.audience = scope
      end
      if clicked and not bar.dragging and (not bar.pressX or scope == bar.audience) then mark = icon.name end
      local cx = x + left + size / 2
      if ui.IsItemHovered() and not bar.pressX then
        ui.DrawCircleFilled(cx, y + size / 2, size / 2, 1, 0.8, 0.35, 1)
        ui.SetTooltip(icon[scope])
      elseif bar == shared then
        ui.DrawCircleFilled(cx, y + size / 2, size / 2, 0.25, 0.88, 0.98, 1)
      end
      paint(icon, cx, y + size, size / 32)
    end
  end
  ui.End()
  if bar.pressX and not ui.IsMouseDown(ui.Mouse.Left) then bar.pressX, bar.dragging = nil, false end
  if mark then plugin.mark_bar(mark, scope) end
end

ui.window("Bastion Personal Marks", function()
  local plugin = Host.FramePlugin()
  local private, audience = Host.MarkBars(plugin)
  if not private then personal.pressX, personal.dragging = nil, false end
  if not audience then shared.pressX, shared.dragging = nil, false end
  if not private and not audience then return end
  icons = icons or artwork(plugin)
  if not icons then return end

  local io = ui.GetIO()
  local size = math.max(18, math.min(48, math.floor(24 * io.uiScale + 0.5)))
  if private then draw(personal, "personal", plugin, io, size) end
  if audience then draw(shared, audience, plugin, io, size) end
end)
