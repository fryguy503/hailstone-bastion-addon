// SPDX-License-Identifier: MIT
#include "personal_marks.h"

#include "citadel_services.h"

#include <algorithm>
#include <cmath>
#include <limits>

namespace bastion {

void PersonalMarks::set_host(const PluginHostApi* api)
{
    clear();
    host_ = api;
    selected_ = in_game_ = warned_ = false;
}

void PersonalMarks::peer(bool selected)
{
    selected_ = selected;
    clear();
}

void PersonalMarks::game_state(int state)
{
    in_game_ = state == GAMESTATE_INGAME;
    if (!in_game_) clear();
}

void PersonalMarks::begin_zone()
{
    in_game_ = false;
    clear();
}

void PersonalMarks::stop_drawing()
{
    if (!registered_) return;
    registered_ = false;
    if (HAILSTONE_HOST_HAS(host_, nameplate_unregister)) host_->nameplate_unregister(host_->host);
}

void PersonalMarks::clear()
{
    marks_ = {};
    stop_drawing();
}

void PersonalMarks::remove(std::uint32_t id)
{
    for (auto& mark : marks_) if (mark.id == id) mark = {};
    if (std::ranges::none_of(marks_, &Mark::id)) stop_drawing();
}

void PersonalMarks::message(const std::string& text) const
{
    if (HAILSTONE_HOST_HAS(host_, write_chat)) host_->write_chat(host_->host, text.c_str(), 0);
}

bool PersonalMarks::live(std::uint32_t id, HailstoneSpawn& spawn) const
{
    // The host's /target id argument is a signed decimal number.
    spawn.size = sizeof(spawn);
    return id && id <= static_cast<std::uint32_t>(std::numeric_limits<std::int32_t>::max()) &&
           HAILSTONE_HOST_HAS(host_, get_spawn) &&
           host_->get_spawn(host_->host, id, &spawn) &&
           spawn.size >= offsetof(HailstoneSpawn, incarnation) + sizeof(spawn.incarnation) &&
           spawn.id == id && spawn.incarnation && !spawn.is_corpse && !spawn.rider_id;
}

const char* PersonalMarks::command(bool target, std::string_view argument)
{
    if (!selected_) return nullptr;
    HailstonePlayer player{};
    player.size = sizeof(player);
    if (!in_game_ || !HAILSTONE_HOST_HAS(host_, get_player) || !host_->get_player(host_->host, &player) ||
        player.size < offsetof(HailstonePlayer, in_zone) + sizeof(player.in_zone) || !player.in_zone || !player.spawn_id) {
        clear();
        message("Enter a zone before using personal marks.");
        return "";
    }
    if (!target && argument == "clearall") {
        clear();
        message("All personal marks cleared.");
        return "";
    }
    const auto found = std::ranges::find(mark_names, argument);
    const bool erase = !target && argument == "clear";
    if (!erase && found == mark_names.end()) {
        message(target ? "Use /targetmark star|sun|moon|diamond|triangle|cross|skull|sword."
                       : "Use /pmark star|sun|moon|diamond|triangle|cross|skull|sword|clear|clearall.");
        return "";
    }
    const auto slot = static_cast<std::size_t>(found - mark_names.begin());
    HailstoneSpawn spawn{};
    if (target) {
        if (!HAILSTONE_HOST_HAS(host_, caps) || !(host_->caps(host_->host) & HAILSTONE_CAP_TARGET)) {
            message("Bastion needs targeting permission for /targetmark.");
            return "";
        }
        const auto mark = marks_[slot];
        if (!mark.id || !live(mark.id, spawn) || spawn.incarnation != mark.incarnation) {
            if (mark.id) remove(mark.id);
            message("No current personal " + std::string(argument) + " mark.");
            return "";
        }
        target_command_ = "/target id " + std::to_string(mark.id) + " targetable";
        return target_command_.c_str();
    }
    if (!live(player.target_id, spawn)) {
        message("Target a player, NPC, pet or mercenary to change a personal mark.");
        return "";
    }
    if (erase) {
        remove(spawn.id);
        message("Personal mark cleared from the current target.");
        return "";
    }
    // A symbol moves with its assignment. A target can carry only one personal symbol.
    for (auto& mark : marks_) if (mark.id == spawn.id) mark = {};
    marks_[slot] = {spawn.id, spawn.incarnation};
    start_drawing();
    const auto name = spawn.size >= offsetof(HailstoneSpawn, display_name) + sizeof(spawn.display_name) && spawn.display_name[0]
        ? services::bounded(spawn.display_name) : services::bounded(spawn.name);
    message("Personal " + std::string(argument) + " mark set on " + name + ".");
    return "";
}

void PersonalMarks::start_drawing()
{
    if (registered_) return;
#ifdef BASTION_SDK_NAMEPLATE_OVERLAYS
    if (HAILSTONE_HOST_HAS(host_, world_capabilities) &&
        (host_->world_capabilities(host_->host) & HAILSTONE_WORLD_NAMEPLATE_OVERLAYS) &&
        HAILSTONE_HOST_HAS(host_, nameplate_register) && HAILSTONE_HOST_HAS(host_, nameplate_unregister) &&
        HAILSTONE_HOST_HAS(host_, nameplate_submit)) {
        registered_ = host_->nameplate_register(host_->host, [](void* data, const HailstoneNameplateFrame* frame) noexcept {
            auto& self = *static_cast<PersonalMarks*>(data);
            services::guarded_ui(self.host_, [&] { self.draw(frame); return 1; });
        }, this) != 0;
    }
#endif
    if (!registered_ && !warned_) {
        warned_ = true;
        message("Personal icons need Hailstone nameplate overlay support and UI permission. /targetmark still works.");
    }
}

void PersonalMarks::pulse()
{
    if (!registered_) return;
    // The host retires the registration when any of these permissions is revoked.
    constexpr auto required = HAILSTONE_CAP_READ | HAILSTONE_CAP_UI | HAILSTONE_CAP_EXTEND;
    if (!HAILSTONE_HOST_HAS(host_, caps) || (host_->caps(host_->host) & required) != required) clear();
}

#ifdef BASTION_SDK_NAMEPLATE_OVERLAYS
void PersonalMarks::draw(const HailstoneNameplateFrame* frame)
{
    if (!registered_ || !selected_ || !in_game_ || !frame || frame->size < sizeof(*frame)) return;
    if (!frame->candidates || !HAILSTONE_NAMEPLATE_CANDIDATE_HAS(frame, incarnation) ||
        !std::isfinite(frame->font_size)) return;
    const float size = std::clamp(frame->font_size * 1.6f, 24.0f, 36.0f);
    for (std::uint32_t i = 0; i < frame->candidate_count; ++i) {
        const auto* actor = hailstone_nameplate_candidate(frame, i);
        if (!actor->spawn_id || !actor->incarnation || (actor->flags & HAILSTONE_NAMEPLATE_CORPSE)) continue;
        const auto mark = std::ranges::find(marks_, actor->spawn_id, &Mark::id);
        if (mark == marks_.end() || mark->incarnation != actor->incarnation) continue;
        const auto icon = draw_mark_icon(static_cast<std::size_t>(mark - marks_.begin()), size);
        HailstoneNameplateModel model{};
        model.size = sizeof(model);
        model.flags = HAILSTONE_NAMEPLATE_OVERLAY;
        model.frame = frame->frame;
        model.candidate_index = i;
        model.bounds = {-size / 2, -size, size, size};
        model.offset_y = -2;
        model.command_count = icon.count;
        model.command_size = sizeof(HailstoneNameplateCommand);
        model.commands = icon.commands.data();
        host_->nameplate_submit(host_->host, &model);
    }
}
#endif

} // namespace bastion
