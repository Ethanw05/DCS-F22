"""Render the SAR-prototype demo images into tools/sar_proto/out/.

    python tools/sar_proto/render_contact_sheet.py            # all pictures + contact sheet
    python tools/sar_proto/render_contact_sheet.py --bench    # per-stage timings (1024^2, 2048^2 grids)
    python tools/sar_proto/render_contact_sheet.py --quick    # the three game views only

The "game" pictures go through render_game_view() from exactly the inputs the game
supplies (scene.make_game_scene mirrors SarScene::SarSceneData) and are what the
cockpit display would show: 1024 x 1024, radar at the bottom.  The "dev" pictures use
the north-east development entry with the rich object lists (roof types, fences,
explicit trees).
"""
from __future__ import annotations

import math
import sys
import time
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parent))

from sar_sim import radar_pos_from, render_game_view, sar_intensity, to_display  # noqa: E402
from scene import class_picture, hillshade, make_airfield_scene, make_game_scene, reference_height  # noqa: E402

OUT = Path(__file__).resolve().parent / "out"
SEED = 11
LOOK_AZ = 335.0
# level -> (runway-frame centre, displayed size m, requested resolution m)
LEVELS = {"WIDE": ((0.0, 40.0), 4000.0, 3.0), "MED": ((-20.0, 170.0), 1200.0, 1.0), "FINE": ((70.0, 172.0), 400.0, 0.3)}
MOVERS = ((-300.0, 110.0, 8.0, "M 818"), (250.0, 110.0, -5.0, "Hummer"), (-60.0, 0.0, 22.0, "Ural-375"))


def game(level, look_az=LOOK_AZ, ground_range=40000.0, radar_alt=9000.0, movers=(), timings=None, grid=None, centre=None):
    centre_rw, size, res = LEVELS[level]
    scene = make_game_scene(centre or centre_rw, size, res, look_az_deg=look_az, ground_range_m=ground_range,
                            radar_alt_m=radar_alt, movers=movers, grid=grid)
    return render_game_view(scene, res, seed=SEED, timings=timings)


def dev(centre_rw, size_m, gsd, rho, looks, az=350.0, dep=30.0, **kw):
    """Development entry, look-aligned frame that fills the picture (no empty corners)."""
    rot = abs(math.cos(math.radians(az))) + abs(math.sin(math.radians(az)))
    H, C, info = make_airfield_scene(gsd=gsd, size_m=size_m * (1.0 if kw.get("north_up") else rot) + 2 * gsd, centre_rw=centre_rw)
    pos = radar_pos_from(az, dep, 12000.0, ref_height=float(np.median(H)))
    img, _ = sar_intensity(H, C, pos, gsd, rho=rho, looks=looks, seed=SEED,
                           frame="patch" if kw.get("north_up") else "fill", **info["render_kwargs"], **kw)
    nominal = math.sqrt(0.1 * math.sin(math.radians(dep)) ** 1.2 / math.cos(math.radians(dep)))
    return to_display(img, ref=nominal, knee=0.42)


def save(img, name, tiles, label):
    OUT.mkdir(parents=True, exist_ok=True)
    Image.fromarray(img).save(OUT / name)
    tiles.append((img, label))
    print(f"  wrote {OUT / name}  {img.shape}", flush=True)


def contact_sheet(tiles, name, cols=4, tile=512):
    rows = (len(tiles) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * tile, rows * (tile + 18)), (0, 0, 0))
    draw = ImageDraw.Draw(sheet)
    for k, (img, label) in enumerate(tiles):
        im = Image.fromarray(img).convert("RGB").resize((tile, tile), Image.LANCZOS)
        x, y = (k % cols) * tile, (k // cols) * (tile + 18)
        sheet.paste(im, (x, y + 18))
        draw.text((x + 4, y + 3), label, fill=(255, 255, 0))
    sheet.save(OUT / name)
    print(f"  wrote {OUT / name}", flush=True)


def bench():
    """Per-stage timings of the game path on 1024^2 and 2048^2 scene grids."""
    for level in ("WIDE", "MED", "FINE"):
        for grid in (1024, 2048):
            centre_rw, size, res = LEVELS[level]
            scene = make_game_scene(centre_rw, size, res, look_az_deg=LOOK_AZ, grid=grid)
            best, best_t = 1e9, None
            for _ in range(2):
                tm = {}
                t0 = time.perf_counter()
                render_game_view(scene, res, seed=1, timings=tm)
                el = time.perf_counter() - t0
                if el < best:
                    best, best_t = el, tm
            parts = "  ".join(f"{k}={v * 1000:.0f}" for k, v in best_t.items())
            print(f"{level} grid {grid}^2: {best:.2f} s   [ms: {parts}]", flush=True)


def main():
    if "--bench" in sys.argv:
        bench()
        return
    quick = "--quick" in sys.argv
    tiles = []
    t0 = time.perf_counter()
    OUT.mkdir(parents=True, exist_ok=True)
    for old in OUT.glob("*.png"):
        old.unlink()
    for k, level in enumerate(("WIDE", "MED", "FINE")):
        _, size, res = LEVELS[level]
        img, info = game(level)
        save(img, f"0{k + 1}_game_{level}_{size:.0f}m.png", tiles,
             f"GAME {level}: {size:.0f} m, {res:g} m res, {info['looks']} looks, dep {info['depression_deg']:.0f}")
    if not quick:
        img, info = game("MED", movers=MOVERS, centre=(-20.0, 90.0))
        for m in info["movers"]:
            print("   mover shift %.0f m, smear az %.1f m, rg %.1f m" % (m["shift_m"], m["smear_az_m"], m["smear_rg_m"]))
        save(img, "04_game_MED_movers.png", tiles, "GAME MED: 3 movers (streak displaced, shadow stays)")
        img, _ = game("MED", look_az=70.0)
        save(img, "05_game_MED_look_along_runway.png", tiles, "GAME MED: looking along the runway")
        img, _ = game("FINE", ground_range=20800.0, radar_alt=12000.0)
        save(img, "06_game_FINE_dep30.png", tiles, "GAME FINE: steep look (dep 30)")
        save(dev((-20.0, 170.0), 720.0, 0.5, 1.0, 4), "07_dev_rho1m_dep30.png", tiles, "DEV rho 1 m, dep 30, 4 looks")
        save(dev((60.0, 180.0), 250.0, 0.25, 0.3, 4), "08_dev_rho0p3m_flightline.png", tiles, "DEV rho 0.3 m flight line")
        save(dev((-250.0, 270.0), 250.0, 0.25, 0.3, 4, dep=15.0), "09_dev_rho0p3m_tanks_dep15.png", tiles,
             "DEV rho 0.3 m tank farm / fence, dep 15")
        save(dev((-20.0, 170.0), 720.0, 0.5, 1.0, 4, north_up=True), "10_dev_rho1m_northup.png", tiles,
             "DEV north-up reprojection")
        H, C, info = make_airfield_scene(gsd=1.0, size_m=1024.0, centre_rw=(-20.0, 170.0))
        H2, C2 = reference_height(H, C, info)
        save(hillshade(H2, 1.0), "00_ref_height_hillshade.png", tiles, "height map incl. objects (north up)")
        Image.fromarray(class_picture(C2)).save(OUT / "00_ref_class_map.png")
        tiles.append((class_picture(C2), "class map (north up)"))
    contact_sheet(tiles, "contact_sheet.png")
    print(f"total {time.perf_counter() - t0:.1f} s")


if __name__ == "__main__":
    main()
