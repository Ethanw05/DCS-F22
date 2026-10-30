"""Read-only actual-EDM SDB fit check; run with Blender Python.

Explicit Lua attachment translations follow the installed FW-190A8/MB-339
declaration contract. This does not qualify DCS's renderer or release physics.
"""
import argparse
import json
from pathlib import Path
import sys

import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0, str(Path(__file__).resolve().parent))
import edm_geometry as geo

ROOT = Path(__file__).resolve().parents[2]
DOOR_OWNERS = (39, 40, 43, 44)


def tree(points, faces):
    return BVHTree.FromPolygons(points.tolist(), faces.tolist(), all_triangles=True)


def transform(points, matrix):
    return (matrix @ np.column_stack((points, np.ones(len(points)))).T).T[:, :3]


def clearance(points, doors):
    distances = []
    seam_samples = 0
    for point in points:
        hit, _, _, distance = doors.ray_cast(Vector(point), Vector((0, -1, 0)), 3)
        if hit is None:
            # The imported closed-door skin has a narrow seam at Z=+/-0.345.
            # Bound it with both neighboring surfaces instead of dropping rays.
            assert abs(abs(point[2]) - .345) < .004
            neighbors = []
            for lateral in (-.008, .008):
                hit, _, _, distance = doors.ray_cast(
                    Vector(point + np.array([0, 0, lateral])), Vector((0, -1, 0)), 3)
                assert hit is not None
                neighbors.append(distance)
            distances.append(min(neighbors))
            seam_samples += 1
        else:
            distances.append(distance)
    assert distances
    return min(distances), seam_samples


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--reader", type=Path, required=True)
    parser.add_argument("--manifest", type=Path, required=True)
    parser.add_argument("--declarations", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    declarations = json.loads(args.declarations.read_text())
    for filename, expected in declarations["source_sha256"].items():
        assert geo.sha256(ROOT / filename) == expected, "Stale Lua capture"
    dependency = json.loads(args.manifest.read_text())
    assert dependency["commit"] == geo.PARSER_COMMIT
    models = {}
    for name in ("F-22A", "jas39_bru_61", "jas39_gbu-39"):
        models[name] = geo.read_model(ROOT / "Shapes" / (name + ".edm"),
                                      args.reader, dependency["sha256"])
    aircraft = models["F-22A"]
    points, faces, owners = geo.extract(aircraft, {309: 2, 317: 2})
    doors = tree(points, faces[np.isin(owners, DOOR_OWNERS)])
    body = tree(points, faces[owners == 0])
    op, of, oo = geo.extract(aircraft, {309: 2, 317: 2, 600: 1})
    open_doors = tree(op, of[np.isin(oo, DOOR_OWNERS)])
    poses, _ = geo.world_poses(aircraft.nodes, {})
    connectors = {c.name: poses[c.parent] for c in aircraft.connectors}
    rows, bombs, meshes = [], [], []
    for station in declarations["stations"]:
        matrix = connectors[station["connector"]].copy()
        matrix[:3, 3] += matrix[:3, :3] @ np.array(station["offset"])
        for index, element in enumerate(declarations["elements"]):
            arguments = {int(k): v for k, v in element["arguments"].items()}
            model = models[element["shape"]]
            ev, ef, _ = geo.extract(model, arguments)
            if not element["adapter"]:
                assert arguments[2] == 1, "Carried wings must be folded"
                ep, _ = geo.world_poses(model.nodes, arguments)
                mount = next(c for c in model.connectors if c.name == "AttachPoint")
                assert np.max(np.abs(ep[mount.parent][:3, 3] + element["offset"])) < 2e-7
            ev = transform(ev + element["position"] + np.array(element["offset"]), matrix)
            et = tree(ev, ef)
            closed_hits = len(et.overlap(doors))
            assert closed_hits == 0, "Carried geometry intersects the closed doors"
            distance, seam_samples = clearance(ev, doors)
            row = dict(station=station["number"], element=index,
                       adapter=element["adapter"], bounds=[ev.min(0).tolist(), ev.max(0).tolist()],
                       closed_door_intersections=closed_hits,
                       open_door_intersections=len(et.overlap(open_doors)),
                       body_intersections=len(et.overlap(body)),
                       minimum_vertical_door_clearance_m=distance,
                       door_seam_neighbor_samples=seam_samples)
            assert row["closed_door_intersections"] == 0
            assert row["open_door_intersections"] == 0
            if not element["adapter"]:
                assert row["body_intersections"] == 0
                assert row["minimum_vertical_door_clearance_m"] >= .012
                for previous in bombs:
                    assert not et.overlap(previous), "Carried bombs intersect"
                bombs.append(et)
                for drop in (.05, .15, .30):
                    dropped = tree(ev + np.array([0, -drop, 0]), ef)
                    assert not dropped.overlap(body), "Initial downward release clips airframe"
                    assert not dropped.overlap(open_doors), "Initial release clips open doors"
            rows.append(row)
            meshes.append((ev, ef))
    assert len(bombs) == 8
    result = dict(declarations=declarations, meshes=rows,
                  model_sha256={n: geo.sha256(ROOT / "Shapes" / (n + ".edm")) for n in models},
                  parser_manifest_sha256=geo.sha256(args.manifest),
                  limitations="Render-mesh pose candidate; DCS attachment/release host check still required. "
                  "Body check covers static owner0, not unqualified sidebay rail animation transforms. "
                  "Upper adapter structure meets/penetrates modeled roof; bomb meshes do not.")
    args.output.mkdir(parents=True, exist_ok=True)
    (args.output / "result.json").write_text(json.dumps(result, indent=2), encoding="utf-8")
    for index, (ev, ef) in enumerate(meshes):
        np.savez_compressed(args.output / (str(index) + ".npz"), vertices=ev, triangles=ef)
    for name, av, af in (("closed", points, faces), ("open", op, of)):
        np.savez_compressed(args.output / (name + ".npz"), vertices=av, triangles=af)
    print("PASS: eight bombs clear static bay, each other, main doors and initial release samples.")
    print("Minimum vertical closed-door clearance (m):", min(
        r["minimum_vertical_door_clearance_m"] for r in rows if not r["adapter"]))


if __name__ == "__main__":
    main()
