// SPDX-License-Identifier: MIT
#pragma once

#include "hailstone_plugin.h"
#include "mark_icons.h"

#include <cstdint>
#include <optional>

namespace bastion::shared_marks {

inline constexpr std::uint16_t opcode = 0x7d1c;
enum class Scope : std::uint8_t { none = 0, group = 1, raid = 2 };
enum class Action : std::uint8_t { set = 1, clear_icon = 2, clear_all = 3, snapshot = 4, clear_target = 5 };

struct Update {
    Scope scope;
    Action action;
    std::uint8_t icon; // 1-based in mark_names, zero for actions without an icon
    std::uint32_t target;
};

std::optional<Update> decode(const HailstonePacket& packet);
Scope allowed_scope(const PluginHostApi* host, const HailstonePlayer& player);
// The caller checks the current role and target. Only a server update confirms the change.
bool send(const PluginHostApi* host, Action action, std::uint8_t icon, std::uint32_t target);

} // namespace bastion::shared_marks
