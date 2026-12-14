-- SPDX-License-Identifier: MIT
-- A slider previews locally. Commit only the last value when ImGui releases
-- the control, including gamepad confirmation. A new settings revision
-- invalidates the gesture even if the new owner has the same value.
return function()
  local pending, owner, blocked = {}, nil, {}
  return function(widget, label, saved, low, high, revision)
    if owner ~= revision then
      for id in pairs(pending) do blocked[id] = true end
      pending, owner = {}, revision
    end
    local value, changed = widget(label, pending[label] or saved, low, high)
    local active = ui.IsItemActive and ui.IsItemActive()
    if blocked[label] then
      if not active then blocked[label] = nil end
      return saved, false
    end
    if changed then pending[label] = value end
    if active then return value, false end
    local draft = pending[label]
    pending[label] = nil
    if draft == nil or draft == saved then return saved, false end
    if changed or not ui.IsItemDeactivatedAfterEdit or ui.IsItemDeactivatedAfterEdit() then
      return draft, true
    end
    return saved, false
  end
end
