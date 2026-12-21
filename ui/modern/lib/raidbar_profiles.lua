local Citadel = dofile("lib/citadel_style.lua")
local C = Citadel
local M = {quickConfig = dofile("lib/raidbar_quick_config.lua")}
local Quick = dofile("lib/raidbar_quick.lua")

local presetIds = {"default", "small", "compact", "super", "notitles", "healer", "wide", "strip", "flat"}
local presets = {
  default = {label = "Hailstone Default"},
  small = {label = "Small raid", columns = 2, width = 172, groupGap = 9, classTags = true},
  compact = {label = "Compact", width = 138, height = 28, groupGap = 4, memberGap = 2, roles = false},
  super = {label = "Super compact", columns = 6, width = 110, height = 20, groupGap = 4, memberGap = 1, mana = false, roles = false},
  notitles = {label = "No titles", columns = 6, width = 110, height = 22, groupGap = 4, memberGap = 1,
    mana = false, title = false, headings = false, roles = false},
  healer = {label = "Healer grid", width = 164, height = 36, groupGap = 5, sort = "health"},
  wide = {label = "Wide groups", columns = 6, width = 126, height = 26, groupGap = 5, memberGap = 2, roles = false},
  strip = {label = "Roster strip", grouped = false, columns = 1, width = 198, height = 20, groupGap = 0,
    memberGap = 1, headings = false, mana = false, roles = false},
  flat = {label = "Flat grid", grouped = false, columns = 8, width = 104, height = 24, groupGap = 3,
    memberGap = 2, headings = false, mana = false, roles = false},
}
local baseLayout = {
  columns = 4, width = 150, height = 44, groupGap = 6, memberGap = 3,
  grouped = true, title = true, headings = true, empty = false, mana = true, endurance = false,
  percent = true, roles = true, classTags = false, sort = "roster",
  growth = "right", mineFirst = false, stable = false,
}
local layoutFields = {
  "columns", "width", "height", "groupGap", "memberGap", "grouped", "title", "headings",
  "empty", "mana", "endurance", "percent", "roles", "classTags", "sort",
  "growth", "mineFirst", "stable",
}
local geometryFields = {
  columns = {"Columns", 1, 12}, width = {"Member width", 80, 500}, height = {"Min. member height", 16, 80},
  groupGap = {"Group spacing", 0, 32}, memberGap = {"Member spacing", 0, 16},
}
local toggleFields = {
  {"title", "Show raid title"}, {"mana", "Show observed mana"}, {"endurance", "Show observed endurance"},
  {"percent", "Show health percentage"}, {"roles", "Show role markers"}, {"classTags", "Show class abbreviations"},
}
local tiers = {
  {"small", "1-12 members", "small"}, {"medium", "13-30 members", "compact"},
  {"large", "31-48 members", "wide"}, {"full", "49-72 members", "super"},
}
local styles, styleLabels = {"hailstone", "class", "subdued"},
  {hailstone = "Hailstone Default", class = "Class Health", subdued = "Subdued"}
local directions, directionLabels = {"right", "left", "down", "up"},
  {right = "Right", left = "Left", down = "Down", up = "Up"}
local groupAnchors = {"off", "tl", "tr", "cl", "cr", "bl", "br"}
local groupLabels = {off = "Off", tl = "Top left", tr = "Top right", cl = "Center left",
  cr = "Center right", bl = "Bottom left", br = "Bottom right"}
local sorts, sortLabels = {"roster", "group", "class", "roles", "name", "health"},
  {roster = "Roster order", group = "Group", class = "Class", roles = "Type",
   name = "Alphabetical", health = "Lowest health"}
local visibilityIds = {"all", "combat", "triage", "my-group", "available", "support", "critical", "custom"}
local visibilityLabels = {all = "All members", combat = "Combat only", triage = "Triage", ["my-group"] = "My subgroup",
  available = "Available members", support = "Tanks & healers", critical = "Critical only", custom = "Custom"}
local presences, presenceLabels = {"raid", "combat", "rest", "never"},
  {raid = "While in a raid", combat = "In combat only", rest = "Out of combat only", never = "Never"}
local actions, actionLabels = {"show", "dim", "hide"}, {show = "Show", dim = "Dim", hide = "Hide"}
local ruleIds = {"low-health", "unavailable", "dead", "self", "my-group", "group", "tank", "healer", "damage", "any"}
local ruleLabels = {
  ["low-health"] = "Health below (%)", unavailable = "Unavailable", dead = "Dead", self = "My character",
  ["my-group"] = "My subgroup", group = "Subgroup number", tank = "Tank", healer = "Healer", damage = "Damage", any = "Any member",
}
local ruleBounds = {["low-health"] = {1, 100, 65}, group = {1, 12, 1}}
local tankClasses, healerClasses = {[1] = true, [3] = true, [5] = true}, {[2] = true, [6] = true, [10] = true}
local capacity, maxRules = 4096, 24

local function integer(value, min, max)
  local number = math.tointeger(value)
  if number and number >= min and number <= max then return number end
end

local function flag(value)
  if value == "1" then return true end
  if value == "0" then return false end
end

local function layoutValue(key, value)
  local bounds = geometryFields[key]
  if bounds then return integer(value, bounds[2], bounds[3]) end
  if key == "sort" and sortLabels[value] then return value end
  if key == "growth" and directionLabels[value] then return value end
  if type(baseLayout[key]) == "boolean" then
    if type(value) == "boolean" then return value end
    return flag(value)
  end
end

local function newVisibility(name)
  local config = {preset = name, presence = "raid", fallback = "show", rules = {}}
  if name == "combat" then config.presence = "combat" end
  if name == "triage" or name == "critical" then
    config.rules = {{condition = "dead", action = "show"},
      {condition = "low-health", action = "show", value = name == "triage" and 65 or 40}}
    config.fallback = name == "triage" and "dim" or "hide"
  elseif name == "my-group" then
    config.rules, config.fallback = {{condition = "my-group", action = "show"}}, "hide"
  elseif name == "available" then
    config.rules = {{condition = "unavailable", action = "hide"}}
  elseif name == "support" then
    config.rules, config.fallback = {{condition = "tank", action = "show"}, {condition = "healer", action = "show"}}, "hide"
  end
  return config
end

local function defaults()
  local mapping = {}
  for _, tier in ipairs(tiers) do mapping[tier[1]] = tier[3] end
  return {legacy = true, selected = "default", automatic = false, sizes = mapping, layouts = {},
    healthStyle = "hailstone", groupAnchor = "off", customSort = "roster", visibility = newVisibility("all")}
end

local function validRule(condition, action, value)
  if not ruleLabels[condition] or not actionLabels[action] then return end
  local bounds = ruleBounds[condition]
  if bounds then
    value = integer(value, bounds[1], bounds[2])
    if not value then return end
  else
    value = nil
  end
  return {condition = condition, action = action, value = value}
end

local function split(text)
  local fields = {}
  for field in (text .. ","):gmatch("([^,]*),") do fields[#fields + 1] = field end
  return fields
end

function M.decode(blob)
  local config = defaults()
  if type(blob) ~= "string" or #blob > capacity or blob:sub(1, 4) ~= "RP1|" or blob:find("[^ -~]") then
    return config
  end
  for token in blob:gmatch("[^|]+") do
    local key, value = token:match("^(%l+)=(.*)$")
    if key == "l" then
      local legacy = flag(value)
      if legacy ~= nil then config.legacy = legacy end
    elseif key == "a" then
      config.automatic = flag(value) == true
    elseif key == "p" and presets[value] then
      config.selected = value
    elseif key == "h" and styleLabels[value] then
      config.healthStyle = value
    elseif key == "g" and groupLabels[value] then
      config.groupAnchor = value
    elseif key == "q" then
      config.quick = M.quickConfig.decode(split(value))
    elseif key == "sort" and sortLabels[value] then
      config.customSort = value
    elseif key == "s" then
      local mapping = split(value)
      for index, tier in ipairs(tiers) do
        if presets[mapping[index]] then config.sizes[tier[1]] = mapping[index] end
      end
    elseif key == "v" then
      local values = split(value)
      if visibilityLabels[values[1]] then config.visibility.preset = values[1] end
      if presenceLabels[values[2]] then config.visibility.presence = values[2] end
      if actionLabels[values[3]] then config.visibility.fallback = values[3] end
    elseif key == "r" and #config.visibility.rules < maxRules then
      local fields = split(value)
      local rule = validRule(fields[1], fields[2], fields[3])
      if rule then config.visibility.rules[#config.visibility.rules + 1] = rule end
    elseif key == "o" then
      local id, values = value:match("^([%w-]+),(.+)$")
      if presets[id] then
        local override = config.layouts[id] or {}
        for field in values:gmatch("[^,]+") do
          local name, item = field:match("^(%a+):([%w-]+)$")
          local setting = layoutValue(name, item)
          if setting ~= nil then override[name] = setting end
        end
        config.layouts[id] = next(override) and override or nil
      end
    end
  end
  return config
end

local function token(value)
  if type(value) == "boolean" then return value and "1" or "0" end
  return tostring(value)
end

function M.encode(config)
  local visibility = config.visibility or newVisibility("all")
  local mapping = {}
  for _, tier in ipairs(tiers) do
    local id = config.sizes and config.sizes[tier[1]]
    mapping[#mapping + 1] = presets[id] and id or tier[3]
  end
  local parts = {"RP1", "l=" .. token(config.legacy ~= false), "a=" .. token(config.automatic == true),
    "p=" .. (presets[config.selected] and config.selected or "default"),
    "s=" .. table.concat(mapping, ","), "h=" .. (styleLabels[config.healthStyle] and config.healthStyle or "hailstone"),
    "v=" .. (visibilityLabels[visibility.preset] and visibility.preset or "custom") .. ","
      .. (presenceLabels[visibility.presence] and visibility.presence or "raid") .. ","
      .. (actionLabels[visibility.fallback] and visibility.fallback or "show")}
  if config.quick then parts[#parts + 1] = "q=" .. M.quickConfig.encode(config.quick) end
  if groupLabels[config.groupAnchor] and config.groupAnchor ~= "off" then
    parts[#parts + 1] = "g=" .. config.groupAnchor
  end
  if sortLabels[config.customSort] and config.customSort ~= "roster" then
    parts[#parts + 1] = "sort=" .. config.customSort
  end
  for index, row in ipairs(visibility.rules or {}) do
    if index > maxRules then break end
    local rule = validRule(row.condition, row.action, row.value)
    if rule then
      parts[#parts + 1] = "r=" .. rule.condition .. "," .. rule.action .. (rule.value and "," .. rule.value or "")
    end
  end
  for _, id in ipairs(presetIds) do
    local override = config.layouts and config.layouts[id]
    if override then
      local fields = {"o=" .. id}
      for _, key in ipairs(layoutFields) do
        local value = layoutValue(key, override[key])
        if value ~= nil then fields[#fields + 1] = key .. ":" .. token(value) end
      end
      if #fields > 1 then parts[#parts + 1] = table.concat(fields, ",") end
    end
  end
  return table.concat(parts, "|")
end

local function presetId(config, count)
  if not config.automatic then return config.selected end
  local tier = count <= 12 and "small" or count <= 30 and "medium" or count <= 48 and "large" or "full"
  return config.sizes[tier]
end

local function layout(config, id)
  local geometry = {id = id, label = presets[id].label, healthStyle = config.healthStyle}
  local override = config.layouts[id]
  for _, key in ipairs(layoutFields) do
    local value = override and override[key]
    if value == nil then value = presets[id][key] end
    if value == nil then value = baseLayout[key] end
    geometry[key] = value
  end
  return geometry
end

-- The live frame retains decoded configurations. The mutable editor uses layout directly.
local cachedLayouts = setmetatable({}, {__mode = "k"})
function M.preset(config, count)
  if config.legacy then return end
  local id = presetId(config, count or 0)
  local cache = cachedLayouts[config]
  if not cache then cache = {}; cachedLayouts[config] = cache end
  if not cache[id] then cache[id] = layout(config, id) end
  return cache[id]
end

function M.presence(config)
  return config.visibility.presence
end

function M.show(config, combat)
  local presence = M.presence(config)
  local active = combat == true or combat == 1
  return presence == "raid" or presence == "combat" and active or presence == "rest" and not active
end

local function matches(rule, row, localGroup)
  local condition = rule.condition
  if condition == "unavailable" then return row.health_known ~= 1 end
  if condition == "dead" then return row.health_known == 1 and row.health == 0 end
  if condition == "low-health" then return row.health_known == 1 and row.health > 0 and row.health < rule.value end
  if condition == "self" then return row.self == 1 end
  if condition == "my-group" then return localGroup and localGroup > 0 and row.group == localGroup end
  if condition == "group" then return row.group == rule.value end
  if condition == "any" then return true end
  if row.pet == 1 then return false end
  if condition == "tank" then return tankClasses[row.class_id] == true end
  if condition == "healer" then return healerClasses[row.class_id] == true end
  local class = row.class_id
  return condition == "damage" and type(class) == "number" and class >= 1 and class <= 16
    and not tankClasses[class] and not healerClasses[class]
end

function M.visibility(config, row, localGroup)
  for _, rule in ipairs(config.visibility.rules) do
    if matches(rule, row, localGroup) then return rule.action end
  end
  return config.visibility.fallback
end

function M.filtersMembers(config)
  local visibility = config.visibility
  if visibility.fallback ~= "show" then return true end
  for _, rule in ipairs(visibility.rules) do
    if rule.action ~= "show" then return true end
  end
  return false
end

function M.vitalSensitive(config)
  for _, rule in ipairs(config.visibility.rules) do
    if rule.condition == "low-health" or rule.condition == "dead" or rule.condition == "unavailable" then return true end
  end
  return false
end

local choiceButtons = {}
local function choose(label, id, values, labels)
  if not ui.BeginCombo(label, labels[id]) then return id end
  local buttons = choiceButtons[label]
  if not buttons then
    buttons = {}
    for i, value in ipairs(values) do buttons[i] = labels[value] .. "##" .. label .. value end
    choiceButtons[label] = buttons
  end
  local selected = id
  for i, value in ipairs(values) do
    if ui.Selectable(buttons[i], value == id) then selected = value end
  end
  ui.EndCombo()
  return selected
end

local presetLabels = {}
for id, preset in pairs(presets) do presetLabels[id] = preset.label end
local sizeChoices, sizeLabels = {12, 24, 48, 72}, {[12] = "12 members", [24] = "24 members", [48] = "48 members", [72] = "72 members"}
local samples = {
  {name = "Brannoc", class_id = 1, health_known = 1, health = 96, group = 1, self = 1},
  {name = "Elara", class_id = 2, health_known = 1, health = 36, group = 1},
  {name = "Wren", class_id = 6, health_known = 1, health = 0, group = 2},
  {name = "Neris", class_id = 11, health_known = 0, health = 0, group = 2},
}
for _, row in ipairs(samples) do
  row.fraction = row.health_known == 1 and row.health / 100 or nil
  row.text = not row.fraction and "Unavailable" or row.fraction == 0 and "Dead" or row.health .. "%"
  row.dimmed = row.text .. " - dimmed"
  row.hidden = row.name .. " - hidden"
  row.color = row.fraction and (row.fraction < 0.5 and "warn" or "good") or "muted"
end
local pages = {"Presets & size", "Layout & text", "Visibility"}
local editor = {page = 1, size = 24, combat = false, version = 0, previewModes = {}}
local tierLabels, ruleTitles, sliderLabels, toggleLabels = {}, {}, {}, {}
for i, tier in ipairs(tiers) do tierLabels[i] = tier[2] .. "##rbsize" end
for i = 1, maxRules do ruleTitles[i] = "Rule " .. i end
for key, field in pairs(geometryFields) do sliderLabels[key] = field[1] .. "##rbprof-" .. key end
for i, field in ipairs(toggleFields) do toggleLabels[i] = field[2] .. "##rbprof" end

local function edited()
  editor.version = editor.version + 1
  cachedLayouts[editor.draft] = nil
end

local function drawGroupNumber(draft)
  ui.SetNextItemWidth(ui.GetContentRegionAvail() * 0.52)
  local anchor = choose("Raid group number##rbprof", draft.groupAnchor, groupAnchors, groupLabels)
  if anchor ~= draft.groupAnchor then draft.groupAnchor = anchor; edited() end
end

local function restoreDraft(encoded)
  editor.draft = M.decode(encoded)
  editor.visibilityPreset = editor.draft.visibility.preset
  edited()
  editor.encoded, editor.encodedVersion = encoded, editor.version
end

local function editorLayout()
  local id = presetId(editor.draft, editor.size)
  if editor.layoutVersion ~= editor.version or editor.layoutId ~= id then
    editor.geometry = layout(editor.draft, id)
    editor.layoutVersion, editor.layoutId = editor.version, id
  end
  return editor.geometry
end

local function drawPresets(draft)
  C.section("Raid layout")
  if Quick.enable(M.quickConfig, draft, edited) then
    return
  end
  local useProfiles, changed = ui.Checkbox("Use layout profiles", not draft.legacy)
  if changed then draft.legacy = not useProfiles; edited() end
  if draft.legacy then C.note("Using your existing raid bar layout.", "muted") end
  if not draft.automatic or draft.legacy then
    local selected = choose("Layout preset##rbprofile", draft.selected, presetIds, presetLabels)
    if selected ~= draft.selected then
      draft.selected, draft.automatic, draft.legacy = selected, false, false
      edited()
    end
  end
  local automatic, toggled = ui.Checkbox("Auto-select by raid size", draft.automatic)
  if toggled then draft.automatic, draft.legacy = automatic, false; edited() end
  if draft.automatic then
    for i, tier in ipairs(tiers) do
      local nextId = choose(tierLabels[i], draft.sizes[tier[1]], presetIds, presetLabels)
      if nextId ~= draft.sizes[tier[1]] then
        draft.sizes[tier[1]], draft.legacy = nextId, false
        edited()
      end
    end
  end
end

local function changeLayout(draft, id, key, value)
  local inherited = presets[id][key]
  if inherited == nil then inherited = baseLayout[key] end
  local override = draft.layouts[id] or {}
  if value == inherited then override[key] = nil else override[key] = value end
  draft.layouts[id] = next(override) and override or nil
  draft.legacy = false
  edited()
end

local function drawOrder(draft, geometry, managed)
  if managed and managed.sort and managed.sort ~= "roster" then
    C.note("The manager sorts by " .. managed.sort .. ". Choose roster under Visibility → Sort members within subgroup to use Member order.", "muted")
    return
  end
  local current = draft.legacy and draft.customSort or geometry.sort
  ui.SetNextItemWidth(ui.GetContentRegionAvail() * 0.55)
  local sort = choose("Member order##rbprof", current, sorts, sortLabels)
  if sort ~= current then
    if draft.legacy then draft.customSort = sort; edited()
    else changeLayout(draft, geometry.id, "sort", sort) end
  end
  if sort == "roles" then C.note("Tanks first, then healers, then DPS. Ties are alphabetical.", "muted")
  elseif sort == "group" then C.note("Groups 1–12, then ungrouped members. Names are alphabetical within each group.", "muted") end
  if not draft.legacy and sort == "health" then
    local stable, toggled = ui.Checkbox("Keep healer targets in roster order##rbprof", geometry.stable)
    if toggled then changeLayout(draft, geometry.id, "stable", stable) end
  end
end

local function drawLayout(draft, managed, inline)
  if not inline then drawGroupNumber(draft) end
  local geometry = editorLayout()
  local id = geometry.id
  local managerGrid = managed and managed["extra.geometry"]
  C.section(geometry.label, inline and draft.automatic and ("Editing the preset for " .. editor.size .. " members.") or nil)
  local grouped, changed = ui.Checkbox("Group members into subgroups##rbprof", geometry.grouped)
  if changed then changeLayout(draft, id, "grouped", grouped) end
  if managerGrid then
    C.note("Use manager geometry is on. Set Subgroups per row below. A narrow frame can fit fewer columns.", "muted")
  else
    if inline then C.note("This preset sets the grid. To use the frame dimensions below, enable Use manager geometry under Visibility.", "muted") end
    local label = grouped and "Subgroups per row##rbprof-columns" or "Members per row##rbprof-columns"
    if inline then ui.SetNextItemWidth(ui.GetContentRegionAvail() * 0.55) end
    local value, moved = ui.SliderInt(label, geometry.columns, geometryFields.columns[2], geometryFields.columns[3])
    if moved then changeLayout(draft, id, "columns", value) end
  end
  local direction = grouped and "Grow groups##rbprof" or "Grow members##rbprof"
  local growth = choose(direction, geometry.growth, directions, directionLabels)
  if growth ~= geometry.growth then changeLayout(draft, id, "growth", growth) end
  if grouped then
    local first, reordered = ui.Checkbox("My subgroup first##rbprof", geometry.mineFirst)
    if reordered then changeLayout(draft, id, "mineFirst", first) end
    if not managerGrid then
      if not managed or managed.showSubgroup ~= false then
        local headings, toggled = ui.Checkbox("Show subgroup headings##rbprof", geometry.headings)
        if toggled then changeLayout(draft, id, "headings", headings) end
      end
      local empty, toggled = ui.Checkbox("Show empty group slots##rbprof", geometry.empty)
      if toggled then changeLayout(draft, id, "empty", empty) end
    end
  end
  drawOrder(draft, geometry, managed)
  for _, key in ipairs(layoutFields) do
    local field = geometryFields[key]
    if field and key ~= "columns" and not managerGrid then
      local label = not grouped and key == "groupGap" and "Column spacing##rbprof-groupGap" or sliderLabels[key]
      if inline then ui.SetNextItemWidth(ui.GetContentRegionAvail() * 0.50) end
      local value, moved = ui.SliderInt(label, geometry[key], field[2], field[3])
      if moved then changeLayout(draft, id, key, value) end
    end
  end
  if inline and not ui.CollapsingHeader("Per-preset overrides##rb-profile") then return end
  for i, field in ipairs(toggleFields) do
    local key = field[1]
    if not (managerGrid and key == "title") then
      local value, toggled = ui.Checkbox(toggleLabels[i], geometry[key])
      if toggled then changeLayout(draft, id, key, value) end
    end
  end
  local healthStyle = choose("Health appearance##rbprof", draft.healthStyle, styles, styleLabels)
  if healthStyle ~= draft.healthStyle then draft.healthStyle = healthStyle; edited() end
  if C.button("Reset layout edits##rbprof", 0, false, draft.layouts[id] ~= nil) then
    draft.layouts[id] = nil
    edited()
  end
end

local function matchesVisibilityPreset(config, id)
  if id == "custom" then return false end
  local preset = newVisibility(id)
  if config.presence ~= preset.presence or config.fallback ~= preset.fallback or #config.rules ~= #preset.rules then
    return false
  end
  for index, rule in ipairs(config.rules) do
    local expected = preset.rules[index]
    if rule.condition ~= expected.condition or rule.action ~= expected.action or rule.value ~= expected.value then
      return false
    end
  end
  return true
end

local function drawRules(draft)
  local config = draft.visibility
  local selected = choose("Visibility preset##rbprof", config.preset, visibilityIds, visibilityLabels)
  if selected ~= config.preset then
    editor.visibilityPreset = selected
    if selected == "custom" then
      config.preset = "custom"
    else
      config = newVisibility(selected)
      draft.visibility = config
    end
    edited()
  end
  local changed = false
  local presence = choose("Show raid bars##rbprof", config.presence, presences, presenceLabels)
  if presence ~= config.presence then config.presence, changed = presence, true end
  C.note("The first matching rule decides what happens to a member.", "muted")
  local from, to, remove
  for index, rule in ipairs(config.rules) do
    ui.PushID(index)
    C.section(ruleTitles[index])
    local condition = choose("Condition##rbrule", rule.condition, ruleIds, ruleLabels)
    if condition ~= rule.condition then
      local bounds = ruleBounds[condition]
      rule.condition, rule.value, changed = condition, bounds and bounds[3] or nil, true
    end
    local bounds = ruleBounds[condition]
    if bounds then
      local label = condition == "group" and "Subgroup number##rbrule" or "Health below (%)##rbrule"
      local value, moved = ui.SliderInt(label, rule.value, bounds[1], bounds[2])
      if moved then rule.value, changed = value, true end
    end
    local action = choose("Action##rbrule", rule.action, actions, actionLabels)
    if action ~= rule.action then rule.action, changed = action, true end
    if C.button("Move up##rbrule", 0, false, index > 1) then from, to = index, index - 1 end
    ui.SameLine()
    if C.button("Move down##rbrule", 0, false, index < #config.rules) then from, to = index, index + 1 end
    ui.SameLine()
    if C.button("Remove##rbrule", 0, false, true) then remove = index end
    ui.PopID()
  end
  if remove then
    table.remove(config.rules, remove)
    changed = true
  elseif from then
    config.rules[from], config.rules[to] = config.rules[to], config.rules[from]
    changed = true
  end
  if C.button("Add rule##rbprof", 0, false, #config.rules < maxRules) then
    config.rules[#config.rules + 1] = {condition = "low-health", action = "show", value = 65}
    changed = true
  end
  ui.SameLine()
  if C.button("Clear rules##rbprof", 0, false, #config.rules > 0) then config.rules, changed = {}, true end
  local fallback = choose("If no rule matches##rbprof", config.fallback, actions, actionLabels)
  if fallback ~= config.fallback then config.fallback, changed = fallback, true end
  if changed then
    config.preset = matchesVisibilityPreset(config, editor.visibilityPreset) and editor.visibilityPreset or "custom"
    edited()
  end
end

local function updatePreview()
  if editor.previewVersion == editor.version and editor.previewSize == editor.size and editor.previewCombat == editor.combat then
    return
  end
  editor.previewVersion, editor.previewSize, editor.previewCombat = editor.version, editor.size, editor.combat
  local draft = editor.draft
  editor.previewVisible = M.show(draft, editor.combat)
  if not editor.previewVisible then return end
  local geometry = not draft.legacy and editorLayout()
  editor.previewLabel = geometry and geometry.label or "Existing raid bar layout"
  editor.previewDetail = geometry and (geometry.width .. " x " .. geometry.height .. " px  |  " .. geometry.columns ..
    (geometry.grouped and " subgroups per row" or " members per row"))
  if draft.quick then
    local q = draft.quick
    editor.previewLabel = M.quickConfig.labels[q.layout]
    editor.previewDetail = q.width .. " x " .. q.height .. " px  |  " .. M.quickConfig.labels[q.sort]
  end
  for i, row in ipairs(samples) do editor.previewModes[i] = M.visibility(draft, row, 1) end
end

local function drawPreview()
  C.section("Sample raid")
  editor.size = choose("Raid size##rb-preview", editor.size, sizeChoices, sizeLabels)
  editor.combat = ui.Checkbox("Preview in combat##rb-preview", editor.combat)
  updatePreview()
  if not editor.previewVisible then
    C.note("The overlay is hidden in this sample.", "muted")
    return
  end
  C.note(editor.previewLabel, "gold")
  C.note(editor.previewDetail, "muted")
  for i, row in ipairs(samples) do
    local shown = editor.previewModes[i]
    if shown == "hide" then
      C.note(row.hidden, "muted")
    else
      C.gauge(row.name, row.fraction, shown == "dim" and row.dimmed or row.text,
        shown == "dim" and "muted" or row.color, 18 * editor.scale)
    end
  end
end

local pageDrawers = {drawPresets, drawLayout, drawRules}
local function drawPage()
  if editor.page == 2 and editor.draft.quick then
    Quick.layout(M.quickConfig, editor.draft.quick, editor.scale, editor.size, edited)
    Quick.indicators(M.quickConfig, editor.draft.quick, editor.scale, edited)
  else
    pageDrawers[editor.page](editor.draft)
    if editor.page == 1 and editor.draft.quick then
      C.note("Set card sizes, sorting and indicators under Layout & text.", "muted")
    end
  end
end

local function syncEditor(config, revision, scale)
  if editor.source ~= config or editor.revision ~= revision then
    editor.source, editor.revision = config, revision
    local committed = M.encode(config)
    if committed ~= editor.saved then editor.message = nil end
    editor.saved = committed
    restoreDraft(committed)
  end
  editor.scale = scale
end

local function drawSave(p, revision, onSave, discardLabel, applyLabel)
  if editor.encodedVersion ~= editor.version then
    editor.encoded, editor.encodedVersion = M.encode(editor.draft), editor.version
  end
  local dirty = editor.encoded ~= editor.saved
  if C.button(discardLabel, 0, false, dirty) then
    restoreDraft(editor.saved)
    editor.message, dirty = "Draft discarded.", false
  end
  ui.SameLine()
  if C.button(applyLabel, 0, true, dirty and math.type(revision) == "integer" and revision > 0) then
    local encoded = editor.encoded
    local result = p.raidbars("presentation_set", encoded, revision)
    if result and (result.ok == 1 or result.ok == true) then
      editor.saved, editor.message = encoded, "Raid presentation applied."
      if onSave then onSave(M.decode(encoded), encoded) end
    else
      editor.message = result and result.error or "Raid presentation could not be saved."
    end
  end
  if editor.message then C.note(editor.message, "muted") end
end

function M.resetDesign()
  editor.source, editor.revision, editor.message = nil, nil, nil
end

function M.designProfile(config, revision, scale)
  syncEditor(config, revision, scale)
  if editor.encodedVersion ~= editor.version then
    editor.encoded, editor.encodedVersion = M.encode(editor.draft), editor.version
  end
  if editor.encoded ~= editor.saved then return editor.draft, editor.encoded end
  return config
end

function M.drawDesign(p, config, revision, scale, onSave, tab, managed, size, live)
  C = Citadel.manager
  syncEditor(config, revision, scale)
  if tab == "Text slots" then
    if editor.draft.quick then Quick.anchor(M.quickConfig, editor.draft.quick, scale, edited)
    else drawGroupNumber(editor.draft) end
    C.note("Show each member’s subgroup (1–12). The separate Group digits checkbox formats large values such as 1,000.", "muted")
  elseif tab == "Appearance" then
    if editor.draft.quick then Quick.indicators(M.quickConfig, editor.draft.quick, scale, edited) end
  elseif tab == "Layout" then
    drawPresets(editor.draft)
    if editor.draft.quick then
      Quick.layout(M.quickConfig, editor.draft.quick, scale, size or editor.size, edited)
      if not p.staged then Quick.indicators(M.quickConfig, editor.draft.quick, scale, edited) end
    elseif p.staged then
      editor.size = size
      if editor.draft.legacy then
        drawOrder(editor.draft, nil, managed)
      else
        drawLayout(editor.draft, managed, true)
        if live and live > 0 and presetId(editor.draft, live) ~= presetId(editor.draft, size) then
          C.note("Your raid uses " .. presetLabels[presetId(editor.draft, live)] .. ". Select Live size under Members to edit it.", "warn")
        end
      end
    elseif ui.CollapsingHeader("Per-preset overrides##rb-profile") then
      editor.size = choose("Raid size##rb-preview", editor.size, sizeChoices, sizeLabels)
      drawLayout(editor.draft, managed)
    end
  else
    drawRules(editor.draft)
  end
  if not p.staged then drawSave(p, revision, onSave, "Discard profile##rbprof", "Apply raid profile##rbprof") end
  return editor.draft.quick ~= nil or not editor.draft.legacy, editor.draft.quick
end

function M.draw(p, config, revision, _state, scale, onSave, managed)
  C = managed and Citadel.manager or Citadel
  syncEditor(config, revision, scale)
  editor.page = C.tabs("raidprofiles-page", pages, editor.page, true)
  local width, height = ui.GetContentRegionAvail()
  if ui.BeginChild("##rbprofiles-body", 0, math.max(1, height - 44 * scale), false) then
    if width >= 680 * scale then
      local panelHeight = math.max(1, height - 48 * scale)
      C.card("raidprofiles-left", width * 0.48, panelHeight, drawPage)
      ui.SameLine()
      C.card("raidprofiles-right", 0, panelHeight, drawPreview)
    else
      drawPage()
      drawPreview()
    end
  end
  ui.EndChild()

  drawSave(p, revision, onSave, "Discard draft##rbprof", "Apply draft##rbprof")
end

return M
