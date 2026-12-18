// SPDX-License-Identifier: MIT
#pragma once

#include "hailstone_plugin.h"

#include <array>
#include <cstdint>
#include <vector>

namespace bastion {

// NPA1 and NPS1 are independent full snapshots. Keep the last complete one
// visible while assembling a newer generation, even when chunks arrive out of order.
class NameplateStatus {
public:
    static constexpr std::uint16_t opcode = 0x7d1d;

    void set_host(const PluginHostApi* api);
    void peer(bool selected);
    void game_state(int state);
    void begin_zone();
    void remove(std::uint32_t id);
    void packet(const HailstonePacket& packet);
    std::uint32_t status(std::uint32_t id, std::uint64_t incarnation);

private:
    struct Row {
        std::uint16_t id;
        std::uint8_t flags;
        std::uint64_t incarnation;
    };
    struct Stream {
        struct Chunk { std::size_t offset, count; };
        std::array<Chunk, 9> chunks{};
        std::vector<Row> pending, live;
        std::uint32_t generation = 0;
        std::uint16_t total = 0, received = 0;
        std::uint64_t started = 0, published = 0;

        void retire();
        void remove(std::uint32_t id);
        std::uint8_t flags(std::uint32_t id, std::uint64_t incarnation, std::uint64_t now) const;
    };
    void clear();
    bool available();
    std::uint64_t clock_ms();

    const PluginHostApi* host_ = nullptr;
    bool selected_ = false, in_game_ = false;
    std::uint64_t last_time_ = 0;
    Stream awareness_, status_;
};

} // namespace bastion
