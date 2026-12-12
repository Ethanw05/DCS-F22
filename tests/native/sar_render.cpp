// Stored ground-map picture: renders a scene dumped by
// tools/sar_proto/dump_scene.py with the native builder, for side-by-side
// comparison with the Python prototype. Not a test; prints per-stage times.
//   f22_sar_render <scene dir> <out.pgm> [seed] [repeats]
// Scene dir: header.txt ("key value" lines), height.f32, intensity.f32,
// cls.u8 (row-major, little endian), objects.txt (one unit per line).
#include "SarImageBuilder.h"
#include <chrono>
#include <fstream>
#include <iostream>
#include <sstream>
#include <string>

namespace {
template <class T> bool read_raw(const std::string& path, std::vector<T>& data, std::size_t count) {
    std::ifstream file(path, std::ios::binary);
    data.resize(count);
    return file && file.read(reinterpret_cast<char*>(data.data()), static_cast<std::streamsize>(count * sizeof(T))) && file.gcount() == static_cast<std::streamsize>(count * sizeof(T));
}
bool write_pgm(const std::string& path, const std::vector<std::uint8_t>& pixels, int size, int scale) {
    std::ofstream file(path, std::ios::binary);
    file << "P5\n" << size << ' ' << size << "\n255\n";
    for (const auto p : pixels) file.put(static_cast<char>(p * scale));
    return static_cast<bool>(file);
}
}

int main(int argc, char** argv) {
    if (argc < 3) { std::cout << "usage: f22_sar_render <scene dir> <out.pgm> [seed] [repeats]\n"; return 2; }
    const std::string dir = argv[1], target = argv[2];
    SarScene::SarSceneData scene;
    SarImageBuilder::SarBuildOptions options;
    options.seed = argc > 3 ? static_cast<std::uint32_t>(std::stoul(argv[3])) : 11u;
    const int repeats = argc > 4 ? std::stoi(argv[4]) : 1;
    std::ifstream header(dir + "/header.txt");
    std::string key;
    while (header >> key) {
        double value{};
        header >> value;
        if (key == "grid") scene.grid = static_cast<int>(value);
        else if (key == "gsd") scene.gsd = value;
        else if (key == "origin_n") scene.origin_n = value;
        else if (key == "origin_e") scene.origin_e = value;
        else if (key == "range_n") scene.range_n = value;
        else if (key == "range_e") scene.range_e = value;
        else if (key == "cross_n") scene.cross_n = value;
        else if (key == "cross_e") scene.cross_e = value;
        else if (key == "radar_n") scene.radar_n = value;
        else if (key == "radar_e") scene.radar_e = value;
        else if (key == "radar_alt") scene.radar_alt = value;
        else if (key == "center_n") scene.center_n = value;
        else if (key == "center_e") scene.center_e = value;
        else if (key == "size_m") scene.size_m = value;
        else if (key == "rho") options.rho = value;
    }
    if (scene.grid <= 0 || scene.grid > 4096) { std::cout << "bad header\n"; return 1; }
    const std::size_t samples = static_cast<std::size_t>(scene.grid) * static_cast<std::size_t>(scene.grid);
    if (!read_raw(dir + "/height.f32", scene.height, samples) || !read_raw(dir + "/intensity.f32", scene.intensity, samples)
        || !read_raw(dir + "/cls.u8", scene.cls, samples)) { std::cout << "grids missing\n"; return 1; }
    std::ifstream units(dir + "/objects.txt");
    for (std::string line; std::getline(units, line);) {
        std::istringstream in(line);
        SarScene::Object o; int kind{}, category{}, is_moving{};
        if (!(in >> o.n >> o.e >> o.alt >> o.yaw >> o.length >> o.width >> o.height >> o.vn >> o.ve >> kind >> category >> is_moving)) continue;
        o.kind = static_cast<std::uint8_t>(kind); o.category = static_cast<std::uint8_t>(category); o.moving = is_moving != 0;
        std::string text;
        std::getline(in >> std::ws, text);
        for (std::size_t i = 0; i < text.size() && i + 1 < o.type.size(); ++i) o.type[i] = text[i];
        (o.moving ? scene.movers : scene.objects).push_back(o);
    }
    scene.look_az = std::atan2(scene.range_e, scene.range_n);
    SarImageBuilder::SarBuildTimings timings, best_timings;
    options.timings = &timings;
    SarImageBuilder::SarImage image;
    std::atomic<bool> cancel{}; std::atomic<float> progress{};
    double best = 1e30;
    for (int repeat = 0; repeat < repeats; ++repeat) {
        const auto t0 = std::chrono::steady_clock::now();
        if (!SarImageBuilder::build(scene, options, image, cancel, progress)) { std::cout << "build failed\n"; return 1; }
        const double ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count();
        if (ms < best) { best = ms; best_timings = timings; }
    }
    std::cout << "grid " << scene.grid << " rho " << options.rho << " objects " << scene.objects.size() << " movers " << scene.movers.size()
              << ": build " << best << " ms\n";
    for (int stage = 0; stage < SarImageBuilder::SarBuildTimings::count; ++stage)
        std::cout << "  " << SarImageBuilder::SarBuildTimings::names[stage] << ": " << best_timings.ms[stage] << " ms\n";
    const std::string stem = target.substr(0, target.rfind('.'));
    return write_pgm(target, image.pixels, image.size, 1) && write_pgm(stem + "_shadow.pgm", image.shadow, image.size, 255) ? 0 : 1;
}
