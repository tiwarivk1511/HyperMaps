"""Generate real-world watertight 3D landmark & transit projections with Sculta 0.4.7.

Outputs per archetype in `assets/3d/models/`:
  - `<name>.sculta` (parametric Sculta-Pipe source)
  - `<name>.glb`    (watertight multi-material 3D mesh)
  - `<name>.png`    (border flood-filled transparent RGBA isometric sprite for Satellite/3D map overlay)
"""

from collections import deque
from pathlib import Path
import subprocess
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "assets" / "3d" / "models"
OUT_DIR.mkdir(parents=True, exist_ok=True)

HELPERS = """
units("m")
def onion_dome(r, h, z0, mname, col, segs=28) = revolve([
  (0, 0), (r * 0.90, 0), (r * 1.0, h * 0.24), (r * 0.95, h * 0.46),
  (r * 0.70, h * 0.70), (r * 0.32, h * 0.88), (r * 0.10, h * 0.96), (0, h)
], segs=segs) | move(0, 0, z0) | mat(mname, color=col, roughness=0.25, metallic=0.06)
"""

MODELS: dict[str, str] = {
    "india_gate": HELPERS + """
_base = box(18, 12, 1.8, at=(0, 0, 0.9))
_step = box(15.6, 10, 1.2, at=(0, 0, 2.2))
_body = box(13.2, 7.2, 20.5, at=(0, 0, 12.6))
_arch_rect = box(5.8, 11.0, 11.8, at=(0, 0, 7.4))
_arch_top = cyl(2.9, 11.0, segs=28, axis=y, at=(0, 0, 13.2))
_cornice = box(15.0, 8.8, 1.8, at=(0, 0, 23.2))
_attic = box(11.4, 6.2, 2.8, at=(0, 0, 25.2))
_crown = cyl(2.2, 1.5, segs=20, z0=26.4)
india_gate = _base | add(_step) | add(_body) | cut(_arch_rect) | cut(_arch_top) | add(_cornice) | add(_attic) | add(_crown)
  | mat("ig_sandstone", color=(0.88, 0.70, 0.46), roughness=0.62)
""",
    "taj_mahal": HELPERS + """
plinth = box(24, 24, 2.8, at=(0, 0, 1.4)) | mat("taj_plinth", color=(0.93, 0.92, 0.89), roughness=0.35)
mausoleum = box(13, 13, 10.5, at=(0, 0, 7.8))
  | bevel(vertical, 2.1, segs=1)
  | mat("taj_marble", color=(0.98, 0.98, 0.96), roughness=0.22)
_drum = cyl(4.7, 2.8, segs=28, z0=12.9) | mat("taj_drum", color=(0.96, 0.95, 0.92), roughness=0.25)
dome = _drum | add(onion_dome(5.2, 8.8, 15.2, "taj_dome", (0.99, 0.99, 0.98)))
finial = cyl(0.18, 2.4, segs=10, z0=23.6) | add(sphere(0.45, segs=12, at=(0, 0, 24.4))) | mat("taj_gold", color=(0.88, 0.72, 0.24), metallic=0.88, roughness=0.25)
_min = cone(1.05, 0.65, 19.0, segs=16, z0=0)
  | add(torus(0.95, 0.16, segs=16, rings=8) | move(0, 0, 6.2))
  | add(torus(0.84, 0.15, segs=16, rings=8) | move(0, 0, 12.2))
  | add(torus(0.74, 0.14, segs=16, rings=8) | move(0, 0, 17.8))
  | add(sphere(0.68, segs=12, at=(0, 0, 19.2)))
  | mat("taj_minaret", color=(0.96, 0.95, 0.93), roughness=0.28)
minarets = inst(_min, at=[(-10.2, -10.2, 2.6), (10.2, -10.2, 2.6), (-10.2, 10.2, 2.6), (10.2, 10.2, 2.6)], name="taj_min")
""",
    "red_fort": HELPERS + """
_wall = box(26, 17, 9.2, at=(0, 0, 4.6))
_gate = box(5.6, 19.5, 5.6, at=(0, 0, 2.8))
_tower_l = cyl(3.1, 14.2, segs=16, at=(-12.6, -8.2, 7.1))
_tower_r = cyl(3.1, 14.2, segs=16, at=(12.6, -8.2, 7.1))
_tower_bl = cyl(2.9, 12.5, segs=16, at=(-12.6, 8.2, 6.25))
_tower_br = cyl(2.9, 12.5, segs=16, at=(12.6, 8.2, 6.25))
_center_keep = box(10, 8, 12.5, at=(0, -3.5, 6.25))
walls = _wall | cut(_gate) | add(_tower_l) | add(_tower_r) | add(_tower_bl) | add(_tower_br) | add(_center_keep)
  | mat("rf_red_sandstone", color=(0.74, 0.25, 0.18), roughness=0.72)
domes = union([
  onion_dome(2.4, 4.0, 14.0, "rf_dome", (0.97, 0.96, 0.93)) | move(-12.6, -8.2, 0),
  onion_dome(2.4, 4.0, 14.0, "rf_dome", (0.97, 0.96, 0.93)) | move(12.6, -8.2, 0),
  onion_dome(2.6, 4.4, 12.4, "rf_dome", (0.97, 0.96, 0.93)) | move(0, -3.5, 0),
]) | mat("rf_dome_white", color=(0.97, 0.96, 0.93), roughness=0.26)
""",
    "qutub_minar": HELPERS + """
plinth = cyl(5.6, 2.0, segs=24, z0=0) | mat("qm_plinth", color=(0.66, 0.36, 0.24), roughness=0.78)
shaft = cone(4.2, 1.55, 36.0, segs=24, z0=1.8)
  | add(torus(3.75, 0.42, segs=24, rings=10) | move(0, 0, 10.0))
  | add(torus(3.25, 0.38, segs=24, rings=10) | move(0, 0, 17.5))
  | add(torus(2.75, 0.34, segs=24, rings=10) | move(0, 0, 24.5))
  | add(torus(2.25, 0.30, segs=24, rings=10) | move(0, 0, 30.8))
  | mat("qm_sandstone", color=(0.78, 0.39, 0.24), roughness=0.68)
top_band = cone(1.65, 1.4, 5.2, segs=20, z0=32.4) | mat("qm_marble", color=(0.95, 0.93, 0.89), roughness=0.32)
""",
    "temple_heritage": HELPERS + """
_p1 = box(22, 20, 2.4, at=(0, 0, 1.2))
_p2 = box(18, 16, 2.2, at=(0, 0, 3.3))
_hall = box(15, 13, 5.8, at=(0, 0, 6.8))
_s_main = cone(4.9, 0.35, 15.5, segs=8, z0=9.4)
_s_mid_l = cone(3.2, 0.25, 10.2, segs=8, z0=9.4) | move(-5.2, 0, 0)
_s_mid_r = cone(3.2, 0.25, 10.2, segs=8, z0=9.4) | move(5.2, 0, 0)
_s_fr = cone(2.8, 0.25, 8.2, segs=8, z0=9.4) | move(0, -4.4, 0)
_s_bk = cone(2.8, 0.25, 8.2, segs=8, z0=9.4) | move(0, 4.4, 0)
temple = _p1 | add(_p2) | add(_hall) | add(_s_main) | add(_s_mid_l) | add(_s_mid_r) | add(_s_fr) | add(_s_bk)
  | mat("temple_pink", color=(0.90, 0.61, 0.45), roughness=0.62)
kalash = [
  sphere(0.65, segs=12, at=(0, 0, 25.0)),
  sphere(0.45, segs=10, at=(-5.2, 0, 19.8)),
  sphere(0.45, segs=10, at=(5.2, 0, 19.8)),
] | mat("temple_gold", color=(0.92, 0.74, 0.22), metallic=0.88, roughness=0.22)
""",
    "mosque_dome": HELPERS + """
base = box(24, 16, 6.2, at=(0, 0, 3.1))
  | add(box(9, 17, 9.6, at=(0, -0.5, 4.8)))
  | add(cyl(1.25, 17.5, segs=14, at=(-10.8, 6.8, 8.75)))
  | add(cyl(1.25, 17.5, segs=14, at=(10.8, 6.8, 8.75)))
  | mat("jm_red", color=(0.74, 0.27, 0.21), roughness=0.70)
domes = union([
  onion_dome(4.0, 6.6, 9.4, "jm_marble", (0.97, 0.97, 0.95)),
  onion_dome(2.6, 4.4, 6.0, "jm_marble", (0.97, 0.97, 0.95)) | move(-7.2, 0, 0),
  onion_dome(2.6, 4.4, 6.0, "jm_marble", (0.97, 0.97, 0.95)) | move(7.2, 0, 0),
]) | mat("jm_domes_white", color=(0.97, 0.97, 0.95), roughness=0.25)
minaret_caps = union([
  onion_dome(1.3, 2.2, 17.2, "jm_cap", (0.97, 0.97, 0.95)) | move(-10.8, 6.8, 0),
  onion_dome(1.3, 2.2, 17.2, "jm_cap", (0.97, 0.97, 0.95)) | move(10.8, 6.8, 0),
]) | mat("jm_caps_white", color=(0.97, 0.97, 0.95), roughness=0.25)
""",
    "rrts_station": HELPERS + """
piers = [
  cyl(0.85, 6.0, segs=14, at=(-9, 0, 3.0)),
  cyl(0.85, 6.0, segs=14, at=(0, 0, 3.0)),
  cyl(0.85, 6.0, segs=14, at=(9, 0, 3.0)),
] | mat("rrts_pier", color=(0.64, 0.70, 0.78), roughness=0.75)
deck = box(26, 9.5, 1.4, at=(0, 0, 6.4)) | mat("rrts_deck", color=(0.82, 0.88, 0.94), roughness=0.55)
body = box(23, 8.6, 4.4, at=(0, 0, 9.2)) | mat("rrts_glass", color=(0.56, 0.85, 0.98), roughness=0.14, transmission=0.55, alpha=0.88)
canopy = box(25.5, 10.6, 1.9, at=(0, 0, 12.2)) | bevel(top_rim, 0.75, segs=3)
  | mat("rrts_cyan", color=(0.04, 0.62, 0.92), metallic=0.45, roughness=0.22)
""",
    "metro_station": HELPERS + """
# Flared concrete viaduct piers + box-girder elevated guideway
_pier_l = cyl(0.92, 5.4, segs=16, at=(-9.0, 0, 2.7)) | add(box(2.2, 5.2, 1.0, at=(-9.0, 0, 5.3)))
_pier_c = cyl(0.92, 5.4, segs=16, at=(0.0, 0, 2.7)) | add(box(2.2, 5.2, 1.0, at=(0.0, 0, 5.3)))
_pier_r = cyl(0.92, 5.4, segs=16, at=(9.0, 0, 2.7)) | add(box(2.2, 5.2, 1.0, at=(9.0, 0, 5.3)))
piers = _pier_l | add(_pier_c) | add(_pier_r) | mat("ms_pier", color=(0.64, 0.69, 0.76), roughness=0.74)

# Ground-to-concourse pedestrian escalator/stair entry foyers flanking station
entry_wings = union([
  box(4.4, 3.6, 5.8, at=(-9.8, -5.8, 2.9)) | bevel(top_rim, 0.25, segs=2),
  box(4.4, 3.6, 5.8, at=(9.8, 5.8, 2.9)) | bevel(top_rim, 0.25, segs=2),
]) | mat("ms_entry", color=(0.86, 0.90, 0.96), roughness=0.45)

# Continuous elevated concrete viaduct deck extending beyond both platform ends
viaduct_deck = box(34.0, 9.6, 1.35, at=(0, 0, 6.2))
  | mat("ms_deck", color=(0.78, 0.83, 0.89), roughness=0.58)

# Sleek modern silver-blue Metro train emerging cleanly along the platform track
train_body = box(29.0, 2.9, 3.0, at=(1.8, -1.6, 8.35))
  | bevel(sharp, 0.35, segs=2)
  | mat("ms_train_silver", color=(0.95, 0.97, 0.99), metallic=0.45, roughness=0.22)
train_stripe = box(29.2, 3.02, 0.52, at=(1.8, -1.6, 8.15))
  | mat("ms_train_stripe", color=(0.06, 0.42, 0.92), metallic=0.35, roughness=0.25)
train_headlight = box(0.28, 2.1, 0.45, at=(16.3, -1.6, 8.6))
  | mat("ms_train_glow", color=(1.0, 0.96, 0.72), emissive=(1.0, 0.92, 0.55), emissive_strength=2.2)

# Glass-walled elevated station concourse + warm platform light strip
concourse_glass = box(23.5, 9.2, 4.6, at=(0, 0, 9.15))
  | mat("ms_glass_wall", color=(0.56, 0.82, 0.98), roughness=0.12, transmission=0.60, alpha=0.78)
platform_glow = box(24.0, 9.7, 0.35, at=(0, 0, 7.05))
  | mat("ms_led_strip", color=(0.24, 0.80, 1.0), emissive=(0.18, 0.72, 1.0), emissive_strength=1.5)

# Structural royal-blue fascia band + steel arch ribs
fascia_band = box(25.2, 10.6, 0.85, at=(0, 0, 11.45))
  | bevel(vertical, 0.3, segs=1)
  | mat("ms_blue_fascia", color=(0.08, 0.40, 0.90), metallic=0.42, roughness=0.26)
arch_ribs = union([
  box(0.55, 11.4, 1.75, at=(-10.0, 0, 12.65)) | bevel(top_rim, 0.45, segs=3),
  box(0.55, 11.4, 1.75, at=(-5.0, 0, 12.65)) | bevel(top_rim, 0.45, segs=3),
  box(0.55, 11.4, 1.75, at=(0.0, 0, 12.65)) | bevel(top_rim, 0.45, segs=3),
  box(0.55, 11.4, 1.75, at=(5.0, 0, 12.65)) | bevel(top_rim, 0.45, segs=3),
  box(0.55, 11.4, 1.75, at=(10.0, 0, 12.65)) | bevel(top_rim, 0.45, segs=3),
]) | mat("ms_steel_rib", color=(0.82, 0.87, 0.93), metallic=0.72, roughness=0.28)

# Multi-tier aero-wing canopy roof + clear central skylight spine + Metro roof fin
canopy_roof = box(25.8, 11.0, 1.15, at=(0, 0, 12.35))
  | bevel(top_rim, 0.50, segs=3)
  | mat("ms_canopy_silver", color=(0.91, 0.94, 0.98), metallic=0.38, roughness=0.24)
skylight = box(21.0, 3.8, 1.10, at=(0, 0, 13.15))
  | bevel(top_rim, 0.45, segs=3)
  | mat("ms_skylight_cyan", color=(0.48, 0.84, 1.0), roughness=0.06, transmission=0.72, alpha=0.84)
metro_fin = box(5.4, 0.55, 2.2, at=(0, -5.2, 13.8))
  | bevel(top_rim, 0.2, segs=2)
  | mat("ms_fin_blue", color=(0.06, 0.36, 0.88), metallic=0.4, roughness=0.25)
""",
    "train_station": HELPERS + """
platform = box(28, 12.5, 1.2, at=(0, 0, 0.6)) | mat("ts_plat", color=(0.76, 0.78, 0.80), roughness=0.78)
body = box(23, 9.8, 6.2, at=(0, 0, 4.2)) | mat("ts_facade", color=(0.95, 0.90, 0.80), roughness=0.68)
clock_tower = box(3.8, 3.8, 12.5, at=(0, -3.2, 6.25)) | mat("ts_tower", color=(0.92, 0.85, 0.72), roughness=0.65)
roof = box(25.5, 11.2, 1.8, at=(0, 0, 8.0)) | bevel(top_rim, 0.65, segs=3)
  | mat("ts_emerald", color=(0.06, 0.58, 0.42), metallic=0.22, roughness=0.42)
spire = cone(2.5, 0.25, 4.2, segs=4, z0=12.4) | rot(0, 0, 45) | move(0, -3.2, 0) | mat("ts_spire", color=(0.04, 0.46, 0.34), roughness=0.38)
""",
    "corporate_tower": HELPERS + """
podium = box(18, 14, 4.2, at=(0, 0, 2.1)) | mat("ct_podium", color=(0.76, 0.82, 0.88), roughness=0.35)
tower_a = box(12.5, 11.5, 29.0, at=(0, 0, 16.5))
  | bevel(vertical, 0.8, segs=1)
  | mat("ct_glass", color=(0.14, 0.48, 0.80), metallic=0.80, roughness=0.14)
tower_b = box(8.5, 9.5, 21.0, at=(5.5, -2.0, 12.0))
  | bevel(vertical, 0.5, segs=1)
  | mat("ct_glass_deep", color=(0.18, 0.36, 0.65), metallic=0.82, roughness=0.16)
crown = box(13.1, 12.1, 1.2, at=(0, 0, 31.3))
  | mat("ct_glow", color=(0.16, 0.86, 1.0), emissive=(0.14, 0.80, 1.0), emissive_strength=1.6)
""",
    "school_campus": HELPERS + """
_wa = box(22, 6.2, 6.8, at=(0, -4.2, 3.4))
_wb = box(6.2, 13.0, 6.8, at=(-7.9, 1.8, 3.4))
_wc = box(6.2, 13.0, 6.8, at=(7.9, 1.8, 3.4))
walls = _wa | add(_wb) | add(_wc) | mat("sc_cream", color=(0.95, 0.89, 0.79), roughness=0.72)
_ra = box(23.0, 7.2, 1.3, at=(0, -4.2, 7.4))
_rb = box(7.2, 14.0, 1.3, at=(-7.9, 1.8, 7.4))
_rc = box(7.2, 14.0, 1.3, at=(7.9, 1.8, 7.4))
roof = _ra | add(_rb) | add(_rc) | mat("sc_indigo", color=(0.29, 0.28, 0.86), roughness=0.45)
""",
    "mall": HELPERS + """
body = box(22, 15, 10.2, at=(0, 0, 5.1))
  | bevel(top_rim, 0.55, segs=2)
  | mat("mall_warm", color=(0.94, 0.63, 0.42), roughness=0.46)
band = box(22.6, 15.6, 1.2, at=(0, 0, 8.6))
  | mat("mall_gold", color=(0.96, 0.78, 0.28), metallic=0.65, roughness=0.28)
skylight = box(14.5, 7.2, 2.8, at=(0, 0, 11.2))
  | bevel(top_rim, 1.3, segs=3)
  | mat("mall_glass", color=(0.56, 0.88, 0.98), roughness=0.08, transmission=0.68, alpha=0.86)
""",
}


def make_transparent_sprite(raw_path: Path, out_path: Path) -> None:
    """Border flood-fill background removal preserving internal white marble/highlights."""
    img = Image.open(raw_path).convert("RGBA")
    w, h = img.size
    px = img.load()

    # Clear top-left "ISO" studio label region into the uniform background color first
    bg = px[w - 2, h - 2][:3]
    for yy in range(min(34, h)):
        for xx in range(min(72, w)):
            px[xx, yy] = (bg[0], bg[1], bg[2], 255)

    def near_bg(rgb):
        return (
            abs(rgb[0] - bg[0]) <= 14
            and abs(rgb[1] - bg[1]) <= 14
            and abs(rgb[2] - bg[2]) <= 14
        )

    visited = [[False] * w for _ in range(h)]
    q: deque[tuple[int, int]] = deque()

    for x in range(w):
        for y in (0, h - 1):
            if not visited[y][x] and near_bg(px[x, y][:3]):
                visited[y][x] = True
                q.append((x, y))
    for y in range(h):
        for x in (0, w - 1):
            if not visited[y][x] and near_bg(px[x, y][:3]):
                visited[y][x] = True
                q.append((x, y))

    while q:
        x, y = q.popleft()
        px[x, y] = (0, 0, 0, 0)
        for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            if 0 <= nx < w and 0 <= ny < h and not visited[ny][nx]:
                if near_bg(px[nx, ny][:3]):
                    visited[ny][nx] = True
                    q.append((nx, ny))

    # Tight auto-crop with clean 8px margin
    bbox = img.getbbox()
    if bbox:
        pad = 8
        crop = (
            max(0, bbox[0] - pad),
            max(0, bbox[1] - pad),
            min(w, bbox[2] + pad),
            min(h, bbox[3] + pad),
        )
        img = img.crop(crop)

    img.save(out_path, optimize=True)


def main() -> None:
    for name, src in MODELS.items():
        sculta_path = OUT_DIR / f"{name}.sculta"
        glb_path = OUT_DIR / f"{name}.glb"
        raw_png = OUT_DIR / f"{name}_raw.png"
        out_png = OUT_DIR / f"{name}.png"
        sculta_path.write_text(src.strip() + "\n", encoding="utf-8")

        cmd = [
            "npx", "-y", "sculta-3d", "eval",
            "--strict", "--scene",
            "--out", str(glb_path),
            "--render", str(raw_png),
            "--view", "iso",
            "--size", "512",
            str(sculta_path),
        ]
        print(f"[Sculta] Generating {name}...")
        subprocess.run(cmd, check=True, shell=True)
        make_transparent_sprite(raw_png, out_png)
        raw_png.unlink(missing_ok=True)
        print(f"  -> {out_png.name} ({out_png.stat().st_size} B), {glb_path.name} ({glb_path.stat().st_size} B)")


if __name__ == "__main__":
    main()
