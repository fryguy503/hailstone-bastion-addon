// SPDX-License-Identifier: MIT
#include "waypoint.h"

#include "citadel_services.h"

#include <cmath>
#include <iterator>

namespace bastion {
namespace {
using Point = Waypoint::Point;
constexpr std::uint16_t channel_message = 0x2b2d;
constexpr std::uint16_t special_message = 0x0083;
constexpr std::uint16_t find_request = 0x5cea;
constexpr std::uint16_t find_reply = 0x7e58;
constexpr std::uint64_t reply_wait_ms = 10000;
constexpr float arrival_range = 8.0f;
constexpr std::string_view instruction = ". Type '#waypoint off' to clear.";

std::string_view word(std::string_view& text) {
    const auto start = text.find_first_not_of(" \t");
    if (start == text.npos) { text = {}; return {}; }
    text.remove_prefix(start);
    const auto end = text.find_first_of(" \t");
    const auto result = text.substr(0, end);
    text.remove_prefix(result.size());
    return result;
}

std::string lower(std::string_view text) {
    std::string result(text);
    for (auto& c : result) if (c >= 'A' && c <= 'Z') c = static_cast<char>(c + ('a' - 'A'));
    return result;
}

std::string clean_name(std::string_view name) {
    // Mob::GetCleanName strips spawn suffixes and replaces underscores with spaces.
    std::string result;
    for (const char c : name) {
        if (c == '_') result += ' ';
        else if ((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || c == '`') result += c;
    }
    return lower(result);
}

std::optional<float> coordinate(std::string_view text) {
    std::string value(text);
    std::erase(value, ',');
    std::string_view number = value;
    if (number.starts_with('+')) number.remove_prefix(1);
    float parsed = 0;
    const auto result = std::from_chars(number.data(), number.data() + number.size(), parsed);
    if (result.ec == std::errc{} && result.ptr == number.data() + number.size() && std::isfinite(parsed)) return parsed;
    return std::nullopt;
}

std::optional<Point> confirmed_location(std::string_view message) {
    constexpr std::string_view prefix = "Waypoint set to Y: ";
    if (!message.starts_with(prefix) || !message.ends_with(instruction)) return std::nullopt;
    message.remove_prefix(prefix.size());
    const auto x_field = message.find(", X: ");
    const auto z_field = message.find(", Z: ");
    const auto distance = message.find(" (Distance: ");
    if (x_field == message.npos || z_field == message.npos || distance == message.npos ||
        z_field <= x_field + 5 || distance <= z_field + 5) return std::nullopt;
    const auto y = coordinate(message.substr(0, x_field));
    const auto x = coordinate(message.substr(x_field + 5, z_field - x_field - 5));
    const auto z = coordinate(message.substr(z_field + 5, distance - z_field - 5));
    // /loc Y, X, Z uses the same order as the client's zone axes.
    if (y && x && z) return Point{*y, *x, *z};
    return std::nullopt;
}

double distance_squared(const Point& a, const Point& b) {
    const double x = static_cast<double>(a[0]) - b[0];
    const double y = static_cast<double>(a[1]) - b[1];
    const double z = static_cast<double>(a[2]) - b[2];
    return x*x + y*y + z*z;
}

bool finite(const Point& point) {
    // Leave room for the ribbon lift and width inside the host's world-geometry bounds.
    constexpr float coordinate_limit = 1048575.0f;
    return std::ranges::all_of(point, [](float value) { return std::abs(value) <= coordinate_limit; });
}

Point position(const HailstoneSpawn& spawn) { return {spawn.x, spawn.y, spawn.z}; }

bool read_spawn(const PluginHostApi* host, std::uint32_t id, HailstoneSpawn& spawn) {
    spawn.size = sizeof(spawn);
    return id && HAILSTONE_HOST_HAS(host, get_spawn) && host->get_spawn(host->host, id, &spawn) &&
           spawn.size >= offsetof(HailstoneSpawn, incarnation) + sizeof(spawn.incarnation) &&
           spawn.id == id && spawn.incarnation && finite(position(spawn));
}

// RoF2 prefixes the chat text with two C strings and 21 bytes of channel metadata.
std::optional<std::string> outgoing_chat(const HailstonePacket& packet) {
    if (!packet.data || packet.size < 24 || packet.size > 4096) return std::nullopt;
    try {
        hailstone::ByteReader reader(packet.data, packet.size);
        reader.cstring();
        reader.cstring();
        reader.skip(21);
        return reader.cstring();
    } catch (const std::out_of_range&) { return std::nullopt; }
}

std::optional<std::string_view> waypoint_message(const HailstonePacket& packet) {
    // Client::Message(Chat::Yellow) is raw common-language text, without an actor or journal position.
    constexpr std::array<unsigned char, 24> header{0, 0, 0, 15};
    if (!packet.data || packet.size <= header.size() || packet.size > 512 ||
        !std::equal(header.begin(), header.end(), packet.data)) return std::nullopt;
    const std::string_view text(reinterpret_cast<const char*>(packet.data + header.size()), packet.size - header.size());
    const auto end = text.find('\0');
    if (end == text.npos) return std::nullopt;
    return text.substr(0, end);
}

void ribbon(const Point& from, const Point& to, HailstoneWorldVertex* vertices) {
    const double dx = static_cast<double>(to[0]) - from[0];
    const double dy = static_cast<double>(to[1]) - from[1];
    const double length = std::hypot(dx, dy);
    constexpr double half_width = 0.28;
    const float x = length > 0.001 ? static_cast<float>(-dy * half_width / length) : static_cast<float>(half_width);
    const float y = length > 0.001 ? static_cast<float>(dx * half_width / length) : 0.0f;
    const auto corner = [x, y](const Point& point, float side) {
        return HailstoneWorldVertex{{point[0] + x*side, point[1] + y*side, point[2] + 0.25f}, {1.0f, 0.72f, 0.16f, 0.92f}};
    };
    vertices[0] = corner(from, 1.0f); vertices[1] = corner(from, -1.0f); vertices[2] = corner(to, 1.0f);
    vertices[3] = vertices[2]; vertices[4] = vertices[1]; vertices[5] = corner(to, -1.0f);
}
} // namespace

void Waypoint::reset() {
    scene_.reset();
    pending_.clear();
    destination_.reset();
    route_deadline_ = find_deadline_ = 0;
    pending_finds_ = point_count_ = first_point_ = 0;
    arrived_ = target_destination_ = false;
}

void Waypoint::set_host(const PluginHostApi* host) { reset(); host_ = host; }
void Waypoint::peer(bool selected) { reset(); selected_ = selected; }
void Waypoint::game_state(int state) {
    in_game_ = state == GAMESTATE_INGAME;
    if (!in_game_) reset();
}
void Waypoint::begin_zone() { in_game_ = false; reset(); }

bool Waypoint::observe_player(HailstonePlayer& player) {
    player.size = sizeof(player);
    HailstoneSpawn self{};
    if (!selected_ || !in_game_ || !HAILSTONE_HOST_HAS(host_, get_player) ||
        !host_->get_player(host_->host, &player) || player.size < offsetof(HailstonePlayer, observation_flags) ||
        !player.in_zone || player.stand_state == 120 || !read_spawn(host_, player.spawn_id, self)) {
        reset();
        return false;
    }
    const Scene current{player.spawn_id, player.zone_id, player.zone_instance, self.incarnation};
    if (scene_ != current) reset();
    scene_ = current;
    player_position_ = position(self);
    return true;
}

void Waypoint::request(std::string_view text, std::uint64_t now) {
    if (!text.starts_with('#') || lower(word(text)) != "#waypoint") return;
    const auto first = word(text);
    const auto second = word(text);
    const auto action = lower(first);
    HailstonePlayer player{};
    if (!observe_player(player)) return;
    std::erase_if(pending_, [now](const auto& intent) { return now >= intent.expires; });
    if (now >= find_deadline_) pending_finds_ = 0;
    const bool allow_route = pending_finds_ == 0;
    const auto expires = now + reply_wait_ms;
    if (second.empty() && (action == "off" || action == "clear" || action == "stop")) {
        pending_.push_back({{}, {}, {}, expires, DestinationKind::Clear, false});
    } else if (first.empty()) {
        HailstoneSpawn target{};
        if (!read_spawn(host_, player.target_id, target)) return;
        pending_.push_back({position(target), {}, clean_name(services::bounded(target.name)), expires, DestinationKind::Target, allow_route});
    } else {
        const auto third = word(text);
        if (!word(text).empty()) return;
        const auto y = coordinate(first);
        const auto x = coordinate(second);
        const auto z = coordinate(third);
        if (!y || !x || !z || !finite(Point{*y, *x, *z})) return;
        pending_.push_back({{*y, *x, *z}, {*x, *y, *z}, {}, expires, DestinationKind::Location, allow_route});
    }
    if (pending_.size() > 16) pending_.pop_front();
    route_deadline_ = 0;
}

void Waypoint::outgoing(const HailstonePacket& packet) {
    if (!selected_ || !in_game_ || !HAILSTONE_HOST_HAS(host_, monotonic_ms)) return;
    if (packet.opcode == find_request) {
        HailstonePlayer player{};
        if (!observe_player(player)) return;
        const auto now = host_->monotonic_ms(host_->host);
        if (now >= find_deadline_) pending_finds_ = 0;
        if (pending_finds_ < 64) ++pending_finds_;
        find_deadline_ = now + reply_wait_ms;
        route_deadline_ = 0;
        for (auto& intent : pending_) intent.allow_route = false;
    } else if (packet.opcode == channel_message) {
        if (const auto text = outgoing_chat(packet)) request(*text, host_->monotonic_ms(host_->host));
    }
}

void Waypoint::confirm(std::string_view text, std::uint64_t now) {
    constexpr std::string_view target_prefix = "Waypoint set to target: ";
    const auto name = text.starts_with(target_prefix) && text.ends_with(instruction) ?
        lower(text.substr(target_prefix.size(), text.size() - target_prefix.size() - instruction.size())) : std::string{};
    const auto location = confirmed_location(text);
    constexpr double rounding_distance_squared = 0.012 * 0.012;
    std::optional<Point> destination;
    const auto match = std::ranges::find_if(pending_, [&](const Intent& intent) {
        if (now >= intent.expires) return false;
        if (intent.kind == DestinationKind::Clear) return text == "Waypoint cleared.";
        if (intent.kind == DestinationKind::Target) {
            if (name.empty() || name != intent.target_name) return false;
            destination = intent.first;
            return true;
        }
        if (!location) return false;
        if (distance_squared(*location, intent.first) <= rounding_distance_squared) destination = intent.first;
        else if (distance_squared(*location, intent.alternate) <= rounding_distance_squared) destination = intent.alternate;
        return destination.has_value();
    });
    if (match == pending_.end()) return;
    destination_ = destination;
    target_destination_ = match->kind == DestinationKind::Target;
    route_deadline_ = destination && match->allow_route && std::next(match) == pending_.end() ? now + reply_wait_ms : 0;
    // Chat confirmations are sent synchronously. Discard older commands the server did not confirm.
    pending_.erase(pending_.begin(), std::next(match));
    point_count_ = first_point_ = 0;
    arrived_ = false;
}

void Waypoint::receive_route(const HailstonePacket& packet) {
    constexpr std::size_t point_bytes = 3 * sizeof(float);
    if (!destination_ || !packet.data || packet.size < 3 * point_bytes ||
        packet.size > max_points * point_bytes || packet.size % point_bytes != 0) return;
    hailstone::ByteReader reader(packet.data, packet.size);
    const auto read_point = [&] { return Point{reader.f32(), reader.f32(), reader.f32()}; };
    const Point endpoint = read_point();
    // A moving target can advance between the client's snapshot and the server's route calculation.
    const double tolerance = target_destination_ ? 32.0 : 0.025;
    if (!finite(endpoint) || distance_squared(endpoint, *destination_) > tolerance*tolerance) return;
    std::array<Point, max_points> points{};
    std::size_t count = 0;
    while (!reader.empty()) {
        const auto point = read_point();
        if (!finite(point)) return;
        if (count == 0 ? point == endpoint : point == points[count - 1]) continue;
        points[count++] = point;
    }
    if (count < 2 || points[count - 1] != endpoint) return;
    destination_ = endpoint;
    route_ = points;
    point_count_ = count;
    // The first server point is the player's old position. Start the visible route at the live player.
    first_point_ = 1;
    route_deadline_ = 0;
    arrived_ = false;
}

void Waypoint::incoming(const HailstonePacket& packet) {
    if (!selected_ || !in_game_ || !HAILSTONE_HOST_HAS(host_, monotonic_ms)) return;
    if (packet.opcode == find_reply) {
        const auto now = host_->monotonic_ms(host_->host);
        if (now >= find_deadline_) pending_finds_ = 0;
        if (pending_finds_) { --pending_finds_; return; }
        if (now < route_deadline_) receive_route(packet);
    } else if (packet.opcode == special_message && !pending_.empty()) {
        if (const auto text = waypoint_message(packet)) confirm(*text, host_->monotonic_ms(host_->host));
    }
}

void Waypoint::pulse() {
    if (!destination_ && pending_.empty()) return;
    HailstonePlayer player{};
    if (!observe_player(player)) return;
    if (!pending_.empty()) {
        const auto now = host_->monotonic_ms(host_->host);
        std::erase_if(pending_, [now](const auto& intent) { return now >= intent.expires; });
    }
    if (!destination_ || arrived_) return;
    arrived_ = distance_squared(player_position_, *destination_) <= arrival_range*arrival_range;
    while (first_point_ + 1 < point_count_ &&
           distance_squared(player_position_, route_[first_point_]) <= arrival_range*arrival_range) ++first_point_;
}

void Waypoint::world_frame(const HailstoneWorldFrame* frame) {
    constexpr auto required_frame_size = offsetof(HailstoneWorldFrame, maximum_vertices) + sizeof(HailstoneWorldFrame::maximum_vertices);
    if (!destination_ || arrived_ || !frame || frame->size < required_frame_size ||
        !(frame->capabilities & HAILSTONE_WORLD_GEOMETRY) || !HAILSTONE_HOST_HAS(host_, world_submit)) return;
    std::array<HailstoneWorldVertex, max_points*6> vertices;
    const auto count = point_count_ ? point_count_ - first_point_ : 1;
    if (count*6 > frame->maximum_vertices || !frame->maximum_batches) return;
    Point from = player_position_;
    for (std::size_t i = 0; i < count; ++i) {
        const auto& to = point_count_ ? route_[first_point_ + i] : *destination_;
        ribbon(from, to, vertices.data() + i*6);
        from = to;
    }
    constexpr std::uint64_t waypoint_tag = 0x776179706f696e74;
    const HailstoneWorldSubmission submission{sizeof(submission), frame->epoch, frame->frame, waypoint_tag, 1,
                                              HAILSTONE_WORLD_TRIANGLES, vertices.data(), count*6};
    host_->world_submit(host_->host, &submission);
}

} // namespace bastion
