// SPDX-License-Identifier: MIT
#include "nameplate_status.h"

#ifdef HAILSTONE_NAMEPLATE_DETECTS_INVIS
#include "hailstone_byte_io.h"

#include <algorithm>

namespace bastion {
namespace {
constexpr std::uint32_t awareness_magic = 0x4e504131, status_magic = 0x4e505331;
constexpr std::uint64_t lifetime_ms = 5000;
constexpr std::size_t max_chunk = 122, max_entries = 1024;
constexpr auto required = HAILSTONE_CAP_READ | HAILSTONE_CAP_UI | HAILSTONE_CAP_EXTEND | HAILSTONE_CAP_PACKETS;

std::uint64_t npc_identity(const PluginHostApi* host, std::uint16_t id)
{
    HailstoneSpawn spawn{};
    spawn.size = sizeof(spawn);
    if (!host->get_spawn(host->host, id, &spawn) ||
        spawn.size < offsetof(HailstoneSpawn, incarnation) + sizeof(spawn.incarnation) ||
        spawn.id != id || !spawn.is_npc || spawn.is_corpse || spawn.is_mercenary) return 0;
    return spawn.incarnation;
}
} // namespace

void NameplateStatus::set_host(const PluginHostApi* api)
{
    host_ = api;
    in_game_ = false;
    peer(false);
}

void NameplateStatus::peer(bool selected)
{
    selected_ = selected;
    clear();
}

void NameplateStatus::game_state(int state)
{
    in_game_ = state == GAMESTATE_INGAME;
    if (!in_game_) clear();
}

void NameplateStatus::begin_zone()
{
    in_game_ = false;
    clear();
}

void NameplateStatus::clear()
{
    awareness_ = {};
    status_ = {};
    last_time_ = 0;
}

bool NameplateStatus::available()
{
    if (selected_ && in_game_ && HAILSTONE_HOST_HAS(host_, caps) &&
        HAILSTONE_HOST_HAS(host_, get_spawn) && HAILSTONE_HOST_HAS(host_, monotonic_ms) &&
        (host_->caps(host_->host) & required) == required) return true;
    if (awareness_.generation || status_.generation) clear();
    return false;
}

std::uint64_t NameplateStatus::clock_ms()
{
    const auto now = host_->monotonic_ms(host_->host);
    if (now < last_time_) clear();
    last_time_ = now;
    return now;
}

void NameplateStatus::Stream::retire()
{
    // A late or repeated chunk must not reopen this generation.
    total = received = 0;
    pending.clear();
    chunks = {};
}

void NameplateStatus::Stream::remove(std::uint32_t id)
{
    // A chunk still in flight might mention this ID for the first time.
    if (total) retire();
    const auto it = std::ranges::lower_bound(live, id, {}, &Row::id);
    if (it != live.end() && it->id == id) live.erase(it);
}

void NameplateStatus::remove(std::uint32_t id)
{
    awareness_.remove(id);
    status_.remove(id);
}

std::uint8_t NameplateStatus::Stream::flags(std::uint32_t id, std::uint64_t incarnation, std::uint64_t now) const
{
    if (now - published > lifetime_ms) return 0;
    const auto it = std::ranges::lower_bound(live, id, {}, &Row::id);
    return it != live.end() && it->id == id && it->incarnation == incarnation ? it->flags : 0;
}

std::uint32_t NameplateStatus::status(std::uint32_t id, std::uint64_t incarnation)
{
    if (!available()) return 0;
    if (!id && !incarnation)
        return HAILSTONE_NAMEPLATE_DETECTS_INVIS | HAILSTONE_NAMEPLATE_PACIFIED | HAILSTONE_NAMEPLATE_MEZZED;
    if (!id || !incarnation) return 0;
    const auto now = clock_ms();
    // Awareness bit 2 means already engaged. It does not prove invisibility detection.
    const auto detection = awareness_.flags(id, incarnation, now);
    const auto effects = status_.flags(id, incarnation, now);
    return ((detection & 1) ? HAILSTONE_NAMEPLATE_DETECTS_INVIS : 0u) |
           ((effects & 1) ? HAILSTONE_NAMEPLATE_MEZZED : 0u) |
           ((effects & 2) ? HAILSTONE_NAMEPLATE_PACIFIED : 0u);
}

void NameplateStatus::packet(const HailstonePacket& packet)
{
    if (packet.opcode != opcode || !packet.data || packet.size < 16 || !available()) return;
    hailstone::ByteReader reader(packet.data, packet.size);
    const auto magic = reader.le<std::uint32_t>();
    if (magic != awareness_magic && magic != status_magic) return;
    auto& stream = magic == awareness_magic ? awareness_ : status_;
    if (reader.le<std::uint8_t>() != 1 || reader.le<std::uint8_t>() != 1) return;
    const auto count = reader.le<std::uint16_t>();
    const auto generation = reader.le<std::uint32_t>();
    const auto index = reader.le<std::uint16_t>();
    const auto total = reader.le<std::uint16_t>();
    if (!generation || !total || total > stream.chunks.size() || index >= total ||
        count > max_chunk || (!count && total != 1) || reader.remaining() != count * 4u) return;

    std::array<Row, max_chunk> rows{};
    for (std::size_t i = 0; i < count; ++i) {
        rows[i].id = reader.le<std::uint16_t>();
        rows[i].flags = reader.le<std::uint8_t>();
        if (!rows[i].id || !rows[i].flags || rows[i].flags > 3 || reader.le<std::uint8_t>() != 0) return;
    }

    const auto now = clock_ms();
    if (generation != stream.generation) {
        if (stream.generation && generation - stream.generation >= 0x80000000u) return;
        stream.retire();
        stream.generation = generation;
        stream.total = total;
        stream.started = now;
    }
    if (!stream.total) return;
    if (stream.total != total || now - stream.started > lifetime_ms) return stream.retire();
    auto& chunk = stream.chunks[index];
    if (chunk.count) {
        if (chunk.count != count) return stream.retire();
        for (std::size_t i = 0; i < count; ++i) {
            const auto& old = stream.pending[chunk.offset + i];
            if (old.id != rows[i].id || old.flags != rows[i].flags) return stream.retire();
        }
        return;
    }
    if (stream.pending.size() + count > max_entries) return stream.retire();
    // Bind at receipt, before another actor can reuse the ID. A missing actor
    // stays unknown until a fresh snapshot, even if it appears before drawing.
    for (std::size_t i = 0; i < count; ++i) rows[i].incarnation = npc_identity(host_, rows[i].id);
    chunk = {stream.pending.size(), count};
    stream.pending.insert(stream.pending.end(), rows.begin(), rows.begin() + count);
    if (++stream.received != stream.total) return;
    std::ranges::sort(stream.pending, {}, &Row::id);
    if (std::ranges::adjacent_find(stream.pending, {}, &Row::id) == stream.pending.end()) {
        stream.live.swap(stream.pending);
        stream.published = now;
    }
    stream.retire();
}

} // namespace bastion
#endif
