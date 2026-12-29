# Bastion for Hailstone

A standalone Bastion addon with native Hailstone Lua windows for Modern and Gamepad.
Open **`/bastion`** for tools, character settings, and the searchable server command catalog.
`/citadel` and `/cit` remain compatible aliases.

Bastion 1.8.0 supports Bastion Hailstone 0.7.5-bastion.5 or newer.
This UI update keeps the 1.7.0 native libraries. Binary details still show 1.7.0.
The integrated Modern HUD and Design panel require 0.7.6-bastion.3 or a client with the same managed-frame API.

Bastion uses Hailstone's server add-on services,
modular UI extensions and map ownership.
The map-local filter panel uses `hs.UI` 1.5. Server-only NPC Find, saved corpse visibility,
Citadel song timing and server-approved fast camp require the corresponding Hailstone updates.
See [SDK compatibility](sdk/README.md).

## Included

| Feature | Behavior |
|---|---|
| Enhanced Citadel follow | Manual start/stop, outside-group player following, configurable distance, movement cancellation, smooth steering/pitch, optional instant mount response. Direct follow does not route around obstacles. |
| Citadel song twisting | Song-gem queues, one-shot interruptions, hold, resume, timing controls and the `Twist` data object. Quiet messages and non-bard use are character settings; native casting permissions still apply. |
| Camping | Use `/camp` for the ordinary countdown. The public build has no fast-camp popup service. |
| Corpse visibility | **Settings → Corpses** or `/hidecorpse` uses Hailstone's character preference. The updated client supports **Always hide**, which also hides your own corpse and corpses that appear later. |
| Personal marks | Toggle the private icon bar with `/pmark bar`. Mark your target with a click or `/pmark skull`, then select it again with `/targetmark skull`. |
| Shared marks | Toggle the cyan icon bar with `/smark bar`. Leaders and main assists can share symbols with their group or raid. |
| Right-click merchant selling | **Off by default.** A deliberate inventory right-click while shopping sells the whole stack using Bastion's protocol. Occupied cursor, bags, unrelated slots and invalid merchant contexts retain the host's guarded behavior. |
| Maps | **Map controls → Bastion filters** selects group members, raid names, NPCs, merchants, other players and corpses. Tracking permissions and Citadel's reduced planar NPC/corpse range apply. On compatible Hailstone clients, Find lists NPCs marked findable by Bastion and requests the server's path. Older clients keep NPC Find disabled. The latest client can also draw a guide to your current target or a selected Bazaar trader. Self, terrain, labels, pins and other-server stock preferences are preserved. Ordinary unrelated players remain unnamed. |
| Raid bars | Nine layouts for up to 72 members, automatic layouts by raid size, visibility rules, class colors and role markers, known resource bars, pets, targeting, and raid management. Both UI packs save layouts per character. |
| Raid Ready Check | Server-owned 45-second check with a separate response window and live counts by subgroup. Raid Bars show a status beside each player's HP. |
| Expedition Journal | `/expeditionjournal`, `/ej`, and `/journal` open Mistmoore, the searchable Bastion Encounter Library, and the Copium tracker. Select a guide for mechanics and role tips. Personal access, replay timers, re-entry, and leader roster checks use matching Bastion quest support. |
| Tradeskill Plans | `/tradeskillplans` opens the recipe catalog and your linked Bastion account's saved plans. Create a plan, check materials against carried inventory, edit quantities and recipe choices, and pin the checklist while crafting. |
| Faction standings | FAC1 categories, global search, numeric values/progress, retained selection, inspection and TSV export, including `/outputfile faction`. |
| DZ manager | Saved expeditions, eligibility/expiry, explicit rejoin, and preserved delegate/server command paths. Rejoin does not teleport or renew an instance. |
| Pet inventory and gear | Eighteen slots, native cursor equip/drop/removal, inspection, ownership/cooldown checks and controller-friendly reviewed actions. Server replies own the inventory. |
| Kinbound | Item labels, explanation, nested-item loot warnings and safe mixed Loot All confirmations. Sharing and attunement remain server decisions. |
| Item details | First discoverer when Bastion has discovery information and base coin value when the client supplies it. Base value is per item, independent of the current merchant or Bazaar price. |
| Gear ratings | Server-provided item/augment ratings, equipped and best-owned summaries, configuration-aware metadata and retry state. |
| Home city | Authoritative selection grants and choices, explicit review, refresh and reminder handling. |
| Encounter telegraphs | Ground-conforming shapes, coral/blue/gold/mint roles, mechanic glyphs, readable impact clocks and a high-contrast preset. Required footprints take priority and reuse verified terrain geometry while it is current. When a footprint cannot draw, both UI packs show an encounter alert with the action and time to impact. |
| Firefell | FFZ1 current-instance negotiation and naming for zone 406, versions 249–255. Old context cannot label a later instance. |
| Server shortcuts | DLL-compatible slash shortcuts and a 205-entry registered server/quest command catalog, with staff access labels, search, help, copy, and explicit argument preparation/send. |
| Native integration checks | The existing DLL check receives the actual loaded `bastion.dll` checksum before login file checks. Newer servers can challenge the actual Hailstone executable/addon pair. Settings distinguish an unconfirmed legacy submission from explicit native acceptance. Existing game-file checks continue. |
| Stock Raid window | Delegate Raid Manager List/Grant/Revoke buttons beside the selected member's actions, with reviewed requests and server replies in chat. These controls work independently of the raid-bar overlay. |

Bastion requests extended spell IDs on each zone entry. This enables custom item clicks
such as Banked Ember and Borrowed Sanctity when the client has the full Bastion spell file.
If you installed the add-on or updated your spell file while logged in, reconnect to refresh
the items and spell list. If effects are still missing, check that Hailstone uses your patched
Bastion game folder.

NPC status indicators require Bastion 1.2.0 or newer and a Hailstone build with the nameplate
status hook. In Modern, enable custom nameplates, then open **EQ → UI Managers → Nameplate Manager →
Design → Shared defaults → Indicators**. **Sees your invis** shows an eye when an NPC detects your
current invisibility. **Pacified and Mezzed** controls both effect icons. Bastion supplies the NPC
states and Hailstone draws the indicators. The states expire after five seconds without a complete
server refresh. No separate nameplate add-on is required.

Sentinel is supplied separately.
No Item Search is bundled.

See the [parity review](docs/PARITY.md) for gaps found, the [validation report](docs/VALIDATION.md),
and the [integrity integration guide](docs/INTEGRITY.md) for DLL allowlist approval and the optional newer server protocol.
The [performance review](docs/PERFORMANCE.md) records the map-stall fix, hidden-window work,
measured costs and remaining live acceptance limits.

## Click casting

On clients with `hs.UI.spells.ClickCastFrame`, open **Character → Click Casting**
or type `/clickcast`. Enable raid casting and bind a memorized beneficial
single-target spell. Hover over a live player's health bar to preview the spell.
Press and release on the same player to cast. A rejected cast consumes the click.

With raid management enabled, Shift, Ctrl or Alt plus left click keeps its
management action. Use another shortcut such as Shift + Ctrl + left click.
Pets, simulation, layout editing and click-through mode never cast. Older
clients retain normal targeting and context menus.

## Useful commands

### Personal marks

Type `/pmark bar` to show eight private icons. Click an icon to mark the current target.
Drag any icon to position the row. Repeat `/pmark bar` to hide it without removing any marks.
Modern and Gamepad remember each bar's position per character. Both bars start off at
character login and stay enabled across zone changes.

Select a player, NPC, pet or mercenary, then type `/pmark skull`. After changing targets,
`/targetmark skull` selects the marked actor again using the usual targeting rules.
Citadel's `/nameplates mark skull` and `/nameplates targetmark skull` work too.
The eight choices are `star`, `sun`, `moon`, `diamond`, `triangle`, `cross`, `skull` and `sword`.

Each icon belongs to one actor at a time. Reuse the icon to move it or give that actor
another icon to replace it. Use `/pmark clear` on the current target or `/pmark clearall`
to remove all personal marks. Marks expire on despawn or zone change. No group or raid
role is required. Assigning or clearing a mark sends nothing to the server. Group and
raid marks are independent.

Icons appear above visible standard and custom nameplates in Modern and Gamepad on
clients with nameplate overlay support. Older clients can still select personal marks
with `/targetmark` and report when icons are unavailable.

### Shared marks

Use `/smark bar` to toggle a second row with cyan rims. You can enable it while solo.
It appears when you become a group leader or main assist and hides when you lose the role.
In a raid, only raid roles count. Raid leaders, delegated managers, raid main assists and
delegated raid markers can use it. Hover over an icon to see who will receive it.

Click a cyan icon or type `/smark skull` to mark a living player, NPC or pet for your group or
raid. The same eight symbols are available. Use `/smark clear` on the target or `/smark clearall`
to remove all shared symbols. Citadel's `/nameplates markshared skull` also works.
Bastion confirms shared changes on the server and can drop requests less than 100 ms apart.
Recipients can see confirmed marks with both bars hidden.

If a target has both kinds of mark, the shared icon takes precedence until cleared.
Your private assignment and `/targetmark` still work. Stock numbered marks are separate.

### Follow and waypoints

Enhanced Follow keeps your current Run or Walk setting, including changes you make while following.
If stock follow is already active, stop it with `/follow off` first. Enable Enhanced Follow with
`/follow citadel on`, then select a player and use `/follow` to start or stop. With Enhanced Follow
off, plain `/follow` uses the client's usual distance-based speed changes. If Bastion can't read
your follow preferences, it reports the problem. You can still use `/follow off` to end the link.

On Bastion, use `#waypoint` to mark your current target, or enter `#waypoint Y X Z`
with coordinates from `/loc`. The zone map and minimap show a gold diamond. The
world guide follows the server route when it can identify the reply and shows a
direct line when no route is available. The guide ends when you arrive. The map
marker stays until you zone, replace it, or type `#waypoint off` (`clear` and `stop`
also work).

```
/bastion
/bastion settings
/bastion commands
/raidbars
/expeditionjournal
/tradeskillplans
/follow citadel on
/follow distance 15
/follow on
/follow off
/twist 1 2 3
/twist once 4 5
/sing 3
/stoptwist
/twist start
/fastcamp
/hcl
/hca
/hcn
/rightclicksell on
/faction [partial name]
/outputfile faction [filename]
/dzmanager
/dzmanager add CharacterName
/petinv
/petinventory
/setstartcity
/gearratings
/firefell
/telegraphs
/telegraphs test all
/season status
/requestdz CharacterName
```

The command browser includes every command parsed from the inspected server's native and quest
registries, plus the addon's local commands. Runtime database aliases, access overrides and later
server changes can differ; `#help` remains the server's current authority. Preparing a command does
not execute it. The server determines whether a submitted command is permitted.

Settings are kept in Hailstone's own per-server/per-character plugin directories. Faction exports
go into the addon's `exports` directory. Nothing writes to the player's game asset folder.

On clients with [the optional UCS service](https://github.com/projecthailstone/hailstone-client/pull/496),
Bastion requests a shared **Add-on UCS** limit of 1,000 messages per
rolling 60 seconds while active. To use it, leave **Use default** on in the login screen's
server settings. Select **Do not allow add-ons to override** to keep the standard default
of 3 per minute, or choose a fixed limit. A fixed value always wins, including **Off** (0).
The request sends no messages, changes no saved settings and leaves server flood controls in effect.
Clients without the service keep their existing limits.

Song twisting uses gems 1–12 and queues of up to 31 entries. `/twist delay 33` sets the interval
in tenths of a second, `/twist adjust 1` sets the long-song refresh lead in ticks, and
`/twist recast 0` sets the recast adjustment in tenths. `/twist help` lists the controls.
Manual `/cast`, `/stopcast`, `/stopsong` or `/melody` releases the addon scheduler; zoning requires
an explicit resume. Citadel's current DLL disables item/AA twisting, so this port does too.

Only a matching Bastion-specific client and add-on build can use fast camp. On that pair, fast camp is explicit through `/fastcamp`, or optional through **Settings → Camping**.
`/fastcamp server` and `/fastcamp desktop` preserve native camp destinations. `/fastcamp cancel`
leaves the normal countdown running. The server decides whether fast camp is available.

`/hidecorpse` accepts `none`, `off`, `all`, `allbutgroup`, `npc`, `looted` and `always`.
`/hc`, `/hideco` and `/hidec` take the same modes. `/hcl` selects `looted`, `/hca` selects `all`,
and `/hcn` selects `none`. The settings selector, saved preference and `always` require the
matching Hailstone update.

Start the addon before world login to receive the server announcement and any early protocol messages.
If it first loads at zone-in or is reloaded in a zone, it can also activate for Bastion - Production
through the official Bastion login server. Its DLL check then requires returning to the login screen
and reconnecting after approval. Zone transfers cannot complete a missed login check.

The stock Raid controls use `hs.UI.extensions` in both UI packs. They list managers or prepare a
grant/revoke request for the selected character, including members in another zone. Opening or drawing
the Raid window sends no command. The server checks actual raid leadership and reports the result
in chat; client leadership flags are not treated as proof of permission.

In Modern, `/raidbars` and **Bastion → Raid bars** open **Unit Frame Manager → Bastion Raid Bars**.
Under **Design → Frame → Layout**, check **Use Quick layout** for compact cards. The initial
sample outside a raid has 32 members in two columns. At 100% UI scale each card is 84 × 30 pixels
with a one-pixel gap. Uncheck **Use Quick layout** to return to your existing layout and presets.

- **Layout** sets the grid, sorting, group number position, card width, height, gap and empty slots.
  Width ranges from 56 to 180 pixels and height from 20 to 58 at 100% UI scale.
  **Fit to screen** adjusts the grid for the selected sample size. Check **Show raid bars** to
  display the bars in a real raid.
- **Appearance** controls role icons, the leader crown, class colors, your subgroup highlight and
  low-health warnings. Warnings leave members in place unless you choose **Lowest health**.
- **Text slots** also offers the group number position. **Visibility** contains filters and raid
  management. Management actions take effect immediately.
- **Arrange** moves, attaches or locks the frame. The arrows in the raid header open Arrange.
  Drag the header to move an unlocked frame. The sliders icon reopens Design.

Outside a raid, choose **Members** (1–72) in the manager preview and press **Simulate** to see
the layout at full size on the HUD. With Quick layout, use **Raid sample** to try mixed health,
ready checks, absent members and ungrouped players. Sample clicks never target a player or
issue a roster command. **Show saved layout** and **Show draft** switch both views together.
**Apply draft** saves the changes for this character. **Discard draft** drops changes and stops
the simulation. Closing the manager leaves the simulation visible. Use **Stop simulation** in
the manager or the orange square in the Quick layout header to end it. Joining a raid or zoning
also ends the simulation.

Use `/raidbars on`, `/raidbars off` or `/raidbars toggle` to change the setting immediately.
`/raidbars status` reports whether the bars are enabled and whether you are in a raid.
It counts rows before the UI applies its visibility rules. If you have rows but see no bars,
check **Hide frame**, **Show in combat** and **Raid visibility rules** under **Visibility**.
If you change the saved preferences while editing a draft, discard the stale draft before editing again.

With **Use Quick layout** off, drag a card to move an unlocked frame or use Alt-right-click
for the HUD menu. Return to the manager to recover a hidden or click-through frame. Enable **Use manager
geometry** to use the manager's frame size and subgroup columns with the selected Bastion layout.
**Use manager resource visibility** applies the manager's mana and endurance visibility in place of the chosen
Bastion layout. **Never** and **Below full** take effect in either mode. An attached raid frame can match its
anchor's width and wraps subgroups when that width is narrow.

In Modern, open **Design → Frame → Layout** and enable **Use layout profiles**.
For example, choose **Roster strip**, set **Members per row** to 4 and choose
**Grow members → Right** to fill each row first or **Down** to fill each column first.
To keep groups together, enable **Group members into subgroups** and set
**Subgroups per row** and **Grow groups**.
Choose **Apply draft** to update the HUD. A narrow screen or attachment can fit fewer columns.

Under **Frame → Text slots → Raid group number**, choose a top, center or bottom
position on either side of the card. The number follows the member's subgroup (1–12)
across layouts. Pets, empty slots and ungrouped members have no number. Choose **Off**
to hide it. The separate **Group digits** checkbox formats large values such as 1,000.

Under **Frame → Layout → Member order**, choose **Roster order**, **Group**, **Class**,
**Type**, **Alphabetical** or **Lowest health**. **Group** puts ungrouped members last.
**Class** uses the game's class order. **Type** puts tanks first, then healers, then DPS.
Names break ties alphabetically. Flat layouts sort the whole raid. Subgroup cards sort
within each group. Keep **Visibility → Sort members within subgroup** on **roster**
to use this order. Other manager choices override it. In Gamepad, look for both
**Raid group number** and **Member order** under **Presets & visibility → Layout & text**.

The Modern preview shows the frame size and actual card sizes in pixels. Quick layout uses its
own card sizes. The following controls apply to standard layouts.

- With **Use manager geometry** off, adjust the preset's **Member width**, **Min. member height**
  and spacing. A custom grid has its own dimensions under **Raid grid and pet dimensions**.
- With **Use manager geometry** on under **Visibility**, set **Frame width**, **Frame height**,
  **Subgroups per row** and **Minimum member height (manager)** under **Layout**.
  A short frame scrolls. **Match attached width** takes priority when the attachment is visible.
- Set the gauge's **Height** and **Width in slot (%)** under **Health → Layout**.
  Cards grow to fit names, bars and padding. An inside health readout needs at least 13 px
  of bar height at normal scale.
- **Pet width** and **Pet height** apply both to separate pet cards and to pets under
  their owners. Set width to 0 to match the member card.

**Auto-select by raid size** assigns presets to the 1–12, 13–30, 31–48 and 49–72
member ranges. The full roster count selects the range. In Modern, **Members → Live size**
previews a sample with your raid's current count. Selecting a different sample size lets
you edit the preset for that size. Changes affect every range that uses that preset.

The first matching visibility rule controls whether
each member is shown, dimmed, or hidden. The **Visibility** switch **Hide group frames while raid frames are
active** is per-character and off by default. The Group HUD returns when the live raid frames stop drawing.
Gamepad and clients without a manager open **Raid Bar Settings**. In **Presets & visibility →
Presets & size**, check **Use Quick layout**, then change settings under **Layout & text**.
Apply the draft, then use **Overview → Simulate** to try the saved layout. Older Modern managers
use **Add-on Settings** and the legacy overlay controls.
Temporary management ends on zoning. Holding Shift, Alt or Ctrl for management never also targets a member.

Open **Bastion → Tools → Raids & adventures → Raid Ready Check** to start or end a check as raid leader.
Members can change their response until the check closes. The response window works with Raid Bars
disabled or set to clickthrough. The Bastion world and zones must support Ready Check for shared results.
Only positively identified legacy sessions show **Not on modern client**. An unconfirmed client or
add-on capability is shown in the **No Response** tooltip.

## Build and validate

```
cmake -S . -B build -DHAILSTONE_SDK_DIR=/path/to/hailstone/sdk
cmake --build build
ctest --test-dir build --output-on-failure
```

Lua 5.4 enables the two-pack UI regression tests. With GCC/Clang, add `-DBASTION_SANITIZE=ON`
for address and undefined-behavior checks, or run `tools/test-sanitizers.sh /path/to/sdk`.
The checked-in SDK is an MIT-licensed ABI 4 snapshot for standalone builds. Build against the SDK for
the Hailstone client that will load the DLL. Optional host services are checked before use.
See [SDK provenance and compatibility](sdk/README.md).
The full UI suite also reads Hailstone's native pack helpers. Providing the companion SDK above
detects them automatically; with the bundled SDK, set `-DHAILSTONE_CLIENT_UI_ROOT=/path/to/hailstone`
to enable those integration tests. SDK-only builds retain the C++ and isolated Lua tests.

### Encounter warnings

Bastion receives and tracks TEL1 warnings. A compatible Hailstone renderer can
project their ground shapes onto the visible floor, with Mistmoore's Retreat,
Brand and Gather using native placement directly. Required warnings show an
independent action cue and countdown in Modern and Gamepad. Older Hailstone
clients continue to use the add-on's terrain mesh and HUD.

The server remains responsible for impacts. Required TEL1 `Presented`
acknowledgments still depend on the existing terrain-certified mesh
and presentation receipt. Native projections and HUD cues are visual
fallbacks when the required terrain proof is unavailable.

Package with Hailstone's `tools/make_addon.py`. `tools/package.py` stages the plugin,
Lua windows, license and documentation. Build output and signing keys do not belong in source control.

### Production releases

The add-on uses stable semantic versions starting at 1.0.0. Change `VERSION` before building.
Increment the patch number for fixes, the minor number for compatible features and the major
number for breaking changes. Reset lower numbers to zero. CMake uses the same version in
the plugin and in a local build receipt. Packaging checks both the version and the library hash.

```
python tools/package.py --client /path/to/hailstone --build build --platform windows-x64 --out release
```

Sign and verify `release/hailstone-addon.txt` using the existing Bastion add-on identity.
Copy the verified manifest to the source root. Approve the measured DLL on the server
before publishing the manifest and ZIP together as a stable GitHub release tagged
`vMAJOR.MINOR.PATCH`. The minimum client version tracks Hailstone independently.

For a UI-only update, keep each platform's native library and licenses from
the previous verified release. Check the previous signature and package hashes,
stage the changed Lua and documentation files, and run `tools/make_addon.py`
with both platform directories. Verify that each native library is byte-for-byte
unchanged before signing. Report the native version separately from the package
version. A new native build still requires its own receipt and approval.

## Acceptance limits

Live acceptance requires an ordinary-account login. Servers enforcing the existing DLL check must
allowlist the exact `bastion.dll` checksum alongside approved legacy DLLs. That protocol has no acknowledgement.
Servers enforcing CIT1 version 3 native integrity
must approve the exact executable and addon pair. Raidwide mana and endurance remain unavailable when
the server does not supply them. Legacy subgroup promotion uses the existing Bastion command, whose
deployed handler still needs confirmation.

Map filtering is client presentation policy. Other scripts can still read spawn data that the
server has sent; this is not a server-side anti-cheat boundary. This port intentionally closes
the legacy selected-target/nontracker corpse reveal exceptions to keep NPC/corpse map permissions
consistent across the map and minimap. On compatible Hailstone clients, Find uses the NPC list
announced by the zone server. Those entries work regardless of Tracking skill, range or marker filters.
Choosing Path requests Bastion's route. Map markers continue to use the six Bastion filters.

Live encounters, slopes/lifts, 72-member raids, roster churn, pet equipment, merchant inventory
updates, home-city grants, Firefell transfers and physical controller use remain acceptance work.
No release or deployment is implied by a successful local build.
The validation report identifies the addon and client versions used for each test.
