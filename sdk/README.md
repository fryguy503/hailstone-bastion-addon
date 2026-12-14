# Public Hailstone SDK snapshot

Bastion 1.1.0 retains the MIT-licensed ABI 4 headers from Bastion Hailstone
`79ca298c5b021e99d24d72a9ad8d511ed2daade8` (0.7.6-bastion.1).
The LF-normalized SHA-256 digests of the updated headers are

- `hailstone_plugin.h` — `2094bd1bfe089eb63e7b2900fb6e7763838dd3a8d2ea2718d794371a7914b004`
- `hailstone_world_geometry.h` — `49443e17db8bfc62f339e7ab67d59cab05594ff50446e55a57f13788962cf0c5`

Fast camp supports the two ABI 4 popup layouts shipped by Bastion 0.7.5-bastion.5
and 0.7.6-bastion.1. Other table sizes leave ordinary camping available.

Use the matching SDK for production builds. The add-on requests a ceiling of
100,000 for an identified Bastion world. Both host callbacks must be available
and report that exact ceiling and compatible spell data before the add-on
announces SPX1. The host reselects the limit on every zone connection.
The original character name and file checksums stay unchanged.

The add-on uses `HAILSTONE_HOST_HAS` before calling optional host services.
Raid observations come from `get_raid_data_bulk`. Raid targeting and
moves use public host calls. The bundled geometry API supports native decals.
Builds against compatible SDKs with optional surface extensions detect them
at configure time.

Map ownership requires the extended map-policy record and a nonzero host-issued world context.
The addon checks for a usable context before activating on a selected Bastion world.
The provider uses the 96-byte map-policy record for server-only NPC Find. It requires the 104-byte
record to enable visual guides for the current target and selected Bazaar traders. The legacy
88-byte record keeps NPC Find disabled and uses Bastion's marker policy.

Fast camp checks the optional `get_large_dialog` and `answer_large_dialog` services in the current
host-table layout. These use current popup/camp tokens. `HAILSTONE_PLAYER_CAMPING` reports
native camping without changing the existing player-record layout. The scheduler reads
`Spell.DurationFormula` and `Spell.DurationCap` for ordinary multi-song rotations; when those
raw members are absent, it pauses with an update message rather than guessing long-song timing.
Single-gem, hold and one-shot controls can run on clients that lack those members.
