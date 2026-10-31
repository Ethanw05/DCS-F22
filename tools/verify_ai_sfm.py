"""Build the actual EFM engine probe and run AI SFM checks without starting DCS."""
import argparse
from collections import Counter
from pathlib import Path
import subprocess
import sys

from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]


def run(command):
    subprocess.run(command, cwd=ROOT, check=True)


def lint(luacheck):
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.globals().lint_root = luacheck.resolve().as_posix()
    checker = lua.execute('''
        package.path = lint_root .. '/?.lua;' .. lint_root .. '/?/init.lua;' .. package.path
        local checker = require('luacheck')
        assert(checker._VERSION == '1.2.0')
        return function(source)
            return checker.check_strings({source}, {
                std='lua51', globals={'current_mod_path'}, max_line_length=120
            })[1]
        end
    ''')
    findings = 0
    for name in ("F-22A.lua", "FM/AI_SFM.lua"):
        old = subprocess.run(["git", "show", "HEAD:" + name], cwd=ROOT,
                             capture_output=True, text=True)
        baseline = Counter((w["code"], w["name"]) for w in checker(old.stdout).values())
        # Generated data has no allowed baseline warnings, even on future runs.
        if name == "FM/AI_SFM.lua":
            baseline.clear()
        for warning in checker((ROOT / name).read_text()).values():
            key = (warning["code"], warning["name"])
            if baseline[key]:
                baseline[key] -= 1
            else:
                print(f'{name}:{warning["line"]}: W{warning["code"]} {warning["name"]}')
                findings += 1
    if findings:
        raise SystemExit(f"{findings} new Lua lint findings")
    print("Lua 5.1 / Luacheck 1.2.0: no new findings")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--build", type=Path, required=True)
    parser.add_argument("--luacheck", type=Path, required=True)
    args = parser.parse_args()
    build = args.build.resolve()
    if build.is_relative_to(ROOT):
        raise SystemExit("Use a build directory outside the source checkout")
    build.mkdir(parents=True, exist_ok=True)
    header = (ROOT / "EFM/source/RAPTOR.h").read_text()
    namespace = header[header.index("namespace FM_DATA"):header.index("// ----- EFM Data")]
    (build / "ai_sfm_data.h").write_text("#include <array>\n" + namespace)
    cmake = f'''cmake_minimum_required(VERSION 3.30)
project(ai_sfm_probe LANGUAGES CXX)
add_executable(ai_sfm_probe "{ROOT.as_posix()}/tests/native/ai_sfm_probe.cpp")
target_include_directories(ai_sfm_probe PRIVATE "{ROOT.as_posix()}/EFM/source" "{build.as_posix()}")
target_compile_features(ai_sfm_probe PRIVATE cxx_std_23)
if(MSVC)
    target_compile_options(ai_sfm_probe PRIVATE /W4 /WX /analyze)
endif()
'''
    (build / "CMakeLists.txt").write_text(cmake)
    run(["cmake", "-S", str(build), "-B", str(build / "build")])
    run(["cmake", "--build", str(build / "build"), "--config", "Release"])
    probe = build / "build/Release/ai_sfm_probe.exe"
    run([sys.executable, "tools/generate_ai_sfm.py", "--check"])
    run([sys.executable, "tests/test_ai_sfm.py", "--probe", str(probe), "-v"])
    lint(args.luacheck)


if __name__ == "__main__":
    main()
