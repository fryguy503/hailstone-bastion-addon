#pragma once

#include "hailstone_plugin.h"
#include "telegraphs_geometry.h"
#include "citadel_preferences.h"

#include <deque>
#include <map>
#include <memory>
#include <optional>

namespace bastion::telegraphs {
std::span<const Preference> preferences();

struct TerrainStamp {
    std::uint32_t collision_revision = 0;
    std::optional<std::array<float, 4>> bounds;
    std::optional<std::uint32_t> regional_revision;
    std::optional<MarkerPlacement> pose;
};

// Completed native queries from a warning at one exact pose. A null patch
// value records a complete planar certificate without allocating its payload.
struct TerrainBuildMemo {
    TerrainStamp stamp;
    std::map<std::array<std::uint32_t, 3>, FloorSample> floors;
    std::map<std::array<std::uint32_t, 10>, std::unique_ptr<SurfacePatchSample>> patches;
    std::size_t size() const { return floors.size() + patches.size(); }
};

// Main-thread SDK-only bridge. Frame availability comes exclusively from the
// live host callback/services; compiled support or settings alone never qualify.
class Adapter final : private WireSender {
public:
    void set_host(const PluginHostApi* host);
    void initialize();
    bool command(std::string_view arguments);
    void peer(bool selected); // Every new world announcement/login resets this context.
    void game_state(int state);
    void begin_zone();
    void pulse();
    void receive(const void* bytes, std::size_t size);
    void world_frame(const HailstoneWorldFrame* frame);
    void world_result(const HailstoneWorldReceipt* receipt);
    // A required warning can begin before the first world-frame result.
    // Keep the deadline check awake for *all* active markers.
    bool may_warn() const { return selected_ && in_zone_ && session_.active_count() != 0; }
private:
    struct Accepted {
        MarkerReceipt marker;
        std::uint64_t revision = 0;
        std::uint32_t vertex_count = 0;
        bool recorded = false, received = false;
    };
    struct PendingFrame {
        std::uint64_t host_frame = 0, session_frame = 0;
        std::uint32_t epoch = 0;
        std::vector<std::pair<std::uint64_t, Accepted>> batches;
    };
    struct Footprint {
        std::vector<HailstoneWorldVertex> vertices;
        MarkerReceipt receipt;
        TerrainStamp terrain;
    };
    struct FallbackWarning {
        RenderMarker marker;
        std::string_view reason;
        std::optional<float> distance;
        std::string_view direction;
    };
    bool services() const;
    bool clock(std::uint64_t& now);
    bool scene_context();
    void unavailable();
    bool send(const Bytes& bytes) override;
    std::uint64_t submit(const HailstoneWorldFrame&, std::uint64_t revision,
                         std::span<const HailstoneWorldVertex>);
#ifdef BASTION_SDK_DECALS
    bool submit_decal(const HailstoneWorldFrame&, const RenderMarker&, const MarkerPlacement&,
                      std::uint32_t now, GeometryQueries&, const GeometryOptions&, bool simplified);
#endif
    void draw(const HailstoneWorldFrame& host_frame, std::uint32_t now);
    void draw_local(const HailstoneWorldFrame&, std::uint32_t now, GeometryQueries&, GeometryBudget&,
                    std::size_t remaining_batches);
    GeometryOptions geometry_options() const;
    bool test(std::string_view arguments);
    static int ui_callback(void*, const HailstoneArgs*, HailstoneOut*) noexcept;
    int ui(const HailstoneArgs*, HailstoneOut*);
    void report(std::string_view text);

    const PluginHostApi* host_ = nullptr;
    Session session_;
    struct CharacterScene {
        std::uint32_t spawn = 0, zone = 0, instance = 0;
        bool operator==(const CharacterScene&) const = default;
    };
    std::optional<CharacterScene> character_scene_;
    bool selected_ = false, in_zone_ = false, available_ = false;
    std::uint32_t epoch_ = 0;
    std::optional<std::uint32_t> retired_zone_epoch_;
    std::optional<std::uint32_t> context_retired_epoch_;
    std::optional<std::uint64_t> last_clock_, last_frame_clock_;
    std::uint64_t last_host_frame_ = 0, next_tag_ = 0;
    GeometryOptions cached_options_;
    std::map<std::uint64_t, Footprint> footprints_; // Current marker incarnations and poses only.
    std::map<std::uint64_t, TerrainBuildMemo> terrain_builds_;
    std::map<std::uint64_t, TerrainBuildMemo> countdown_terrain_;
    std::vector<HailstoneWorldVertex> pulse_vertices_;
    // Main-thread draw scratch, bounded by kMaximumActive. Pending proofs
    // own their tags so the following draw can reuse this storage.
    RenderFrame render_frame_;
    std::vector<std::uint64_t> active_, active_clocks_;
    std::array<std::size_t, 2> fresh_actor_order_{};
    std::size_t reused_footprints_ = 0, deferred_warning_footprints_ = 0;
    std::map<std::uint64_t, FallbackWarning> fallbacks_;
    std::deque<PendingFrame> pending_; // Matches Session's eight issued-frame bound.
    Preferences preferences_{"telegraphs.cfg", preferences()};
    std::vector<RenderMarker> local_;
    std::uint64_t local_serial_ = 0;
    std::uint32_t local_submitted_ = 0;
    std::uint32_t local_player_ = 0, local_zone_ = 0;
    std::uint64_t local_owner_ = 0;
    std::string message_;
};
} // namespace bastion::telegraphs
