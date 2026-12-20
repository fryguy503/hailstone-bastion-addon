// SPDX-License-Identifier: MIT
#include "citadel_test_host.h"
#include "personal_marks.h"

#include <iostream>
#include <set>

namespace {
using citadel_test::check;

struct Fixture {
    PluginHostApi api{};
    bastion::PersonalMarks marks;
    std::uint32_t target = 42, caps = HAILSTONE_CAP_READ | HAILSTONE_CAP_TARGET | HAILSTONE_CAP_UI | HAILSTONE_CAP_EXTEND;
    std::uint64_t incarnation = 7654321000ULL;
    bool zoned = true, corpse = false, missing = false, truncated = false;
    HailstoneNameplateFn callback = nullptr;
    void* owner = nullptr;
    std::string last_message;
    unsigned registrations = 0;
    std::set<std::uint32_t> drawn;

    Fixture()
    {
        api.size = sizeof(api);
        api.host = this;
        api.caps = [](void* data) { return static_cast<Fixture*>(data)->caps; };
        api.write_chat = [](void* data, const char* text, std::uint32_t) {
            static_cast<Fixture*>(data)->last_message = text;
        };
        api.get_player = [](void* data, HailstonePlayer* out) {
            const auto& f = *static_cast<Fixture*>(data);
            out->spawn_id = 7;
            out->target_id = f.target;
            out->in_zone = f.zoned;
            return 1;
        };
        api.get_spawn = [](void* data, std::uint32_t id, HailstoneSpawn* out) {
            const auto& f = *static_cast<Fixture*>(data);
            if (f.missing) return 0;
            if (f.truncated) out->size = offsetof(HailstoneSpawn, incarnation);
            out->id = id;
            out->incarnation = f.incarnation;
            out->is_corpse = f.corpse;
            out->is_npc = id != 7;
            std::memcpy(out->name, "Twin", 5);
            return 1;
        };
        api.nameplate_register = [](void* data, HailstoneNameplateFn fn, void* user) {
            auto& f = *static_cast<Fixture*>(data);
            ++f.registrations;
            f.callback = fn;
            f.owner = user;
            return 1;
        };
        api.nameplate_unregister = [](void* data) {
            static_cast<Fixture*>(data)->callback = nullptr;
            return 1;
        };
#ifdef BASTION_SDK_NAMEPLATE_OVERLAYS
        api.world_capabilities = [](void*) -> std::uint32_t { return HAILSTONE_WORLD_NAMEPLATE_OVERLAYS; };
        api.nameplate_submit = [](void* data, const HailstoneNameplateModel* model) {
            check(model->frame == 27 && model->flags == HAILSTONE_NAMEPLATE_OVERLAY &&
                  model->size == sizeof(*model), "mark claimed a caption or used an invalid frame");
            check(model->bounds.y + model->bounds.height <= 0 && model->bounds.width >= 24 &&
                  model->command_size == sizeof(HailstoneNameplateCommand) && model->commands &&
                  model->command_count > 2 && model->command_count <= 32, "invalid icon model");
            static_cast<Fixture*>(data)->drawn.insert(model->candidate_index);
            return 1;
        };
#endif
        marks.set_host(&api);
        marks.peer(true);
        marks.game_state(GAMESTATE_INGAME);
    }

    void set(std::string_view icon = "skull") { check(marks.command(false, icon) == std::string_view{}, "mark escaped"); }
    std::string_view select(std::string_view icon = "skull") { return marks.command(true, icon); }
};

void assignments()
{
    Fixture f;
    f.target = 0;
    f.set();
    check(f.select().empty(), "accepted empty target");
    f.target = 42;
    f.set();
    f.target = 43;
    check(f.select() == "/target id 42 targetable", "did not retarget exact original actor");
    f.set();
    check(f.select() == "/target id 43 targetable", "same icon did not move");
    f.set("moon");
    check(f.select().empty() && f.select("moon") == "/target id 43 targetable", "multiple marks on one target");
    f.target = 42;
    f.set();
    f.set("1");
    f.set("unknown");
    check(f.select("clear").empty() && f.select() == "/target id 42 targetable", "invalid command changed marks");
    f.set("clear");
    check(f.select().empty() && !f.select("moon").empty(), "clear affected another actor");
    f.target = 0;
    f.set("clearall");
    check(!f.callback && f.select("moon").empty(), "clearall required a target or left a canvas callback");
}

void lifetime()
{
    Fixture f;
    f.set();
    f.caps &= ~HAILSTONE_CAP_TARGET;
    check(f.select().empty(), "retarget without permission");
    f.caps |= HAILSTONE_CAP_TARGET;
    ++f.incarnation;
    check(f.select().empty() && !f.callback, "a reused spawn ID inherited a mark");
    f.set();
    f.corpse = true;
    check(f.select().empty(), "retargeted a corpse");
    f.set();
    f.corpse = false;
    check(f.select().empty(), "assigned a mark to a corpse");
    f.truncated = true;
    f.set();
    f.truncated = false;
    check(f.select().empty(), "accepted truncated spawn");
    f.set();
    f.missing = true;
    check(f.select().empty(), "retargeted a missing spawn");
    f.missing = false;
    f.set();
    f.marks.remove(f.target);
    check(f.select().empty() && !f.callback, "despawn kept a personal mark");
    f.set();
    f.marks.begin_zone();
    f.set();
    f.marks.game_state(GAMESTATE_INGAME);
    check(f.select().empty() && !f.callback, "mark survived zoning");
    f.set();
    f.marks.game_state(GAMESTATE_CHARSELECT);
    f.marks.game_state(GAMESTATE_INGAME);
    check(f.select().empty(), "mark survived character select");
    f.set();
    f.marks.peer(false);
    check(!f.callback && !f.marks.command(false, "moon"), "marking remained active off server");
    f.marks.peer(true);
    check(f.select().empty(), "mark survived world change");
    f.set();
    f.zoned = false;
    check(f.select().empty() && !f.callback, "retarget outside a zone");
    f.zoned = true;
    f.api.nameplate_register = nullptr;
    f.set();
    check(!f.callback && !f.select().empty(), "missing canvas prevented local retargeting");
}

#ifdef BASTION_SDK_NAMEPLATE_OVERLAYS
void overlays()
{
    Fixture f;
    struct Candidate { HailstoneNameplateCandidate actor{}; std::uint64_t extra = 0; };
    std::array<Candidate, 9> candidates{};
    for (std::size_t i = 0; i < bastion::mark_names.size(); ++i) {
        f.target = 42 + static_cast<std::uint32_t>(i);
        f.set(bastion::mark_names[i]);
        auto& actor = candidates[i + 1].actor;
        actor.spawn_id = f.target;
        actor.incarnation = f.incarnation;
    }
    check(f.callback && f.registrations == 1, "marking duplicated the drawing provider");
    f.marks.pulse();
    HailstoneNameplateFrame frame{};
    frame.size = sizeof(frame);
    frame.frame = 27;
    frame.font_size = 18;
    frame.candidate_size = sizeof(Candidate);
    frame.candidate_count = static_cast<std::uint32_t>(candidates.size());
    frame.candidates = candidates.data();
    f.callback(f.owner, &frame);
    check(f.drawn.size() == 8 && !f.drawn.contains(0), "did not draw eight marks at the host's stride");
    f.drawn.clear();
    candidates[1].actor.incarnation++;
    candidates[2].actor.flags = HAILSTONE_NAMEPLATE_CORPSE;
    f.callback(f.owner, &frame);
    check(f.drawn.size() == 6 && !f.drawn.contains(1) && !f.drawn.contains(2), "drew a stale mark");
    f.caps &= ~HAILSTONE_CAP_UI;
    f.marks.pulse();
    check(!f.callback && f.select().empty(), "a revoked registration kept stale personal marks");
    f.caps |= HAILSTONE_CAP_UI;
    f.set();
    check(f.callback && f.registrations == 2, "could not resume marking after restoring permissions");
    f.drawn.clear();
    frame.size = offsetof(HailstoneNameplateFrame, candidates);
    f.callback(f.owner, &frame);
    check(f.drawn.empty(), "truncated frame accepted");
    f.set("clearall");
    f.api.world_capabilities = [](void*) -> std::uint32_t { return HAILSTONE_WORLD_PLACEMENT; };
    f.set();
    check(!f.callback && f.registrations == 2 && !f.select().empty(),
          "older host lost its caption or personal retargeting");
}
#endif
} // namespace

int main()
{
    try {
        assignments();
        lifetime();
#ifdef BASTION_SDK_NAMEPLATE_OVERLAYS
        overlays();
#endif
        std::cout << citadel_test::checks << " personal mark checks passed\n";
    } catch (const std::exception& error) {
        std::cerr << error.what() << '\n';
        return 1;
    }
}
