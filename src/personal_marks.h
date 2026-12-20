// SPDX-License-Identifier: MIT
#pragma once

#include "hailstone_plugin.h"
#include "mark_icons.h"

#include <string>

namespace bastion {

class PersonalMarks {
public:
    void set_host(const PluginHostApi* api);
    void peer(bool selected);
    void game_state(int state);
    void begin_zone();
    void remove(std::uint32_t id);
    void pulse();
    // The host dispatches the returned /target under the original caller's permissions.
    const char* command(bool target, std::string_view argument);

private:
    struct Mark {
        std::uint32_t id = 0;
        std::uint64_t incarnation = 0;
    };
    void clear();
    void stop_drawing();
    void start_drawing();
    void draw(const HailstoneNameplateFrame* frame);
    void message(const std::string& text) const;
    bool live(std::uint32_t id, HailstoneSpawn& spawn) const;

    const PluginHostApi* host_ = nullptr;
    bool selected_ = false, in_game_ = false, registered_ = false;
    bool warned_ = false;
    std::array<Mark, mark_names.size()> marks_{};
    std::string target_command_;
};

} // namespace bastion
