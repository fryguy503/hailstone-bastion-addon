// SPDX-License-Identifier: MIT
#include "shared_marks.h"
#include "citadel_test_host.h"

#include <algorithm>
#include <array>
#include <cstring>
#include <iostream>
#include <string_view>

using namespace bastion::shared_marks;
using citadel_test::Bytes;
using citadel_test::check;
using citadel_test::put;

namespace {
Bytes wire(std::uint8_t action, std::uint8_t icon, std::uint8_t scope, std::uint32_t target)
{
    Bytes bytes(16);
    put(bytes, 0, 0x4e504d31);
    put(bytes, 4, 1, 1);
    put(bytes, 5, action, 1);
    put(bytes, 6, icon, 1);
    put(bytes, 7, scope, 1);
    put(bytes, 8, target);
    return bytes;
}

HailstonePacket packet(Bytes& bytes)
{
    return {0x7d1c, reinterpret_cast<std::uint8_t*>(bytes.data()), bytes.size()};
}

struct Fixture {
    PluginHostApi api{};
    HailstonePlayer player{};
    std::uint32_t capabilities = HAILSTONE_CAP_READ | HAILSTONE_CAP_PACKETS;
    std::string_view roles = "TRUE FALSE";
    HS_BulkRaidHeader header{};
    std::array<HS_BulkRaidData, 2> members{};
    Bytes sent;
    bool accept = true;

    Fixture()
    {
        player.size = sizeof(player);
        player.spawn_id = 42;
        player.in_zone = player.in_group = 1;
        header.size = sizeof(header);
        header.version = 1;
        header.active = 1;
        header.count = header.total = 2;
        header.recordSize = sizeof(HS_BulkRaidData);
        members[0].flags = HS_BULK_RAID_LEADER;
        members[0].spawnID = 13;
        members[1].flags = HS_BULK_RAID_ME;
        members[1].spawnID = player.spawn_id;
        api.size = sizeof(api);
        api.host = this;
        api.caps = [](void* ctx) { return static_cast<Fixture*>(ctx)->capabilities; };
        api.parse = [](void* ctx, const char* input, char* out, std::size_t size) {
            check(std::string_view(input) == "${Group.Member[0].Leader} ${Group.Member[0].MainAssist}",
                  "expected both local group roles");
            const auto result = static_cast<Fixture*>(ctx)->roles;
            if (result.empty() || !size) return -1;
            const auto count = std::min(result.size(), size - 1);
            std::memcpy(out, result.data(), count);
            out[count] = '\0';
            return static_cast<int>(result.size());
        };
        api.get_raid_data_bulk = [](void* ctx, unsigned char* out, std::int32_t size) -> std::int32_t {
            const auto& f = *static_cast<Fixture*>(ctx);
            constexpr auto length = static_cast<std::int32_t>(sizeof(f.header) + sizeof(f.members));
            if (size < length) return 0;
            std::memcpy(out, &f.header, sizeof(f.header));
            std::memcpy(out + sizeof(f.header), f.members.data(), sizeof(f.members));
            return length;
        };
        api.send_packet = [](void* ctx, int stream, std::uint16_t op, const void* data, std::size_t size) {
            auto& f = *static_cast<Fixture*>(ctx);
            check(stream == HAILSTONE_STREAM_ZONE && op == 0x7d1c, "wrong marker stream or opcode");
            const auto* begin = static_cast<const std::byte*>(data);
            f.sent.assign(begin, begin + size);
            return f.accept ? 1 : 0;
        };
    }
    Scope scope() const { return allowed_scope(&api, player); }
};

void protocol()
{
    Fixture f;
    struct Example {
        Action action;
        std::uint8_t code, icon;
        std::uint32_t target;
    };
    for (const Example row : {Example{Action::set, 1, 1, 0x12345678}, Example{Action::set, 1, 8, 42},
                              Example{Action::clear_icon, 2, 7, 0}, Example{Action::clear_all, 3, 0, 0},
                              Example{Action::snapshot, 4, 0, 0}, Example{Action::clear_target, 5, 0, 42}}) {
        auto bytes = wire(row.code, row.icon, 1, row.target);
        const auto group = decode(packet(bytes));
        check(group && group->scope == Scope::group && group->action == row.action &&
              group->icon == row.icon && group->target == row.target, "incorrect group update");
        bytes[7] = std::byte{2};
        const auto raid = decode(packet(bytes));
        check(raid && raid->scope == Scope::raid && raid->action == row.action &&
              raid->icon == row.icon && raid->target == row.target, "incorrect raid update");
        bytes[7] = std::byte{0};
        check(!decode(packet(bytes)), "request treated as a confirmed update");
        f.sent.clear();
        const bool ok = send(&f.api, row.action, row.icon, row.target);
        if (row.action == Action::snapshot) check(!ok && f.sent.empty(), "sent a server-only snapshot");
        else check(ok && f.sent == bytes, "incorrect marker request");
    }
    f.accept = false;
    check(!send(&f.api, Action::clear_all, 0, 0), "ignored host send failure");
    f.api.send_packet = nullptr;
    check(!send(&f.api, Action::set, 1, 42), "missing packet service accepted");
}

void malformed()
{
    auto bytes = wire(1, 7, 1, 42);
    auto p = packet(bytes);
    for (p.size = 0; p.size < bytes.size(); ++p.size) check(!decode(p), "truncated packet accepted");
    check(!decode({0x7d1c, nullptr, 16}) && !decode({0x7d1d, p.data, 16}), "wrong packet accepted");
    for (const std::size_t at : {0, 4, 5, 6, 7, 12, 15}) {
        auto corrupt = bytes;
        corrupt[at] = std::byte{255};
        check(!decode(packet(corrupt)), "bad marker field accepted");
    }
    bytes.push_back(std::byte{0});
    check(!decode(packet(bytes)), "trailing bytes accepted");
    Fixture f;
    struct Fields {
        std::uint8_t action, icon;
        std::uint32_t target;
    };
    constexpr Fields invalid[] = {
        {0, 0, 0}, {1, 0, 42}, {1, 9, 42}, {1, 1, 0}, {2, 0, 0}, {2, 9, 0}, {2, 7, 42},
        {3, 1, 0}, {3, 0, 1}, {4, 0, 1}, {4, 1, 0}, {5, 0, 0}, {5, 1, 42}, {6, 0, 0}
    };
    for (const auto& bad : invalid) {
        auto data = wire(bad.action, bad.icon, 1, bad.target);
        check(!decode(packet(data)), "invalid action fields accepted");
        check(!send(&f.api, static_cast<Action>(bad.action), bad.icon, bad.target) && f.sent.empty(),
              "invalid request sent");
    }
}

void group_roles()
{
    Fixture f;
    for (const auto* roles : {"TRUE FALSE", "FALSE TRUE", "TRUE TRUE"}) {
        f.roles = roles;
        check(f.scope() == Scope::group, "group leader or main assist rejected");
    }
    for (const auto* roles : {"FALSE FALSE", "TRUE", "TRUE NULL", "NULL TRUE", "true true", "TRUE FALSE !", ""}) {
        f.roles = roles;
        check(f.scope() == Scope::none, "unconfirmed group role accepted");
    }
    f.roles = "TRUE TRUE";
    for (auto caps : {HAILSTONE_CAP_READ, HAILSTONE_CAP_PACKETS}) {
        f.capabilities = caps;
        check(f.scope() == Scope::none && !send(&f.api, Action::set, 1, 42) && f.sent.empty(),
              "missing permission ignored");
    }
    f.capabilities = HAILSTONE_CAP_READ | HAILSTONE_CAP_PACKETS;
    f.player.in_group = 0;
    check(f.scope() == Scope::none, "solo player allowed");
    f.player.in_group = 1;
    f.player.in_zone = 0;
    check(f.scope() == Scope::none, "zoning player allowed");
    f.player.in_zone = 1;
    f.player.spawn_id = 0;
    check(f.scope() == Scope::none, "missing player allowed");
    f.player.spawn_id = 42;
    f.player.size = offsetof(HailstonePlayer, in_zone);
    check(f.scope() == Scope::none, "short player record accepted");
    f.player.size = sizeof(f.player);
    f.api.parse = nullptr;
    check(f.scope() == Scope::none, "missing group role service ignored");
}

void raid_roles()
{
    Fixture f;
    f.player.in_raid = 1;
    auto& me = f.members[1];
    check(f.scope() == Scope::none, "group role or another raider's role leaked into raid");
    me.flags |= HS_BULK_RAID_GROUP_LEADER | HS_BULK_RAID_LOOTER | HS_BULK_RAID_WAYPOINTER;
    check(f.scope() == Scope::none, "subgroup leader, looter or waypointer allowed");
    for (auto role : {HS_BULK_RAID_LEADER, HS_BULK_RAID_MAIN_ASSIST, HS_BULK_RAID_MARKER}) {
        me.flags = HS_BULK_RAID_ME | role;
        check(f.scope() == Scope::raid, "eligible raid role rejected");
    }
    me.flags = HS_BULK_RAID_MARKER;
    check(f.scope() == Scope::none, "missing local member flag accepted");
    me.flags |= HS_BULK_RAID_ME;
    me.spawnID = 11;
    check(f.scope() == Scope::none, "wrong raid player accepted");
    me.spawnID = f.player.spawn_id;
    f.members[0] = me;
    check(f.scope() == Scope::none, "ambiguous raid player accepted");
    f.members[0] = {};
    f.header.total = 3;
    check(f.scope() == Scope::none, "incomplete raid accepted");
    f.header.total = 2;
    f.header.active = 0;
    check(f.scope() == Scope::none, "inactive raid accepted");
    f.api.get_raid_data_bulk = nullptr;
    check(f.scope() == Scope::none, "missing raid data fell back to group privileges");
}
} // namespace

int main()
{
    try {
        protocol();
        malformed();
        group_roles();
        raid_roles();
        std::cout << citadel_test::checks << " shared marker checks passed\n";
    } catch (const std::exception& e) {
        std::cerr << e.what() << '\n';
        return 1;
    }
}
