// SPDX-License-Identifier: MIT
#pragma once

#include "hailstone_nameplates.h"

#include <array>
#include <cstddef>
#include <cstdint>
#include <string_view>

namespace bastion {

inline constexpr std::array<std::string_view, 8> mark_names{
    "star", "sun", "moon", "diamond", "triangle", "cross", "skull", "sword"
};

struct MarkIcon {
    std::array<HailstoneNameplateCommand, 32> commands{};
    std::uint32_t count = 0;
};

// Bottom center is the anchor. The index is zero-based in mark_names.
MarkIcon draw_mark_icon(std::size_t index, float size, bool shared = false) noexcept;

} // namespace bastion
