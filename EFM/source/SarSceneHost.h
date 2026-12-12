// GPL-3.0-or-later. Game-side scene inputs of the stored ground-map picture:
// terrain heights (the same globalLand ray NativeGroundSensor uses) and the
// units standing inside the patch (the same viObjectManager box search
// NativeAesaRadar uses), plus the map's own buildings and trees: with the
// scenery bits set, that search also asks the terrain for its scene objects
// (TerrainSceneObject) and its forest (ForestSceneObject). Runs only on the owned cockpit device clock. Every
// entry is gated on the exact DCS 2.9.33.31054 module bundle and fails closed.
// Read-only: nothing here changes a game object.
#pragma once
#include "GroundSensorHostProfile.h"
#include "NativeHostAccess.h"
#include "SarScene.h"
#include <Windows.h>
#include <atomic>
#include <functional>
#include <array>
#include <new>
#include <unordered_map>
#include <vector>

namespace SarSceneHost {
struct VecF { float n{}, u{}, e{}; };
struct VecD { double n{}, u{}, e{}; };
struct Box { VecF minimum{}, maximum{}; };
struct Scene {};
// Native owns/destroys the 64-byte by-value callback (inspected MSVC ABI).
using Query = std::function<int(Scene&)>;
static_assert(sizeof(Query) == 64 && sizeof(Box) == 24 && sizeof(VecD) == 24);
// Virtual slots shared with NativeGroundSensor / NativeAesaRadar.
inline constexpr unsigned land_ray_slot = 13, manager_box_slot = 20, scene_registered_slot = 6, registered_moving_slot = 7,
    scene_id_slot = 1, velocity_slot = 38;
inline constexpr std::size_t type_text_offset = 296;
// Reason codes: 0 ready, 1 modules not loaded, 2 unsupported game build,
// 3 export missing, 4 native fault (latched for the process).
struct Api {
    using Aircraft = void* (__cdecl*)();
    using Point = VecD* (__fastcall*)(void*, VecD*);
    using Type = const unsigned char* (__fastcall*)(const void*);
    using Dead = bool (__fastcall*)(const void*);
    using Flag = bool (__fastcall*)(const void*, int);
    using Position = const float* (__fastcall*)(void*);
    Aircraft aircraft{}; Point point{}; Type type{}; Dead dead{}; Flag flag{}; Position position{};
    void** manager{}; void** land{};
    // Map scenery (optional: units work without it). Exact vtable identities of
    // the two temporary object types the search hands out, and their accessors.
    using Matrix = std::array<double, 16>;
    using Pose = Matrix* (__fastcall*)(const void*, Matrix*);
    using Model = void* (__fastcall*)(const void*);
    void* building_table{}; void* tree_table{};
    Pose building_pose{}, tree_pose{}; Model building_model{}, tree_model{};
    std::atomic<bool> scenery{};
    std::atomic<bool> ready{};
    std::atomic<int> reason{1};
    static bool image(HMODULE module, AesaHostProfile::Image& out) noexcept {
        DWORD stamp{}, size{};
        if (!NativeHostAccess::image_identity(module, stamp, size)) return false;
        out = {stamp, size};
        return true;
    }
    void initialize() noexcept {
        if (ready.load(std::memory_order_acquire) || reason.load() >= 2) return;
        const auto common = GetModuleHandleW(L"CockpitBase.dll"), objects = GetModuleHandleW(L"edObjects.dll"),
            world = GetModuleHandleW(L"World.dll"), general = GetModuleHandleW(L"WorldGeneral.dll"),
            graphics = GetModuleHandleW(L"GraphicsVista.dll");
        if (!common || !objects || !world || !general || !graphics) return;
        GroundSensorHostProfile::Modules modules{};
        // Only the 2.9.33 bundle (last profile) is qualified for this path.
        if (!image(common, modules.scene.cockpit) || !image(objects, modules.scene.objects) || !image(world, modules.scene.world)
            || !image(general, modules.scene.general) || !image(graphics, modules.graphics)
            || GroundSensorHostProfile::select(modules) != &GroundSensorHostProfile::profiles.back()) { reason = 2; return; }
        aircraft = reinterpret_cast<Aircraft>(GetProcAddress(common, "?c_LA@cockpit@@YAPEAVIwoLA@@XZ"));
        point = reinterpret_cast<Point>(GetProcAddress(general, "?GetPoint@MovingObject@@UEAA?AVVec3d@osg@@XZ"));
        type = reinterpret_cast<Type>(GetProcAddress(general, "?Type@MovingObject@@QEBAAEBVwsType@@XZ"));
        dead = reinterpret_cast<Dead>(GetProcAddress(general, "?IsDead@MovingObject@@UEBA_NXZ"));
        flag = reinterpret_cast<Flag>(GetProcAddress(general, "?IsFlag@MovingObject@@QEBA?B_NH@Z"));
        position = reinterpret_cast<Position>(GetProcAddress(general, "?Position@MovingObject@@UEAAAEBV?$wPosition3@M@@XZ"));
        manager = reinterpret_cast<void**>(GetProcAddress(objects, "?instance@viObjectManager@@2PEAV1@EA"));
        land = reinterpret_cast<void**>(GetProcAddress(general, "?globalLand@@3PEAVwTerrain@@EA"));
        const bool ok = aircraft && point && type && dead && flag && position && manager && land;
        reason = ok ? 0 : 3;
        building_table = GetProcAddress(objects, "??_7TerrainSceneObject@@6B@");
        tree_table = GetProcAddress(objects, "??_7ForestSceneObject@@6B@");
        building_pose = reinterpret_cast<Pose>(GetProcAddress(objects, "?getObjectPosition@TerrainSceneObject@@UEBA?AVMatrixd@osg@@XZ"));
        tree_pose = reinterpret_cast<Pose>(GetProcAddress(objects, "?getObjectPosition@ForestSceneObject@@UEBA?AVMatrixd@osg@@XZ"));
        building_model = reinterpret_cast<Model>(GetProcAddress(objects, "?getObjectType@TerrainSceneObject@@UEBAPEAVIModel@model@@XZ"));
        tree_model = reinterpret_cast<Model>(GetProcAddress(objects, "?getObjectType@ForestSceneObject@@UEBAPEAVIModel@model@@XZ"));
        scenery.store(ok && building_table && tree_table && building_pose && tree_pose && building_model && tree_model,
            std::memory_order_release);
        ready.store(ok, std::memory_order_release);
    }
    void fault() noexcept { ready.store(false, std::memory_order_release); scenery.store(false, std::memory_order_release); reason = 4; }
    // Scenery alone failed: units and terrain heights stay available.
    void scenery_fault() noexcept { scenery.store(false, std::memory_order_release); }
};
inline Api api;
inline bool executable(const void* address) noexcept {
    MEMORY_BASIC_INFORMATION region{};
    if (!address || !VirtualQuery(address, &region, sizeof(region)) || region.State != MEM_COMMIT
        || (region.Protect & (PAGE_GUARD | PAGE_NOACCESS))) return false;
    return (region.Protect & (PAGE_EXECUTE | PAGE_EXECUTE_READ | PAGE_EXECUTE_READWRITE | PAGE_EXECUTE_WRITECOPY)) != 0;
}
template <class F> F method(void* object, std::size_t slot) noexcept {
    const auto function = NativeHostAccess::method<void*>(object, slot);
    return executable(function) ? reinterpret_cast<F>(function) : nullptr;
}
// Terrain height under (n, e) by a vertical ray. False when unavailable.
inline bool terrain_ray(void* land, bool (__fastcall* ray)(void*, const VecF&, const VecF&, float, VecF*), const VecF& from,
                        VecF& hit) noexcept {
    __try {
        const VecF down{0.f, -1.f, 0.f};
        return ray(land, from, down, 14000.f, &hit);
    } __except (NativeHostAccess::native_fault(GetExceptionCode())) {
        return false;
    }
}
inline bool terrain_height(double n, double e, float& height) noexcept {
    if (!api.ready.load(std::memory_order_acquire) || !std::isfinite(n) || !std::isfinite(e)) return false;
    using Ray = bool (__fastcall*)(void*, const VecF&, const VecF&, float, VecF*);
    void* land{};
    if (!NativeHostAccess::read(api.land, land) || !land) return false;
    const auto ray = method<Ray>(land, land_ray_slot);
    if (!ray) return false;
    const VecF from{static_cast<float>(n), 12000.f, static_cast<float>(e)};
    VecF hit{};
    if (!terrain_ray(land, ray, from, hit)) return false;
    // The ray is vertical: a hit far from the column means a different contract.
    if (!std::isfinite(hit.u) || hit.u < -1000 || hit.u > 12000 || std::abs(hit.n - from.n) > 50 || std::abs(hit.e - from.e) > 50) return false;
    height = hit.u;
    return true;
}
// The box search with the by-value callback passed the way the compiler does
// it (address of a caller-built temporary that the callee destroys), so the
// call can sit in a frame with a fault handler. A fault abandons the search.
using SearchRaw = int (__fastcall*)(void*, const Box*, unsigned, void*);
inline constexpr unsigned unit_classes = 32;
inline bool guarded_search(SearchRaw search, void* manager, const Box* box, void* callback, unsigned classes = unit_classes) noexcept {
    __try {
        (void)search(manager, box, classes, callback);
        return true;
    } __except (NativeHostAccess::native_fault(GetExceptionCode())) {
        return false;
    }
}
// Units inside the footprint of `plan` (not the ownship, not airborne ones).
// Box extents are per-category defaults: no per-model bounding box is read.
inline bool objects(const SarScene::Plan& plan, std::vector<SarScene::Object>& out) {
    out.clear();
    if (!api.ready.load(std::memory_order_acquire) || !plan.valid) return false;
    void* manager{};
    if (!NativeHostAccess::read(api.manager, manager) || !manager) return false;
    const auto search = method<SearchRaw>(manager, manager_box_slot);
    if (!search) return false;
    struct Context { const SarScene::Plan* plan; std::vector<SarScene::Object>* out; void* own; unsigned visits{}; };
    Context context{&plan, &out, NativeHostAccess::own_object(api.aircraft())};
    // Built in place and never destroyed here: the search destroys its argument.
    alignas(Query) unsigned char callback[sizeof(Query)];
    new (callback) Query([c = &context](Scene& scene) {
        constexpr unsigned maximum_visits = 512;
        if (++c->visits > maximum_visits || c->out->size() >= SarScene::maximum_objects) return 1;
        using Convert = void* (__fastcall*)(void*);
        const auto registered = method<Convert>(&scene, scene_registered_slot);
        void* object = registered ? registered(&scene) : nullptr;
        const auto convert = method<Convert>(object, registered_moving_slot);
        void* unit = convert ? convert(object) : nullptr;
        if (!unit || unit == c->own || api.dead(unit) || !api.flag(unit, 32)) return 0;
        const auto type = api.type(unit);
        if (!NativeHostAccess::readable(type, 4)) return 0;
        // wsType level 1: 1 air, 2 ground, 3 navy, 5 static.
        const unsigned category = type[0];
        if (category != 1 && category != 2 && category != 3 && category != 5) return 0;
        VecD point{};
        api.point(unit, &point);
        if (!std::isfinite(point.n) || !std::isfinite(point.u) || !std::isfinite(point.e)) return 0;
        const auto& p = *c->plan;
        const double dn = point.n - p.center_n, de = point.e - p.center_e;
        if (std::abs(dn * p.look_n + de * p.look_e) > p.footprint / 2 || std::abs(dn * p.right_n + de * p.right_e) > p.footprint / 2) return 0;
        float ground{};
        if (category == 1 && terrain_height(point.n, point.e, ground) && point.u - ground > 30) return 0; // Airborne.
        SarScene::Object o;
        using Identity = unsigned (__fastcall*)(void*);
        const auto identity = method<Identity>(&scene, scene_id_slot);
        o.id = identity ? identity(&scene) : 0;
        o.n = point.n; o.e = point.e; o.alt = point.u;
        const auto basis = api.position(unit);
        if (NativeHostAccess::readable(basis, 64) && std::isfinite(basis[0]) && std::isfinite(basis[2]))
            o.yaw = std::atan2(basis[2], basis[0]);
        using Velocity = const VecF* (__fastcall*)(const void*);
        const auto get_velocity = method<Velocity>(unit, velocity_slot);
        const auto velocity = get_velocity ? get_velocity(unit) : nullptr;
        if (velocity && NativeHostAccess::readable(velocity, sizeof(VecF)) && std::isfinite(velocity->n) && std::isfinite(velocity->e)) {
            o.vn = velocity->n; o.ve = velocity->e;
            o.moving = std::hypot(o.vn, o.ve) > 1;
        }
        o.category = static_cast<std::uint8_t>(category);
        switch (category) {
            case 1: o.length = 16; o.width = 12; o.height = 4.5f; break;
            case 3: o.length = 110; o.width = 16; o.height = 18; break;
            case 5: o.length = 12; o.width = 10; o.height = 6; o.kind = SarScene::structure; break;
            default: o.length = 7; o.width = 3; o.height = 2.6f; break;
        }
        // Model type text of the borrowed object (same field NativeAesaRadar reads).
        struct Text { union { const char* pointer; char local[16]; }; std::size_t size, capacity; };
        Text text{};
        if (NativeHostAccess::read(static_cast<const std::byte*>(unit) + type_text_offset, text) && text.size
            && text.size < o.type.size() && text.capacity >= text.size && text.capacity < 1048576) {
            const char* source = text.capacity > 15 ? text.pointer : text.local;
            if (text.capacity <= 15 || NativeHostAccess::readable(source, text.size + 1)) {
                bool printable = true;
                for (std::size_t i = 0; i < text.size; ++i) printable = printable && source[i] >= 32 && source[i] <= 126;
                if (printable) std::memcpy(o.type.data(), source, text.size);
            }
        }
        c->out->push_back(o);
        return 0;
    });
    const auto a = SarScene::offset(plan, -plan.footprint / 2, -plan.footprint / 2), b = SarScene::offset(plan, -plan.footprint / 2, plan.footprint / 2),
        c2 = SarScene::offset(plan, plan.footprint / 2, -plan.footprint / 2), d = SarScene::offset(plan, plan.footprint / 2, plan.footprint / 2);
    const Box box{{static_cast<float>(std::min({a.n, b.n, c2.n, d.n})), -1000.f, static_cast<float>(std::min({a.e, b.e, c2.e, d.e}))},
        {static_cast<float>(std::max({a.n, b.n, c2.n, d.n})), 12000.f, static_cast<float>(std::max({a.e, b.e, c2.e, d.e}))}};
    if (!guarded_search(search, manager, &box, callback)) { api.fault(); out.clear(); return false; }
    return true;
}

// ---- map scenery: buildings and trees ---------------------------------------
// Search classes (edObjects 2.9.33, manager slot 20): any of 0x1d000009 makes
// the search ask the terrain as well; 0x10000000 adds the forest. No unit class
// (32) here: units are gathered by objects() above.
inline constexpr unsigned building_classes = 0x1u | 0x40u | 0x1000000u | 0x4000000u | 0x8000000u, tree_class = 0x10000000u;
inline constexpr unsigned model_box_slot = 1; // model::IModel::getBoundingBox() const -> const Box&.
struct ModelBox { bool valid{}; std::array<float, 3> minimum{}, maximum{}; };
struct Scenery {
    std::vector<SarScene::Object> buildings;
    std::vector<SarScene::Tree> trees;
    bool buildings_full{}, trees_full{};
    unsigned visits{}, other{};                      // Callbacks; objects of neither type.
    std::unordered_map<void*, ModelBox> models;      // One box read per model, not per instance.
};
// Local box of a model (x forward, y up, z right; metres). The pointer comes
// from the game: every read is checked and the result must look like a box.
inline ModelBox model_box(void* model) noexcept {
    ModelBox result;
    using Get = const void* (__fastcall*)(const void*);
    const auto get = method<Get>(model, model_box_slot);
    if (!get) return result;
    std::array<float, 6> v{};
    if (!NativeHostAccess::read(get(model), v)) return result;
    for (int k = 0; k < 3; ++k) {
        const float lo = v[static_cast<std::size_t>(k)], hi = v[static_cast<std::size_t>(k + 3)];
        if (!std::isfinite(lo) || !std::isfinite(hi) || !(hi > lo) || std::abs(lo) > 3000 || std::abs(hi) > 3000) return result;
        result.minimum[static_cast<std::size_t>(k)] = lo; result.maximum[static_cast<std::size_t>(k)] = hi;
    }
    result.valid = true;
    return result;
}
// World placement from a model matrix (rows: forward, up, right, position;
// game axes x north, y up, z east).
struct Placement {
    bool valid{};
    double n{}, u{}, e{}, fn{1}, fe{}, rn{}, re{1}; // Position; unit forward / right, horizontal.
    double scale_forward{1}, scale_up{1}, scale_right{1};
};
inline Placement placement(const Api::Matrix& m) noexcept {
    Placement p;
    for (const double x : m) if (!std::isfinite(x)) return p;
    p.scale_forward = std::sqrt(m[0] * m[0] + m[1] * m[1] + m[2] * m[2]);
    p.scale_up = std::sqrt(m[4] * m[4] + m[5] * m[5] + m[6] * m[6]);
    p.scale_right = std::sqrt(m[8] * m[8] + m[9] * m[9] + m[10] * m[10]);
    for (const double scale : {p.scale_forward, p.scale_up, p.scale_right}) if (!(scale > 0.05) || !(scale < 20)) return p;
    p.n = m[12]; p.u = m[13]; p.e = m[14];
    if (std::abs(p.n) > 3e7 || std::abs(p.e) > 3e7 || p.u < -1000 || p.u > 12000) return p;
    // Horizontal heading of the model's forward axis; its right is 90 degrees clockwise.
    const double horizontal = std::hypot(m[0], m[2]);
    if (horizontal > 1e-6 * p.scale_forward) { p.fn = m[0] / horizontal; p.fe = m[2] / horizontal; }
    p.rn = -p.fe; p.re = p.fn;
    p.valid = true;
    return p;
}
// Pure: one map building from its placement and model box; false when it is
// not worth a box (flat decals, tiny props, absurd sizes).
inline bool building_from(const Placement& p, const ModelBox& box, SarScene::Object& out) noexcept {
    if (!p.valid || !box.valid) return false;
    const double length = (box.maximum[0] - box.minimum[0]) * p.scale_forward, width = (box.maximum[2] - box.minimum[2]) * p.scale_right;
    const double height = box.maximum[1] * p.scale_up;
    if (!(height >= 1.5) || !(length >= 1) || !(width >= 1) || length > 600 || width > 600 || height > 700) return false;
    const double forward = (box.maximum[0] + box.minimum[0]) / 2 * p.scale_forward, right = (box.maximum[2] + box.minimum[2]) / 2 * p.scale_right;
    out = {};
    out.n = p.n + forward * p.fn + right * p.rn; out.e = p.e + forward * p.fe + right * p.re; out.alt = p.u;
    out.yaw = static_cast<float>(std::atan2(p.fe, p.fn));
    out.length = static_cast<float>(length); out.width = static_cast<float>(width); out.height = static_cast<float>(height);
    out.kind = SarScene::structure; out.category = 5; out.measured = true;
    return true;
}
inline bool tree_from(const Placement& p, const ModelBox& box, SarScene::Tree& out) noexcept {
    if (!p.valid || !box.valid) return false;
    const double height = box.maximum[1] * p.scale_up;
    const double radius = std::max((box.maximum[0] - box.minimum[0]) * p.scale_forward, (box.maximum[2] - box.minimum[2]) * p.scale_right) / 2;
    if (!(height >= SarScene::minimum_tree_height_m) || !(radius > 0)) return false;
    out.n = p.n; out.e = p.e;
    out.height = static_cast<float>(std::min(height, SarScene::maximum_tree_height_m));
    out.radius = static_cast<float>(std::clamp(radius, SarScene::minimum_tree_radius_m, SarScene::maximum_tree_radius_m));
    return true;
}
// World cells (north / east aligned) covering the footprint, searched one at
// a time so no single game query is large.
inline constexpr int maximum_cells_per_side = 8;
inline constexpr double cell_side_m = 800;
struct Cells { int per_side{}; double n0{}, e0{}, side_n{}, side_e{}; };
inline Cells cells(const SarScene::Plan& plan) noexcept {
    Cells c;
    if (!plan.valid) return c;
    const double h = plan.footprint / 2;
    const auto a = SarScene::offset(plan, -h, -h), b = SarScene::offset(plan, -h, h), d = SarScene::offset(plan, h, -h), g = SarScene::offset(plan, h, h);
    const double n1 = std::max({a.n, b.n, d.n, g.n}), e1 = std::max({a.e, b.e, d.e, g.e});
    c.n0 = std::min({a.n, b.n, d.n, g.n}); c.e0 = std::min({a.e, b.e, d.e, g.e});
    c.per_side = std::clamp(static_cast<int>(std::ceil(std::max(n1 - c.n0, e1 - c.e0) / cell_side_m)), 1, maximum_cells_per_side);
    c.side_n = (n1 - c.n0) / c.per_side; c.side_e = (e1 - c.e0) / c.per_side;
    return c;
}
inline int cell_count(const SarScene::Plan& plan) noexcept {
    if (!plan.valid || plan.footprint > SarScene::scenery_footprint_m) return 0;
    const int n = cells(plan).per_side;
    return n * n;
}
inline bool wants_trees(const SarScene::Plan& plan) noexcept { return plan.valid && plan.footprint <= SarScene::tree_footprint_m; }
// Buildings and trees whose origin lies in cell `index` and inside the
// footprint, appended to `out`. False: the game query faulted (scenery is then
// off for the process; `out` keeps what earlier cells gave).
inline bool scenery_cell(const SarScene::Plan& plan, int index, Scenery& out) {
    if (!api.scenery.load(std::memory_order_acquire) || !api.ready.load(std::memory_order_acquire) || !plan.valid) return false;
    const Cells grid = cells(plan);
    if (index < 0 || index >= grid.per_side * grid.per_side) return false;
    void* manager{};
    if (!NativeHostAccess::read(api.manager, manager) || !manager) return false;
    const auto search = method<SearchRaw>(manager, manager_box_slot);
    if (!search) return false;
    const double n0 = grid.n0 + (index / grid.per_side) * grid.side_n, e0 = grid.e0 + (index % grid.per_side) * grid.side_e;
    struct Context { const SarScene::Plan* plan; Scenery* out; double n0, n1, e0, e1; bool trees; };
    Context context{&plan, &out, n0, n0 + grid.side_n, e0, e0 + grid.side_e, wants_trees(plan)};
    // Built in place and never destroyed here: the search destroys its argument.
    alignas(Query) unsigned char callback[sizeof(Query)];
    new (callback) Query([c = &context](Scene& scene) {
        try {
            auto& out = *c->out;
            constexpr unsigned maximum_visits = 2000000;
            if (++out.visits > maximum_visits || (out.buildings_full && (out.trees_full || !c->trees))) return 1;
            // The search hands out a live object: its table pointer is its type.
            void* const table = *reinterpret_cast<void* const*>(&scene);
            const bool tree = table == api.tree_table;
            if (!tree && table != api.building_table) { ++out.other; return 0; }
            if (tree ? (!c->trees || out.trees_full) : out.buildings_full) return 0;
            Api::Matrix matrix{};
            (tree ? api.tree_pose : api.building_pose)(&scene, &matrix);
            const Placement at = placement(matrix);
            // Each object belongs to the one cell that holds its origin.
            if (!at.valid || at.n < c->n0 || at.n >= c->n1 || at.e < c->e0 || at.e >= c->e1) return 0;
            const auto& p = *c->plan;
            const double dn = at.n - p.center_n, de = at.e - p.center_e;
            if (std::abs(dn * p.look_n + de * p.look_e) > p.footprint / 2 || std::abs(dn * p.right_n + de * p.right_e) > p.footprint / 2) return 0;
            void* model = (tree ? api.tree_model : api.building_model)(&scene);
            if (!model) return 0;
            auto found = out.models.find(model);
            if (found == out.models.end()) {
                if (out.models.size() >= 4096) return 0;
                found = out.models.emplace(model, model_box(model)).first;
            }
            if (tree) {
                SarScene::Tree t;
                if (!tree_from(at, found->second, t)) return 0;
                out.trees.push_back(t);
                out.trees_full = out.trees.size() >= SarScene::maximum_trees;
            } else {
                SarScene::Object o;
                if (!building_from(at, found->second, o)) return 0;
                using Identity = unsigned (__fastcall*)(void*);
                const auto identity = method<Identity>(&scene, scene_id_slot);
                o.id = identity ? identity(&scene) : 0;
                out.buildings.push_back(o);
                out.buildings_full = out.buildings.size() >= SarScene::maximum_buildings;
            }
            return 0;
        } catch (...) { return 1; } // Out of memory: stop; never unwind into the game.
    });
    const Box box{{static_cast<float>(context.n0), -1000.f, static_cast<float>(context.e0)},
        {static_cast<float>(context.n1), 12000.f, static_cast<float>(context.e1)}};
    if (!guarded_search(search, manager, &box, callback, building_classes | (context.trees ? tree_class : 0u))) { api.scenery_fault(); return false; }
    return true;
}
}
