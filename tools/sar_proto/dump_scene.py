"""Dump the prototype's game scenes for the native builder and compare the pictures.

    python tools/sar_proto/dump_scene.py OUT_DIR            # scenes + Python renders
    python tools/sar_proto/dump_scene.py OUT_DIR --sheets   # after f22_sar_render: side-by-side sheets
    python tools/sar_proto/dump_scene.py OUT_DIR --grid 1024  # smaller scene grids (benchmarks)

Per case (WIDE, MED, FINE, MOVERS) OUT_DIR/<case>/ gets header.txt ("key value" lines),
height.f32 / intensity.f32 / cls.u8 (grid x grid, row-major, little endian, row 0
nearest the radar) and objects.txt (n e alt yaw length width height vn ve kind
category moving type-text), i.e. exactly SarScene::SarSceneData.  make_game_scene()
paints the unit boxes into height / class (the prototype then un-paints them with
lift_painted_objects); the native scene never has them, so the dump stores the grids
AFTER the prototype's own un-painting.  OUT_DIR/<case>_python.png is the prototype's
picture of the same scene; f22_sar_render writes OUT_DIR/<case>_cpp.pgm.
"""
from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parent))

import sar_sim  # noqa: E402
from render_contact_sheet import LEVELS, LOOK_AZ, MOVERS, SEED  # noqa: E402
from scene import make_game_scene  # noqa: E402

CASES = {"WIDE": ("WIDE", None, ()), "MED": ("MED", None, ()), "FINE": ("FINE", None, ()),
         "MOVERS": ("MED", (-20.0, 90.0), MOVERS)}


def unpainted(scene):
    """Height / class grids without the unit boxes (the prototype's own stage-1 un-painting)."""
    S = sar_sim._new_ctx(dict(sar_sim.GAME_PARAMS), 0, None)
    rn, re_ = scene["range_n"], scene["range_e"]
    ground_range = (scene["center_n"] - scene["radar_n"]) * rn + (scene["center_e"] - scene["radar_e"]) * re_
    sar_sim.stage1_frame_from_scene(S, scene["height"], scene["intensity"], scene["cls"], scene["gsd"], ground_range,
                                    scene["radar_alt"], (rn, re_), (scene["cross_n"], scene["cross_e"]),
                                    (scene["center_n"], scene["center_e"]))
    boxes, movers = sar_sim.boxes_from_objects(list(scene["objects"]) + list(scene["movers"]))
    sar_sim.lift_painted_objects(S, boxes + movers)
    cls = S.Cr.copy()
    cls[cls == sar_sim.CONCRETE] = sar_sim.PAVED          # derived from the intensity again
    return S.Hr.astype("<f4"), cls.astype(np.uint8)


def dump(scene, res_m, folder):
    folder.mkdir(parents=True, exist_ok=True)
    height, cls = unpainted(scene)
    height.tofile(folder / "height.f32")
    np.asarray(scene["intensity"], dtype="<f4").tofile(folder / "intensity.f32")
    cls.tofile(folder / "cls.u8")
    keys = ("grid", "gsd", "origin_n", "origin_e", "range_n", "range_e", "cross_n", "cross_e", "radar_n", "radar_e",
            "radar_alt", "center_n", "center_e", "size_m")
    lines = [f"{k} {float(scene[k])!r}" for k in keys] + [f"rho {float(max(res_m, 2.0 * scene['gsd']))!r}"]
    (folder / "header.txt").write_text("\n".join(lines) + "\n", encoding="ascii")
    with open(folder / "objects.txt", "w", encoding="ascii") as f:
        for o in list(scene["objects"]) + list(scene["movers"]):
            category = 5 if o["kind"] == 5 else (1 if o["width"] > 5.0 else 2)
            f.write(" ".join(repr(float(o[k])) for k in ("n", "e", "alt", "yaw", "length", "width", "height", "vn", "ve"))
                    + f" {int(o['kind'])} {category} {int(bool(o['moving']))} {o['type']}\n")


def sheets(out):
    for case in CASES:
        py, cpp = out / f"{case}_python.png", out / f"{case}_cpp.pgm"
        if not py.exists() or not cpp.exists():
            print(f"  {case}: missing {py.name if not py.exists() else cpp.name}")
            continue
        a, b = Image.open(py).convert("L"), Image.open(cpp).convert("L")
        b.save(out / f"{case}_cpp.png")
        sheet = Image.new("L", (2 * 1024 + 8, 1024 + 20), 0)
        sheet.paste(a, (0, 20))
        sheet.paste(b, (1032, 20))
        draw = ImageDraw.Draw(sheet)
        draw.text((4, 4), f"{case}: Python prototype (render_game_view)", fill=255)
        draw.text((1036, 4), f"{case}: C++ SarImageBuilder", fill=255)
        sheet.save(out / f"{case}_side_by_side.png")
        # the middle of both at full scale (object signatures)
        box = (256, 256, 768, 768)
        crop = Image.new("L", (2 * 512 + 8, 512), 0)
        crop.paste(a.crop(box), (0, 0))
        crop.paste(b.crop(box), (520, 0))
        crop.save(out / f"{case}_centre_crop.png")
        pa, pb = np.asarray(a, dtype=np.float64), np.asarray(b, dtype=np.float64)
        print(f"  {case}: mean python {pa.mean():.1f} cpp {pb.mean():.1f}; std {pa.std():.1f} / {pb.std():.1f}; "
              f"percentiles 5/50/95 python {np.percentile(pa, [5, 50, 95])} cpp {np.percentile(pb, [5, 50, 95])}")
        print(f"     wrote {out / (case + '_side_by_side.png')}")


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if not args:
        print(__doc__)
        return
    out = Path(args[0])
    if "--sheets" in sys.argv:
        sheets(out)
        return
    grid = int(sys.argv[sys.argv.index("--grid") + 1]) if "--grid" in sys.argv else None
    if grid is not None:
        args = [a for a in args if a != str(grid)]
        out = Path(args[0])
    for case, (level, centre, movers) in CASES.items():
        centre_rw, size, res = LEVELS[level]
        scene = make_game_scene(centre or centre_rw, size, res, look_az_deg=LOOK_AZ, movers=movers, grid=grid)
        dump(scene, res, out / case)
        tm = {}
        img, info = sar_sim.render_game_view(scene, res, seed=SEED, timings=tm)
        Image.fromarray(img).save(out / f"{case}_python.png")
        Image.fromarray((info["shadow"] * 255).astype(np.uint8)).save(out / f"{case}_python_shadow.png")
        print(f"  {case}: grid {scene['grid']} gsd {scene['gsd']:.3f} looks {info['looks']} rho {info['rho']:.2f} "
              f"python {sum(tm.values()):.2f} s  ref {info['display_ref']:.4f}", flush=True)


if __name__ == "__main__":
    main()
