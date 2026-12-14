-- SPDX-License-Identifier: MIT
local root = ADDON_ROOT or (arg and arg[1]) or "."
local setup = assert(loadfile(root .. "/tests/received_tools_ui_harness.lua"))()
local checks = 0

local function check(ok, why)
  checks = checks + 1
  if not ok then error(why, 2) end
end

local function fixtures()
  local relic = {
    relicId = 170009, name = "Jelvan", quantity = 1, credit = "credited",
    relicName = "Relic of the Tormentors",
    achievementId = 1800100201, componentId = 1800200211, componentType = 1,
  }
  local detail = {}
  for key, value in pairs(relic) do detail[key] = value end
  detail.rewards = {
    {itemId = 47308, name = "Bazu Claw Hammer", availability = "available"},
    {itemId = 47300, name = "Mask of Lament", availability = "lore_conflict"},
    {itemId = 47301, availability = "unavailable"},
  }
  return {
    ["normal:0"] = {
      serverNow = 1000, unlock = {state = "unlocked"},
      run = {state = "rejoin", expiresAt = 8200, sealed = true},
      replay = {state = "locked", expiresAt = 260200},
      roster = {state = "ready", kind = "run", members = {
        {name = "Journal Member", state = "eligible", isLeader = true},
      }},
    },
    ["hard:0"] = {serverNow = 1000, unlock = {state = "locked"}, run = {state = "none"}, replay = {state = "clear"}},
    ["vigil:0"] = {serverNow = 1000, unlock = {state = "not_required"}, run = {state = "none"}, replay = {state = "clear"}},
    ["copium:0"] = {serverNow = 1000, relics = {relic}},
    ["copium:170009"] = {serverNow = 1000, relic = detail},
    ["sleepers:0"] = {serverNow = 1000, publicPhase = "2.0", nextPhase = "1.0", rotation = "alternating",
      nextRotationAt = 8200, savedRun = {phase = "2.0", expiresAt = 1060}},
    ["tofs_group:0"] = {serverNow = 1000, unlock = {state = "not_required"},
      run = {state = "rejoin", expiresAt = 8200}, replay = {state = "locked", expiresAt = 22600},
      roster = {kind = "run", state = "ready", members = {{name = "Assigned Group Member", state = "eligible"}}}},
    ["tofs_raid:0"] = {serverNow = 1000, unlock = {state = "unlocked", payment = "paid",
      items = {{name = "Splinters of the Unwritten Hour", quantity = 2, required = 3}}},
      run = {state = "resume", expiresAt = 8200}, replay = {state = "clear"}},
    ["broken_accord:0"] = {serverNow = 1000, unlock = {state = "locked", reason = "personal_velious_required"},
      run = {state = "none"}, replay = {state = "clear"}, roster = {state = "unavailable", reason = "leader_only"}},
    ["firefell:0"] = {serverNow = 1000, unlock = {state = "unlocked"},
      run = {state = "none"}, replay = {state = "locked", expiresAt = 2200},
      completion = {state = "locked", expiresAt = 44200}, chapters = {
        {name = "Velious", state = "unlocked", roster = {kind = "request", state = "ready",
          members = {{name = "Velious Tester", state = "eligible"}}}},
        {name = "Luclin", state = "locked", reason = "chapter_locked", roster = {kind = "request", state = "blocked",
          members = {{name = "Luclin Tester", state = "blocked", reason = "chapter_locked"}}}},
      }},
  }
end

for _, pack in ipairs({"modern", "gamepad"}) do
  local draw, clicks, texts = nil, {}, {}
  local selected, refreshed, inspected, spells = {}, {}, {}, {}
  local snapshots, closed, windowReads = 0, 0, 0
  local search, combo, scroll, detailLoads = nil, nil, 0, 0
  local picker = "##journal-expedition-selector"
  local activeCombo, expeditionPreview, expeditionItems, expeditionSelected, expeditionFocused
  local future = {
    id = "future_trial",
    label = "The Observatory of Ancient Échoes and Forgotten Constellations of the Celestial Explorers",
    title = "The Observatory Trial",
    zone = "The Observatory",
    subtitle = "Group expedition",
    description = "Ascend the observatory and align its instruments.",
    access = {{"Entry NPC", "The Observatory Keeper"}},
    encounters = {},
  }
  local state = {shown = false, connected = true, canInspectItem = true,
    character = "Journal Character", revision = "1", generation = "1"}
  local data = fixtures()
  local plugin = {
    expedition_journal = function(op, mode, id)
      if op == "window" then
        windowReads = windowReads + 1
        check(mode == "visible", "journal polled the full state when hidden")
        if state.shown then return state end
        return
      end
      if op == "close" then state.shown = false; closed = closed + 1; return end
      if op == "inspect_item" then inspected[#inspected + 1] = tonumber(mode); return end
      local key = mode .. ":" .. id
      if op == "select" then selected[#selected + 1] = key
      elseif op == "refresh" then refreshed[#refreshed + 1] = key
      elseif op == "snapshot" then snapshots = snapshots + 1; return {data = data[key]}
      else error("Unexpected Expedition Journal operation " .. tostring(op)) end
    end,
  }
  eq = {
    Plugin = function() return plugin end,
    SpellDetails = function(id) if id == 50903 then return "Spell Information  Dying-Light Frost" end end,
    ShowSpell = function(id) spells[#spells + 1] = id end,
  }
  local function buttonClicked(label)
    local id = label:match("##.*$")
    local click = clicks[label] or clicks[id]
    clicks[label] = nil
    if id then clicks[id] = nil end
    return click
  end
  ui = {
    window = function(_, fn) draw = fn end,
    Begin = function() return true, true end, End = function() end,
    BeginChild = function() return true end, EndChild = function() end,
    TextWrapped = function(text) texts[#texts + 1] = text end,
    Button = buttonClicked,
    Selectable = function(label, isSelected)
      if activeCombo == picker then
        local title = label:match("^(.-)##") or label
        expeditionItems[#expeditionItems + 1] = title
        if isSelected then expeditionSelected = title end
      end
      return buttonClicked(label)
    end,
    SameLine = function() end,
    SetScrollY = function(value) scroll = value end,
    GetScrollY = function() return scroll end,
    InputTextWithHint = function(_, _, value) return search or value end,
    BeginCombo = function(id, preview)
      if id == picker then expeditionPreview, expeditionItems, expeditionSelected, expeditionFocused = preview, {}, nil, nil end
      if id ~= combo then return false end
      activeCombo = id
      return true
    end,
    EndCombo = function() activeCombo = nil end,
    SetItemDefaultFocus = function()
      if activeCombo == picker then expeditionFocused = expeditionItems[#expeditionItems] end
    end,
  }
  local harness = setup(root, pack, ui, eq, check)
  local guideTable, guideColumns, guideWeights = false, 0, {}
  local beginTable, endTable, setupColumn = ui.BeginTable, ui.EndTable, ui.TableSetupColumn
  function ui.BeginTable(id, columns, ...)
    guideTable = id == "##journal-guardian-table"
    if guideTable then guideColumns, guideWeights = columns, {} end
    return beginTable(id, columns, ...)
  end
  function ui.TableSetupColumn(label, flags, weight)
    if guideTable then guideWeights[#guideWeights + 1] = weight end
    return setupColumn(label, flags, weight)
  end
  function ui.EndTable(...)
    guideTable = false
    return endTable(...)
  end
  local packDofile = dofile
  dofile = function(path)
    if path:match("^lib/encounter_library/detail_") then detailLoads = detailLoads + 1 end
    local result = packDofile(path)
    if path == "lib/expedition_journal_featured.lua" then result[#result + 1] = future end
    return result
  end
  dofile(root .. "/ui/" .. pack .. "/expedition_journal.lua")
  local function frame()
    texts = {}
    harness.advance()
    draw()
    harness.balanced()
  end
  local function shows(value)
    return table.concat(texts, "\n"):find(value, 1, true) ~= nil
  end
  local function showsTitle(value)
    return table.concat(texts, " "):gsub("%s+", " "):find(value, 1, true) ~= nil
  end
  local function click(label)
    clicks[label] = true
    frame()
  end
  local function selectExpedition(id)
    combo = picker
    click("##journal-expedition-" .. id)
    combo = nil
  end

  frame()
  check(windowReads == 1, "legacy provider lost its Journal visibility check")
  plugin.ui_visibility = function() return (1 << 12) | (state.shown and 1 << 13 or 0) end
  for _ = 1, 1000 do frame() end
  check(windowReads == 1 and snapshots == 0 and #selected == 0, "hidden journal read or requested server snapshots")

  state.shown = true
  frame()
  check(shows("Last Eclipse") and shows("Rejoin your saved run") and shows("2h left") and shows("3d left"),
    "native overview lost the saved run or separate replay clock")
  check(shows("Archivist of the Eclipse") and shows("Huntmaster Draeven"), "native overview omitted the packaged guide")
  check(guideColumns == 2 and #guideWeights == 2 and guideWeights[1] == 1 and guideWeights[2] == 1,
    "wide guardian guide let content set unequal column widths")
  local initialSnapshots = snapshots
  for _ = 1, 20 do frame() end
  check(snapshots == initialSnapshots and #selected == 1, "stable native frames rebuilt the snapshot or sent requests")
  check(detailLoads == 0, "overview eagerly loaded encounter details")

  combo = picker
  frame()
  combo = nil
  check(table.concat(expeditionItems, "|") == table.concat({"Mistmoore Eclipse", "Midnight Vigil", "Tower of Frozen Shadow",
    "ToV Broken Accord", "Firefell", "Sleeper's Tomb", "Seasonal", "Sanctus Seru", "Grieg's End", "Vex Thal",
    "Firefell Chapter 2", future.label}, "|") and
    expeditionSelected == "Mistmoore Eclipse" and expeditionFocused == expeditionSelected and #selected == 1,
    "opening the expedition selector omitted a catalog row, lost the current page, or sent a request")

  scroll = 124
  click("##journal-guide:expedition:gravekeeper-vhal")
  frame()
  check(shows("Ring of Blood") and shows("Break the Grave Seal") and shows("Tanks") and shows("Stay in the battle"),
    "Mistmoore guardian did not open its published ability, phase, role, and encounter notes")
  check(detailLoads == 1 and snapshots == initialSnapshots and #selected == 1,
    "native guardian details required a live query or repeatedly loaded their data")
  click("Back to expedition##journal-guide-back")
  frame()
  check(shows("Rejoin your saved run") and scroll == 124, "guardian back did not restore the expedition and scroll")

  click("Roster##journal-tab")
  check(shows("Journal Member · Leader") and shows("Can rejoin"), "saved run roster omitted the named leader or eligibility")
  harness.frame = harness.frame + 60 * 31
  frame()
  check(shows("Refresh to check the current roster.") and not shows("Journal Member"), "stale roster kept disclosing member rows")
  click("Refresh##journal-status")
  check(refreshed[#refreshed] == "normal:0", "native refresh did not request the current roster mode")

  click("Bloodbound##journal-mode")
  click("Overview##journal-tab")
  check(selected[#selected] == "hard:0" and shows("Writ required") and shows("Bloodbound requests"),
    "Bloodbound selection used the wrong live mode or unlock")
  selectExpedition("vigil")
  check(selected[#selected] == "vigil:0" and shows("Admission relics") and shows("3–6 characters"),
    "Midnight Vigil omitted its mode and prerequisites")

  click("##journal-route-copium")
  check(shows("Exact credit") and shows("1800200211") and shows("Ready to visit Copium")
    and shows("Bazu Claw Hammer") and shows("Lore conflict"), "native Copium detail omitted credit or vendor choices")
  check(selected[#selected] == "copium:170009", "Copium picked the wrong relic detail")
  click("##journal-item-copium-relic")
  click("##journal-item-copium-reward-47308")
  click("##journal-item-copium-reward-47301")
  check(#inspected == 2 and inspected[1] == 170009 and inspected[2] == 47308,
    "Copium did not inspect named items or allowed an unnamed item preview")

  local liveSnapshots, liveSelections = snapshots, #selected
  click("##journal-route-library")
  frame()
  check(shows("Encounter Library") and shows("Acrylia Caverns") and shows("Anguish, the Fallen Palace"),
    "native library omitted published encounters from multiple zones")
  click("Next##journal-library-next")
  check(shows("13–24 of") and not shows("Acrylia Caverns"), "library could not advance through more encounters")
  search = "sERu lord"
  frame()
  check(shows("Lord Inquisitor Seru") and shows("1–1 of 1 encounters"), "search failed to match terms across the encounter index")
  combo = "##journal-library-kind"
  click("Event##journal-library-kind:event")
  check(shows("No encounters match these filters."), "encounter-type filter did not narrow the search results")
  click("Raid##journal-library-kind:raid")
  combo = "##journal-library-zone"
  click("Acrylia Caverns##journal-library-zone:Acrylia Caverns")
  check(shows("No encounters match these filters."), "zone filter did not narrow the search results")
  click("Sanctus Seru##journal-library-zone:Sanctus Seru")
  combo = nil
  check(shows("Lord Inquisitor Seru") and shows("1–1 of 1 encounters"), "zone and raid filters lost the matching encounter")
  click("##journal-guide:library:sseru-lord-inquisitor-seru")
  frame()
  check(shows("Encounter plan") and shows("Lord Inquisitor Seru") and shows("Role tips") and detailLoads == 2,
    "native library did not load the selected encounter detail lazily")
  click("Back to encounters##journal-guide-back")
  search = nil
  frame()
  check(shows("1–1 of 1 encounters") and snapshots == liveSnapshots and #selected == liveSelections,
    "returning to the library lost filters or requested live expedition state")
  click("##journal-route-copium")

  state.generation, state.revision, state.connected = "2", "2", false
  state.canInspectItem = false
  frame()
  check(shows("Live status unavailable") and shows("Redemption status unavailable") and not shows("1800200211"),
    "disconnected window retained old character credit or failed to identify the unavailable live status")
  harness.width, harness.height = 420, 900
  selectExpedition("normal")
  check(shows("Gravekeeper Vhal") and shows("Personal status and roster eligibility are unavailable."),
    "narrow offline journal lost its packaged guide or unavailable state")
  check(guideColumns == 1 and #guideWeights == 1 and guideWeights[1] == 1,
    "narrow guardian guide retained side-by-side columns")
  click("##journal-route-library")
  frame()
  check(shows("Lord Inquisitor Seru") and not shows("unavailable"), "disconnect disabled the native guide library")

  local offlineSnapshots, offlineSelections = snapshots, #selected
  selectExpedition("tofs")
  check(showsTitle("The Seven Silences") and shows("3–6 characters") and shows("Keeper Avel Rimeglass"),
    "narrow featured menu did not open the group guide with access requirements")
  click("##journal-guide:featured:tofs-the-last-ember")
  frame()
  click("##journal-guide:spell:tofs-the-last-ember:1:50903")
  check(shows("Dying-Light Frost") and #spells == 1 and spells[1] == 50903,
    "the published encounter did not open its native spell record")
  click("##journal-guide-back")
  frame()
  click("Raid##journal-mode")
  frame()
  check(showsTitle("The Unwritten Hour") and shows("12–36 characters"), "ToFS raid reused group access requirements")
  combo = picker
  frame()
  combo = nil
  check(expeditionSelected == "Tower of Frozen Shadow" and expeditionFocused == expeditionSelected,
    "ToFS raid did not select the shared tower in the expedition selector")
  selectExpedition("broken_accord")
  check(showsTitle("The Broken Accord") and shows("Kreizenn"), "Broken Accord omitted raid encounter links")
  click("##journal-guide:featured:north-tov-broken-accord-kreizenn")
  frame()
  check(shows("Kreizenn") and shows("tribute drakes"), "featured encounter link did not open its full guide")
  click("##journal-guide-back")
  frame()
  check(showsTitle("The Broken Accord"), "featured encounter did not return to its previous page")
  selectExpedition("firefell")
  check(showsTitle("The Ember Chronicle") and shows("Chronicler Sihra") and shows("Saved run"),
    "Firefell omitted its entrance or chapter information")
  selectExpedition("sleepers")
  frame()
  check(shows("Public Tomb\nUnavailable") and shows("Sentinel of the Ages") and not shows("Your saved run"),
    "offline Sleeper page guessed the public phase or hid the guide")
  check(snapshots == offlineSnapshots and #selected == offlineSelections, "offline featured navigation made live requests")

  harness.width, harness.height = 1280, 900
  state.generation, state.revision, state.connected = "3", "3", true
  state.canInspectItem = true
  frame()
  check(selected[#selected] == "sleepers:0" and shows("Public Tomb\n2.0") and
    shows("Your guild’s next Static Mode request\n1.0") and shows("Your saved run\n2.0") and shows("2h left"),
    "Sleeper page conflated the public, next guild, or saved phase")
  click("Refresh##journal-status")
  check(refreshed[#refreshed] == "sleepers:0", "Sleeper refresh did not target phase status")
  harness.frame = harness.frame + 61 * 60
  frame()
  check(not shows("Your saved run"), "Sleeper page displayed an expired saved run")
  data["sleepers:0"] = {serverNow = 2000, nextPhase = "1.0", rotation = "guildless"}
  state.revision = "4"
  frame()
  check(shows("Public Tomb\nUnavailable") and shows("Your next Static Mode request\n1.0"),
    "partial Sleeper status guessed the public version or implied guild membership")
  selectExpedition("broken_accord")
  frame()
  check(selected[#selected] == "broken_accord:0" and shows("Combat tuning") and shows("24–36 level-60 characters")
    and shows("This character needs Velious access."), "Broken Accord missed live entry requirements or static tuning")
  click("Roster##journal-tab")
  check(shows("Ask the roster leader") and not shows("Assigned Group Member"), "Broken Accord exposed another roster")
  click("Overview##journal-tab")
  local beforeGuideSnapshots, beforeGuideSelections = snapshots, #selected
  click("##journal-guide:featured:north-tov-broken-accord-kreizenn")
  frame()
  check(shows("tribute drakes") and snapshots == beforeGuideSnapshots and #selected == beforeGuideSelections,
    "opening a published guide issued another live query")
  selectExpedition("tofs")
  check(selected[#selected] == "tofs_raid:0" and showsTitle("The Unwritten Hour"),
    "returning to the tower lost the remembered raid selection")
  click("Group##journal-mode")
  check(selected[#selected] == "tofs_group:0" and shows("Rejoin your saved run") and shows("2h left") and shows("6h left"),
    "ToFS Group did not separate active rejoin from the replay lockout")
  click("Roster##journal-tab")
  check(shows("Assigned Group Member") and shows("Can rejoin"), "ToFS Group did not show assigned roster eligibility")
  click("Raid##journal-mode")
  check(selected[#selected] == "tofs_raid:0" and shows("2 of 3 held") and shows("Already paid")
    and shows("Resume in DZ Manager"), "ToFS Raid lost materials, paid retry, or distinct restore instructions")
  selectExpedition("firefell")
  frame()
  check(selected[#selected] == "firefell:0" and shows("20m left") and shows("12h left")
    and shows("Chapter access"), "Firefell lost request, completion, or chapter state")
  click("Roster##journal-tab")
  check(shows("Velious Tester") and not shows("Luclin Tester"), "Firefell roster mixed chapter results")
  combo = "##journal-roster-chapter"
  click("Luclin")
  combo = nil
  check(shows("Luclin Tester") and not shows("Velious Tester"), "Firefell roster chapter selection ignored the new chapter")

  click("Overview##journal-tab")
  check(shows("Firefell Chapter 2 encounter guides"), "Firefell status omitted its Chapter 2 guide link")
  local beforeLuclinSnapshots, beforeLuclinSelections = snapshots, #selected
  click("##journal-related:firefell-chapter-2")
  frame()
  check(showsTitle("Firefell Chapter 2: The Stolen Names") and shows("request luclin"),
    "Firefell status did not open the chapter guide")

  local luclinGuides = {
    {"luclin-seasonal", "Luclin Seasonal Raids", "Theta Sigma", "thedeep-thought-horror-overfiend-seasonal", "Whispers from the Deep Mind"},
    {"unclaimed-dawn-seru", "The Day the Bells Went Sideways", "the sideways bells", "unclaimed-dawn-seru-1", "Quillik"},
    {"griegs-end", "The House That Forgot Morning", "the forgotten morning", "unclaimed-dawn-house-1", "Porter of the Unpacked Life"},
    {"vex-thal-stolen-names", "The Court of Stolen Names", "the stolen names", "vex-thal-stolen-names-va-dyn-khar", "Va Dyn Khar"},
    {"firefell-chapter-2", "Firefell Chapter 2: The Stolen Names", "request luclin", "firefell-chapter-2-nhar-vell", "Nhar"},
  }
  harness.width, harness.height = 420, 900
  for _, guide in ipairs(luclinGuides) do
    local id, title, entrance, slug, encounter = table.unpack(guide)
    selectExpedition(id)
    check(showsTitle(title) and shows(entrance) and showsTitle(encounter), "Luclin expedition missed entry details or guide: " .. id)
    click("##journal-guide:featured:" .. slug)
    frame()
    check(showsTitle(encounter) and shows("Overview"), "Luclin encounter did not open its packaged guide: " .. slug)
    click("##journal-guide-back")
    frame()
    check(showsTitle(title), "Luclin encounter did not return to its expedition: " .. slug)
  end
  check(snapshots == beforeLuclinSnapshots and #selected == beforeLuclinSelections,
    "Luclin static guides queried live state")
  click("##journal-related:firefell")
  frame()
  check(selected[#selected] == "firefell:0" and shows("Chapter access"),
    "Chapter 2 guide did not return to Firefell live status")

  local beforeFutureSnapshots, beforeFutureSelections = snapshots, #selected
  harness.width, harness.height = 420, 900
  selectExpedition(future.id)
  frame()
  check(shows(future.title) and shows("The Observatory Keeper") and not shows("unavailable")
    and utf8.len(expeditionPreview) and expeditionPreview:sub(-3) == "…"
    and snapshots == beforeFutureSnapshots and #selected == beforeFutureSelections,
    "new guide-only catalog row clipped its narrow selector preview or used live status")
  selectExpedition("normal")
  check(selected[#selected] == "hard:0" and shows("Huntmaster Draeven (Bloodbound)"),
    "expedition selector lost the remembered Eclipse difficulty")
  harness.close = true
  frame()
  check(closed == 1 and not state.shown, "native window close did not retire the view")
  harness.finish()
end

print("Expedition Journal UI PASS " .. checks .. " checks")
