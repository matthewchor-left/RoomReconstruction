#!/usr/bin/env python3
"""
External display (monitor / TV) AprilTag registry for ARKit image tracking.

Problem
-------
An iPhone runs ARKit and must recover the 3D size and pose of an EXTERNAL
screen (computer monitor, TV) running the viewer/server.

The server cannot know its physical size from software alone. Your hack:

  1. Server UI lists monitor/TV size classes (16:9 assumed).
  2. User picks their display class (or it is configured once).
  3. Server shows the matching AprilTag (tag36h11 ID = class ID) at a fixed
     pixel size and position on the display.
  4. iPhone registers every tag image with the physical width that tag has
     ON THAT display class (computed below).
  5. ARKit detects the tag -> anchor pose + which class matched.
  6. From class dimensions + tag placement on screen, derive full display plane.

ARKit settings
--------------
  automaticImageScaleEstimationEnabled = false

  Each ARReferenceImage.physicalWidth must equal the real-world width of the
  square tag as rendered on the user's actual monitor for that class.

Run
---
    python3 external_display_apriltag_registry.py
    python3 external_display_apriltag_registry.py --tag-fraction 0.12
    python3 external_display_apriltag_registry.py --csv registry.csv
"""

from __future__ import annotations

import argparse
import csv
import math
from dataclasses import dataclass

INCH_TO_M = 0.0254
APRILTAG36H11_MAX_ID = 586

# Viewing distance guidance (phone camera -> display).
# Tags on large TVs can be smaller in *fraction* but still huge in cm.
MIN_TAG_WIDTH_M_TV = 0.06       # 6 cm at 2-3 m
MIN_TAG_WIDTH_M_MONITOR = 0.05  # 5 cm at 0.5-1.5 m
COMFORT_TAG_WIDTH_M = 0.08

DEFAULT_DISPLAY_WIDTH_PX = 1920   # server fullscreen layout width
DEFAULT_TAG_U = 0.5               # tag center, normalized screen coords (0..1)
DEFAULT_TAG_V = 0.5


@dataclass(frozen=True)
class DisplayClass:
    class_id: int
    name: str
    diagonal_in: float
    category: str  # "monitor" | "tv"
    aspect_w: int = 16
    aspect_h: int = 9
    notes: str = ""


# Common consumer monitor / TV diagonal buckets (16:9).
# ~20 classes covers the vast majority of setups; tag36h11 has 587 IDs.
DEFAULT_DISPLAY_CLASSES: tuple[DisplayClass, ...] = (
    # Desktop monitors
    DisplayClass(0, "monitor_22", 21.5, "monitor", notes='21.5" office'),
    DisplayClass(1, "monitor_24", 23.8, "monitor", notes='23.8" very common'),
    DisplayClass(2, "monitor_24_std", 24.0, "monitor", notes='24"'),
    DisplayClass(3, "monitor_27", 27.0, "monitor", notes='27" common'),
    DisplayClass(4, "monitor_28", 28.0, "monitor", notes='28"'),
    DisplayClass(5, "monitor_32", 32.0, "monitor", notes='32" desk'),
    DisplayClass(6, "monitor_34_uw", 34.0, "monitor", aspect_w=21, aspect_h=9, notes="34\" ultrawide"),
    DisplayClass(7, "monitor_43", 43.0, "monitor", notes='43" desk / small TV'),
    # TVs / large displays
    DisplayClass(8, "tv_32", 32.0, "tv"),
    DisplayClass(9, "tv_40", 40.0, "tv"),
    DisplayClass(10, "tv_43", 43.0, "tv"),
    DisplayClass(11, "tv_50", 50.0, "tv"),
    DisplayClass(12, "tv_55", 55.0, "tv", notes="most common living-room TV"),
    DisplayClass(13, "tv_58", 58.0, "tv"),
    DisplayClass(14, "tv_65", 65.0, "tv"),
    DisplayClass(15, "tv_75", 75.0, "tv"),
    DisplayClass(16, "tv_85", 85.0, "tv"),
    DisplayClass(17, "tv_98", 98.0, "tv", notes="large format"),
)


def display_physical_size_m(diagonal_in: float, aspect_w: int, aspect_h: int) -> tuple[float, float]:
    """Return (width_m, height_m) of the visible 16:9 (or custom) panel."""
    diag_m = diagonal_in * INCH_TO_M
    height_m = diag_m / math.sqrt(aspect_w**2 + aspect_h**2) * aspect_h
    width_m = height_m * aspect_w / aspect_h
    return width_m, height_m


def tag_physical_width_m(screen_width_m: float, screen_width_px: float, tag_pixels: float) -> float:
    return tag_pixels / screen_width_px * screen_width_m


def tag_center_offset_from_screen_center_m(
    screen_width_m: float,
    screen_height_m: float,
    tag_width_m: float,
    tag_u: float,
    tag_v: float,
) -> tuple[float, float]:
    """
    Offset from screen center to tag center, in screen plane coords (x right, y up), meters.

    u,v are normalized 0..1 from bottom-left of the display (match typical UI layout).
      u=0 left, u=1 right; v=0 bottom, v=1 top.
    """
    tag_cx = (tag_u - 0.5) * screen_width_m
    tag_cy = (tag_v - 0.5) * screen_height_m
    return tag_cx, tag_cy


@dataclass(frozen=True)
class RegistryRow:
    class_id: int
    name: str
    category: str
    diagonal_in: float
    aspect: str
    display_width_m: float
    display_height_m: float
    display_width_px: int
    tag_pixels: int
    tag_width_m: float
    tag_u: float
    tag_v: float
    tag_offset_x_m: float
    tag_offset_y_m: float
    apriltag_id: int
    status: str
    notes: str


def build_registry(
    classes: tuple[DisplayClass, ...],
    display_width_px: int,
    tag_pixels: int,
    tag_u: float,
    tag_v: float,
) -> list[RegistryRow]:
    rows: list[RegistryRow] = []
    for display in classes:
        if display.class_id > APRILTAG36H11_MAX_ID:
            raise ValueError(f"class_id {display.class_id} > {APRILTAG36H11_MAX_ID}")

        dw, dh = display_physical_size_m(display.diagonal_in, display.aspect_w, display.aspect_h)
        tw = tag_physical_width_m(dw, display_width_px, tag_pixels)
        ox, oy = tag_center_offset_from_screen_center_m(dw, dh, tw, tag_u, tag_v)

        min_w = MIN_TAG_WIDTH_M_TV if display.category == "tv" else MIN_TAG_WIDTH_M_MONITOR
        if tw < min_w:
            status = f"WARN: tag < {min_w*100:.0f} cm — increase --tag-fraction"
        elif tw < COMFORT_TAG_WIDTH_M:
            status = "OK (marginal)"
        else:
            status = "OK"

        rows.append(
            RegistryRow(
                class_id=display.class_id,
                name=display.name,
                category=display.category,
                diagonal_in=display.diagonal_in,
                aspect=f"{display.aspect_w}:{display.aspect_h}",
                display_width_m=dw,
                display_height_m=dh,
                display_width_px=display_width_px,
                tag_pixels=tag_pixels,
                tag_width_m=tw,
                tag_u=tag_u,
                tag_v=tag_v,
                tag_offset_x_m=ox,
                tag_offset_y_m=oy,
                apriltag_id=display.class_id,
                status=status,
                notes=display.notes,
            )
        )
    return rows


def print_report(rows: list[RegistryRow], tag_pixels: int, display_width_px: int) -> None:
    print("External display AprilTag registry (ARKit on phone -> monitor/TV pose)")
    print("=" * 80)
    print(f"Server layout width: {display_width_px}px")
    print(f"Tag: {tag_pixels}px square")
    print(f"Classes: {len(rows)}  |  tag36h11 IDs 0..{len(rows)-1}")
    print()
    print(
        f"{'ID':>3}  {'name':<16}  {'cat':<7}  {'diag':>5}  "
        f"{'display (cm)':>14}  {'tag (cm)':>8}  status"
    )
    print("-" * 80)
    for r in rows:
        disp = f"{r.display_width_m*100:.0f}x{r.display_height_m*100:.0f}"
        print(
            f"{r.apriltag_id:3d}  {r.name:<16}  {r.category:<7}  {r.diagonal_in:5.1f}\"  "
            f"{disp:>14}  {r.tag_width_m*100:5.1f}  {r.status}"
        )

    print()
    print("ARKit ARReferenceImage registration (automaticImageScaleEstimation = OFF):")
    for r in rows:
        print(
            f"  tag36h11_{r.apriltag_id:03d}  physicalWidth={r.tag_width_m:.4f} m  "
            f"// {r.diagonal_in}\" {r.category} display={r.display_width_m*100:.1f}x{r.display_height_m*100:.1f} cm"
        )

    print()
    print("Full display plane from ARImageAnchor (tag flat on screen, facing camera):")
    print("  screen_width_m, screen_height_m from matched class row")
    print("  tag offset from screen center (screen plane x=right, y=up):")
    for r in rows[:5]:
        print(
            f"    {r.name}: offset=({r.tag_offset_x_m:+.3f}, {r.tag_offset_y_m:+.3f}) m"
        )
    print("    ...")
    print()
    print("  T_screen = T_tag * Translate(-offset_x, -offset_y, 0)")
    print("  Screen corners at ±width/2, ±height/2 in screen local frame.")

    warned = [r for r in rows if r.status.startswith("WARN")]
    if warned:
        smallest = min(r.display_width_m for r in warned)
        need_px = math.ceil(MIN_TAG_WIDTH_M_MONITOR / smallest * display_width_px)
        print()
        print(f"WARNING: {len(warned)} classes below minimum tag size.")
        print(f"Try --tag-fraction 0.15 or higher (need ~{need_px}px on {display_width_px}px layout).")


def write_csv(path: str, rows: list[RegistryRow]) -> None:
    fields = [
        "class_id", "name", "category", "diagonal_in", "aspect",
        "display_width_m", "display_height_m", "display_width_px",
        "tag_pixels", "tag_width_m", "tag_u", "tag_v",
        "tag_offset_x_m", "tag_offset_y_m", "apriltag_id", "status", "notes",
    ]
    with open(path, "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=fields)
        w.writeheader()
        for r in rows:
            w.writerow({
                "class_id": r.class_id,
                "name": r.name,
                "category": r.category,
                "diagonal_in": r.diagonal_in,
                "aspect": r.aspect,
                "display_width_m": f"{r.display_width_m:.6f}",
                "display_height_m": f"{r.display_height_m:.6f}",
                "display_width_px": r.display_width_px,
                "tag_pixels": r.tag_pixels,
                "tag_width_m": f"{r.tag_width_m:.6f}",
                "tag_u": r.tag_u,
                "tag_v": r.tag_v,
                "tag_offset_x_m": f"{r.tag_offset_x_m:.6f}",
                "tag_offset_y_m": f"{r.tag_offset_y_m:.6f}",
                "apriltag_id": r.apriltag_id,
                "status": r.status,
                "notes": r.notes,
            })


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--display-width-px", type=int, default=DEFAULT_DISPLAY_WIDTH_PX)
    p.add_argument("--tag-fraction", type=float, default=0.12,
                   help="Tag width as fraction of display width (default 12%%).")
    p.add_argument("--tag-pixels", type=int, default=None)
    p.add_argument("--tag-u", type=float, default=DEFAULT_TAG_U,
                   help="Tag center horizontal position 0..1 (0=left).")
    p.add_argument("--tag-v", type=float, default=DEFAULT_TAG_V,
                   help="Tag center vertical position 0..1 (0=bottom).")
    p.add_argument("--csv", type=str, default=None)
    args = p.parse_args()

    tag_pixels = args.tag_pixels or max(1, round(args.display_width_px * args.tag_fraction))
    rows = build_registry(
        DEFAULT_DISPLAY_CLASSES,
        display_width_px=args.display_width_px,
        tag_pixels=tag_pixels,
        tag_u=args.tag_u,
        tag_v=args.tag_v,
    )
    print_report(rows, tag_pixels, args.display_width_px)
    if args.csv:
        write_csv(args.csv, rows)
        print(f"\nWrote {args.csv}")


if __name__ == "__main__":
    main()
