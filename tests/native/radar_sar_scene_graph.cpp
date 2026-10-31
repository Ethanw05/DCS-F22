// GPL-3.0-or-later. Artificial address-space/schema tests, not DCS qualification.
#include "../../EFM/source/SarSceneGraph.h"
#include <algorithm>
#include <array>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <limits>
#include <memory>

namespace {
using SarSceneGraph::Address;
using SarSceneGraph::Status;
unsigned checks{}, failures{};
void check(bool value, const char* why) {
    ++checks;
    if (!value) { ++failures; std::printf("FAIL %s\n", why); }
}
constexpr Address base = 0x100000, graph_address = base + 0x100, nodes = base + 0x1000;
constexpr Address ortho = base + 0x2000, shadow_pass = base + 0x3000, main_pass = base + 0x5000;
constexpr Address module = base + 0x6000, descriptors = base + 0x7000;
constexpr Address persistent = base + 0x8000, transient = base + 0x9000;
constexpr Address owners = base + 0xa000, owner_table = base + 0xb000, permutation = base + 0xc000;
constexpr Address other_pass = base + 0xd000;
constexpr Address overlay_pass = base + 0xe000, copy_pass = base + 0xe400;
constexpr Address scene_module_base = 0x40000000, backend_module_base = 0x50000000;
constexpr Address graphics_module_base = 0x60000000;
constexpr std::array<float, 3> origin{1024, 0, 2048};
constexpr std::array<double, 3> antenna{1250, 500, 2300};

struct Memory {
    std::array<std::byte, 0x50000> bytes{};
    Address denied{};
    std::size_t denied_size{};
    mutable unsigned reads{};
    template<class T> void put(Address address, const T& value) {
        if (address < base || address - base > bytes.size() - sizeof(T)) std::abort();
        std::memcpy(bytes.data() + address - base, &value, sizeof(T));
    }
    template<class T> bool operator()(Address address, T& value) const noexcept {
        ++reads;
        if (address < base || sizeof(T) > bytes.size() || address - base > bytes.size() - sizeof(T)) return false;
        if (denied_size && address < denied + denied_size && denied < address + sizeof(T)) return false;
        std::memcpy(&value, bytes.data() + address - base, sizeof(T));
        return true;
    }
};
struct Fixture {
    Memory memory;
    Fixture() {
        memory.put(graph_address + 360, nodes);
        memory.put(graph_address + 368, nodes + 5*384);
        memory.put(graph_address + 1312, permutation);
        memory.put(graph_address + 1320, 5u);
        for (unsigned i = 0; i < 5; ++i) memory.put(permutation + i*4, i);
        pass(0, ortho, scene_module_base + 0x52580);
        pass(1, shadow_pass, scene_module_base + 0x526e0);
        pass(2, main_pass, scene_module_base + 0x52790);
        pass(3, overlay_pass, scene_module_base + 0x51938);
        pass(4, copy_pass, graphics_module_base + 0xd8290);
        memory.put(main_pass + 192, module);
        memory.put(ortho + 112, module);
        memory.put(shadow_pass + 136, module);
        memory.put(main_pass + 200, antenna);
        memory.put(shadow_pass + 4400, 3u);
        camera(ortho + 120);
        for (unsigned i = 0; i < 3; ++i) camera(shadow_pass + 144 + i*1416);
        memory.put(graph_address + 864, persistent);
        memory.put(graph_address + 872, persistent + 3*40);
        memory.put(graph_address + 480, transient);
        memory.put(graph_address + 488, transient + 2*40);
        for (unsigned i = 0; i < 5; ++i) resource(i);
        memory.put(ortho + 80, descriptors);
        memory.put(ortho + 96, descriptors + 256);
        memory.put(shadow_pass + 80, descriptors + 512);
        memory.put(main_pass + 176, descriptors + 768);
        memory.put(overlay_pass + 96, descriptors + 768);
        memory.put(copy_pass + 80, descriptors + 768);
        memory.put(copy_pass + 96, descriptors + 1024);
        // The actual radar destination is a heap-named intermediate, not mfd8.
        constexpr char intermediate[] = "mfdLdrBuffer_1024x1024";
        memory.put(base + 0xf000, intermediate);
        memory.put(owners + 3*256 + 80, base + 0xf000);
        memory.put(owners + 3*256 + 96, std::uint64_t{sizeof(intermediate) - 1});
        memory.put(owners + 3*256 + 104, std::uint64_t{31});
        memory.put(owners + 4*256, owner_table);
        memory.put(owner_table + 16, backend_module_base + 0x47c00);
        std::array<char, 16> name{};
        std::memcpy(name.data(), "mfd8", 4);
        memory.put(owners + 4*256 + 80, name);
        memory.put(owners + 4*256 + 96, std::uint64_t{4});
        memory.put(owners + 4*256 + 104, std::uint64_t{15});
    }
    void pass(unsigned index, Address address, Address table) {
        memory.put(nodes + index*384 + 8, address);
        memory.put(address, table);
        memory.put(address + 64, graph_address);
        memory.put(address + 56, index);
    }
    void extra_pass(Address table) {
        pass(5, other_pass, table);
        memory.put(graph_address + 368, nodes + 6*384);
        memory.put(graph_address + 1320, 6u);
        memory.put(permutation + 20, 5u);
    }
    void camera(Address context) {
        std::array<float, 16> identity{};
        for (unsigned i = 0; i < 4; ++i) identity[i*5] = 1;
        memory.put(context + 388, identity);
        memory.put(context + 452, identity);
        memory.put(context + 776, antenna);
        memory.put(context + 812, origin);
        memory.put(context + 1276, origin);
        memory.put(context + 920, 42u);
        memory.put(context + 928, 1234.5);
    }
    void resource(unsigned index) {
        const Address descriptor = descriptors + index*256;
        const bool external = index < 3;
        memory.put(descriptor + 56, static_cast<std::int16_t>(external ? index : index - 3));
        memory.put(descriptor + 80, static_cast<std::uint8_t>(external ? 2 : 0));
        memory.put((external ? persistent + index*40 : transient + (index - 3)*40) + 8, owners + index*256);
        if (external) {
            memory.put(main_pass + 128 + index*16, descriptor);
            memory.put(module + 24 + index*16, descriptor);
        }
    }
    Status inspect(SarSceneGraph::Frame& frame) const noexcept {
        return SarSceneGraph::inspect(memory, graph_address, scene_module_base, backend_module_base, graphics_module_base, frame);
    }
};
auto fixture() { return std::make_unique<Fixture>(); }

void valid_contract() {
    auto f = fixture();
    SarSceneGraph::Frame frame;
    check(f->inspect(frame) == Status::paired, "valid five-pass scene/output contract accepted");
    check(frame.graph == graph_address && frame.module == module && frame.shadow_count == 3,
        "graph and producer identities retained");
    check(frame.scene.world_origin == antenna && frame.scene.render_origin == origin
        && frame.scene.model_time_raw == 1234.5 && frame.scene.frame_sequence == 42,
        "camera and original native clock retained");
    for (unsigned i = 0; i < 5; ++i)
        check(frame.owners[i] == owners + i*256, "paired owner matches graph descriptor table");
    check(frame.pass_indices == std::array<unsigned, 5>{0, 1, 2, 3, 4}, "producer pass indices retained");
    check(f->memory.reads < 220, "valid fixture read workload bounded");
    const auto original_frame = frame.scene.frame_sequence;
    const auto original_time = frame.scene.model_time_raw;
    check(f->inspect(frame) == Status::paired && frame.scene.frame_sequence == original_frame
        && frame.scene.model_time_raw == original_time,
        "stateless repeated read preserves original frame/time; it does not establish freshness");
    f->memory.put(shadow_pass + 4400, 1u);
    check(f->inspect(frame) == Status::paired && frame.shadow_count == 1, "one declared cascade is supported");
    f->memory.put(permutation, 1u);
    f->memory.put(permutation + 4, 0u);
    check(f->inspect(frame) == Status::paired, "both scene producers may precede main in either order");
}
void maximum_graph() {
    auto f = fixture();
    SarSceneGraph::Frame frame;
    constexpr Address large_nodes = base + 0x10000;
    f->memory.put(graph_address + 360, large_nodes);
    f->memory.put(graph_address + 368, large_nodes + 512*384);
    f->memory.put(graph_address + 1320, 512u);
    f->memory.put(other_pass, scene_module_base + 0x11110);
    constexpr std::array<Address, 5> required{ortho, shadow_pass, main_pass, overlay_pass, copy_pass};
    for (unsigned i = 0; i < 512; ++i) {
        f->memory.put(large_nodes + i*384 + 8, i < required.size() ? required[i] : other_pass);
        f->memory.put(permutation + i*4, i);
    }
    check(f->inspect(frame) == Status::paired, "exact 512-node graph includes unrelated passes without losing producer identity");
    check(f->memory.reads < 4300, "maximum graph traversal has bounded reader work");
}
void graph_bounds_and_producers() {
    SarSceneGraph::Frame frame;
    auto f = fixture();
    f->memory.put(graph_address + 368, nodes);
    f->memory.put(graph_address + 1320, 0u);
    check(f->inspect(frame) != Status::paired, "empty graph is not fresh scene evidence");
    f = fixture();
    f->memory.put(graph_address + 368, nodes - 384);
    check(f->inspect(frame) == Status::malformed, "reversed node vector rejected");
    f->memory.put(graph_address + 368, nodes + 1);
    check(f->inspect(frame) == Status::malformed, "partial node rejected");
    f->memory.put(graph_address + 368, nodes + 513*384);
    const auto before = f->memory.reads;
    check(f->inspect(frame) == Status::malformed && f->memory.reads - before < 8,
        "oversized graph rejected before traversal");
    for (const auto address : {ortho, shadow_pass, main_pass}) {
        f = fixture();
        f->memory.put(address, scene_module_base + 0x11110);
        check(f->inspect(frame) != Status::paired, "missing required producer cannot pair");
    }
    f = fixture();
    // An alternate depth-only pass is deliberately not the paired Ortho type.
    f->memory.put(ortho, scene_module_base + 0x11110);
    check(f->inspect(frame) != Status::paired, "depth-only update cannot refresh retained radiance");
    for (const auto table : {scene_module_base + 0x52580, scene_module_base + 0x526e0, scene_module_base + 0x52790}) {
        f = fixture();
        f->pass(5, other_pass, table);
        f->memory.put(graph_address + 368, nodes + 6*384);
        f->memory.put(graph_address + 1320, 6u);
        f->memory.put(permutation + 20, 5u);
        check(f->inspect(frame) == Status::ambiguous, "multiple producers of a required type are ambiguous");
    }
}
void graph_identity_and_order() {
    SarSceneGraph::Frame frame;
    for (const auto address : {ortho, shadow_pass, main_pass}) {
        auto f = fixture();
        f->memory.put(address + 64, graph_address + 8);
        check(f->inspect(frame) != Status::paired, "pass cannot claim a different graph");
        f = fixture();
        f->memory.put(address + 56, 512u);
        check(f->inspect(frame) != Status::paired, "pass index must belong to its graph node");
    }
    auto f = fixture();
    f->memory.put(graph_address + 1320, 2u);
    check(f->inspect(frame) != Status::paired, "incomplete execution permutation rejected");
    f = fixture();
    f->memory.put(permutation + 4, 0u);
    check(f->inspect(frame) != Status::paired, "duplicate execution-order entry rejected");
    f = fixture();
    f->memory.put(permutation + 8, 5u);
    check(f->inspect(frame) != Status::paired, "out-of-bounds execution entry rejected");
    f = fixture();
    f->memory.put(permutation, 2u);
    f->memory.put(permutation + 8, 0u);
    check(f->inspect(frame) != Status::paired, "main cannot precede matching scene producer");
}
void output_chain_identity() {
    SarSceneGraph::Frame frame;
    for (const auto pass : {overlay_pass, copy_pass}) {
        auto f = fixture();
        f->memory.put(pass, scene_module_base + 0x11110);
        check(f->inspect(frame) == Status::incomplete, "missing overlay or copy cannot establish final mfd8 chain");
        f = fixture();
        f->memory.put(pass + 64, graph_address + 8);
        check(f->inspect(frame) == Status::malformed, "matched output-chain pass must own the same graph");
        f = fixture();
        f->memory.put(pass + 56, 512u);
        check(f->inspect(frame) == Status::malformed, "matched output-chain pass must own its exact node index");
    }
    auto f = fixture();
    f->memory.put(overlay_pass + 96, descriptors);
    check(f->inspect(frame) == Status::incomplete, "overlay on another descriptor cannot complete radar chain");
    f = fixture();
    f->memory.put(copy_pass + 80, descriptors);
    check(f->inspect(frame) == Status::incomplete, "copy from another descriptor cannot complete radar chain");
    f = fixture();
    f->memory.put(copy_pass + 96, Address{});
    check(f->inspect(frame) != Status::paired, "unresolved final destination rejected");
    f = fixture();
    f->memory.put(copy_pass + 96, descriptors + 768);
    check(f->inspect(frame) == Status::malformed, "final copy destination cannot alias radar intermediate");
    f = fixture();
    f->memory.put(transient + 48, owners);
    check(f->inspect(frame) == Status::malformed, "final output owner cannot alias raw scene input");
    f = fixture();
    check(SarSceneGraph::inspect(f->memory, graph_address, scene_module_base, backend_module_base,
        graphics_module_base + 8, frame) == Status::incomplete, "wrong GraphicsCore copy-pass profile rejected");
}
void output_chain_ambiguity() {
    SarSceneGraph::Frame frame;
    auto f = fixture();
    f->extra_pass(scene_module_base + 0x51938);
    f->memory.put(other_pass + 96, descriptors + 768);
    check(f->inspect(frame) == Status::ambiguous, "duplicate overlay on shared intermediate rejected");
    f = fixture();
    f->extra_pass(graphics_module_base + 0xd8290);
    f->memory.put(other_pass + 80, descriptors + 768);
    f->memory.put(other_pass + 96, descriptors);
    check(f->inspect(frame) == Status::ambiguous, "duplicate copy of shared intermediate rejected even to another target");
    f = fixture();
    f->extra_pass(graphics_module_base + 0xd8290);
    f->memory.put(other_pass + 80, descriptors);
    f->memory.put(other_pass + 96, descriptors + 1024);
    check(f->inspect(frame) == Status::ambiguous, "other source cannot add a competing final mfd8 writer");
    f = fixture();
    f->extra_pass(graphics_module_base + 0xd8290);
    f->memory.put(other_pass + 80, descriptors);
    f->memory.put(other_pass + 96, descriptors + 256);
    check(f->inspect(frame) == Status::paired, "unrelated main-view copy to another target is ignored");
    f = fixture();
    f->extra_pass(scene_module_base + 0x51938);
    f->memory.put(other_pass + 96, descriptors);
    check(f->inspect(frame) == Status::paired, "unrelated overlay on another descriptor is ignored");
}
void output_chain_adjacency() {
    SarSceneGraph::Frame frame;
    auto f = fixture();
    f->memory.put(permutation + 12, 4u);
    f->memory.put(permutation + 16, 3u);
    check(f->inspect(frame) == Status::malformed, "copy cannot execute before overlay");
    f = fixture();
    f->extra_pass(scene_module_base + 0x11110);
    f->memory.put(permutation + 12, 5u);
    f->memory.put(permutation + 16, 3u);
    f->memory.put(permutation + 20, 4u);
    check(f->inspect(frame) == Status::malformed, "unqualified intermediate writer between main and overlay rejected");
    f = fixture();
    f->extra_pass(scene_module_base + 0x11110);
    f->memory.put(permutation + 16, 5u);
    f->memory.put(permutation + 20, 4u);
    check(f->inspect(frame) == Status::malformed, "optional effect between overlay and copy remains unavailable");
}
void partial_reads() {
    SarSceneGraph::Frame frame;
    constexpr std::array<Address, 18> required{
        graph_address + 360, nodes + 8, ortho, ortho + 64, main_pass + 192,
        ortho + 120 + 388, ortho + 120 + 452, ortho + 120 + 812,
        shadow_pass + 144 + 928, main_pass + 128, descriptors + 56,
        persistent + 8, owner_table + 16, owners + 4*256 + 80, graph_address + 1312,
        overlay_pass + 96, copy_pass + 80, copy_pass + 96};
    for (const auto address : required) {
        auto f = fixture();
        f->memory.denied = address + 1;
        f->memory.denied_size = 1;
        check(f->inspect(frame) != Status::paired, "partial reader failure withdraws paired authority");
    }
}
void metadata_validation() {
    SarSceneGraph::Frame frame;
    for (const auto field : {main_pass + 192, ortho + 112, shadow_pass + 136}) {
        auto f = fixture();
        f->memory.put(field, module + 8);
        check(f->inspect(frame) == Status::metadata_mismatch, "all three passes require same producer module");
    }
    auto f = fixture();
    auto different_antenna = antenna;
    different_antenna[0] += 1;
    f->memory.put(main_pass + 200, different_antenna);
    check(f->inspect(frame) == Status::metadata_mismatch, "main antenna must match scene original world origin");
    for (unsigned i = 0; i < 3; ++i) {
        const auto camera = shadow_pass + 144 + i*1416;
        f = fixture();
        f->memory.put(camera + 920, 43u);
        check(f->inspect(frame) == Status::metadata_mismatch, "each cascade must match scene frame sequence");
        f = fixture();
        f->memory.put(camera + 928, 1234.6);
        check(f->inspect(frame) == Status::metadata_mismatch, "each cascade must match original native clock");
        f = fixture();
        auto changed = origin;
        changed[2] += 1;
        f->memory.put(camera + 812, changed);
        f->memory.put(camera + 1276, changed);
        check(f->inspect(frame) == Status::metadata_mismatch, "each cascade must match scene render origin");
    }
    for (unsigned count : {0u, 4u, std::numeric_limits<unsigned>::max()}) {
        f = fixture();
        f->memory.put(shadow_pass + 4400, count);
        check(f->inspect(frame) == Status::metadata_mismatch, "cascade count bounded before reads");
    }
}
void camera_validation() {
    SarSceneGraph::Frame frame;
    const auto context = ortho + 120;
    for (const auto field : {context + 388, context + 452, context + 812}) {
        auto f = fixture();
        f->memory.put(field, std::numeric_limits<float>::quiet_NaN());
        check(f->inspect(frame) == Status::metadata_mismatch, "nonfinite native camera fields rejected");
    }
    for (const auto time : {-1., std::numeric_limits<double>::infinity(), std::numeric_limits<double>::quiet_NaN()}) {
        auto f = fixture();
        f->memory.put(context + 928, time);
        check(f->inspect(frame) == Status::metadata_mismatch, "invalid native observation clock rejected");
    }
    auto f = fixture();
    f->memory.put(context + 776, std::numeric_limits<double>::infinity());
    check(f->inspect(frame) == Status::metadata_mismatch, "nonfinite world origin rejected");
    f = fixture();
    f->memory.put(context + 388, std::array<float, 16>{});
    check(f->inspect(frame) == Status::metadata_mismatch, "finite singular view/projection rejected");
    f = fixture();
    f->memory.put(context + 452, 2.f);
    check(f->inspect(frame) == Status::metadata_mismatch, "inverse must invert this projection");
    f = fixture();
    auto changed = origin;
    changed[0] += 1;
    f->memory.put(context + 1276, changed);
    check(f->inspect(frame) == Status::metadata_mismatch, "context and embedded frame origins must agree");
    f = fixture();
    std::array<float, 16> projection{}, inverse{};
    projection[0] = 2; projection[5] = 4; projection[10] = 8; projection[15] = 1;
    projection[12] = 1024; projection[13] = -2048; projection[14] = 4096;
    inverse[0] = .5f; inverse[5] = .25f; inverse[10] = .125f; inverse[15] = 1;
    inverse[12] = -512; inverse[13] = 512; inverse[14] = -512;
    f->memory.put(context + 388, projection);
    f->memory.put(context + 452, inverse);
    check(f->inspect(frame) == Status::paired, "scaled translated row-vector inverse is accepted");
}
void resource_identity() {
    SarSceneGraph::Frame frame;
    for (unsigned i = 0; i < 3; ++i) {
        auto f = fixture();
        f->memory.put(module + 24 + i*16, descriptors + ((i + 1) % 3)*256);
        check(f->inspect(frame) == Status::resource_mismatch, "main input must equal producer module descriptor");
        f = fixture();
        f->memory.put(descriptors + i*256 + 80, std::uint8_t{0});
        check(f->inspect(frame) == Status::resource_mismatch, "native persistent input flag required");
        f = fixture();
        f->memory.put(descriptors + i*256 + 56, std::int16_t{-1});
        check(f->inspect(frame) == Status::resource_mismatch, "invalid descriptor index rejected");
    }
    for (const auto field : {ortho + 80, ortho + 96, shadow_pass + 80}) {
        auto f = fixture();
        f->memory.put(field, descriptors + 768);
        check(f->inspect(frame) == Status::resource_mismatch, "producer must write corresponding main input descriptor");
    }
    auto f = fixture();
    f->memory.put(persistent + 8, owners + 256);
    check(f->inspect(frame) == Status::malformed, "radiance and depth cannot alias native owner");
    f = fixture();
    f->memory.put(transient + 8, owners);
    check(f->inspect(frame) == Status::malformed, "output cannot alias scene input");
}
void resource_bounds_and_output() {
    SarSceneGraph::Frame frame;
    auto f = fixture();
    f->memory.put(graph_address + 872, persistent + 3*40 - 1);
    check(f->inspect(frame) == Status::resource_mismatch, "partial resource-table record rejected");
    f->memory.put(graph_address + 872, persistent - 40);
    check(f->inspect(frame) == Status::resource_mismatch, "reversed resource table rejected");
    f->memory.put(graph_address + 872, persistent + 4097*40);
    check(f->inspect(frame) == Status::resource_mismatch, "resource table capacity enforced");
    f = fixture();
    f->memory.put(descriptors + 56, std::int16_t{3});
    check(f->inspect(frame) == Status::resource_mismatch, "resource index at end rejected");
    f = fixture();
    f->memory.put(persistent + 8, Address{});
    check(f->inspect(frame) == Status::resource_mismatch, "missing native texture owner rejected");
    f = fixture();
    f->memory.put(owner_table + 16, backend_module_base + 0x47c08);
    check(f->inspect(frame) == Status::wrong_output, "output owner must match qualified native texture method");
    f = fixture();
    std::array<char, 16> name{};
    std::memcpy(name.data(), "mfd7", 4);
    f->memory.put(owners + 4*256 + 80, name);
    check(f->inspect(frame) == Status::wrong_output, "other cockpit output is not owned mfd8");
    f = fixture();
    f->memory.put(owners + 4*256 + 96, std::uint64_t{5});
    check(f->inspect(frame) == Status::wrong_output, "mfd8 prefix does not establish exact output name");
    f = fixture();
    f->memory.put(owners + 4*256 + 104, std::uint64_t{31});
    check(f->inspect(frame) == Status::wrong_output, "heap string cannot masquerade as inline texture name");
}
}
int main() {
    valid_contract(); maximum_graph(); graph_bounds_and_producers(); graph_identity_and_order(); partial_reads();
    output_chain_identity(); output_chain_ambiguity(); output_chain_adjacency();
    metadata_validation(); camera_validation(); resource_identity(); resource_bounds_and_output();
    std::printf("SAR scene-graph schema checks=%u failures=%u (artificial reader; no DCS qualification)\n", checks, failures);
    return failures ? 1 : 0;
}
