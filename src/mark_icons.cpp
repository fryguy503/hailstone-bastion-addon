// SPDX-License-Identifier: MIT
#include "mark_icons.h"

#include <cassert>

namespace bastion {

MarkIcon draw_mark_icon(std::size_t index, float size, bool shared) noexcept
{
    MarkIcon icon;
    if (index >= mark_names.size() || !(size >= 1 && size <= 256)) return icon;

    // Draw around the center of a 32-unit square. Leave room for the antialiasing
    // fringe so the canvas clip never cuts into the rim at normal plate sizes.
    const float unit = size / 32;
    const auto add = [&](HailstoneNameplateCommandKind kind, std::uint32_t color) -> HailstoneNameplateCommand& {
        assert(icon.count < icon.commands.size());
        auto& c = icon.commands[icon.count++];
        c.kind = kind;
        c.color = color;
        c.alpha = 1;
        return c;
    };
    const auto disc = [&](float x, float y, float radius, std::uint32_t color) {
        auto& c = add(HAILSTONE_NAMEPLATE_CIRCLE_FILLED, color);
        c.x = x * unit;
        c.y = (y - 16) * unit;
        c.radius = radius * unit;
        c.segments = radius > 6 ? 32 : 16;
    };
    const auto line = [&](float x0, float y0, float x1, float y1, float width, std::uint32_t color) {
        auto& c = add(HAILSTONE_NAMEPLATE_LINE, color);
        c.x0 = x0 * unit;
        c.y0 = (y0 - 16) * unit;
        c.x1 = x1 * unit;
        c.y1 = (y1 - 16) * unit;
        c.thickness = width * unit;
    };
    const auto triangle = [&](float x0, float y0, float x1, float y1, float x2, float y2, std::uint32_t color) {
        auto& c = add(HAILSTONE_NAMEPLATE_TRIANGLE_FILLED, color);
        c.x0 = x0 * unit;
        c.y0 = (y0 - 16) * unit;
        c.x1 = x1 * unit;
        c.y1 = (y1 - 16) * unit;
        c.x2 = x2 * unit;
        c.y2 = (y2 - 16) * unit;
    };

    constexpr std::uint32_t ink = 0x101321;
    disc(0, 0, 14.5f, shared ? 0x41dffb : 0x69768a);
    disc(0, 0, 13.25f, ink);
    switch (index) {
    case 0: // Star
        triangle(-12, -3, 12, -3, 0, 5.5f, 0xffd532);
        triangle(-7, 10, -3, -3, 5, 2, 0xffd532);
        triangle(7, 10, -5, 2, 3, -3, 0xffd532);
        triangle(0, -12, 5, 2, -5, 2, 0xffd532);
        triangle(0, -12, 0, 0, -3, -3, 0xfff7aa);
        break;
    case 1: // Sun
        triangle(0, -12, 2, -7, -2, -7, 0xff942e);
        triangle(12, 0, 7, 2, 7, -2, 0xff942e);
        triangle(0, 12, -2, 7, 2, 7, 0xff942e);
        triangle(-12, 0, -7, -2, -7, 2, 0xff942e);
        triangle(8.5f, -8.5f, 6.5f, -3.5f, 3.5f, -6.5f, 0xff942e);
        triangle(8.5f, 8.5f, 3.5f, 6.5f, 6.5f, 3.5f, 0xff942e);
        triangle(-8.5f, 8.5f, -6.5f, 3.5f, -3.5f, 6.5f, 0xff942e);
        triangle(-8.5f, -8.5f, -3.5f, -6.5f, -6.5f, -3.5f, 0xff942e);
        disc(0, 0, 6, 0xff8c21);
        disc(0, -1, 4.5f, 0xffdc64);
        break;
    case 2: // Moon
        disc(0, 0, 10, 0x84caff);
        disc(-1, -1, 9, 0xd4f4ff);
        disc(4, -3, 8, ink);
        triangle(4, -8, 5.5f, -2, 2.5f, -2, 0x84caff);
        triangle(0, -3, 8, -3, 4, 0, 0x84caff);
        break;
    case 3: // Diamond
        triangle(0, -12, 9, 0.5f, -9, 0.5f, 0xe597ff);
        triangle(0, 12, -9, -0.5f, 9, -0.5f, 0xad55ec);
        triangle(0, -12, 0, 0, -9, 0, 0xfce3ff);
        triangle(0, 12, 0, 0, 9, 0, 0xd672ff);
        break;
    case 4: // Triangle
        triangle(0, -12, 10.5f, 7, -10.5f, 7, 0x38f38b);
        triangle(0, -12, 0, -4, -10.5f, 7, 0xb2ffd0);
        triangle(0, -4, 4, 3, -4, 3, ink);
        break;
    case 5: // Cross
        line(-7, -7, 7, 7, 6, 0xff3c52);
        line(-7, 7, 7, -7, 6, 0xff3c52);
        line(-7, -7, 7, 7, 2, 0xff8a82);
        line(-7, 7, 7, -7, 2, 0xff8a82);
        break;
    case 6: { // Skull
        disc(0, -2, 9, 0xfff4d9);
        auto& jaw = add(HAILSTONE_NAMEPLATE_RECT_FILLED, 0xfff4d9);
        jaw.x0 = -5 * unit;
        jaw.y0 = -13 * unit;
        jaw.x1 = 5 * unit;
        jaw.y1 = -6 * unit;
        disc(-3.75f, -1, 2.5f, ink);
        disc(3.75f, -1, 2.5f, ink);
        triangle(0, 1, 1.75f, 4, -1.75f, 4, ink);
        line(-2, 7, -2, 11, 1.5f, ink);
        line(1, 7, 1, 11, 1.5f, ink);
        break;
    }
    case 7: // Sword
        line(-8, 8, -4, 4, 3, 0xe17c42);
        line(-4, 4, 5, -5, 5, 0x76d7f6);
        triangle(9, -9, 7, -3, 3, -7, 0x76d7f6);
        triangle(9, -9, -4, 4, -6, 2, 0xecffff);
        triangle(9, -9, -6, 2, 3, -7, 0xecffff);
        line(-8, 0, 0, 8, 3, 0xffc454);
        disc(-8, 8, 2, 0xffdc84);
        break;
    }
    return icon;
}

} // namespace bastion
