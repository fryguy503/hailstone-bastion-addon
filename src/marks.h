// SPDX-License-Identifier: MIT
#pragma once

#include "hailstone_plugin.h"
#include "mark_icons.h"
#include "shared_marks.h"

#include <string>

namespace bastion {

// The host gives each add-on a single nameplate callback. Keep the two sets
// independent and choose which icon to display only when painting.
class Marks {
public:
    void set_host(const PluginHostApi* api);
    void peer(bool selected);
    void game_state(int state);
    void begin_zone();
    void remove(std::uint32_t id);
    void pulse();
    void packet(const HailstonePacket& packet);
    bool active() const { return selected_ && in_game_; }
    bool shown() const { return active() && bar_shown_; }
    shared_marks::Scope shared_bar() const { return active() ? bar_scope_ : shared_marks::Scope::none; }
    int bar(const HailstoneArgs* args, HailstoneOut* out);
    // The host dispatches the returned /target under the original caller's permissions.
    const char* command(bool target, std::string_view argument);
    const char* share(std::string_view argument, shared_marks::Scope expected = shared_marks::Scope::none);

private:
    struct Mark {
        std::uint32_t id = 0;
        std::uint64_t incarnation = 0;
    };
    using Slots = std::array<Mark, mark_names.size()>;
    static void erase(Slots& slots, std::uint32_t id);
    bool read_player(HailstonePlayer& out) const;
    void clear();
    void refresh_drawing();
    void stop_drawing();
    void start_drawing();
    void draw(const HailstoneNameplateFrame* frame);
    void message(const std::string& text) const;
    bool live(std::uint32_t id, HailstoneSpawn& spawn) const;

    const PluginHostApi* host_ = nullptr;
    bool selected_ = false, in_game_ = false, registered_ = false;
    bool warned_ = false, bar_shown_ = false, shared_enabled_ = false;
    std::uint64_t last_role_check_ = 0;
    shared_marks::Scope bar_scope_ = shared_marks::Scope::none;
    shared_marks::Scope received_scope_ = shared_marks::Scope::none;
    Slots personal_{}, shared_{};
    std::string target_command_;
};

} // namespace bastion
