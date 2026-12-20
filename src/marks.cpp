// SPDX-License-Identifier: MIT
#include "marks.h"

#include "citadel_services.h"

#include <algorithm>
#include <cmath>
#include <limits>

namespace bastion {
using shared_marks::Scope;
using shared_marks::Action;

namespace {
Scope membership(const HailstonePlayer& player)
{
    return player.in_raid ? Scope::raid : player.in_group ? Scope::group : Scope::none;
}
} // namespace

void Marks::set_host(const PluginHostApi* api)
{
    clear();
    host_ = api;
    selected_ = in_game_ = warned_ = bar_shown_ = shared_enabled_ = false;
}

void Marks::peer(bool selected)
{
    selected_ = selected;
    clear();
}

void Marks::game_state(int state)
{
    in_game_ = state == GAMESTATE_INGAME;
    // The world also reconnects during ordinary zone transfers.
    if (state == GAMESTATE_CHARSELECT || state == GAMESTATE_CHARCREATE || state == GAMESTATE_UNLOADING)
        bar_shown_ = shared_enabled_ = false;
    if (!in_game_) clear();
    else if (received_scope_ != Scope::none) refresh_drawing();
}

void Marks::begin_zone()
{
    in_game_ = false;
    clear();
}

void Marks::stop_drawing()
{
    if (!registered_) return;
    registered_ = false;
    if (HAILSTONE_HOST_HAS(host_, nameplate_unregister)) host_->nameplate_unregister(host_->host);
}

void Marks::clear()
{
    personal_ = shared_ = {};
    bar_scope_ = received_scope_ = Scope::none;
    last_role_check_ = 0;
    stop_drawing();
}

void Marks::erase(Slots& slots, std::uint32_t id)
{
    for (auto& mark : slots) if (mark.id == id) mark = {};
}

void Marks::remove(std::uint32_t id)
{
    erase(personal_, id);
    erase(shared_, id);
    refresh_drawing();
}

void Marks::refresh_drawing()
{
    if (std::ranges::none_of(shared_, &Mark::id)) received_scope_ = Scope::none;
    if (received_scope_ == Scope::none && std::ranges::none_of(personal_, &Mark::id)) stop_drawing();
    else if (active()) start_drawing();
}

bool Marks::read_player(HailstonePlayer& out) const
{
    out.size = sizeof(out);
    return selected_ && HAILSTONE_HOST_HAS(host_, get_player) && host_->get_player(host_->host, &out) &&
           out.size >= offsetof(HailstonePlayer, in_zone) + sizeof(out.in_zone) && out.in_zone && out.spawn_id;
}

void Marks::message(const std::string& text) const
{
    if (HAILSTONE_HOST_HAS(host_, write_chat)) host_->write_chat(host_->host, text.c_str(), 0);
}

bool Marks::live(std::uint32_t id, HailstoneSpawn& spawn) const
{
    // The host's /target id argument is a signed decimal number.
    spawn.size = sizeof(spawn);
    return id && id <= static_cast<std::uint32_t>(std::numeric_limits<std::int32_t>::max()) &&
           HAILSTONE_HOST_HAS(host_, get_spawn) &&
           host_->get_spawn(host_->host, id, &spawn) &&
           spawn.size >= offsetof(HailstoneSpawn, incarnation) + sizeof(spawn.incarnation) &&
           spawn.id == id && spawn.incarnation && !spawn.is_corpse && !spawn.rider_id;
}

const char* Marks::command(bool target, std::string_view argument)
{
    if (!selected_) return nullptr;
    HailstonePlayer player{};
    if (!in_game_ || !read_player(player)) {
        clear();
        message("Enter a zone before using personal marks.");
        return "";
    }
    if (!target && argument == "bar") {
        bar_shown_ = !bar_shown_;
        return "";
    }
    if (!target && argument == "clearall") {
        personal_ = {};
        refresh_drawing();
        message("All personal marks cleared.");
        return "";
    }
    const auto found = std::ranges::find(mark_names, argument);
    const bool clear_target = !target && argument == "clear";
    if (!clear_target && found == mark_names.end()) {
        message(target ? "Use /targetmark star|sun|moon|diamond|triangle|cross|skull|sword."
                       : "Use /pmark star|sun|moon|diamond|triangle|cross|skull|sword|bar|clear|clearall.");
        return "";
    }
    const auto slot = static_cast<std::size_t>(found - mark_names.begin());
    HailstoneSpawn spawn{};
    if (target) {
        if (!HAILSTONE_HOST_HAS(host_, caps) || !(host_->caps(host_->host) & HAILSTONE_CAP_TARGET)) {
            message("Bastion needs targeting permission for /targetmark.");
            return "";
        }
        const auto mark = personal_[slot];
        if (!mark.id || !live(mark.id, spawn) || spawn.incarnation != mark.incarnation) {
            personal_[slot] = {};
            refresh_drawing();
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
    if (clear_target) {
        erase(personal_, spawn.id);
        refresh_drawing();
        message("Personal mark cleared from the current target.");
        return "";
    }
    // A symbol moves with its assignment. A target can carry only one personal symbol.
    erase(personal_, spawn.id);
    personal_[slot] = {spawn.id, spawn.incarnation};
    start_drawing();
    const auto name = spawn.size >= offsetof(HailstoneSpawn, display_name) + sizeof(spawn.display_name) && spawn.display_name[0]
        ? services::bounded(spawn.display_name) : services::bounded(spawn.name);
    message("Personal " + std::string(argument) + " mark set on " + name + ".");
    return "";
}

const char* Marks::share(std::string_view argument, Scope expected)
{
    if (!selected_) return nullptr;
    HailstonePlayer player{};
    if (!in_game_ || !read_player(player)) {
        message("Enter a zone before using shared marks.");
        return "";
    }
    if (argument == "bar") {
        shared_enabled_ = !shared_enabled_;
        bar_scope_ = shared_enabled_ ? shared_marks::allowed_scope(host_, player) : Scope::none;
        if (!shared_enabled_) message("Shared mark bar off.");
        else if (bar_scope_ == Scope::none) message("Shared mark bar on. It appears when you lead or assist a group or raid.");
        return "";
    }
    const auto icon = std::ranges::find(mark_names, argument);
    const auto action = argument == "clear" ? Action::clear_target :
                        argument == "clearall" ? Action::clear_all : Action::set;
    if (action == Action::set && icon == mark_names.end()) {
        message("Use /smark star|sun|moon|diamond|triangle|cross|skull|sword|bar|clear|clearall.");
        return "";
    }

    // Never let a click on a group bar publish to a newly joined raid, or vice versa.
    const auto scope = shared_marks::allowed_scope(host_, player);
    if (shared_enabled_) bar_scope_ = scope;
    if (scope == Scope::none || (expected != Scope::none && scope != expected)) {
        message("Check your group or raid marking role before sharing a mark.");
        return "";
    }
    HailstoneSpawn spawn{};
    if (action != Action::clear_all && (!live(player.target_id, spawn) || spawn.is_mercenary)) {
        message("Target a living player, NPC or pet to change a shared mark.");
        return "";
    }
    const auto number = static_cast<std::uint8_t>(action == Action::set ? icon - mark_names.begin() + 1 : 0);
    if (!shared_marks::send(host_, action, number, spawn.id))
        message("Bastion could not send the shared mark.");
    return "";
}

void Marks::packet(const HailstonePacket& packet)
{
    const auto update = shared_marks::decode(packet);
    if (!update || !selected_ || !HAILSTONE_HOST_HAS(host_, caps) ||
        !(host_->caps(host_->host) & HAILSTONE_CAP_PACKETS)) return;
    // Zone packets drain before OnZoned. The new player and actors may already
    // be in-zone when the server sends its only snapshot. Drawing waits for OnZoned.
    HailstonePlayer player{};
    if (!read_player(player) || membership(player) != update->scope) return;
    if (received_scope_ != update->scope) shared_ = {};
    received_scope_ = update->scope;
    switch (update->action) {
    case Action::set: {
        auto& slot = shared_[update->icon - 1];
        erase(shared_, update->target);
        slot = {};
        HailstoneSpawn spawn{};
        if (live(update->target, spawn) && !spawn.is_mercenary) slot = {spawn.id, spawn.incarnation};
        break;
    }
    case Action::clear_icon: shared_[update->icon - 1] = {}; break;
    case Action::clear_target: erase(shared_, update->target); break;
    case Action::snapshot: // NPM1 resets the scope, then sends each assignment separately.
    case Action::clear_all: shared_ = {}; break;
    }
    refresh_drawing();
}

int Marks::bar(const HailstoneArgs* args, HailstoneOut* out)
{
    const services::Output result{host_, out};
    if ((!shown() && shared_bar() == Scope::none) || !result.valid()) return 0;
    const auto action = services::argument(host_, args, 0, 16);
    if (!action) return 0;
    if (*action != "icons") {
        if (std::ranges::find(mark_names, *action) == mark_names.end()) return 0;
        const auto scope = services::argument(host_, args, 1, 8);
        if (!scope) return 0;
        if (*scope == "personal" && shown()) command(false, *action);
        else if (*scope == "group" && shared_bar() == Scope::group) share(*action, Scope::group);
        else if (*scope == "raid" && shared_bar() == Scope::raid) share(*action, Scope::raid);
        else return 0;
        result.number(1);
        return 1;
    }

    // The UI keeps this artwork across draws. Use the same bottom-center anchor as the plates.
    result.begin();
    result.array("icons");
    for (std::size_t i = 0; i < mark_names.size(); ++i) {
        const auto icon = draw_mark_icon(i, 32);
        result.begin();
        result.string("name", mark_names[i]);
        result.array("shapes");
        for (std::uint32_t j = 0; j < icon.count; ++j) {
            const auto& c = icon.commands[j];
            result.begin();
            result.number("color", c.color);
            if (c.kind == HAILSTONE_NAMEPLATE_CIRCLE_FILLED) {
                result.real("x", c.x);
                result.real("y", c.y);
                result.real("radius", c.radius);
            } else {
                result.real("x", c.x0);
                result.real("y", c.y0);
                result.real("x1", c.x1);
                result.real("y1", c.y1);
                if (c.kind == HAILSTONE_NAMEPLATE_LINE) result.real("thickness", c.thickness);
                if (c.kind == HAILSTONE_NAMEPLATE_TRIANGLE_FILLED) {
                    result.real("x2", c.x2);
                    result.real("y2", c.y2);
                }
            }
            result.end();
        }
        result.end();
        result.end();
    }
    result.end();
    result.end();
    return 1;
}

void Marks::start_drawing()
{
    if (registered_) return;
#ifdef BASTION_SDK_NAMEPLATE_OVERLAYS
    if (HAILSTONE_HOST_HAS(host_, world_capabilities) &&
        (host_->world_capabilities(host_->host) & HAILSTONE_WORLD_NAMEPLATE_OVERLAYS) &&
        HAILSTONE_HOST_HAS(host_, nameplate_register) && HAILSTONE_HOST_HAS(host_, nameplate_unregister) &&
        HAILSTONE_HOST_HAS(host_, nameplate_submit)) {
        registered_ = host_->nameplate_register(host_->host, [](void* data, const HailstoneNameplateFrame* frame) noexcept {
            auto& self = *static_cast<Marks*>(data);
            services::guarded_ui(self.host_, [&] { self.draw(frame); return 1; });
        }, this) != 0;
    }
#endif
    if (!registered_ && !warned_) {
        warned_ = true;
        message("Mark icons need Hailstone nameplate overlay support and UI permission. /targetmark still works.");
    }
}

void Marks::pulse()
{
    if (!active() || (!registered_ && !shared_enabled_ && received_scope_ == Scope::none)) return;
    const auto caps = HAILSTONE_HOST_HAS(host_, caps) ? host_->caps(host_->host) : 0u;
    // The host retires the registration when any of these permissions is revoked.
    constexpr auto required = HAILSTONE_CAP_READ | HAILSTONE_CAP_UI | HAILSTONE_CAP_EXTEND;
    if (registered_ && (caps & required) != required) { clear(); return; }
    if (!shared_enabled_ && received_scope_ == Scope::none) return;

    // Do not parse group roles or copy the raid roster on the draw path.
    const auto now = HAILSTONE_HOST_HAS(host_, monotonic_ms) ? host_->monotonic_ms(host_->host) : 0;
    const bool poll = shared_enabled_ && (!last_role_check_ || now < last_role_check_ || now - last_role_check_ >= 250);
    if (!poll && received_scope_ == Scope::none) return;
    HailstonePlayer player{};
    const bool ready = (caps & HAILSTONE_CAP_PACKETS) && read_player(player);
    if (received_scope_ != Scope::none && (!ready || membership(player) != received_scope_)) {
        shared_ = {};
        refresh_drawing();
    }
    if (poll) {
        last_role_check_ = now;
        bar_scope_ = ready ? shared_marks::allowed_scope(host_, player) : Scope::none;
    }
}

#ifdef BASTION_SDK_NAMEPLATE_OVERLAYS
void Marks::draw(const HailstoneNameplateFrame* frame)
{
    if (!registered_ || !selected_ || !in_game_ || !frame || frame->size < sizeof(*frame)) return;
    if (!frame->candidates || !HAILSTONE_NAMEPLATE_CANDIDATE_HAS(frame, incarnation) ||
        !std::isfinite(frame->font_size)) return;
    const float size = std::clamp(frame->font_size * 1.6f, 24.0f, 36.0f);
    for (std::uint32_t i = 0; i < frame->candidate_count; ++i) {
        const auto* actor = hailstone_nameplate_candidate(frame, i);
        if (!actor->spawn_id || !actor->incarnation || (actor->flags & HAILSTONE_NAMEPLATE_CORPSE)) continue;
        const auto find = [actor](const Slots& slots) {
            const auto mark = std::ranges::find(slots, actor->spawn_id, &Mark::id);
            return mark != slots.end() && mark->incarnation == actor->incarnation ?
                static_cast<std::size_t>(mark - slots.begin()) : slots.size();
        };
        const auto shared = received_scope_ != Scope::none ? find(shared_) : shared_.size();
        const bool confirmed = shared < shared_.size();
        const auto slot = confirmed ? shared : find(personal_);
        if (slot == mark_names.size()) continue;
        const auto icon = draw_mark_icon(slot, size, confirmed);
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
