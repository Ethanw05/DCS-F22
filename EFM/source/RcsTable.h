#pragma once

// Radar cross-section by DCS unit type, square metres. Values are the RCS
// fields of the aircraft definitions in the DCS 2.9.32 install
// (CoreMods/Mods aircraft *.lua) plus this mod's F-22A.lua. Types whose
// definitions are not readable (most stock FC3/legacy aircraft) use
// default_rcs_m2, a fighter-class value matching the stock fighters listed.
#include <array>
#include <cctype>
#include <string_view>

namespace RaptorRcs {
struct Entry { std::string_view type; double rcs_m2; };

constexpr double default_rcs_m2 = 5.0;

constexpr std::array<Entry, 26> table{{
    {"F-22A", 0.0001},
    {"A-10A", 10.0},
    {"AJS37", 3.0},
    {"C-130J-30", 80.0},
    {"Christen Eagle II", 1.5},
    {"F-100D", 3.0},
    {"F-15ESE", 6.0},
    {"F-16C_50", 4.0},
    {"F-4E-45MC", 6.0},
    {"H-6J", 55.0},
    {"Hawk", 5.0},
    {"I-16", 2.5},
    {"J-11A", 5.5},
    {"JF-17", 3.0},
    {"KC130", 80.0},
    {"KC135MPRS", 80.0},
    {"KJ-2000", 80.0},
    {"La-7", 2.5},
    {"M-2000C", 4.0},
    {"MB-339A", 1.5},
    {"MB-339APAN", 1.5},
    {"MQ-9 Reaper", 0.5},
    {"Mi-24P", 12.0},
    {"MiG-19P", 5.0},
    {"MiG-29 Fulcrum", 0.25},
    {"Su-34", 6.0},
}};

constexpr bool same_type(std::string_view a, std::string_view b) {
    if (a.size() != b.size()) return false;
    for (std::size_t i = 0; i < a.size(); ++i) {
        const auto x = static_cast<unsigned char>(a[i]), y = static_cast<unsigned char>(b[i]);
        const auto lx = x >= 'A' && x <= 'Z' ? x + 32 : x, ly = y >= 'A' && y <= 'Z' ? y + 32 : y;
        if (lx != ly) return false;
    }
    return true;
}

// Unknown or empty type names fall back to the fighter-class default.
constexpr double lookup(std::string_view type) {
    for (const auto& entry : table) if (same_type(entry.type, type)) return entry.rcs_m2;
    return default_rcs_m2;
}
static_assert(lookup("F-22A") == 0.0001 && lookup("f-22a") == 0.0001 && lookup("unknown") == default_rcs_m2);
} // namespace RaptorRcs
