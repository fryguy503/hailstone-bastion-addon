// SPDX-License-Identifier: MIT
#include "waypoint.h"
#include "citadel_test_host.h"

#include <bit>
#include <cmath>
#include <iostream>
#include <limits>
#include <utility>

namespace {
using citadel_test::Bytes;
using citadel_test::check;
using citadel_test::put;
using citadel_test::text;
using Point = bastion::Waypoint::Point;

constexpr std::uint16_t channel_message = 0x2b2d;
constexpr std::uint16_t special_message = 0x0083;
constexpr std::uint16_t find_request = 0x5cea;
constexpr std::uint16_t find_reply = 0x7e58;
constexpr Point player_position{11.0f, -31.0f, 4.0f};
constexpr Point target_position{95.0f, 70.0f, 7.0f};
constexpr Point target_endpoint{97.0f, 73.0f, 7.0f};
constexpr Point bend{35.0f, -20.0f, 6.0f};
constexpr std::string_view target_confirmation = "Waypoint set to target: a Guard. Type '#waypoint off' to clear.";
constexpr std::string_view location_confirmation =
    "Waypoint set to Y: 93.12, X: -76.44, Z: 24.38 (Distance: 91.00). Type '#waypoint off' to clear.";
constexpr Point location{-76.4375f, 93.125f, 24.375f};
constexpr Point alternate_location{93.125f, -76.4375f, 24.375f};
constexpr std::string_view location_command = "#waypoint -76.4375, +93.125, 24.375";

Bytes say(std::string_view message, std::string_view target = {}) {
    constexpr std::string_view sender = "Fixture";
    const auto metadata = sender.size() + target.size() + 2;
    Bytes bytes(metadata + 21 + message.size() + 1 + 15);
    text(bytes, 0, sender);
    text(bytes, sender.size() + 1, target);
    put(bytes, metadata + 8, 8);
    put(bytes, metadata + 17, 100);
    text(bytes, metadata + 21, message);
    return bytes;
}

Bytes yellow(std::string_view message) {
    Bytes bytes(24 + message.size() + 1);
    put(bytes, 3, 15);
    text(bytes, 24, message);
    return bytes;
}

Bytes route(std::initializer_list<Point> points) {
    Bytes bytes(points.size() * 3 * sizeof(float));
    std::size_t offset = 0;
    for (const auto& point : points) {
        for (float value : point) {
            put(bytes, offset, std::bit_cast<std::uint32_t>(value));
            offset += sizeof(float);
        }
    }
    return bytes;
}

struct Rig {
    bastion::Waypoint waypoint;
    PluginHostApi api{};
    Point player = player_position;
    std::uint64_t now = 1000;
    std::uint64_t incarnation = 21;
    std::uint32_t target_id = 9;
    std::uint32_t instance = 2;
    std::vector<HailstoneWorldVertex> vertices;
    HailstoneWorldSubmission submission{};

    explicit Rig(bool selected = true) {
        api.size = sizeof(api);
        api.host = this;
        api.monotonic_ms = [](void* host) { return static_cast<Rig*>(host)->now; };
        api.get_player = [](void* host, HailstonePlayer* out) {
            const auto& self = *static_cast<Rig*>(host);
            out->size = sizeof(*out);
            out->spawn_id = 7;
            out->target_id = self.target_id;
            out->zone_id = 2;
            out->zone_instance = self.instance;
            out->in_zone = 1;
            return 1;
        };
        api.get_spawn = [](void* host, std::uint32_t id, HailstoneSpawn* out) {
            if (id != 7 && id != 9) return 0;
            const auto& self = *static_cast<Rig*>(host);
            out->size = sizeof(*out);
            out->id = id;
            out->incarnation = id == 7 ? self.incarnation : 42;
            const auto& position = id == 7 ? self.player : target_position;
            out->x = position[0];
            out->y = position[1];
            out->z = position[2];
            if (id == 9) std::memcpy(out->name, "#a_Guard009", sizeof("#a_Guard009"));
            return 1;
        };
        api.world_submit = [](void* host, const HailstoneWorldSubmission* batch) {
            auto& self = *static_cast<Rig*>(host);
            self.submission = *batch;
            self.submission.vertices = nullptr;
            self.vertices.assign(batch->vertices, batch->vertices + batch->vertex_count);
            return 1;
        };
        waypoint.set_host(&api);
        waypoint.peer(selected);
        waypoint.game_state(GAMESTATE_INGAME);
    }

    void out(std::uint16_t opcode, Bytes bytes) {
        waypoint.outgoing({opcode, reinterpret_cast<std::uint8_t*>(bytes.data()), bytes.size()});
    }

    void in(std::uint16_t opcode, Bytes bytes) {
        waypoint.incoming({opcode, reinterpret_cast<std::uint8_t*>(bytes.data()), bytes.size()});
    }

    void stock_find() {
        Bytes bytes(40);
        put(bytes, 0, 1);
        put(bytes, 4, target_id, 2);
        out(find_request, std::move(bytes));
    }

    void target_command() { out(channel_message, say("#waypoint", "#a_Guard009")); }
    void target_ack() { in(special_message, yellow(target_confirmation)); }
    void location_mark() {
        out(channel_message, say(location_command));
        in(special_message, yellow(location_confirmation));
    }

    void draw(std::uint32_t limit = 228, std::uint32_t capabilities = HAILSTONE_WORLD_GEOMETRY) {
        HailstoneWorldFrame frame{};
        frame.size = sizeof(frame);
        frame.frame = 13;
        frame.epoch = 4;
        frame.capabilities = capabilities;
        frame.maximum_batches = 8;
        frame.maximum_vertices = limit;
        vertices.clear();
        waypoint.world_frame(&frame);
    }

    void check_segment(std::size_t segment, const Point& from, const Point& to) const {
        const auto offset = segment * 6;
        const auto near = [](float a, float b) { return std::abs(a - b) < 0.001f; };
        for (std::size_t i = 0; i < from.size(); ++i) {
            const auto z_lift = i == 2 ? 0.25f : 0.0f;
            const auto first = (vertices.at(offset).position[i] + vertices.at(offset + 1).position[i]) * 0.5f;
            const auto last = (vertices.at(offset + 2).position[i] + vertices.at(offset + 5).position[i]) * 0.5f;
            check(near(first, from[i] + z_lift) && near(last, to[i] + z_lift), "world ribbon moved off its route");
        }
    }
};

void target_route() {
    Rig rig;
    rig.target_command();
    check(!rig.waypoint.destination(), "unconfirmed target appeared on the map");
    rig.target_ack();
    check(rig.waypoint.destination() == target_position, "target acknowledgement used the wrong spawn or axes");
    // Target routes can repeat the destination before the player and at the end.
    rig.in(find_reply, route({target_endpoint, target_endpoint, player_position, bend, target_endpoint, target_endpoint}));
    check(rig.waypoint.destination() == target_endpoint, "the map ignored the server's actual target endpoint");
    rig.waypoint.pulse();
    rig.draw();
    check(rig.vertices.size() == 12, "duplicate points hid or added a world-route segment");
    check(rig.submission.frame == 13 && rig.submission.epoch == 4 && rig.submission.tag != 0 &&
          rig.submission.primitive == HAILSTONE_WORLD_TRIANGLES, "world submission lost its frame or primitive");
    rig.check_segment(0, player_position, bend);
    rig.check_segment(1, bend, target_endpoint);
    rig.draw(11);
    check(rig.vertices.empty(), "waypoint exceeded the frame's vertex budget");
    rig.draw(228, 0);
    check(rig.vertices.empty(), "waypoint drew without world geometry capability");
    rig.player = bend;
    rig.waypoint.pulse();
    rig.draw();
    check(rig.vertices.size() == 6, "world route kept its passed bend");
    rig.check_segment(0, bend, target_endpoint);
    rig.player = target_endpoint;
    rig.waypoint.pulse();
    rig.draw();
    check(rig.vertices.empty(), "arrival did not retire the world line");
}

void coordinate_order() {
    Rig rig;
    rig.location_mark();
    check(rig.waypoint.destination() == alternate_location, "alternate axis order or precision was lost");
    rig.in(find_reply, route({alternate_location, player_position, bend, alternate_location, alternate_location}));
    rig.waypoint.pulse();
    rig.draw();
    check(rig.vertices.size() == 12, "coordinate waypoint ignored the server's bent route");
    rig.check_segment(1, bend, alternate_location);

    rig.out(channel_message, say(location_command));
    rig.in(special_message, yellow(
        "Waypoint set to Y: -76.44, X: 93.12, Z: 24.38 (Distance: 91.00). Type '#waypoint off' to clear."));
    check(rig.waypoint.destination() == location, "ordinary /loc order was lost");
    rig.draw();
    check(rig.vertices.size() == 6, "the confirmed coordinate did not draw a fallback line");
    rig.check_segment(0, player_position, location);
}

void overlapping_find() {
    Rig rig;
    rig.stock_find();
    rig.target_command();
    rig.target_ack();
    rig.in(find_reply, route({target_endpoint, player_position, bend, target_endpoint, target_endpoint}));
    check(rig.waypoint.destination() == target_position, "an in-flight stock Find was adopted as a waypoint");
    rig.draw();
    check(rig.vertices.size() == 6, "the confirmed waypoint lost its direct line while ordinary Find was in flight");

    rig.target_command();
    rig.target_ack();
    rig.stock_find();
    rig.in(find_reply, route({target_endpoint, player_position, bend, target_endpoint, target_endpoint}));
    check(rig.waypoint.destination() == target_position, "a subsequent stock Find changed the waypoint endpoint");
}

void consecutive_commands() {
    Rig rig;
    rig.out(channel_message, say("#waypoint 130 210 12"));
    rig.out(channel_message, say("#waypoint 210 130 12"));
    rig.in(special_message, yellow(
        "Waypoint set to Y: 130.00, X: 210.00, Z: 12.00 (Distance: 91.00). Type '#waypoint off' to clear."));
    check(rig.waypoint.destination() == Point{130, 210, 12}, "first confirmation was dropped");
    rig.in(special_message, yellow(
        "Waypoint set to Y: 210.00, X: 130.00, Z: 12.00 (Distance: 91.00). Type '#waypoint off' to clear."));
    check(rig.waypoint.destination() == Point{210, 130, 12}, "an earlier confirmation took the newer command's place");

    rig.out(channel_message, say("#waypoint off"));
    rig.target_command();
    rig.in(find_reply, {});
    rig.in(special_message, yellow("Waypoint cleared."));
    check(!rig.waypoint.destination(), "clear was lost ahead of a subsequent command");
    rig.target_ack();
    check(rig.waypoint.destination() == target_position, "clear discarded a newer target command");
}

void clear_and_lifecycle() {
    Rig rig;
    rig.location_mark();
    for (std::string_view command : {"#waypoint off", "#waypoint clear", "#waypoint STOP"}) {
        rig.out(channel_message, say(command));
        rig.in(find_reply, {});
        check(rig.waypoint.destination() == alternate_location, "an empty Find reply cleared the waypoint before confirmation");
        rig.in(special_message, yellow("Waypoint cleared."));
        check(!rig.waypoint.destination(), "clear alias left a map marker behind");
        rig.in(find_reply, route({alternate_location, player_position, alternate_location}));
        rig.draw();
        check(!rig.waypoint.destination() && rig.vertices.empty(), "a late route resurrected a cleared waypoint");
        rig.location_mark();
    }
    ++rig.instance;
    rig.waypoint.pulse();
    check(!rig.waypoint.destination(), "zone instance change retained the old map marker");
    rig.location_mark();
    ++rig.incarnation;
    rig.waypoint.pulse();
    check(!rig.waypoint.destination(), "a new spawn incarnation inherited the prior waypoint");
    rig.target_command();
    rig.waypoint.begin_zone();
    rig.waypoint.game_state(GAMESTATE_INGAME);
    rig.target_ack();
    check(!rig.waypoint.destination(), "late acknowledgement crossed a zone transition");
    rig.location_mark();
    rig.waypoint.peer(false);
    check(!rig.waypoint.destination(), "peer change retained the old waypoint");
    rig.location_mark();
    check(!rig.waypoint.destination(), "an unselected peer drew a waypoint");
}

void invalid_packets() {
    Rig inactive(false);
    inactive.target_command();
    inactive.target_ack();
    check(!inactive.waypoint.destination(), "inactive addon consumed a waypoint acknowledgement");

    Rig rig;
    rig.target_ack();
    check(!rig.waypoint.destination(), "unsolicited yellow text created a waypoint");
    auto truncated = say("#waypoint");
    truncated.resize(10);
    rig.out(channel_message, truncated);
    rig.target_ack();
    check(!rig.waypoint.destination(), "truncated outgoing channel message created an intent");
    rig.target_id = 0;
    rig.target_command();
    rig.target_ack();
    check(!rig.waypoint.destination(), "a missing target created a waypoint");
    rig.target_id = 9;
    rig.target_command();
    auto forged = yellow(target_confirmation);
    forged[3] = std::byte{14};
    rig.in(special_message, forged);
    forged = yellow(target_confirmation);
    forged[7] = std::byte{1};
    rig.in(special_message, forged);
    forged = yellow(target_confirmation);
    forged.pop_back();
    rig.in(special_message, forged);
    rig.in(special_message, yellow("Waypoint set to target: another Guard. Type '#waypoint off' to clear."));
    check(!rig.waypoint.destination(), "forged, truncated, or mismatched acknowledgement was accepted");
    rig.target_ack();
    auto invalid = route({target_endpoint, player_position, bend, target_endpoint});
    invalid.pop_back();
    rig.in(find_reply, invalid);
    const Point nonfinite{std::numeric_limits<float>::infinity(), 0.0f, 0.0f};
    rig.in(find_reply, route({target_endpoint, player_position, nonfinite, target_endpoint}));
    rig.in(find_reply, route({target_endpoint, player_position, bend}));
    check(rig.waypoint.destination() == target_position, "a malformed route changed the waypoint endpoint");
    rig.draw();
    check(rig.vertices.size() == 6, "a malformed route replaced the direct fallback");
    rig.waypoint.begin_zone();
    rig.waypoint.game_state(GAMESTATE_INGAME);
    rig.out(channel_message, say("#waypoint 1 nan 2"));
    rig.in(special_message, yellow(location_confirmation));
    check(!rig.waypoint.destination(), "nonfinite coordinates were accepted");
    rig.target_command();
    rig.now += 10001;
    rig.target_ack();
    check(!rig.waypoint.destination(), "expired intent accepted a late acknowledgement");
}
} // namespace

int main() {
    try {
        target_route();
        coordinate_order();
        overlapping_find();
        consecutive_commands();
        clear_and_lifecycle();
        invalid_packets();
        std::cout << "Waypoint passed " << citadel_test::checks << " checks\n";
    } catch (const std::exception& error) {
        std::cerr << error.what() << '\n';
        return 1;
    }
}
