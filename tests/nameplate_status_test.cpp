// SPDX-License-Identifier: MIT
#include "citadel_test_host.h"
#include "hailstone_byte_io.h"
#include "nameplate_status.h"

#include <iostream>
#include <utility>

using namespace citadel_test;
namespace {
constexpr std::uint32_t awareness = 0x4e504131, effects = 0x4e505331;
constexpr auto eye = HAILSTONE_NAMEPLATE_DETECTS_INVIS;
constexpr auto pacified = HAILSTONE_NAMEPLATE_PACIFIED, mezzed = HAILSTONE_NAMEPLATE_MEZZED;
using Rows = std::vector<std::pair<std::uint16_t, std::uint8_t>>;

Bytes snapshot(std::uint32_t magic, std::uint32_t generation, const Rows& rows,
               std::uint16_t index = 0, std::uint16_t chunks = 1)
{
    hailstone::ByteWriter writer;
    writer.le(magic);
    writer.le<std::uint8_t>(1);
    writer.le<std::uint8_t>(1);
    writer.le(static_cast<std::uint16_t>(rows.size()));
    writer.le(generation);
    writer.le(index);
    writer.le(chunks);
    for (const auto& [id, flags] : rows) {
        writer.le(id);
        writer.le(flags);
        writer.le<std::uint8_t>(0);
    }
    return writer.take();
}

struct Fixture {
    Host host;
    bastion::NameplateStatus plates;
    Fixture()
    {
        host.api.caps = [](void* ctx) {
            return HAILSTONE_CAP_READ | HAILSTONE_CAP_EXTEND | HAILSTONE_CAP_UI |
                   (static_cast<Host*>(ctx)->admit ? HAILSTONE_CAP_PACKETS : 0u);
        };
        host.api.get_spawn = [](void* ctx, std::uint32_t id, HailstoneSpawn* spawn) {
            spawn->id = id;
            spawn->incarnation = static_cast<Host*>(ctx)->incarnation;
            spawn->is_npc = id != 12;
            spawn->is_corpse = id == 13;
            spawn->is_mercenary = id == 14;
            return id == 15 ? 0 : 1;
        };
        plates.set_host(&host.api);
        plates.peer(true);
        plates.game_state(GAMESTATE_INGAME);
    }
    void send(Bytes bytes)
    {
        plates.packet({0x7d1d, reinterpret_cast<std::uint8_t*>(bytes.data()), bytes.size()});
    }
    auto flags(std::uint32_t id) { return plates.status(id, host.incarnation); }
};

void streams()
{
    Fixture f;
    check(f.plates.status(0, 0) == (eye | pacified | mezzed), "support requires no active effects");
    f.send(snapshot(awareness, 8, {{42, 1}, {43, 2}, {44, 3}}));
    check(f.flags(42) == eye && !f.flags(43) && f.flags(44) == eye, "engagement alone cannot show the eye");
    f.send(snapshot(effects, 1, {{42, 1}, {43, 2}, {44, 3}}));
    check(f.flags(42) == (eye | mezzed) && f.flags(43) == pacified && f.flags(44) == (eye | pacified | mezzed),
          "independent snapshot flags were mixed up");
    check(!f.plates.status(42, 0) && !f.plates.status(0, 10), "partial identity treated as a support query");
    f.send(snapshot(awareness, 9, {}));
    check(f.flags(42) == mezzed, "clearing awareness removed mez");
    f.send(snapshot(effects, 2, {{53, 3}}, 1, 2));
    f.send(snapshot(effects, 2, {{53, 3}}, 1, 2));
    check(f.flags(42) == mezzed && !f.flags(53), "partial or repeated chunk published");
    f.send(snapshot(effects, 2, {{50, 1}}, 0, 2));
    check(!f.flags(42) && f.flags(50) == mezzed && f.flags(53) == (mezzed | pacified), "out-of-order assembly");
    f.send(snapshot(effects, 1, {{53, 1}}));
    check(f.flags(53) == (mezzed | pacified), "stale generation replaced published data");
    f.host.now += 5000;
    f.send(snapshot(effects, 2, {{53, 3}}));
    ++f.host.now;
    check(!f.flags(53), "duplicate extended freshness");
    f.send(snapshot(effects, 2, {{53, 3}}));
    check(!f.flags(53), "expired generation replayed");
    f.send(snapshot(effects, 3, {{56, 3}}, 0, 2));
    f.host.now += 5001;
    f.send(snapshot(effects, 3, {{57, 3}}, 1, 2));
    check(!f.flags(57), "expired partial generation published");
    f.send(snapshot(effects, 4, {{58, 3}}));
    --f.host.now;
    check(!f.flags(58), "backwards clock kept old data");
}

void invalid_chunks()
{
    Fixture f;
    const auto valid = snapshot(effects, 3, {{42, 3}});
    for (std::size_t n = 0; n < valid.size(); ++n) {
        auto short_packet = valid;
        short_packet.resize(n);
        f.send(short_packet);
    }
    auto trailing = valid;
    trailing.push_back(std::byte{0});
    f.send(trailing);
    for (const auto offset : {0, 4, 5, 6, 19}) {
        auto corrupt = valid;
        corrupt[offset] = std::byte{5};
        f.send(corrupt);
    }
    f.send(snapshot(effects, 0, {{42, 3}}));
    f.send(snapshot(effects, 1, {{42, 3}}, 1, 1));
    f.send(snapshot(effects, 1, {{42, 3}}, 0, 0));
    f.send(snapshot(effects, 1, {{42, 3}}, 0, 10));
    for (const Rows& bad : {Rows{{0, 1}}, Rows{{42, 0}}, Rows{{42, 4}}}) f.send(snapshot(effects, 1, bad));
    check(!f.flags(42), "bad header, entry, or packet size accepted");
    f.send(snapshot(effects, 1, {{42, 1}}));
    check(f.flags(42) == mezzed, "malformed update advanced generation");
    f.send(snapshot(effects, 2, {{43, 1}, {43, 2}}));
    f.send(snapshot(effects, 3, {{43, 1}}, 0, 2));
    f.send(snapshot(effects, 3, {{43, 2}}, 1, 2));
    f.send(snapshot(effects, 4, {{43, 1}}, 0, 2));
    f.send(snapshot(effects, 4, {{43, 2}}, 0, 2));
    f.send(snapshot(effects, 4, {{44, 3}}, 1, 2));
    f.send(snapshot(effects, 5, {{43, 1}}, 0, 2));
    f.send(snapshot(effects, 5, {{44, 1}}, 1, 3));
    f.send(snapshot(effects, 5, {{44, 1}}, 1, 2));
    check(f.flags(42) == mezzed && !f.flags(43), "conflicting chunks overwrote live state");
}

void bounds()
{
    Fixture f;
    f.send(snapshot(effects, 0xffffffffu, {{42, 3}}));
    f.send(snapshot(effects, 1, {{43, 2}}));
    check(!f.flags(42) && f.flags(43) == pacified, "generation wraparound");
    const auto rows = [](int start, int count) {
        Rows entries;
        for (int n = 0; n < count; ++n) entries.emplace_back(static_cast<std::uint16_t>(start + n), 1);
        return entries;
    };
    f.send(snapshot(effects, 2, rows(100, 123)));
    for (const auto generation : {3u, 4u}) {
        for (std::uint16_t i = 0; i < 8; ++i)
            f.send(snapshot(effects, generation, rows(100 + i * 122, 122), i, 9));
        f.send(snapshot(effects, generation, rows(1076, generation == 3 ? 49 : 48), 8, 9));
        if (generation == 3) check(f.flags(43) == pacified, "accepted oversized chunk or snapshot");
    }
    check(f.flags(100) == mezzed && f.flags(1123) == mezzed && !f.flags(1124), "1024 entry limit");
}

void lifetime()
{
    Fixture f;
    f.send(snapshot(effects, 1, {{12, 1}, {13, 1}, {14, 1}, {15, 1}, {42, 1}}));
    check(!f.flags(12) && !f.flags(13) && !f.flags(14) && !f.flags(15), "non-NPC or unknown actor matched");
    f.send(snapshot(awareness, 1, {{42, 1}}, 0, 2));
    ++f.host.incarnation;
    f.send(snapshot(awareness, 1, {{43, 1}}, 1, 2));
    check(!f.flags(42) && f.flags(43) == eye, "spawn ID reused between chunks");
    f.send(snapshot(effects, 2, {{44, 3}}, 0, 2));
    f.plates.remove(43);
    f.send(snapshot(effects, 2, {{43, 3}}, 1, 2));
    check(!f.flags(43), "removed NPC revived by a late chunk");
    f.send(snapshot(effects, 3, {{43, 3}}));
    check(f.flags(43) == (mezzed | pacified), "new incarnation did not recover");
    f.host.admit = false;
    check(!f.plates.status(0, 0) && !f.flags(43), "missing permission leaked status");
    f.host.admit = true;
    check(!f.flags(43), "permissions restored stale data");
    f.send(snapshot(effects, 4, {{43, 3}}));
    f.plates.begin_zone();
    f.send(snapshot(effects, 5, {{43, 3}}));
    f.plates.game_state(GAMESTATE_INGAME);
    check(!f.flags(43), "old zone remained active");
    f.send(snapshot(effects, 1, {{43, 2}}));
    check(f.flags(43) == pacified, "new zone could not restart generations");
    f.plates.game_state(GAMESTATE_CHARSELECT);
    check(!f.plates.status(0, 0) && !f.flags(43), "character select leaked support");
    f.plates.game_state(GAMESTATE_INGAME);
    f.plates.peer(false);
    f.send(snapshot(effects, 2, {{43, 1}}));
    check(!f.plates.status(0, 0) && !f.flags(43), "unrelated peer advertised support");
}
} // namespace

int main()
{
    try {
        streams();
        invalid_chunks();
        bounds();
        lifetime();
        std::cout << checks << " nameplate checks passed\n";
    } catch (const std::exception& e) {
        std::cerr << e.what() << '\n';
        return 1;
    }
}
