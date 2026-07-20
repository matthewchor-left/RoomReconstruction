#!/usr/bin/env python3
"""Receive RoomReconstruction room batches and visualize them in real time."""

from __future__ import annotations

import argparse
import json
import math
import socket
import threading
from dataclasses import dataclass, field
from http.server import BaseHTTPRequestHandler, HTTPServer
from typing import Any, Callable


@dataclass
class RoomState:
    session_id: str | None = None
    points: dict[int, list[float]] = field(default_factory=dict)
    frame_points: list[list[float]] = field(default_factory=list)
    planes: list[dict[str, Any]] = field(default_factory=list)
    playground: dict[str, Any] = field(default_factory=dict)
    session: dict[str, Any] = field(default_factory=dict)
    last_add_count: int = 0
    last_remove_count: int = 0


class RoomStateStore:
    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._state = RoomState()
        self._version = 0
        self.on_update: Callable[[], None] | None = None

    def apply_batch(self, batch: dict[str, Any]) -> None:
        with self._lock:
            _apply_batch(self._state, batch)
            self._version += 1
        if self.on_update is not None:
            try:
                self.on_update()
            except Exception as exc:
                print(f"viz refresh scheduling failed: {exc}")

    def snapshot(self) -> tuple[RoomState, int]:
        with self._lock:
            return copy_room_state(self._state), self._version


def copy_room_state(state: RoomState) -> RoomState:
    return RoomState(
        session_id=state.session_id,
        points=dict(state.points),
        frame_points=list(state.frame_points),
        planes=list(state.planes),
        playground=dict(state.playground),
        session=dict(state.session),
        last_add_count=state.last_add_count,
        last_remove_count=state.last_remove_count,
    )


def _apply_batch(state: RoomState, batch: dict[str, Any]) -> None:
    session_id = batch.get("sessionId")
    if session_id and session_id != state.session_id:
        state.session_id = session_id
        state.points = {}

    add_count = 0
    remove_count = 0
    for op in batch.get("pointOps", []):
        kind = op.get("kind")
        if kind == "addPoints":
            for point in op.get("points", []):
                point_id = int(point["id"])
                state.points[point_id] = point["position"]
                add_count += 1
        elif kind == "removePoints":
            for point_id in op.get("ids", []):
                state.points.pop(int(point_id), None)
                remove_count += 1

    state.last_add_count = add_count
    state.last_remove_count = remove_count
    state.frame_points = list(batch.get("framePoints", []))
    state.planes = list(batch.get("planes", []))
    state.playground = batch.get("objects", {}).get("playground", {})
    state.session = batch.get("session", {})


def guess_lan_ip() -> str:
    # ponytail: one UDP trick; fails offline → fall back to localhost
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
            sock.connect(("8.8.8.8", 80))
            return sock.getsockname()[0]
    except OSError:
        return "127.0.0.1"


def phone_urls(host: str, port: int) -> list[str]:
    paths = ("/api/v1/room",)
    if host != "0.0.0.0":
        return [f"http://{host}:{port}{path}" for path in paths]
    lan = guess_lan_ip()
    return [f"http://{lan}:{port}{path}" for path in paths]


def log_batch(batch: dict[str, Any]) -> None:
    planes = batch.get("planes", [])
    playground = batch.get("objects", {}).get("playground", {})
    frame_points = batch.get("framePoints", [])
    session = batch.get("session", {})
    point_ops = batch.get("pointOps", [])
    add_count = sum(len(op.get("points", [])) for op in point_ops if op.get("kind") == "addPoints")
    remove_count = sum(len(op.get("ids", [])) for op in point_ops if op.get("kind") == "removePoints")

    print(
        f"batch v={batch.get('protocolVersion')} seq={batch.get('sequence')} "
        f"session={batch.get('sessionId')} "
        f"tracking={session.get('trackingState')} "
        f"mapping={session.get('worldMappingStatus')} "
        f"planes={len(planes)} "
        f"pointOps=+{add_count}/-{remove_count} "
        f"framePoints={len(frame_points)} "
        f"playground_detected={playground.get('detected')} "
        f"playground_tracked={playground.get('tracked')}"
    )
    if playground.get("error"):
        print(f"  playground error: {playground['error']}")


def make_handler(store: RoomStateStore) -> type[BaseHTTPRequestHandler]:
    class RoomBatchHandler(BaseHTTPRequestHandler):
        def log_message(self, fmt: str, *args) -> None:
            print(f"[{self.log_date_time_string()}] {fmt % args}")

        def do_GET(self) -> None:
            if self.path == "/api/health":
                self._json(200, {"ok": True})
                return
            self._json(404, {"error": "not_found"})

        def do_POST(self) -> None:
            if self.path != "/api/v1/room":
                self._json(404, {"error": "not_found"})
                return

            length = int(self.headers.get("Content-Length", "0"))
            raw = self.rfile.read(length) if length else b"{}"
            try:
                batch = json.loads(raw.decode("utf-8"))
            except json.JSONDecodeError:
                self._json(400, {"error": "invalid_json"})
                return

            store.apply_batch(batch)
            log_batch(batch)
            world_point_count = len(store.snapshot()[0].points)
            self._json(200, {"ok": True, "worldPointCount": world_point_count})

        def _json(self, code: int, payload: dict[str, Any]) -> None:
            body = json.dumps(payload).encode("utf-8")
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

    return RoomBatchHandler


# Matches RoomReconstruction/PlaneVisualizationStyle.swift (iOS system colors + alphas).
_SELECTED_ALPHA = 0.40
_CLASSIFIED_ALPHA = 0.22
_FALLBACK_ALPHA = 0.15

_IOS_PLANE_COLORS: dict[str, tuple[float, float, float, float]] = {
    "Floor": (0.204, 0.780, 0.349, _CLASSIFIED_ALPHA),
    "Table": (1.000, 0.584, 0.000, _CLASSIFIED_ALPHA),
    "Wall": (0.686, 0.322, 0.871, _CLASSIFIED_ALPHA),
    "Ceiling": (0.196, 0.678, 0.902, _CLASSIFIED_ALPHA),
    "Door": (0.635, 0.518, 0.369, _CLASSIFIED_ALPHA),
    "Window": (0.188, 0.690, 0.780, _CLASSIFIED_ALPHA),
    "Seat": (1.000, 0.800, 0.000, _CLASSIFIED_ALPHA),
    "Horizontal plane": (0.557, 0.557, 0.576, _FALLBACK_ALPHA),
    "Vertical plane": (0.345, 0.337, 0.839, _FALLBACK_ALPHA),
}


def _plane_color(plane: dict[str, Any]) -> tuple[float, float, float, float]:
    if plane.get("isSelectedFloor"):
        return _IOS_PLANE_COLORS["Floor"][:3] + (_SELECTED_ALPHA,)

    classification = plane.get("classification", "")
    if classification in _IOS_PLANE_COLORS:
        return _IOS_PLANE_COLORS[classification]

    if plane.get("alignment") == "vertical":
        return _IOS_PLANE_COLORS["Vertical plane"]
    return _IOS_PLANE_COLORS["Horizontal plane"]


def _transform_point_col_major(matrix: list[float], point: list[float]) -> list[float]:
    x, y, z = point
    return [
        matrix[0] * x + matrix[4] * y + matrix[8] * z + matrix[12],
        matrix[1] * x + matrix[5] * y + matrix[9] * z + matrix[13],
        matrix[2] * x + matrix[6] * y + matrix[10] * z + matrix[14],
    ]


def _rotate_y(point: list[float], angle: float) -> list[float]:
    x, y, z = point
    cosine = math.cos(angle)
    sine = math.sin(angle)
    return [x * cosine + z * sine, y, -x * sine + z * cosine]


def _horizontal_plane_corners_legacy(plane: dict[str, Any]) -> list[list[float]]:
    px, py, pz = plane["position"]
    hw = plane["extent"]["width"] * 0.5
    hd = plane["extent"]["depth"] * 0.5
    return [
        [px - hw, py, pz - hd],
        [px + hw, py, pz - hd],
        [px + hw, py, pz + hd],
        [px - hw, py, pz + hd],
    ]


def _vertical_plane_corners_legacy(plane: dict[str, Any]) -> list[list[float]]:
    px, py, pz = plane["position"]
    hw = plane["extent"]["width"] * 0.5
    hh = plane["extent"]["depth"] * 0.5
    return [
        [px - hw, py - hh, pz],
        [px + hw, py - hh, pz],
        [px + hw, py + hh, pz],
        [px - hw, py + hh, pz],
    ]


def _local_vertex_to_world(
    vertex: list[float],
    transform: list[float],
    center: list[float],
    rotation_y: float,
) -> list[float]:
    rotated = _rotate_y(vertex, rotation_y)
    local = [
        rotated[0] + center[0],
        rotated[1] + center[1],
        rotated[2] + center[2],
    ]
    return _transform_point_col_major(transform, local)


def _plane_pose(plane: dict[str, Any]) -> tuple[list[float], list[float], float] | None:
    transform = plane.get("transform")
    if not (isinstance(transform, list) and len(transform) == 16):
        return None
    center = plane.get("center", [0.0, 0.0, 0.0])
    rotation_y = float(plane.get("rotationOnYAxis", 0.0))
    return transform, center, rotation_y


def _plane_world_vertices(plane: dict[str, Any]) -> list[list[float]]:
    geometry = plane.get("geometry")
    pose = _plane_pose(plane)
    if (
        pose is not None
        and isinstance(geometry, dict)
        and geometry.get("vertices")
    ):
        transform, center, rotation_y = pose
        return [
            _local_vertex_to_world(vertex, transform, center, rotation_y)
            for vertex in geometry["vertices"]
        ]

    return _plane_extent_corners_world(plane)


def _plane_world_triangles(plane: dict[str, Any]) -> list[list[list[float]]]:
    geometry = plane.get("geometry")
    pose = _plane_pose(plane)
    if (
        pose is not None
        and isinstance(geometry, dict)
        and geometry.get("vertices")
        and geometry.get("triangleIndices")
    ):
        transform, center, rotation_y = pose
        world_vertices = [
            _local_vertex_to_world(vertex, transform, center, rotation_y)
            for vertex in geometry["vertices"]
        ]
        indices = geometry["triangleIndices"]
        triangles: list[list[list[float]]] = []
        vertex_count = len(world_vertices)
        for index in range(0, len(indices) - 2, 3):
            i0, i1, i2 = indices[index], indices[index + 1], indices[index + 2]
            if (
                i0 < 0
                or i1 < 0
                or i2 < 0
                or i0 >= vertex_count
                or i1 >= vertex_count
                or i2 >= vertex_count
            ):
                continue
            triangles.append([world_vertices[i0], world_vertices[i1], world_vertices[i2]])
        if triangles:
            return triangles

    return [_plane_extent_corners_world(plane)]


def _convex_hull_xz(points: list[tuple[float, float]]) -> list[tuple[float, float]]:
    if len(points) <= 2:
        return points

    unique = sorted(set(points))
    if len(unique) <= 2:
        return unique

    def cross(origin: tuple[float, float], a: tuple[float, float], b: tuple[float, float]) -> float:
        return (a[0] - origin[0]) * (b[1] - origin[1]) - (a[1] - origin[1]) * (b[0] - origin[0])

    lower: list[tuple[float, float]] = []
    for point in unique:
        while len(lower) >= 2 and cross(lower[-2], lower[-1], point) <= 0:
            lower.pop()
        lower.append(point)

    upper: list[tuple[float, float]] = []
    for point in reversed(unique):
        while len(upper) >= 2 and cross(upper[-2], upper[-1], point) <= 0:
            upper.pop()
        upper.append(point)

    return lower[:-1] + upper[:-1]


def _plane_footprint_xz(plane: dict[str, Any]) -> list[tuple[float, float]]:
    world_vertices = _plane_world_vertices(plane)
    projected = [(vertex[0], vertex[2]) for vertex in world_vertices]
    hull = _convex_hull_xz(projected)
    return hull if len(hull) >= 3 else projected


def _plane_extent_corners_world(plane: dict[str, Any]) -> list[list[float]]:
    """World-space extent rectangle matching iOS PlaneMeshFactory fallback."""
    pose = _plane_pose(plane)
    if pose is None:
        return (
            _horizontal_plane_corners_legacy(plane)
            if plane.get("alignment") == "horizontal"
            else _vertical_plane_corners_legacy(plane)
        )

    transform, center, rotation_y = pose
    width = float(plane["extent"]["width"])
    depth = float(plane["extent"]["depth"])
    half_width = width * 0.5
    half_depth = depth * 0.5

    local_corners = [
        [-half_width, 0.0, -half_depth],
        [half_width, 0.0, -half_depth],
        [half_width, 0.0, half_depth],
        [-half_width, 0.0, half_depth],
    ]

    return [
        _local_vertex_to_world(corner, transform, center, rotation_y)
        for corner in local_corners
    ]


def _playground_corners(playground: dict[str, Any]) -> list[list[float]] | None:
    if not playground.get("detected"):
        return None
    extent = playground.get("extent")
    if not extent:
        return None

    center = playground.get("center") or [0.0, 0.0, 0.0]
    cx, cy, cz = center[0], center[1], center[2]
    hx, hy, hz = extent[0] * 0.5, extent[1] * 0.5, extent[2] * 0.5
    local_corners = [
        [cx - hx, cy - hy, cz - hz],
        [cx + hx, cy - hy, cz - hz],
        [cx + hx, cy + hy, cz - hz],
        [cx - hx, cy + hy, cz - hz],
        [cx - hx, cy - hy, cz + hz],
        [cx + hx, cy - hy, cz + hz],
        [cx + hx, cy + hy, cz + hz],
        [cx - hx, cy + hy, cz + hz],
    ]

    transform = playground.get("transform")
    if isinstance(transform, list) and len(transform) == 16:
        return [_transform_point_col_major(transform, corner) for corner in local_corners]

    position = playground.get("position")
    if not position:
        return None

    px, py, pz = position
    return [
        [px + corner[0], py + corner[1], pz + corner[2]]
        for corner in local_corners
    ]


def _box_faces(corners: list[list[float]]) -> list[list[list[float]]]:
    c = corners
    return [
        [c[0], c[1], c[2], c[3]],
        [c[4], c[5], c[6], c[7]],
        [c[0], c[1], c[5], c[4]],
        [c[3], c[2], c[6], c[7]],
        [c[0], c[3], c[7], c[4]],
        [c[1], c[2], c[6], c[5]],
    ]


def _arkit_to_plot3d(point: list[float]) -> list[float]:
    """ARKit is Y-up; matplotlib 3D draws Z as screen-up — map (x, y, z) → (x, z, y)."""
    x, y, z = point
    return [x, z, y]


def _arkit_points_to_plot3d(points: list[list[float]]) -> tuple[list[float], list[float], list[float]]:
    if not points:
        return [], [], []
    xs, ys, zs = zip(*(_arkit_to_plot3d(point) for point in points))
    return list(xs), list(ys), list(zs)


def _arkit_mesh_to_plot3d(mesh: list[list[list[float]]]) -> list[list[list[float]]]:
    return [[_arkit_to_plot3d(vertex) for vertex in triangle] for triangle in mesh]


class RoomVisualizer:
    def __init__(self, store: RoomStateStore) -> None:
        try:
            import matplotlib.pyplot as plt
        except ImportError as exc:
            raise SystemExit(
                "matplotlib is required for visualization.\n"
                "  python3 -m venv .venv && source .venv/bin/activate\n"
                "  pip install -r requirements.txt"
            ) from exc

        self._plt = plt
        self.store = store
        self._last_version = -1
        self._timer = None
        self._refresh_timer = None
        self._last_good_state: RoomState | None = None
        self.fig = plt.figure(figsize=(13, 6))
        self.ax3d = self.fig.add_subplot(1, 2, 1, projection="3d")
        self.ax2d = self.fig.add_subplot(1, 2, 2)
        self.fig.canvas.manager.set_window_title("RoomReconstruction room viewer")
        self._status = self.fig.text(0.5, 0.02, "Waiting for first batch…", ha="center", fontsize=10)
        store.on_update = self._request_refresh

    def start(self) -> None:
        self._plt.tight_layout(rect=(0, 0.05, 1, 1))
        # ponytail: canvas timer (not FuncAnimation) — FuncAnimation was GC'd when unassigned
        self._timer = self.fig.canvas.new_timer(interval=250)
        self._timer.add_callback(self._poll)
        self._timer.start()
        self._poll()
        self._plt.show(block=True)

    def _request_refresh(self) -> None:
        # HTTP thread → schedule redraw on the matplotlib GUI thread.
        if self._refresh_timer is not None:
            self._refresh_timer.stop()
        self._refresh_timer = self.fig.canvas.new_timer(interval=1)
        self._refresh_timer.single_shot = True
        self._refresh_timer.add_callback(self._poll)
        self._refresh_timer.start()

    def _poll(self) -> None:
        try:
            state, version = self.store.snapshot()
            if version == self._last_version:
                return
            self._last_version = version
            if not self._draw(state) and self._last_good_state is not None:
                self._draw(self._last_good_state)
        except Exception as exc:
            print(f"viz poll failed: {exc}")

    def _clear_axes(self) -> None:
        self.ax2d.cla()
        # Repeated cla() on 3D axes breaks rendering in many matplotlib backends.
        for artist in list(self.ax3d.collections):
            artist.remove()
        for artist in list(self.ax3d.patches):
            artist.remove()
        for artist in list(self.ax3d.lines):
            artist.remove()

    def _draw(self, state: RoomState) -> bool:
        from matplotlib.patches import Polygon, Rectangle
        from mpl_toolkits.mplot3d.art3d import Poly3DCollection

        try:
            self._clear_axes()

            world_points = list(state.points.values())
            frame_points = state.frame_points
            planes = state.planes
            playground = state.playground
            session = state.session
            world_point_count = len(world_points)
            frame_point_count = len(frame_points)

            if world_points:
                xs3d, ys3d, zs3d = _arkit_points_to_plot3d(world_points)
                self.ax3d.scatter(xs3d, ys3d, zs3d, c="#bbbbbb", s=4, alpha=0.35, depthshade=False)
                self.ax2d.scatter(xs3d, ys3d, c="#bbbbbb", s=4, alpha=0.35)

            if frame_points:
                xs3d, ys3d, zs3d = _arkit_points_to_plot3d(frame_points)
                self.ax3d.scatter(xs3d, ys3d, zs3d, c="#4a90d9", s=6, alpha=0.55, depthshade=False)
                self.ax2d.scatter(xs3d, ys3d, c="#4a90d9", s=6, alpha=0.55)

            for plane in planes:
                rgba = _plane_color(plane)
                edge = (rgba[0], rgba[1], rgba[2], min(1.0, rgba[3] + 0.25))
                triangles = _arkit_mesh_to_plot3d(_plane_world_triangles(plane))

                self.ax3d.add_collection3d(
                    Poly3DCollection(
                        triangles,
                        facecolors=rgba,
                        edgecolors=edge,
                        alpha=rgba[3],
                    )
                )

                footprint = _plane_footprint_xz(plane)
                if len(footprint) >= 3:
                    self.ax2d.add_patch(
                        Polygon(
                            footprint,
                            closed=True,
                            facecolor=rgba,
                            edgecolor=edge,
                            label=plane.get("classification"),
                        )
                    )

            playground_corners = _playground_corners(playground)
            if playground_corners:
                tracked = playground.get("tracked", False)
                edge = "#e67e22" if tracked else "#f1c40f"
                faces = _arkit_mesh_to_plot3d(_box_faces(playground_corners))
                self.ax3d.add_collection3d(
                    Poly3DCollection(
                        faces,
                        facecolors="none",
                        edgecolors=edge,
                        linewidths=1.5,
                        alpha=0.9,
                    )
                )
                px, _, pz = playground["position"]
                ex, _, ez = playground["extent"]
                self.ax2d.add_patch(
                    Rectangle(
                        (px - ex * 0.5, pz - ez * 0.5),
                        ex,
                        ez,
                        fill=False,
                        edgecolor=edge,
                        linewidth=2,
                    )
                )

            self._set_equal_limits(world_points, frame_points, planes, playground)
            self.ax3d.set_xlabel("X (m)")
            self.ax3d.set_ylabel("Z (m)")
            self.ax3d.set_zlabel("Y (m)")
            self.ax3d.set_title(f"3D room (Y-up) — {world_point_count} world pts")
            self.ax3d.view_init(elev=25, azim=-60)

            self.ax2d.set_xlabel("X (m)")
            self.ax2d.set_ylabel("Z (m)")
            self.ax2d.set_title(f"Top-down — {world_point_count} world / {frame_point_count} frame")
            self.ax2d.set_aspect("equal", adjustable="box")
            self.ax2d.grid(True, alpha=0.3)

            pg = playground
            pg_line = (
                f"playground: detected={pg.get('detected')} tracked={pg.get('tracked')}"
                if not pg.get("error")
                else f"playground error: {pg.get('error')}"
            )
            self._status.set_text(
                f"tracking={session.get('trackingState')}  "
                f"mapping={session.get('worldMappingStatus')}  "
                f"planes={len(planes)}  "
                f"worldPoints={world_point_count}  "
                f"framePoints={frame_point_count} (ephemeral)  "
                f"lastOps=+{state.last_add_count}/-{state.last_remove_count}  "
                f"{pg_line}"
            )
            self.fig.canvas.draw_idle()
            self._last_good_state = state
            return True
        except Exception as exc:
            print(f"viz draw failed: {exc}")
            self._status.set_text(f"Draw error: {exc}")
            self.fig.canvas.draw_idle()
            return False

    def _set_equal_limits(
        self,
        world_points: list[list[float]],
        frame_points: list[list[float]],
        planes: list[dict[str, Any]],
        playground: dict[str, Any],
    ) -> None:
        plot_points: list[list[float]] = list(world_points)
        plot_points.extend(frame_points)

        for plane in planes:
            plot_points.extend(_plane_world_vertices(plane))

        if playground.get("detected") and playground.get("position") and playground.get("extent"):
            corners = _playground_corners(playground)
            if corners:
                plot_points.extend(corners)

        xs3d, ys3d, zs3d = _arkit_points_to_plot3d(plot_points)

        if not xs3d:
            for lim in (self.ax3d.set_xlim, self.ax3d.set_ylim, self.ax3d.set_zlim):
                lim(-1, 1)
            self.ax2d.set_xlim(-1, 1)
            self.ax2d.set_ylim(-1, 1)
            return

        pad = 0.5
        self.ax3d.set_xlim(min(xs3d) - pad, max(xs3d) + pad)
        self.ax3d.set_ylim(min(ys3d) - pad, max(ys3d) + pad)
        self.ax3d.set_zlim(min(zs3d) - pad, max(zs3d) + pad)
        self.ax2d.set_xlim(min(xs3d) - pad, max(xs3d) + pad)
        self.ax2d.set_ylim(min(ys3d) - pad, max(ys3d) + pad)


def main() -> None:
    parser = argparse.ArgumentParser(description="Receive and visualize RoomReconstruction room batches.")
    parser.add_argument("--host", default="0.0.0.0", help="bind address (default: 0.0.0.0)")
    parser.add_argument("--port", type=int, default=9527, help="bind port (default: 9527)")
    parser.add_argument("--no-viz", action="store_true", help="run HTTP server only (no matplotlib window)")
    args = parser.parse_args()

    store = RoomStateStore()
    handler = make_handler(store)
    server = HTTPServer((args.host, args.port), handler)

    urls = phone_urls(args.host, args.port)
    print("RoomReconstruction room batch server")
    print(f"Listening on http://{args.host}:{args.port}")
    print("Paste this URL into the iPhone app:")
    for url in urls:
        print(f"  {url}")
    print("Health check: GET /api/health")
    if not args.no_viz:
        print("Matplotlib viewer: opens automatically; updates on each POST")
    print()

    visualizer: RoomVisualizer | None = None
    if not args.no_viz:
        visualizer = RoomVisualizer(store)

    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()

    try:
        if args.no_viz:
            thread.join()
        else:
            assert visualizer is not None
            visualizer.start()
    except KeyboardInterrupt:
        print("\nStopped.")
    finally:
        server.shutdown()


if __name__ == "__main__":
    main()
