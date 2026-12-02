-- SPDX-License-Identifier: MIT
local map = hs and hs.UI and hs.UI.map
if not map or not map.RegisterOverlay then return end

local Host = dofile("lib/bastion_host.lua")
local Style = dofile("lib/citadel_style.lua")
local gold = Style.colors.gold

local function diamond(x, y, size, r, g, b, a)
  ui.DrawTriangleFilled(x, y - size, x + size, y, x - size, y, r, g, b, a)
  ui.DrawTriangleFilled(x - size, y, x + size, y, x, y + size, r, g, b, a)
end

map.RegisterOverlay(function(view)
  if not view.current_zone then return end
  local plugin = Host.FramePlugin()
  local read = plugin and plugin.waypoint
  local waypoint = type(read) == "function" and read()
  if type(waypoint) ~= "table" or type(waypoint.x) ~= "number" or type(waypoint.y) ~= "number" then return end

  -- The client's map coordinates are (-world Y, -world X).
  local dx = (-waypoint.y - view.center_x) * view.scale
  local dy = (-waypoint.x - view.center_y) * view.scale
  local size = 6 * Style.scale()
  local margin = size + 2

  if view.kind == "minimap" then
    local reach = view.radius - margin
    if reach <= 0 or dx * dx + dy * dy > reach * reach then return end
    local turn = math.modf(view.turn) * math.pi / 256
    local sine, cosine = math.sin(turn), math.cos(turn)
    dx, dy = dx * cosine - dy * sine, dx * sine + dy * cosine
  end
  local x, y = view.cx + dx, view.cy + dy
  if x - margin < view.x0 or x + margin > view.x1 or y - margin < view.y0 or y + margin > view.y1 then return end

  diamond(x, y, size + 1, 0, 0, 0, 0.9)
  diamond(x, y, size, gold[1], gold[2], gold[3], gold[4])
end)
