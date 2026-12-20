# Public Hailstone SDK snapshot

This tree uses the MIT-licensed ABI 4 headers from Hailstone. The snapshot matches
`hailstone_plugin.h` at [9976dcdbd](https://github.com/projecthailstone/hailstone-client/pull/494/commits/9976dcdbd50730ed327b70ebab06234cefbbcafd)
with the optional `HailstoneHooks::nameplate_status` tail after `aa_string`
and `PluginHostApi::set_addon_ucs_per_minute` after `ucs_channel`.
The LF-normalized SHA-256 digests of the updated headers are

- `hailstone_plugin.h` — `2d13a1d42a6aed8395f7f7af3001505696a66df923300b1f89bb6cb8905a1e90`
- `hailstone_world_geometry.h` — `586e22afffd3411e2806210f01eefdfd628d6decc733d8e033e35884a8f670f9`
- `hailstone_nameplates.h` — `60534610b039636ccf1847d2ab6128903266915050f2d8a5c747772ee8e73f62`

Personal marks submit only `HAILSTONE_NAMEPLATE_OVERLAY` models and only when
`world_capabilities` includes `HAILSTONE_WORLD_NAMEPLATE_OVERLAYS`. This leaves
the ABI 4 record layouts unchanged. Older hosts and SDKs retain the private
assignments and retargeting commands without replacing any captions.

The nameplate hook requires read, UI, extend and packet permissions. A query for `(0, 0)`
reports supported states in a selected Bastion zone. Actor queries return only fresh observations
for the requested NPC and incarnation. Older hosts ignore the appended hook. Building with an
older SDK omits this integration.

The optional UCS service uses the existing `extend` permission. Bastion requests 1,000
messages per rolling minute when it selects a supported Bastion world and withdraws the
request on deselection or unload. Hailstone decides whether the player's settings allow it.
An older SDK omits the request. An older host skips it through `HAILSTONE_HOST_HAS`.

The public SDK includes `arg_node` and `get_spawn_page`. The Bastion-specific SDK used the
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
