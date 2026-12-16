# Public Hailstone SDK snapshot

Bastion 1.1.1 uses the MIT-licensed ABI 4 headers from Hailstone upstream/main
`a8600167d22c6a333ebddbc36ac01a4bdcbbbb55`.
The LF-normalized SHA-256 digests of the updated headers are

- `hailstone_plugin.h` — `8c2144ea2fa038a42139d438ed2bf59f8c6860f89bfffeb245bac9eeed3ee997`
- `hailstone_world_geometry.h` — `49443e17db8bfc62f339e7ab67d59cab05594ff50446e55a57f13788962cf0c5`

The public SDK ends with `arg_node` and `get_spawn_page`. The Bastion-specific SDK used the
same offsets for dialog callbacks. Table size cannot distinguish these layouts. The general
release keeps ordinary camping and never calls either slot as a dialog service. A build
using a private popup SDK must be restricted to its matching host.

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
The provider uses the 96-byte map-policy record for server-only NPC Find. Only builds with the optional actor-guide extension can use the 104-byte
record to enable visual guides for the current target and selected Bazaar traders. The legacy
88-byte record keeps NPC Find disabled and uses Bastion's marker policy.

On matching private builds, fast camp checks the optional `get_large_dialog` and `answer_large_dialog` services in the current
host-table layout. These use current popup/camp tokens. `HAILSTONE_PLAYER_CAMPING` reports
native camping without changing the existing player-record layout. The scheduler reads
`Spell.DurationFormula` and `Spell.DurationCap` for ordinary multi-song rotations; when those
raw members are absent, it pauses with an update message rather than guessing long-song timing.
Single-gem, hold and one-shot controls can run on clients that lack those members.
