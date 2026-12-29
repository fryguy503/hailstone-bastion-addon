# Changes

## 1.8.0

- Use the character's native click casting shortcuts on live raid members in Modern and Gamepad. Open **Character → Click Casting** on a supporting client.
- Preview spells on hover and show why a cast is unavailable. Keep management shortcuts and ordinary target and menu clicks.
- Retain the 1.7.0 native libraries, permissions and minimum client. Older clients continue to use the existing controls.

## 1.7.0

- Use `/pmark bar` for a draggable row of private icons and `/smark bar` for a
  separate cyan row for group and raid leaders, main assists and delegated raid markers.
  Click a symbol to mark your current target. Shared marks appear on server confirmation.
- Assign one of eight private nameplate icons with `/pmark skull` and select the same
  actor again with `/targetmark skull`. The icons require Hailstone's nameplate overlay
  support. Citadel's `/nameplates mark` and `/nameplates targetmark` also work.

## 1.6.0

- In **Unit Frame Manager → Bastion Raid Bars**, enable **Use Quick layout** for compact cards
  with group numbers, role icons, a leader crown and low-health warnings. Cards default to
  84 × 30 pixels and can shrink to 56 × 20. Simulate 1–72 members
  on the HUD and compare the draft with the saved layout. Gamepad includes Quick layout in
  **Raid Bar Settings → Presets & visibility**.

## 1.5.0

- **Raid group number** puts a member's subgroup on the left or right edge of the
  card. **Member order** now offers Group, Class, Type and Alphabetical in Modern
  and Gamepad. Type lists tanks first, followed by healers and DPS.
- The Modern preview respects fixed frame height and shows actual card sizes.
  With manager geometry enabled, member spacing controls the gaps between cards
  and bar spacing controls the resources inside each card. Pet dimensions now
  work for separate pets as well as pets shown under their owners.

## 1.4.2

- **Roster strip** and **Flat grid** now place individual members according to
  **Members per row** and **Grow members** in Modern and Gamepad. In Modern,
  **Layout** edits the preset shown in the preview and starts at the current
  raid size. It also shows when the manager controls the grid or sorting.

## 1.4.1

- Enhanced Follow keeps your Run or Walk setting. If the client refuses to start it or
  Bastion can't read your settings, `/follow` reports the problem instead of starting
  stock follow. Stop any existing stock follow before enabling Enhanced Follow.

## 1.4.0

- **Simulate** places a sample raid on the HUD in Modern and Gamepad. Choose a raid
  size, close settings and drag a member card to position the real frame. **Stop**,
  zoning or joining a raid clears the sample.

## 1.3.2

- Fixed `/raidbars on`, `off`, `toggle`, `status` and other raid bar commands that could
  fail silently. Switching the bars on or off now confirms the setting in chat.

## 1.3.1

- Fixed a false “Raid preferences changed” warning when applying **Show raid bars** or
  other edits in Modern’s Unit Frame Manager. If another add-on fails to save, Bastion
  restores the previous visibility and layout and keeps your edits for another try.

## 1.3.0

- On supported clients, Bastion requests a shared default of 1,000 add-on UCS messages per
  rolling minute while active. Your fixed limit, **Off** or **Do not allow add-ons to override**
  takes priority.

## 1.2.0

- Bastion now supplies **Sees your invis**, **Pacified** and **Mezzed** to the built-in
  Nameplate Manager on compatible clients.

## 1.1.1

- Use the public Hailstone ABI 4 SDK and the 96-byte map policy with server NPC Find.
  The public build uses normal camping. Fast-camp popups and actor guides require matching
  Bastion-specific builds.
- Modern and Gamepad resolve plugin, artwork and journal calls through `hs` alone.

## 1.1.0

- Move, snap, lock, scale and fade raid bars with Modern's native HUD controls on supported clients.
  Choose **Arrange** for anchors or **Design** for a live-style sample from 6 to 72 members.
- Apply or discard layout and raid preference edits together. Grow groups in four directions,
  put your group first or keep healer targets in stable positions.
- Keep health, Ready Check responses and pets readable in compact groups. A drag cancels targeting.
  Explicit targeting and pet cycling verify the current actor. Temporary management preserves your settings.
- Restore Party when raid cards stop taking its place. Ready Check prompts work with the grid hidden.
- Keep pending Tradeskill Plans across reconnects and unrelated replies. Closing Factions and Pet
  Inventory from a command or controller also stops their background UI reads.
- Reduce repeated work in raid updates, maps, hidden windows and dense encounter warnings.
  Group preference edits into fewer saves and recover interrupted preference writes.

## 1.0.0

- Move from Preview 29 to stable release numbering. Existing installations can update in place.

- Restore extended spell IDs on Bastion for players with a compatible spell file. All 30 custom Tower of Frozen Shadow clickies can now use their assigned spells.
- Restore the 200-point spell shield and 18-second duration in the Shield of the Last Ember tooltip when Spell Slot Details is enabled.
- Keep fast camp working across Bastion Hailstone 0.7.5-bastion.5 and 0.7.6-bastion.1.
- Reconnect after updating so the server sends the correct spell IDs for equipped and carried items.

## 0.1.0-preview.29

- Add Luclin Seasonal, Sanctus Seru, Grieg's End, Vex Thal, and Firefell Chapter 2 to the Expedition Journal in Modern and Gamepad.

## 0.1.0-preview.28

- Open all Bastion Raid Bars controls in the Modern Unit Frame Manager and draw the managed roster with
  Modern unit frame styling. Add an option to temporarily hide the Group HUD while raid frames are active.
  Open raid frame settings from a member's context menu and wrap subgroups to match a narrow attached frame.
- Open the Expedition Journal with `/ej` or `/journal`.

## 0.1.0-preview.27

- Add `/petinv` to open the Pet Inventory window in Modern and Gamepad.

## 0.1.0-preview.26

- Show Citadel `#waypoint` destinations with a gold marker on the zone map and minimap in Modern and Gamepad.
- Follow Bastion's Find route with a world guide. Use bare `#waypoint` for the current target, three coordinates
  for a location, or `#waypoint off`, `clear`, or `stop` to remove the waypoint.

## 0.1.0-preview.25

- Add nine raid layouts for up to 72 players in Modern and Gamepad, including Hailstone Default,
  Super Compact, and No Titles. Choose a layout manually or assign layouts to four raid-size ranges.
- Add per-character visibility presets and ordered rules that show, dim, or hide members.
- Register Bastion Raid Bars with the Modern Unit Frame Manager on compatible Hailstone clients.
- Reduce Lua allocations in raid bars, Ready Check, and hidden Bastion windows. Raid bars reuse roster
  data and apply changed vitals in place. Ready Check reuses unchanged reports.

## 0.1.0-preview.24

- Fix `/twist` stalling after the first Bard song on Hailstone 0.7.4-bastion.8.
  The rotation waits for the cast timer, then stops the sustained song and advances to the next gem.

## 0.1.0-preview.23

- Draw terrain-clamped encounter warnings through Hailstone's native ground decal pass when available.
  Mistmoore's Retreat, Brand, and Gather use the native pass directly with their authored radii.
- Show critical action cues with their impact countdown in Modern and Gamepad, including during skipped
  world frames. Existing clients can still draw using the terrain mesh path.
- Required TEL1 acknowledgments still require the certified terrain mesh and its presentation receipt.
  A native projection or an under-compass cue can show the warning while that proof is unavailable.

## 0.1.0-preview.22.1

- Declare `Me`, `Window`, and `Spell` as optional dependencies for song twisting in Hailstone Server Management.
- Keep the Preview 22 DLL so the server's existing binary integrity check applies.

## 0.1.0-preview.22

- Hover over a tracked NPC dot on the Modern or Gamepad zone map to see its name with Labels off. This requires a Hailstone client with map marker hover labels support.

## 0.1.0-preview.21

- Show the first discoverer in Modern and Gamepad item details when Bastion supplies discovery information.
- Show an item's base coin value in platinum, gold, silver and copper with Hailstone Bastion Preview 05 or a client that provides the item value field.

## 0.1.0-preview.20

- Combine ToFS Group and Raid into one Tower of Frozen Shadow page with a mode switch.
- Give each expedition an illustrated native banner and matching status and entry cards.
- Open native item previews for named journal rewards and entry items, and spell details for published spell references supported by the client.

## 0.1.0-preview.19

- Gather all expedition pages in one selector in Modern and Gamepad. The Encounter Library and Copium tracker keep direct shortcuts.

## 0.1.0-preview.18

- Track live entry, replay, saved runs and roster eligibility for ToFS Group, ToFS Raid, the Broken Accord, and Firefell.
- Show the ToFS Raid Writ and offering separately. Show chapter access and the separate completion lockout for Firefell.

## 0.1.0-preview.17

- Keep Mistmoore encounter columns equal and allow room for wrapped guide text.
- Add journal shortcuts for the Tower of Frozen Shadow group and raid expeditions, the Broken Accord, Firefell, and Sleeper's Tomb.
- Show the public Tomb phase, next Static Mode phase, and saved run phase when Bastion supplies them.

## 0.1.0-preview.16

- Click an encounter in the Mistmoore guide to read its overview, mechanics, and role tips in the journal.
- Browse the bundled Bastion Encounter Library. Search or filter by zone and encounter type.

## 0.1.0-preview.15

- Make the Expedition Journal native in both Modern and Gamepad. The eclipse layout, encounter guides, roster, and Copium tracker open directly in the client UI.
- Read live journal status through the existing Bastion game connection. The bundled catalog is available offline.
- Remove the Web permission from the add-on.

## 0.1.0-preview.14

- Add **Bastion → Tools → Equipment → Tradeskill Plans** and the `/tradeskillplans` shortcut.
- Browse Bastion recipes by tradeskill or name. Preview a target quantity and save the plan to your linked Bastion account.
- Check your bags, edit recipe choices and manual inventory, and pin your next steps while crafting. The website and game share checklist progress.
- Import older browser saves from the website's **Saved Tradeskill Plans** page in the browser that holds them. The browser keeps its copy.
- Keep pending edits locally until Bastion confirms the save. Changes made on another device prompt you to review the current plan.

## 0.1.0-preview.13

- Add Expedition Journal to **Bastion → Tools → Raids & adventures**, with the `/expeditionjournal` shortcut.
- Show Mistmoore Eclipse and Midnight Vigil entry instructions, requirements and encounter guides. Live Bastion quest support adds personal unlocks, replay timers, re-entry, and leader roster checks.
- Add Master Artificer Copium's tracker for exact individual encounter credit, owned relics and reward choices.
- The journal uses the embedded browser and requests the `web` permission. The bundled native guide remains available without it.

## 0.1.0-preview.12

- Add Raid Ready Check to Modern and Gamepad. Raid leaders can start a 45-second check or end it early, and members can change their answers while it is open.
- Show each player's response beside HP and report totals by subgroup. The response window works with Raid Bars hidden or set to clickthrough.
- This Windows preview requires Hailstone 0.7.3-beta or newer. Shared checks require the matching Bastion server update.

## 0.1.0-preview.10

- Allow server-managed dire-charmed pets to equip cursor items and return eligible gear through Pet Inventory.
- Refresh the window when it opens and resync equipment after ordinary pet hand-ins.

## 0.1.0-preview.9

- Keep active encounter warnings and server updates across skipped background draws.
- Reuse terrain work for actor-following warnings while their resolved placement and terrain are current.
- Show an encounter alert in Modern and Gamepad when a ground warning cannot draw.
- Retry unacknowledged telegraph readiness renewals before the lease can expire.

## 0.1.0-preview.8

- Keep verified encounter warning footprints visible while other markers use the terrain budget.
- Separate impact clocks from the warning footprint and make the clock strokes easier to see.
- Resume interrupted terrain work on stationary markers. Invalidate cached geometry when its marker or supporting surfaces change.
- Add telegraph status counts for reused and deferred required warnings. Use bounded terrain work and regional cache validation when supported by Hailstone.

## 0.1.0-preview.7

- Restore Find and server paths for NPCs that Bastion marks findable on compatible Hailstone clients.
- Enable visual guides to your current target and a selected Bazaar trader when supported by Hailstone.
- Restore Citadel's corpse shortcuts and add a corpse visibility selector in both packs using Hailstone's saved mode.

## 0.1.0-preview.6

- Add Citadel song twisting: gem queues, once/hold/resume controls, historical timing, quiet settings and the `Twist` data object.
- Yield to manual casts and native melody; stop across character, zone and permission changes without starting automatically.
- Add `/fastcamp` and optional server-offered fast camp using the native camp destination and normal-countdown fallback.
- Add compact twist and camping controls to both Settings pages and include all new commands in the command browser.
- Use the companion client's token-bound popup services and raw duration fields, with explicit fallback on older hosts.

## 0.1.0-preview.5

- Keep the original login verification state across zone transfers instead of submitting a fresh report that the server intentionally ignores while zoning.
- Show **Reconnect required** when Bastion first loads after the login checks, and cancel incomplete reports when the login's WORLD connection ends.
- Preserve the real server acknowledgement and DLL measurement from a completed login without per-zone rehashing or retransmission.

## 0.1.0-preview.4

- Submit the measured, loaded `bastion.dll` checksum through Bastion's existing DLL integrity check before login file checks or EnterWorld.
- Measure once per login, retry only the cached report up to three times, and prefer the newer challenge protocol whenever offered.
- Distinguish legacy submission from server acceptance in both UI packs, and provide a review-only tool to append the checksum to the server's DLL allowlist.

## 0.1.0-preview.3

- Build with upstream Hailstone `6446875a` and use its standard native plugin entry points.
- Read raid and map roster data through the public bulk raid API and use upstream's raid targeting and move calls.

## 0.1.0-preview.2

- Removed repeated raid-member enumeration from map filtering while retaining fresh roster and actor checks.
- Avoided full state generation for hidden windows and disabled raid bars, and removed repeated settings-directory filesystem work.
- Retired stale panel state on zoning/logout and kept character settings isolated across reconnects and failed path resolution.
- Fixed the raid overlay on hosts missing the optional scrollbar flag; shortened and ordered manager actions.
- Wrapped action and review buttons cleanly in both UI packs, including narrow windows and differing UI scales.
- Stacked narrow browser panes and made home-city details and choices readable at smaller widths.
- Added native performance measurements and regression coverage; the reported live Inventory timeout remains under investigation.

## 0.1.0-preview.1

- Rebuilt against Canonical 2 of the public SDK after the released raid-bulk field was added.
  Current and prior marked layouts use separate typed host views.

- Added compact map-local filters shared with Bastion settings, including an independent group-member toggle.
  Tracking permissions still apply, self remains visible, and explicit filters also work for GMs.

- Migrated to the canonical ABI 3 SDK layout, preserving four released bulk-reader slots before the addon services.
  The DLL uses layout negotiation and a versioned host setter; older clients refuse it before initialization.

- Claimed Bastion map ownership, disabling stock NPC overlays and NPC Find while preserving terrain,
  labels, pins and stock preferences on other servers. Existing NPC Find walks stop when blocked.
- Tightened the hub's Tools and Settings layouts with compact groups, shorter labels and optional binary details.
- Integrated the modular `hs.UI` facade and owned stock-window extensions in both UI packs.
- Added a standalone Bastion plugin with Modern and Gamepad Lua windows.
- Added `/bastion` tools, settings and a searchable server command catalog.
- Added negotiated executable/addon integrity reporting, explicit server acknowledgement status
  and tools to prepare the corresponding server integration and binary-pair approval.
- Added follow, optional right-click selling, tracking map policy, native raid bars, factions,
  saved expeditions and delegates, pet gear, Kinbound, gear ratings, home-city selection,
  encounter telegraphs, Firefell context and server shortcuts.
- Refined telegraphs with a shared role palette, fine semantic glyphs, compact impact clocks
  and surface-boundary clipping over rendered terrain, small props and stair treads.
- Improved raid layouts and retained unknown-state and stale-identity checks across roster
  and equipment actions.
- Added raid-manager List, Grant and Revoke buttons to the stock Raid window and raid-bar settings,
  with current-roster selection, explicit grant/revoke review and server confirmation in chat.
- Kept Sentinel, nameplates, spell-ID expansion and Item Search outside this addon.
