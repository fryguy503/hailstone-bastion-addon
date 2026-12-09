-- SPDX-License-Identifier: MIT
local tofsZone = "Tower of Frozen Shadow"
local tofsEntry = "Keeper Avel Rimeglass in Iceclad"

local featured = {
  {
    id = "tofs_group",
    label = "ToFS Group",
    title = "The Seven Silences",
    art = "tofs",
    bannerTitle = "The Seven\nSilences",
    tagline = "Climb the tower floor by floor",
    zone = tofsZone,
    subtitle = "Group expedition",
    description = "Climb the tower floor by floor. Hail each unlocked floor's Echo Guide and have the group leader say begin.",
    access = {
      {"Entry NPC", tofsEntry},
      {"Roster", "3–6 characters, level 55+"},
      {"Request", "The group leader says group. Assigned members say enter."},
      {"Run length", "8 hours"},
      {"Replay", "8 hours from acceptance"},
    },
    encounters = {
      "tofs-the-last-ember",
      "tofs-the-missing-chapter",
      "tofs-supper-for-the-sightless",
      "tofs-a-body-on-loan",
      "tofs-until-death-refuses",
      "tofs-the-borrowed-furnace",
    },
  },
  {
    id = "tofs_raid",
    label = "ToFS Raid",
    title = "The Unwritten Hour",
    art = "tofs",
    bannerTitle = "The Unwritten\nHour",
    tagline = "Face the tower's raid trials",
    zone = tofsZone,
    subtitle = "Raid expedition",
    description = "Work through the tower's trials together. The first boss victory seals the raid's reward roster.",
    referenceItems = {
      {id = 147760, name = "Blood-Sealed Writ of the Last Eclipse"},
      {id = 148252, name = "Splinter of the Unwritten Hour"},
    },
    access = {
      {"Entry NPC", tofsEntry},
      {"Roster", "12–36 characters, level 55+"},
      {"Leader unlock", "Give one Blood-Sealed Writ of the Last Eclipse to the Mistmoore Archivist. This also unlocks Bloodbound."},
      {"New request", "Give Avel three Splinters of the Unwritten Hour together."},
      {"Saved run", "Say enter to rejoin an assigned expedition."},
      {"Run length", "8 hours"},
      {"Replay", "72 hours from the first boss victory"},
    },
    encounters = {
      "tofs-bailiff-of-borrowed-names",
      "tofs-the-uninvited-court",
      "tofs-the-marriage-of-ash",
      "tofs-vhalsera-and-the-borrowed-heart",
    },
  },
  {
    id = "broken_accord",
    label = "ToV Broken Accord",
    title = "The Broken Accord",
    art = "broken_accord",
    bannerTitle = "The Broken\nAccord",
    tagline = "Break the six court oaths to reveal Vulak",
    zone = "Temple of Veeshan",
    subtitle = "Seasonal raid",
    description = "Challenge one court at a time. Defeat all six courts in any order to reveal Vulak.",
    access = {
      {"Entry NPC", "Echo of the First Brood at the public ToV entrance"},
      {"Request size", "12–36 characters, level 55+"},
      {"Combat tuning", "24–36 level-60 characters"},
      {"Access", "Season 1 characters with Velious access"},
      {"Request", "The raid leader says The Broken Accord. Eligible members say Ready to enter."},
      {"Run length", "8 hours"},
      {"Replay", "48 hours from creation"},
    },
    encounters = {
      "north-tov-broken-accord-mirenilla",
      "north-tov-broken-accord-nevederia",
      "north-tov-broken-accord-koi",
      "north-tov-broken-accord-kreizenn",
      "north-tov-broken-accord-vyemm",
      "north-tov-broken-accord-feshlak",
      "north-tov-broken-accord-vulak",
    },
  },
  {
    id = "firefell",
    label = "Firefell",
    related = {id = "firefell-chapter-2", label = "Firefell Chapter 2 encounter guides"},
    title = "The Ember Chronicle",
    art = "firefell",
    bannerTitle = "The Ember\nChronicle",
    tagline = "Explore the public zone or request a chapter",
    zone = "Firefell",
    subtitle = "Public zone and group chapters",
    description = "Explore the public chapter or take your group into an eligible story chapter with Chronicler Sihra.",
    access = {
      {"Public entrance", "Follow the lava tunnel from the Ember Fissure in Shadeweaver's Thicket to the sealed wall."},
      {"Chapter NPC", "Chronicler Sihra inside the public entrance"},
      {"Roster", "3–6 characters for private chapters"},
      {"Run length", "6 hours"},
      {"Request replay", "30 minutes from creation"},
      {"Completion lockout", "24 hours across all chapters"},
      {"Saved run", "Say continue to Sihra to return to your original chapter."},
    },
    encounters = {},
  },
  {
    id = "sleepers",
    label = "Sleeper's Tomb",
    title = "Sleeper's Tomb",
    art = "sleepers",
    tagline = "Check the public phase and your guild’s rotation",
    zone = "Sleeper's Tomb",
    subtitle = "Static raid",
    description = "The requesting guild determines the next private run. Defeat two different original Warders to unlock the weekly rotation between 1.0 and 2.0.",
    access = {
      {"Entry NPC", "Sentinel of the Ages in the public Tomb"},
      {"Roster", "12–72 characters"},
      {"Request", "Hail and choose Static Mode. Assigned members say enter."},
      {"Run length", "8 hours"},
      {"Replay", "36 hours from creation"},
    },
    encounters = {
      "sleeper-master-of-the-guard",
      "sleeper-awakening-the-sleeper",
    },
  },
}

for _, entry in ipairs(dofile("lib/expedition_journal_luclin.lua")) do
  if entry.id == "firefell-chapter-2" then
    entry.art = "firefell"
    entry.related = {id = "firefell", label = "Check Firefell chapter access and roster"}
  end
  featured[#featured + 1] = entry
end

return featured
