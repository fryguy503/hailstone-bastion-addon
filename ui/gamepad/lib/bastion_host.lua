-- SPDX-License-Identifier: MIT
-- Keep host lookups live: the UI facade may be a guarded proxy and plugins can unload between frames.
local M = {}
BASTION_FRAME_PLUGIN = BASTION_FRAME_PLUGIN or {}
local cached = BASTION_FRAME_PLUGIN
local visibilityBits = {citadel=0, factions=2, home_city=4, pet_inventory=6, saved_expeditions=8, tradeskill_plans=10}
local function method(module, name, previous)
  local api = type(hs) == "table" and hs.UI or nil
  local service = type(api) == "table" and api[module] or nil
  local current = type(service) == "table" and service[name] or nil
  if type(current) == "function" then return current end
  local flat = type(hs) == "table" and hs[previous] or nil
  if type(flat) == "function" then return flat end
end
function M.Plugin(name)
  local call = method("plugins", "Get", "Plugin")
  if call then return call(name) end
end
function M.FramePlugin()
  local frameCount = type(ui) == "table" and ui.GetFrameCount
  if type(frameCount) ~= "function" then return M.Plugin("bastion") end
  local frame = frameCount()
  if cached.frame ~= frame then
    cached.frame, cached.plugin, cached.flagsRead = frame, M.Plugin("bastion"), false
  end
  return cached.plugin
end
function M.InvalidateVisibility()
  cached.flagsRead = false
end
local function frameFlags(plugin)
  local share = cached.plugin == plugin
  local flags
  if share and cached.flagsRead then
    flags = cached.flags
  else
    local read = plugin.ui_visibility
    flags = type(read) == "function" and read()
    if share then cached.flags, cached.flagsRead = flags, true end
  end
  if math.type(flags) == "integer" then return flags end
end
-- Legacy providers have no wake bits. Keep their dedicated visible-only
-- probes running, including checks for deadlines before a render receipt.
local wakeBits = {expedition_journal=13, telegraphs=14}
function M.FrameMayShow(plugin, name)
  if not plugin then return false end
  local flags = frameFlags(plugin)
  return not flags or flags & (1 << 12) == 0 or flags & (1 << wakeBits[name]) ~= 0
end
function M.MarkBars(plugin)
  local flags = plugin and frameFlags(plugin)
  if not flags then return false end
  local scope = (flags >> 16) & 3
  return flags & (1 << 15) ~= 0, scope == 1 and "group" or scope == 2 and "raid" or nil
end
function M.FrameVisibility(plugin, name)
  if not plugin then return false, false end
  local flags = frameFlags(plugin)
  if flags then
    local bits = (flags >> visibilityBits[name]) & 3
    return (bits & 1) ~= 0, (bits & 2) ~= 0
  end
  local read = plugin[name]
  local state = type(read) == "function" and read("visibility")
  if type(state) == "table" then return state.active == true, state.shown == true, state end
  return false, false
end
function M.ItemIcon(icon)
  local call = method("assets", "ItemIcon", "ItemIcon")
  if call then return call(icon) end
end
function M.UiAnimation(name)
  local call = method("assets", "Animation", "UiAnimation")
  if call then return call(name) end
end
return M
