// SPDX-License-Identifier: MIT
#pragma once

#include "hailstone_plugin.h"

#include <array>
#include <deque>
#include <optional>
#include <string>
#include <string_view>

namespace bastion {

class Waypoint {
public:
    using Point = std::array<float, 3>;

    void set_host(const PluginHostApi* host);
    void peer(bool selected);
    void game_state(int state);
    void begin_zone();
    void pulse();
    void outgoing(const HailstonePacket& packet);
    void incoming(const HailstonePacket& packet);
    void world_frame(const HailstoneWorldFrame* frame);
    std::optional<Point> destination() const { return destination_; }

private:
    // Citadel's SendPathPacket allows 36 route points, a destination header and a final duplicate.
    static constexpr std::size_t max_points = 38;
    enum class DestinationKind { Location, Target, Clear };
    struct Intent {
        Point first;
        Point alternate;
        std::string target_name;
        std::uint64_t expires;
        DestinationKind kind;
        bool allow_route;
    };
    struct Scene {
        std::uint32_t player, zone, instance;
        std::uint64_t incarnation;
        bool operator==(const Scene&) const = default;
    };

    void reset();
    bool observe_player(HailstonePlayer& player);
    void request(std::string_view text, std::uint64_t now);
    void confirm(std::string_view text, std::uint64_t now);
    void receive_route(const HailstonePacket& packet);

    const PluginHostApi* host_ = nullptr;
    bool selected_ = false;
    bool in_game_ = false;
    std::optional<Scene> scene_;
    Point player_position_{};
    std::deque<Intent> pending_;
    std::optional<Point> destination_;
    std::uint64_t route_deadline_ = 0;
    std::uint64_t find_deadline_ = 0;
    std::size_t pending_finds_ = 0;
    std::array<Point, max_points> route_{};
    std::size_t point_count_ = 0;
    std::size_t first_point_ = 0;
    bool arrived_ = false;
    bool target_destination_ = false;
};

} // namespace bastion
