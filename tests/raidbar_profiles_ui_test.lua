local root = ADDON_ROOT or (arg and arg[1]) or "."
local Host = dofile(root .. "/tests/raidbars_ui_host.lua")
local checks = 0
local function check(ok, reason)
  checks = checks + 1
  assert(ok, reason)
end

for _, pack in ipairs({"modern", "gamepad"}) do
  local requests, accepted, fail = {}, nil, false
  local plugin = {raidbars = function(op, blob, revision)
    requests[#requests + 1] = {op, blob, revision}
    return fail and {ok = 0, error = "Scope changed."} or {ok = 1}
  end}
  local h = Host.new(root, pack, check, plugin)
  local BastionHost = dofile("lib/bastion_host.lua")
  local Profiles = dofile("lib/raidbar_profiles.lua")
  local state = {}
  local config, revision = Profiles.decode(""), 137
  check(Profiles.preset(config, 12) == nil and Profiles.show(config, false), "Empty scope changed existing geometry")
  check(Profiles.preset(Profiles.decode("RP2|l=0"), 24) == nil, "Unknown presentation schema was accepted")
  check(Profiles.preset(Profiles.decode("RP1|l=0|\n"), 24) == nil, "A multiline profile was accepted")
  check(Profiles.preset(Profiles.decode("RP1|l=0|" .. string.rep("a", 4096)), 24) == nil, "An oversized profile was accepted")
  check(config.groupAnchor == "off" and Profiles.decode("RP1|g=unknown").groupAnchor == "off"
    and not Profiles.encode(config):find("|g=", 1, true), "An old or invalid profile enabled raid group numbers")
  check(config.customSort == "roster" and Profiles.decode("RP1|l=1|sort=unknown").customSort == "roster"
    and not Profiles.encode(config):find("|sort=", 1, true), "An old or invalid profile changed the custom grid order")
  for _, anchor in ipairs({"tl", "cl", "bl", "tr", "cr", "br"}) do
    local numbered = Profiles.decode("RP1|l=1|g=" .. anchor)
    local saved = Profiles.decode(Profiles.encode(numbered))
    check(numbered.groupAnchor == anchor and saved.groupAnchor == anchor and saved.legacy,
      "Raid group number anchor did not round-trip independently of layout profiles")
  end

  local automatic = Profiles.decode("RP1|l=0|a=1|s=small,compact,wide,super")
  for _, pair in ipairs({{1, "small"}, {12, "small"}, {13, "compact"}, {30, "compact"}, {31, "wide"},
      {48, "wide"}, {49, "super"}, {72, "super"}}) do
    check(Profiles.preset(automatic, pair[1]).id == pair[2], "A raid-size boundary selected the wrong layout")
  end
  for _, id in ipairs({"default", "small", "compact", "super", "notitles", "healer", "wide", "strip", "flat"}) do
    local preset = Profiles.preset(Profiles.decode("RP1|l=0|p=" .. id), 24)
    check(preset.id == id and preset.width > 0 and preset.height > 0, "A layout preset was missing")
  end
  local overridden = Profiles.decode("RP1|l=0|a=1|s=small,,wide,super|h=class|o=compact,width:145,title:0,groupGap:0,sort:name,mana:0|future=value")
  local geometry = Profiles.preset(overridden, 24)
  check(geometry.width == 145 and not geometry.title and not geometry.mana and geometry.groupGap == 0 and geometry.sort == "name",
    "An override lost a zero or false field")
  check(geometry.healthStyle == "class" and geometry == Profiles.preset(overridden, 24), "Effective profile did not cache or publish health appearance")
  local serialized = Profiles.encode(overridden)
  check(#serialized < 4096 and not serialized:find("[^ -~]"), "Profile cannot pass native file validation")
  check(Profiles.encode(Profiles.decode(serialized)) == serialized, "The profile codec is not deterministic")
  local malformed = Profiles.decode("RP1|l=0|o=default,width:0,columns:100,height:78|r=group,hide,99|r=low-health,bad,55")
  check(Profiles.preset(malformed).width == 150 and Profiles.preset(malformed).height == 78 and #malformed.visibility.rules == 0,
    "Malformed fields changed settings outside the supported range")
  local crowded = Profiles.decode("RP1|l=0" .. string.rep("|r=any,show", 30))
  check(#crowded.visibility.rules == 24, "Unbounded visibility rule count")

  local mixed = Profiles.decode("RP1|v=custom,rest,show|r=unavailable,hide|r=healer,show|r=low-health,dim,60|r=dead,dim")
  local member = {class_id = 2, group = 1, health_known = 1, health = 30, self = 1}
  check(Profiles.presence(mixed) == "rest" and Profiles.show(mixed, 0) and not Profiles.show(mixed, 1), "Combat presence used Lua truthiness for SDK flags")
  check(Profiles.visibility(mixed, member, 1) == "show", "First matching rule did not win")
  member.health_known = 0
  check(Profiles.visibility(mixed, member, 1) == "hide" and Profiles.vitalSensitive(mixed), "Unavailable vitals did not take priority")
  member.health_known, member.health, member.class_id = 1, 0, 4
  check(Profiles.visibility(mixed, member, 1) == "dim", "Known zero was confused with a missing health measurement")
  check(not Profiles.vitalSensitive(config), "Default rules forced geometry rebuilds on every vital change")
  check(not Profiles.filtersMembers(config) and Profiles.filtersMembers(mixed) and
    not Profiles.filtersMembers(Profiles.decode("RP1|r=low-health,show,65")), "Member filtering detected a policy with no visible changes")

  local encodes, previewLooks = 0, 0
  local encode, visibility = Profiles.encode, Profiles.visibility
  Profiles.encode = function(...)
    encodes = encodes + 1
    return encode(...)
  end
  Profiles.visibility = function(...)
    previewLooks = previewLooks + 1
    return visibility(...)
  end

  ui.window("Profile fixture", function()
    Profiles.draw(BastionHost.FramePlugin(), config, revision, state, 1, function(nextConfig, blob)
      accepted = {nextConfig, blob}
    end)
  end)
  local function frame() h.frame("Profile fixture") end
  local function choose(label, caption, id)
    h.combos[label], h.selects[caption .. "##" .. label .. id] = true, true
    frame()
    h.combos[label] = nil
  end
  local function click(label)
    h.buttons[label] = true
    frame()
  end
  frame()
  check(#requests == 0 and h.texts["Using your existing raid bar layout."], "Opening the panel changed the previous layout")
  local initialEncodes, initialLooks = encodes, previewLooks
  for _, page in ipairs({"Layout & text", "Visibility", "Presets & size"}) do
    click(page .. "##raidprofiles-page")
    for _ = 1, 12 do frame() end
  end
  check(encodes == initialEncodes and previewLooks == initialLooks, "An untouched page repeated profile serialization or preview evaluation")
  choose("Raid size##rb-preview", "48 members", "48")
  check(encodes == initialEncodes and previewLooks == initialLooks + 4, "Preview size changed the draft or did not rebuild the preview")
  local resizedLooks = previewLooks
  frame()
  check(previewLooks == resizedLooks, "Preview size failed to stabilize")
  choose("Layout preset##rbprofile", "No titles", "notitles")
  check(h.texts["No titles"] and #requests == 0 and Profiles.preset(config, 24) == nil, "A draft modified committed geometry")
  click("Discard draft##rbprof")
  frame()
  check(h.texts["Existing raid bar layout"] and #requests == 0, "Discard did not restore the legacy preview")
  choose("Layout preset##rbprofile", "Healer grid", "healer")
  click("Layout & text##raidprofiles-page")
  choose("Raid group number##rbprof", "Bottom right", "br")
  h.sliders["Member width##rbprof-width"] = 183
  frame()
  choose("Health appearance##rbprof", "Subdued", "subdued")
  click("Visibility##raidprofiles-page")
  choose("Visibility preset##rbprof", "Triage", "triage")
  check(h.texts["96% - dimmed"] and h.texts["36%"] and h.texts["Dead"], "Triage preview did not distinguish healthy, injured and dead members")
  click("Apply draft##rbprof")
  check(accepted and requests[1][1] == "presentation_set" and requests[1][2] == accepted[2] and requests[1][3] == revision,
    "Apply omitted the native revision or did not hand back its committed config")
  geometry = Profiles.preset(accepted[1], 24)
  check(geometry.id == "healer" and geometry.width == 183 and geometry.healthStyle == "subdued", "Apply lost per-preset layout or independent style")
  check(accepted[1].groupAnchor == "br" and config.groupAnchor == "off", "Apply lost the raid group number or changed the original")

  config, revision = accepted[1], revision + 1
  frame()
  local beforeRevert = #requests
  h.sliders["Health below (%)##rbrule"] = 66
  frame()
  h.sliders["Health below (%)##rbrule"] = 65
  frame()
  click("Apply draft##rbprof")
  check(#requests == beforeRevert, "Reverting a visibility threshold left the draft dirty")
  click("Layout & text##raidprofiles-page")
  choose("Raid group number##rbprof", "Off", "off")
  click("Discard draft##rbprof")
  click("Apply draft##rbprof")
  check(#requests == beforeRevert and config.groupAnchor == "br", "Discard changed the saved number anchor")
  h.sliders["Member width##rbprof-width"] = 184
  frame()
  h.sliders["Member width##rbprof-width"] = 183
  frame()
  click("Apply draft##rbprof")
  check(#requests == beforeRevert, "Reverting a layout override left the draft dirty")
  click("Visibility##raidprofiles-page")
  choose("Visibility preset##rbprof", "Tanks & healers", "support")
  member.class_id, member.health = 9, 18
  fail = true
  local previous = accepted
  click("Apply draft##rbprof")
  check(accepted == previous and h.texts["Scope changed."], "A rejected save mutated the committed profile or hid its reason")
  fail = false
  click("Apply draft##rbprof")
  check(Profiles.visibility(accepted[1], member, 1) == "hide" and not Profiles.vitalSensitive(accepted[1]),
    "Support visibility accepted a damage member or unnecessarily watched vitals")
  check(Profiles.preset(config, 24).healthStyle == "subdued", "Visibility editing contaminated the caller's saved data")

  config, revision = accepted[1], revision + 1
  frame()
  choose("Visibility preset##rbprof", "Available members", "available")
  choose("Condition##rbrule", "Any member", "any")
  click("Add rule##rbprof")
  check(h.texts["Elara - hidden"], "The first rule did not hide a low-health member")
  click("Move down##rbrule")
  check(h.texts["36%"] and not h.texts["Elara - hidden"], "Moving a rule did not update first-match priority")
  click("Clear rules##rbprof")
  choose("If no rule matches##rbprof", "Dim", "dim")
  click("Apply draft##rbprof")
  check(#accepted[1].visibility.rules == 0 and Profiles.visibility(accepted[1], member, 1) == "dim",
    "Clear or default action was not saved")

  config, revision = accepted[1], revision + 1
  click("Presets & size##raidprofiles-page")
  choose("Layout preset##rbprofile", "Flat grid", "flat")
  click("Layout & text##raidprofiles-page")
  for _, order in ipairs({{"Group", "group"}, {"Class", "class"}, {"Type", "roles"}, {"Alphabetical", "name"}}) do
    choose("Member order##rbprof", order[1], order[2])
    click("Apply draft##rbprof")
    config, revision = Profiles.decode(accepted[2]), revision + 1
    local preset = Profiles.preset(config, 24)
    check(preset.id == "flat" and preset.sort == order[2] and config.customSort == "roster",
      pack .. " failed to save " .. order[1] .. " order specifically for Flat grid")
  end
  h.boxes["Use layout profiles"] = false
  click("Presets & size##raidprofiles-page")
  click("Layout & text##raidprofiles-page")
  choose("Member order##rbprof", "Type", "roles")
  click("Apply draft##rbprof")
  local custom = Profiles.decode(accepted[2])
  check(custom.legacy and custom.customSort == "roles" and custom.layouts.flat.sort == "name",
    "Saving a custom grid order changed the active geometry or overwrote the Flat grid order")
  h.restore()
end

print("Raid bar profile UI PASS " .. checks .. " checks")
