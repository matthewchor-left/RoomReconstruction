#!/usr/bin/env python3
"""Receive FloorDetection room batches and visualize them in real time."""

from __future__ import annotations

import argparse
import json
import socket
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer
from typing import Any, Callable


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


class BatchStore:
    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._batch: dict[str, Any] | None = None
        self._version = 0
        self.on_update: Callable[[], None] | None = None

    def update(self, batch: dict[str, Any]) -> None:
        with self._lock:
            self._batch = batch
            self._version += 1
        if self.on_update is not None:
            try:
                self.on_update()
            except Exception as exc:
                print(f"viz refresh scheduling failed: {exc}")

    def snapshot(self) -> tuple[dict[str, Any] | None, int]:
        with self._lock:
            return self._batch, self._version


def log_batch(batch: dict[str, Any]) -> None:
    planes = batch.get("planes", [])
    playground = batch.get("objects", {}).get("playground", {})
    points = batch.get("points", {}).get("worldMap", [])
    session = batch.get("session", {})

    print(
        f"batch capturedAt={batch.get('capturedAt')} "
        f"tracking={session.get('trackingState')} "
        f"mapping={session.get('worldMappingStatus')} "
        f"planes={len(planes)} "
        f"worldMapPoints={len(points)} "
        f"playground_detected={playground.get('detected')} "
        f"playground_tracked={playground.get('tracked')}"
    )
    if playground.get("error"):
        print(f"  playground error: {playground['error']}")


def make_handler(store: BatchStore) -> type[BaseHTTPRequestHandler]:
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

            store.update(batch)
            log_batch(batch)
            self._json(200, {"ok": True})

        def _json(self, code: int, payload: dict[str, Any]) -> None:
            body = json.dumps(payload).encode("utf-8")
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

    return RoomBatchHandler


def _plane_color(plane: dict[str, Any]) -> str:
    if plane.get("isSelectedFloor"):
        return "#2ecc71"
    if plane.get("alignment") == "vertical":
        return "#d4a574"
    return "#5dade2"


def _horizontal_plane_corners(plane: dict[str, Any]) -> list[list[float]]:
    px, py, pz = plane["position"]
    hw = plane["extent"]["width"] * 0.5
    hd = plane["extent"]["depth"] * 0.5
    return [
        [px - hw, py, pz - hd],
        [px + hw, py, pz - hd],
        [px + hw, py, pz + hd],
        [px - hw, py, pz + hd],
    ]


def _vertical_plane_corners(plane: dict[str, Any]) -> list[list[float]]:
    px, py, pz = plane["position"]
    hw = plane["extent"]["width"] * 0.5
    hh = plane["extent"]["depth"] * 0.5
    return [
        [px - hw, py - hh, pz],
        [px + hw, py - hh, pz],
        [px + hw, py + hh, pz],
        [px - hw, py + hh, pz],
    ]


def _playground_corners(playground: dict[str, Any]) -> list[list[float]] | None:
    if not playground.get("detected"):
        return None
    position = playground.get("position")
    extent = playground.get("extent")
    if not position or not extent:
        return None

    px, py, pz = position
    hx, hy, hz = (extent[0] * 0.5, extent[1] * 0.5, extent[2] * 0.5)
    return [
        [px - hx, py - hy, pz - hz],
        [px + hx, py - hy, pz - hz],
        [px + hx, py + hy, pz - hz],
        [px - hx, py + hy, pz - hz],
        [px - hx, py - hy, pz + hz],
        [px + hx, py - hy, pz + hz],
        [px + hx, py + hy, pz + hz],
        [px - hx, py + hy, pz + hz],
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


class RoomVisualizer:
    def __init__(self, store: BatchStore) -> None:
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
        self.fig = plt.figure(figsize=(13, 6))
        self.ax3d = self.fig.add_subplot(1, 2, 1, projection="3d")
        self.ax2d = self.fig.add_subplot(1, 2, 2)
        self.fig.canvas.manager.set_window_title("FloorDetection room viewer")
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
        batch, version = self.store.snapshot()
        if version == self._last_version:
            return
        self._last_version = version
        if batch is None:
            return
        self._draw(batch)

    def _draw(self, batch: dict[str, Any]) -> None:
        from matplotlib.patches import Rectangle
        from mpl_toolkits.mplot3d.art3d import Poly3DCollection

        self.ax3d.cla()
        self.ax2d.cla()

        points = batch.get("points", {}).get("worldMap", [])
        planes = batch.get("planes", [])
        playground = batch.get("objects", {}).get("playground", {})
        session = batch.get("session", {})

        if points:
            xs, ys, zs = zip(*points)
            self.ax3d.scatter(xs, ys, zs, c="#bbbbbb", s=4, alpha=0.35, depthshade=False)
            self.ax2d.scatter(xs, zs, c="#bbbbbb", s=4, alpha=0.35)

        for plane in planes:
            color = _plane_color(plane)
            alpha = 0.45 if plane.get("isSelectedFloor") else 0.25
            corners = (
                _horizontal_plane_corners(plane)
                if plane.get("alignment") == "horizontal"
                else _vertical_plane_corners(plane)
            )
            self.ax3d.add_collection3d(
                Poly3DCollection([corners], facecolors=color, edgecolors=color, alpha=alpha)
            )

            px, _, pz = plane["position"]
            hw = plane["extent"]["width"] * 0.5
            hd = plane["extent"]["depth"] * 0.5
            rect = Rectangle(
                (px - hw, pz - hd),
                plane["extent"]["width"],
                plane["extent"]["depth"],
                facecolor=color,
                edgecolor=color,
                alpha=alpha,
                label=plane.get("classification"),
            )
            self.ax2d.add_patch(rect)

        playground_corners = _playground_corners(playground)
        if playground_corners:
            tracked = playground.get("tracked", False)
            edge = "#e67e22" if tracked else "#f1c40f"
            faces = _box_faces(playground_corners)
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

        self._set_equal_limits(points, planes, playground)
        self.ax3d.set_xlabel("X (m)")
        self.ax3d.set_ylabel("Y (m)")
        self.ax3d.set_zlabel("Z (m)")
        self.ax3d.set_title("3D room")
        self.ax3d.view_init(elev=25, azim=-60)

        self.ax2d.set_xlabel("X (m)")
        self.ax2d.set_ylabel("Z (m)")
        self.ax2d.set_title("Top-down (floor plan)")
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
            f"planes={len(planes)}  points={len(points)}  {pg_line}"
        )
        self.fig.canvas.draw()

    def _set_equal_limits(
        self,
        points: list[list[float]],
        planes: list[dict[str, Any]],
        playground: dict[str, Any],
    ) -> None:
        xs: list[float] = []
        ys: list[float] = []
        zs: list[float] = []

        for point in points:
            xs.append(point[0])
            ys.append(point[1])
            zs.append(point[2])

        for plane in planes:
            px, py, pz = plane["position"]
            hw = plane["extent"]["width"] * 0.5
            hd = plane["extent"]["depth"] * 0.5
            xs.extend([px - hw, px + hw])
            ys.append(py)
            zs.extend([pz - hd, pz + hd])

        if playground.get("detected") and playground.get("position") and playground.get("extent"):
            px, py, pz = playground["position"]
            ex, ey, ez = playground["extent"]
            xs.extend([px - ex * 0.5, px + ex * 0.5])
            ys.extend([py - ey * 0.5, py + ey * 0.5])
            zs.extend([pz - ez * 0.5, pz + ez * 0.5])

        if not xs:
            for lim in (self.ax3d.set_xlim, self.ax3d.set_ylim, self.ax3d.set_zlim):
                lim(-1, 1)
            self.ax2d.set_xlim(-1, 1)
            self.ax2d.set_ylim(-1, 1)
            return

        pad = 0.5
        self.ax3d.set_xlim(min(xs) - pad, max(xs) + pad)
        self.ax3d.set_ylim(min(ys) - pad, max(ys) + pad)
        self.ax3d.set_zlim(min(zs) - pad, max(zs) + pad)
        self.ax2d.set_xlim(min(xs) - pad, max(xs) + pad)
        self.ax2d.set_ylim(min(zs) - pad, max(zs) + pad)


def main() -> None:
    parser = argparse.ArgumentParser(description="Receive and visualize FloorDetection room batches.")
    parser.add_argument("--host", default="0.0.0.0", help="bind address (default: 0.0.0.0)")
    parser.add_argument("--port", type=int, default=9527, help="bind port (default: 9527)")
    parser.add_argument("--no-viz", action="store_true", help="run HTTP server only (no matplotlib window)")
    args = parser.parse_args()

    store = BatchStore()
    handler = make_handler(store)
    server = HTTPServer((args.host, args.port), handler)

    urls = phone_urls(args.host, args.port)
    print("FloorDetection room batch server")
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
