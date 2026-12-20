// SPDX-License-Identifier: MIT
#include "shared_marks.h"

#include "hailstone_byte_io.h"
#include "raid_snapshot.h"

#include <array>
#include <cstddef>
#include <string_view>

namespace bastion::shared_marks {
namespace {
constexpr std::uint32_t magic = 0x4e504d31;
constexpr std::uint8_t version = 1;
constexpr std::size_t packet_size = 16;
static_assert(mark_names.size() == 8);

bool valid_fields(Action action, std::uint8_t icon, std::uint32_t target)
{
    const bool has_icon = icon >= 1 && icon <= mark_names.size();
    switch (action) {
    case Action::set: return has_icon && target != 0;
    case Action::clear_icon: return has_icon && target == 0;
    case Action::clear_all:
    case Action::snapshot: return icon == 0 && target == 0;
    case Action::clear_target: return icon == 0 && target != 0;
    }
    return false;
}

bool permitted(const PluginHostApi* host)
{
    constexpr auto required = HAILSTONE_CAP_READ | HAILSTONE_CAP_PACKETS;
    return HAILSTONE_HOST_HAS(host, caps) && (host->caps(host->host) & required) == required;
}

bool group_role(const PluginHostApi* host)
{
    if (!HAILSTONE_HOST_HAS(host, parse)) return false;
    // Group member 0 is the local player. Read both confirmed roles together.
    constexpr auto query = "${Group.Member[0].Leader} ${Group.Member[0].MainAssist}";
    std::array<char, sizeof("FALSE FALSE")> buffer{};
    const int length = host->parse(host->host, query, buffer.data(), buffer.size());
    if (length < 0 || static_cast<std::size_t>(length) >= buffer.size()) return false;
    const std::string_view roles(buffer.data(), static_cast<std::size_t>(length));
    return buffer[roles.size()] == '\0' && (roles == "TRUE FALSE" || roles == "FALSE TRUE" || roles == "TRUE TRUE");
}
} // namespace

std::optional<Update> decode(const HailstonePacket& packet)
{
    if (packet.opcode != opcode || !packet.data || packet.size != packet_size) return std::nullopt;
    hailstone::ByteReader reader(packet.data, packet.size);
    if (reader.le<std::uint32_t>() != magic || reader.le<std::uint8_t>() != version) return std::nullopt;
    const auto action = static_cast<Action>(reader.le<std::uint8_t>());
    const auto icon = reader.le<std::uint8_t>();
    const auto scope = static_cast<Scope>(reader.le<std::uint8_t>());
    const auto target = reader.le<std::uint32_t>();
    if (reader.le<std::uint32_t>() != 0 || (scope != Scope::group && scope != Scope::raid) ||
        !valid_fields(action, icon, target)) return std::nullopt;
    return Update{scope, action, icon, target};
}

Scope allowed_scope(const PluginHostApi* host, const HailstonePlayer& player)
{
    if (player.size < offsetof(HailstonePlayer, in_zone) + sizeof(player.in_zone) ||
        player.in_zone != 1 || !player.spawn_id || !permitted(host)) return Scope::none;
    // The server routes every raider's request to the raid, even in a subgroup.
    if (!player.in_raid) return player.in_group == 1 && group_role(host) ? Scope::group : Scope::none;
    const auto roster = raid::read(host);
    if (!roster || roster->header.active != 1) return Scope::none;
    constexpr auto roles = HS_BULK_RAID_LEADER | HS_BULK_RAID_MAIN_ASSIST | HS_BULK_RAID_MARKER;
    bool found = false;
    for (const auto& member : roster->members) {
        if (!(member.flags & HS_BULK_RAID_ME)) continue;
        if (found || (member.spawnID && member.spawnID != player.spawn_id) || !(member.flags & roles))
            return Scope::none;
        found = true;
    }
    return found ? Scope::raid : Scope::none;
}

bool send(const PluginHostApi* host, Action action, std::uint8_t icon, std::uint32_t target)
{
    if (action == Action::snapshot || !valid_fields(action, icon, target) ||
        !permitted(host) || !HAILSTONE_HOST_HAS(host, send_packet)) return false;
    hailstone::ByteWriter writer;
    writer.reserve(packet_size);
    writer.le(magic);
    writer.le(version);
    writer.le(static_cast<std::uint8_t>(action));
    writer.le(icon);
    writer.le<std::uint8_t>(0); // Request scope. The server selects group or raid.
    writer.le(target);
    writer.le<std::uint32_t>(0);
    return host->send_packet(host->host, HAILSTONE_STREAM_ZONE, opcode, writer.data().data(), writer.size()) != 0;
}

} // namespace bastion::shared_marks
