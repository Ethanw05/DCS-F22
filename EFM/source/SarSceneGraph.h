// GPL-3.0-or-later. Read-only DCS 2.9.31.29434 render-graph adapter.
// Caller must qualify module profiles and the end-of-frame ownership phase.
// No pointer returned here may outlive that phase without separate ownership.
#pragma once
#include <array>
#include <cmath>
#include <cstdint>
#include <cstring>

namespace SarSceneGraph {
using Address = std::uintptr_t;
enum class Status : unsigned {
    absent, incomplete, paired, malformed, ambiguous, wrong_output, metadata_mismatch, resource_mismatch
};
struct Camera {
    std::array<float, 16> projection{}, inverse{}; // Row-vector world-to-clip and inverse.
    std::array<float, 3> render_origin{};
    std::array<double, 3> world_origin{};
    std::uint32_t frame_sequence{};
    double model_time_raw{}; // Original native GetModelTimeRaw domain.
};
struct Frame {
    Address graph{}, module{};
    std::array<Address, 5> owners{}; // Radiance, depth, shadow, intermediate, final mfd8.
    std::array<Address, 3> descriptors{};
    std::array<unsigned, 5> pass_indices{}; // Ortho, shadow, main, overlay, copy.
    Camera scene{};
    std::array<Camera, 3> shadows{};
    unsigned shadow_count{};
    std::array<double, 3> antenna{};
};
struct Passes { Address ortho{}, shadow{}, main{}, overlay{}, copy{}; };

inline bool inverse_pair(const Camera& value) noexcept {
    for (unsigned row = 0; row < 4; ++row) {
        for (unsigned column = 0; column < 4; ++column) {
            double sum = 0, scale = 0;
            for (unsigned k = 0; k < 4; ++k) {
                const double term = static_cast<double>(value.projection[row * 4 + k]) * value.inverse[k * 4 + column];
                sum += term;
                scale += std::abs(term);
            }
            // Float host matrices may contain large translated coordinates.
            // This is a structural inverse check, not SAR position accuracy.
            if (std::abs(sum - (row == column ? 1.0 : 0.0)) > .02 + 1e-6 * scale) return false;
        }
    }
    return true;
}

template<class Reader>
bool nodes(const Reader& read, Address graph, Address& begin, Address& end) noexcept {
    return read(graph + 360, begin) && read(graph + 368, end) && end >= begin
        && (end - begin) % 384 == 0 && end - begin <= 512 * 384;
}
template<class Reader>
bool pass_identity(const Reader& read, Address graph, Address pass, unsigned expected_index) noexcept {
    Address parent{};
    unsigned index{};
    return read(pass + 64, parent) && parent == graph && read(pass + 56, index) && index == expected_index;
}

template<class Reader>
Status add_pass(const Reader& read, Address graph, Address scene_base, Address pass,
    unsigned expected_index, Passes& out) noexcept {
    Address table{};
    if (!read(pass, table)) return Status::malformed;
    Address* destination{};
    if (table == scene_base + 0x52580) destination = &out.ortho;
    if (table == scene_base + 0x526e0) destination = &out.shadow;
    if (table == scene_base + 0x52790) destination = &out.main;
    if (!destination) return Status::absent;
    if (*destination) return Status::ambiguous;
    if (!pass_identity(read, graph, pass, expected_index)) return Status::malformed;
    *destination = pass;
    return Status::paired;
}

// Native radar first writes the shared LDR intermediate. Follow only overlay
// and resolve-copy passes using that exact descriptor; other view copies are
// unrelated. Names alone cannot associate a shared intermediate with mfd8.
template<class Reader>
Status add_chain_pass(const Reader& read, Address graph, Address scene_base, Address graphics_base,
    Address intermediate, Address pass, unsigned expected_index, Passes& out) noexcept {
    Address table{}, source{};
    if (!read(pass, table)) return Status::malformed;
    Address* destination{};
    unsigned source_offset{};
    if (table == scene_base + 0x51938) { destination = &out.overlay; source_offset = 96; }
    else if (table == graphics_base + 0xd8290) { destination = &out.copy; source_offset = 80; }
    if (!destination) return Status::absent;
    if (!read(pass + source_offset, source)) return Status::malformed;
    if (source != intermediate) return Status::absent;
    if (*destination) return Status::ambiguous;
    if (!pass_identity(read, graph, pass, expected_index)) return Status::malformed;
    *destination = pass;
    return Status::paired;
}

template<class Reader>
Status final_writer(const Reader& read, Address graph, Address graphics_base, const Passes& p) noexcept {
    Address begin{}, end{}, destination{};
    if (!nodes(read, graph, begin, end) || !read(p.copy + 96, destination) || !destination)
        return Status::malformed;
    for (Address node = begin; node < end; node += 384) {
        Address pass{}, table{}, target{};
        if (!read(node + 8, pass) || !read(pass, table)) return Status::malformed;
        if (pass == p.copy || table != graphics_base + 0xd8290) continue;
        if (!read(pass + 96, target)) return Status::malformed;
        if (target == destination) return Status::ambiguous;
    }
    return Status::paired;
}

template<class Reader>
Status output_chain(const Reader& read, Address graph, Address scene_base, Address graphics_base,
    Passes& out) noexcept {
    Address begin{}, end{}, intermediate{};
    if (!nodes(read, graph, begin, end) || !read(out.main + 176, intermediate) || !intermediate)
        return Status::malformed;
    for (Address node = begin; node < end; node += 384) {
        Address pass{};
        if (!read(node + 8, pass)) return Status::malformed;
        const auto result = add_chain_pass(read, graph, scene_base, graphics_base, intermediate, pass,
            static_cast<unsigned>((node - begin) / 384), out);
        if (result != Status::absent && result != Status::paired) return result;
    }
    if (!out.overlay || !out.copy) return Status::incomplete;
    return final_writer(read, graph, graphics_base, out);
}
template<class Reader>
Status passes(const Reader& read, Address graph, Address scene_base, Passes& out) noexcept {
    Address begin{}, end{};
    if (!nodes(read, graph, begin, end)) return Status::malformed;
    for (Address node = begin; node < end; node += 384) {
        Address pass{};
        if (!read(node + 8, pass)) return Status::malformed;
        const auto result = add_pass(read, graph, scene_base, pass, static_cast<unsigned>((node - begin) / 384), out);
        if (result != Status::absent && result != Status::paired) return result;
    }
    return out.ortho && out.shadow && out.main ? Status::paired : Status::incomplete;
}

template<class Values> bool finite(const Values& values) noexcept {
    for (auto v : values) if (!std::isfinite(v)) return false;
    return true;
}

template<class Reader>
bool camera(const Reader& read, Address context, Camera& out) noexcept {
    if (!read(context + 388, out.projection) || !read(context + 452, out.inverse)
        || !read(context + 776, out.world_origin) || !read(context + 812, out.render_origin)
        || !read(context + 920, out.frame_sequence) || !read(context + 928, out.model_time_raw)) return false;
    if (!finite(out.projection) || !finite(out.inverse) || !finite(out.world_origin) || !finite(out.render_origin)) return false;
    std::array<float, 3> frame_origin{};
    return std::isfinite(out.model_time_raw) && out.model_time_raw >= 0
        && read(context + 1276, frame_origin) && frame_origin == out.render_origin && inverse_pair(out);
}

// Reproduce only the side-effect-free lookup portion of SceneRenderer!0x10B70.
// Calling that function would also perform first-use clears and mutate the graph.
template<class Reader>
bool texture(const Reader& read, Address graph, Address descriptor, Address& owner) noexcept {
    std::int16_t index{};
    std::uint8_t flags{};
    Address begin{}, end{};
    if (!descriptor || !read(descriptor + 56, index) || index < 0
        || !read(descriptor + 80, flags)) return false;
    const unsigned offset = flags & 2 ? 864 : 480;
    if (!read(graph + offset, begin) || !read(graph + offset + 8, end)
        || end < begin || (end - begin) % 40 || end - begin > 4096 * 40) return false;
    const auto position = 40 * static_cast<unsigned>(index);
    return position < end - begin && read(begin + position + 8, owner) && owner;
}

template<class Reader>
bool resources(const Reader& read, const Passes& p, Frame& frame) noexcept {
    constexpr std::array<unsigned, 3> input_offsets{120, 136, 152};
    for (unsigned i = 0; i < 3; ++i) {
        Address descriptor{}, module_descriptor{};
        std::uint8_t flags{};
        if (!read(p.main + input_offsets[i] + 8, descriptor)
            || !read(frame.module + 16 + i * 16 + 8, module_descriptor)
            || descriptor != module_descriptor || !read(descriptor + 80, flags) || !(flags & 2)) return false;
        frame.descriptors[i] = descriptor;
        if (!texture(read, frame.graph, descriptor, frame.owners[i])) return false;
    }
    Address color{}, depth{}, shadow{}, output{};
    if (!read(p.ortho + 80, color) || !read(p.ortho + 96, depth)
        || !read(p.shadow + 80, shadow) || !read(p.main + 176, output)) return false;
    if (color != frame.descriptors[0] || depth != frame.descriptors[1]
        || shadow != frame.descriptors[2]) return false;
    return texture(read, frame.graph, output, frame.owners[3]);
}

template<class Reader>
bool same_module(const Reader& read, const Passes& p, Frame& frame) noexcept {
    Address ortho_module{}, shadow_module{};
    return read(p.main + 192, frame.module) && read(p.ortho + 112, ortho_module)
        && read(p.shadow + 136, shadow_module) && frame.module
        && frame.module == ortho_module && frame.module == shadow_module;
}
inline bool same_frame(const Camera& a, const Camera& b) noexcept {
    return a.frame_sequence == b.frame_sequence && a.model_time_raw == b.model_time_raw && a.render_origin == b.render_origin;
}
template<class Reader>
bool metadata(const Reader& read, const Passes& p, Frame& frame) noexcept {
    if (!same_module(read, p, frame)) return false;
    if (!camera(read, p.ortho + 120, frame.scene) || !read(p.main + 200, frame.antenna)
        || frame.antenna != frame.scene.world_origin) return false;
    if (!read(p.shadow + 4400, frame.shadow_count) || frame.shadow_count < 1 || frame.shadow_count > 3) return false;
    for (unsigned i = 0; i < frame.shadow_count; ++i) {
        if (!camera(read, p.shadow + 144 + i * 1416, frame.shadows[i])) return false;
        if (!same_frame(frame.shadows[i], frame.scene)) return false;
    }
    return read(p.ortho + 56, frame.pass_indices[0]) && read(p.shadow + 56, frame.pass_indices[1])
        && read(p.main + 56, frame.pass_indices[2]);
}

template<class Reader>
bool final_resource(const Reader& read, const Passes& p, Frame& frame) noexcept {
    Address descriptor{};
    return read(p.copy + 96, descriptor) && texture(read, frame.graph, descriptor, frame.owners[4])
        && read(p.overlay + 56, frame.pass_indices[3]) && read(p.copy + 56, frame.pass_indices[4]);
}

inline bool ordered_chain(const std::array<unsigned, 5>& positions, unsigned count) noexcept {
    // Initial qualified path is adjacent Main -> Overlay -> Copy. Reject
    // optional effects/intervening writers to the shared LDR intermediate.
    return positions[4] < count && positions[0] < positions[2] && positions[1] < positions[2]
        && positions[3] == positions[2] + 1 && positions[4] == positions[3] + 1;
}

template<class Reader>
bool order(const Reader& read, const Frame& frame) noexcept {
    Address begin{}, end{}, indices{};
    unsigned count{};
    if (!nodes(read, frame.graph, begin, end)) return false;
    if (!read(frame.graph + 1312, indices) || !read(frame.graph + 1320, count)
        || !count || count != (end - begin) / 384) return false;
    std::array<bool, 512> seen{};
    std::array<unsigned, 5> positions{512, 512, 512, 512, 512};
    for (unsigned i = 0; i < count; ++i) {
        unsigned index{};
        if (!read(indices + 4 * i, index) || index >= count || seen[index]) return false;
        seen[index] = true;
        for (unsigned p = 0; p < positions.size(); ++p) if (index == frame.pass_indices[p]) positions[p] = i;
    }
    return ordered_chain(positions, count);
}

template<class Reader>
bool output(const Reader& read, Address owner, Address backend_base) noexcept {
    Address table{}, resource_getter{};
    std::array<char, 16> name{};
    std::uint64_t length{}, capacity{};
    if (!read(owner, table) || !read(table + 16, resource_getter)
        || resource_getter != backend_base + 0x47c00) return false;
    return read(owner + 80, name) && read(owner + 96, length) && read(owner + 104, capacity)
        && length == 4 && capacity == 15 && std::memcmp(name.data(), "mfd8", 4) == 0;
}

template<class Reader>
Status inspect(const Reader& read, Address graph, Address scene_base, Address backend_base, Address graphics_base,
    Frame& frame) noexcept {
    frame = {};
    frame.graph = graph;
    Passes p;
    const auto found = passes(read, graph, scene_base, p);
    if (found != Status::paired) return found;
    if (!metadata(read, p, frame)) return Status::metadata_mismatch;
    if (!resources(read, p, frame)) return Status::resource_mismatch;
    const auto linked = output_chain(read, graph, scene_base, graphics_base, p);
    if (linked != Status::paired) return linked;
    if (!final_resource(read, p, frame)) return Status::resource_mismatch;
    if (!order(read, frame)) return Status::malformed;
    for (unsigned i = 0; i < frame.owners.size(); ++i) {
        for (unsigned j = 0; j < i; ++j) if (frame.owners[i] == frame.owners[j]) return Status::malformed;
    }
    return output(read, frame.owners[4], backend_base) ? Status::paired : Status::wrong_output;
}
}
