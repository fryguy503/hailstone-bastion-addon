#pragma once

#include "hailstone_plugin.h"
#include "citadel_preferences.h"
#include "raid_snapshot.h"
#include <array>
#include <cstdint>
#include <filesystem>
#include <map>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace bastion::raidbars {
struct Setting { const char* key; int minimum, maximum, initial; };
const std::vector<Setting>& settings_definitions();
struct Settings {
    Settings();
    std::map<std::string, int, std::less<>> values;
    std::vector<std::uint32_t> priority;
    int get(std::string_view key) const;
    bool set(std::string_view key, int value);
    bool set_priority(std::string_view names);
    std::string priority_text() const;
    bool operator==(const Settings&) const = default;
};
struct Vital {
    bool known = false;
    std::uint32_t percent = 0;
    bool operator==(const Vital&) const = default;
};
struct Row {
    std::string name;
    std::uint32_t group = 0, class_id = 0, level = 0, flags = 0, spawn_id = 0, owner_id = 0;
    std::uint64_t incarnation = 0;
    bool pet = false, self = false;
    Vital health, mana, endurance;
    std::vector<Row> pets;
    bool operator==(const Row&) const = default;
};
// Unknown health never becomes a synthetic zero or satisfies a low-HP filter.
std::vector<Row> visible_rows(std::vector<Row> rows, const Settings& settings);

class Adapter {
public:
    void set_host(const PluginHostApi* host);
    void initialize();
    void shutdown();
    void peer(bool selected);
    void game_state(int state);
    void begin_zone();
    void pulse() {}
    void invalidate_pets() noexcept { pets_dirty_ = true; }
    bool command(std::string_view args);
private:
    struct RosterState {
        std::uint64_t revision = 0, owner_incarnation = 0;
        std::size_t count = 0;
    };
    bool observe_player(HailstonePlayer& player) const;
    void clear_roster();
    void load_settings();
    Settings editable_settings() const;
    void finish_management();
    bool commit(Settings next, std::optional<std::string_view> layout = {});
    bool select(const std::vector<Row>& rows, std::uint32_t, std::uint64_t, std::string_view intent,
                std::uint32_t pet_id, std::uint64_t pet_incarnation);
    void observe_pets(bool force);
    bool sample(RosterState&, std::vector<Row>&, bool refresh_pets = false);
    static int callback(void*, const HailstoneArgs*, HailstoneOut*) noexcept;
    static int flags_callback(void*, const HailstoneArgs*, HailstoneOut*) noexcept;
    static int stock_callback(void*, const HailstoneArgs*, HailstoneOut*) noexcept;
    int ui(const HailstoneArgs*, HailstoneOut*);
    int stock_action(const HailstoneArgs*, HailstoneOut*);
    const PluginHostApi* host_ = nullptr;
    Settings settings_, preferences_;
    std::filesystem::path file_;
    CharacterDirectory directory_cache_;
    std::string error_;
    std::string presentation_;
    std::int64_t presentation_revision_ = 0;
    struct ManagerReview {
        std::uint64_t revision = 0, owner_incarnation = 0;
        std::string action, name, token;
        bool operator==(const ManagerReview&) const = default;
    };
    std::optional<ManagerReview> manager_review_, stock_manager_review_;
    struct DisplayState {
        std::string error;
        std::uint64_t roster_revision;
        std::size_t raid_count;
        std::uint32_t local_group;
        bool available, in_zone, manager_supported, manage_supported, can_manage;
        Settings settings;
        std::optional<ManagerReview> manager_review;
        std::vector<Row> rows;
    };
    std::optional<DisplayState> display_;
    std::int64_t display_revision_ = 0;
    void retire_manager_reviews(const RosterState&, bool available);
    bool manager_request(const RosterState&, bool available, std::optional<std::uint64_t> revision,
                         std::string_view verb, std::string_view target, bool stock,
                         std::string_view review_token, std::string& error);
    struct ManagerMember {
        std::string name;
        bool self;
        std::uint32_t group, class_id, level, flags, spawn_id;
        std::uint64_t incarnation;
        bool operator==(const ManagerMember&) const = default;
    };
    RosterState roster_state_;
    bool roster_locked_ = false;
    std::vector<ManagerMember> roster_members_, members_scratch_;
    raid::Snapshot snapshot_;
    std::vector<Row> observed_, rows_scratch_;
    std::vector<std::size_t> order_;
    struct PetOwner {
        std::size_t index = 0;
        std::array<std::uint32_t, 4> ids{};
    };
    std::map<std::uint32_t, PetOwner> owners_;
    std::uint64_t last_pet_scan_ = 0;
    bool pets_dirty_ = true;
    std::array<std::uint32_t,13> group_counts_{};
    std::uint32_t local_group_ = 0;
    bool selected_ = false, in_zone_ = false, initialized_ = false, local_leader_ = false;
    bool stock_function_ = false, flags_function_ = false;
};
} // namespace bastion::raidbars
