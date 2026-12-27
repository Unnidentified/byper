#!/usr/bin/env python3
"""Generate background-free release showcase cutouts with layered drop shadows.

Cuts out the byper popover shell using the exact NotchedRoundedRect CoreGraphics
path from src/app/GlassPopover.swift, extracts or renders a symmetric menu bar
selection pill capsule, recolors the pill (default #2c2c2c) while cleanly
unmixing and re-blending the BatteryPillIcon track and nub, adds layered drop
shadows, and preserves Display P3 PNG metadata (iCCP, cICP, pHYs).

Dependencies (macOS):
  - python3 with numpy and Pillow
  - swiftc (Xcode Command Line Tools) for scripts/render_shell_mask.swift
"""

from __future__ import annotations

import argparse
from collections import deque
import hashlib
import os
import struct
import subprocess
import sys
import tempfile
import zlib

import numpy as np
from PIL import Image, ImageFilter

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
SWIFT_MASK_SRC = os.path.join(SCRIPT_DIR, "render_shell_mask.swift")
COLOR_CHUNK_TYPES = (b"iCCP", b"cICP", b"pHYs")

# BatteryPillIcon.swift defaults (used as fallback when track/nub cannot be sampled).
DARK_TRACK_OPACITY = 0.50
LIGHT_COLOURED_TRACK_OPACITY = 0.20
LIGHT_IDLE_TRACK_OPACITY = 0.425
NUB_OPACITY = 0.58
PAPER_WHITE = np.array([241.23, 241.23, 241.23], dtype=np.float32)  # 0.946 * 255
PURE_WHITE = np.array([255.0, 255.0, 255.0], dtype=np.float32)
INK_DARK = np.array([23.0, 23.0, 23.0], dtype=np.float32)  # 0.09 * 255 (alpha 0.91)
CARD_FILL_P3 = np.array([41.0, 27.0, 22.0], dtype=np.float32)

STATE_SRGB = {
    "charging": np.array([0x30, 0xD1, 0x58], dtype=np.float32),
    "bypass": np.array([0xDC, 0x80, 0x38], dtype=np.float32),
    "low-power": np.array([0xFF, 0xD6, 0x0A], dtype=np.float32),
    "low-battery": np.array([0xFF, 0x45, 0x3A], dtype=np.float32),
}

# Layered drop shadows in 2x Retina pixels: (blur_radius, offset_x, offset_y, opacity).
SHELL_SHADOW_LAYERS = [
    (26.0, 0, 22, 0.30),
    (11.0, 0, 8, 0.20),
    (2.5, 0, 2, 0.14),
]
PILL_SHADOW_LAYERS = [
    (10.0, 0, 6, 0.24),
    (3.5, 0, 2, 0.14),
    (1.2, 0, 1, 0.10),
]


def parse_csv_ints(value: str, count: int, name: str) -> tuple[int, ...]:
    parts = [p.strip() for p in value.split(",")]
    if len(parts) != count:
        raise ValueError(f"{name} expects {count} comma-separated integers, got {value!r}")
    return tuple(int(p) for p in parts)


def parse_csv_floats(value: str, count: int, name: str) -> tuple[float, ...]:
    parts = [p.strip() for p in value.split(",")]
    if len(parts) != count:
        raise ValueError(f"{name} expects {count} comma-separated numbers, got {value!r}")
    return tuple(float(p) for p in parts)


def parse_hex_rgb(value: str) -> np.ndarray:
    s = value.strip().lstrip("#")
    if len(s) != 6:
        raise ValueError(f"Expected 6-digit hex color, got {value!r}")
    return np.array([int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16)], dtype=np.float32)


def extract_color_chunks(png_path: str, want=COLOR_CHUNK_TYPES) -> list[tuple[bytes, bytes]]:
    """Read verbatim PNG metadata chunks so Display P3 profile and DPI survive Pillow saves."""
    with open(png_path, "rb") as f:
        data = f.read()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError(f"{png_path} is not a PNG file")
    pos = 8
    chunks: dict[bytes, bytes] = {}
    while pos + 8 <= len(data):
        length = struct.unpack(">I", data[pos:pos + 4])[0]
        ctype = data[pos + 4:pos + 8]
        payload = data[pos + 8:pos + 8 + length]
        if ctype in want:
            chunks[ctype] = payload
        pos += 12 + length
    return [(t, chunks[t]) for t in want if t in chunks]


def inject_chunks_after_ihdr(png_path: str, extra_chunks: list[tuple[bytes, bytes]]) -> None:
    """Insert metadata chunks right after IHDR and drop any pre-existing duplicates."""
    if not extra_chunks:
        return
    with open(png_path, "rb") as f:
        data = f.read()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError(f"{png_path} is not a PNG file")
    pos = 8
    out = bytearray(data[:8])
    drop_types = {t for t, _ in extra_chunks}
    ihdr_done = False
    while pos + 8 <= len(data):
        length = struct.unpack(">I", data[pos:pos + 4])[0]
        ctype = data[pos + 4:pos + 8]
        full = data[pos:pos + 12 + length]
        if ctype not in drop_types:
            out.extend(full)
        if ctype == b"IHDR" and not ihdr_done:
            ihdr_done = True
            for ct, payload in extra_chunks:
                crc = zlib.crc32(ct + payload) & 0xFFFFFFFF
                out.extend(struct.pack(">I", len(payload)))
                out.extend(ct)
                out.extend(payload)
                out.extend(struct.pack(">I", crc))
        pos += 12 + length
    with open(png_path, "wb") as f:
        f.write(out)


def compile_mask_binary() -> str:
    """Compile scripts/render_shell_mask.swift into a content-hashed temp binary."""
    if not os.path.exists(SWIFT_MASK_SRC):
        raise FileNotFoundError(f"Missing Swift mask helper: {SWIFT_MASK_SRC}")
    with open(SWIFT_MASK_SRC, "rb") as f:
        digest = hashlib.sha256(f.read()).hexdigest()[:12]
    bin_path = os.path.join(tempfile.gettempdir(), f"byper_render_shell_mask_{digest}")
    if os.path.exists(bin_path) and os.access(bin_path, os.X_OK):
        return bin_path
    proc = subprocess.run(
        ["swiftc", "-O", SWIFT_MASK_SRC, "-o", bin_path],
        capture_output=True,
        text=True,
    )
    if proc.returncode != 0:
        raise RuntimeError(f"swiftc failed:\n{proc.stderr or proc.stdout}")
    return bin_path


def render_shell_mask(
    canvas_w: int,
    canvas_h: int,
    rect: tuple[float, float, float, float],
    scale: float,
    corner_r: float,
    top_right_r: float,
    bottom_right_r: float,
    br_style: str,
    notch_base_w: float,
    notch_caret_h: float,
    notch_fillet: float,
    notch_tip_r: float,
    notch_x: float,
) -> np.ndarray:
    bin_path = compile_mask_binary()
    fd, tmp_png = tempfile.mkstemp(prefix="byper_shell_mask_", suffix=".png")
    os.close(fd)
    try:
        cmd = [
            bin_path,
            str(canvas_w),
            str(canvas_h),
            str(rect[0]),
            str(rect[1]),
            str(rect[2]),
            str(rect[3]),
            str(scale),
            str(corner_r),
            str(top_right_r),
            str(bottom_right_r),
            br_style,
            str(notch_base_w),
            str(notch_caret_h),
            str(notch_fillet),
            str(notch_tip_r),
            str(notch_x),
            tmp_png,
        ]
        proc = subprocess.run(cmd, capture_output=True, text=True)
        if proc.returncode != 0:
            raise RuntimeError(f"render_shell_mask failed:\n{proc.stderr or proc.stdout}")
        return np.array(Image.open(tmp_png).convert("L"), dtype=np.float32) / 255.0
    finally:
        if os.path.exists(tmp_png):
            os.unlink(tmp_png)


def _snap_edge(profile: np.ndarray, approx: int, radius: int) -> int:
    lo = max(0, approx - radius)
    hi = min(len(profile) - 1, approx + radius)
    if hi <= lo:
        return approx
    return int(lo + np.argmax(profile[lo:hi + 1])) + 1


def detect_shell_rect(
    rgb: np.ndarray,
    scale: float,
    shell_width_pt: float,
    notch_caret_h_pt: float,
) -> tuple[float, float, float, float]:
    """Locate the popover shell rectangle from the opaque inner card plus edge snapping."""
    h, w = rgb.shape[:2]
    shell_w = int(round(shell_width_pt * scale))
    card_dist = np.linalg.norm(rgb - CARD_FILL_P3, axis=2)
    mask = card_dist < 8.0

    # Filter out narrow noise columns/rows (e.g. dark wallpaper slivers) using
    # the card's guaranteed inner height/width footprint.
    min_row = max(40, int(round(120 * scale / 2.0)))
    min_col = max(40, int(round(120 * scale / 2.0)))
    ys = np.where(mask.sum(axis=1) >= min_row)[0]
    xs = np.where(mask.sum(axis=0) >= min_col)[0]
    if len(ys) < 10 or len(xs) < 10:
        raise RuntimeError("Could not auto-detect inner card; pass --shell-rect x,y,w,h explicitly")

    # Find the rightmost contiguous card span in case a dark wallpaper sits at x=0.
    x_splits = np.where(np.diff(xs) > 10)[0]
    if len(x_splits):
        groups = np.split(xs, x_splits + 1)
        best_x = max(groups, key=len)
    else:
        best_x = xs
    # Keep card spans separated by the graph curve (<= 40 pt gap) together.
    y_splits = np.where(np.diff(ys) > int(round(40 * scale)))[0]
    if len(y_splits):
        groups = np.split(ys, y_splits + 1)
        best_y = max(groups, key=len)
    else:
        best_y = ys

    card_right = int(best_x[-1]) + 1
    card_top = int(best_y[0])
    card_bottom = int(best_y[-1]) + 1

    # Inner card sits 11 pt inside right and bottom edges, and ~31.5 pt below notch crown.
    pad = int(round(11.0 * scale))
    top_to_card = int(round((notch_caret_h_pt + 21.0) * scale))

    approx_right = card_right + pad
    approx_bottom = card_bottom + pad
    approx_top = card_top - top_to_card

    # Snap right and bottom edges to strongest local gradient peaks.
    y0_r = max(0, card_top + int(round(20 * scale)))
    y1_r = min(h, card_bottom - int(round(30 * scale)))
    gx = np.linalg.norm(np.diff(rgb[y0_r:y1_r, :, :], axis=1), axis=2).mean(axis=0)
    right = _snap_edge(gx, approx_right - 1, int(round(4 * scale)))
    left = right - shell_w
    if left < 0 or right > w:
        raise RuntimeError(
            f"Detected shell horizontal bounds [{left}, {right}] outside image width {w}; "
            "pass --shell-rect x,y,w,h"
        )

    x0_b = max(left + int(round(40 * scale)), 0)
    x1_b = min(right - int(round(40 * scale)), w)
    gy = np.linalg.norm(np.diff(rgb[:, x0_b:x1_b, :], axis=0), axis=2).mean(axis=1)
    bottom = _snap_edge(gy, approx_bottom - 1, int(round(5 * scale)))

    # Inner card top sits a fixed layout offset below the notch crown
    # (notchCaretHeight + top bar height = 31.5 pt), which avoids snapping onto
    # the bright inner bevel of Liquid Glass on busy wallpapers.
    top = approx_top
    return (float(left), float(top), float(shell_w), float(bottom - top))


def detect_notch_x(
    rgb: np.ndarray,
    shell_rect: tuple[float, float, float, float],
    scale: float,
    notch_caret_h_pt: float,
) -> float:
    """Estimate notch tip X by matching the notch interior to the shell top bar."""
    left, top, width, _ = shell_rect
    h, w = rgb.shape[:2]
    nh = int(round(notch_caret_h_pt * scale))
    body_top = int(round(top)) + nh
    sh_x0 = max(0, int(round(left + 35 * scale)))
    sh_x1 = min(w, int(round(left + width - 35 * scale)))
    bar_y = min(h - 1, body_top + int(round(1.5 * scale)))
    # Sample shell bar color away from center notch and green top progress bar.
    bar_sample = np.concatenate([
        rgb[bar_y, max(0, int(round(left + 18 * scale))):max(1, int(round(left + 35 * scale)))],
        rgb[bar_y, min(w - 1, int(round(left + width - 85 * scale))):min(w, int(round(left + width - 60 * scale)))],
    ], axis=0)
    shell_bar = np.median(bar_sample, axis=0)

    y_crown = max(0, int(round(top)) + int(round(4 * scale)))
    y_mid = min(h, body_top - max(1, int(round(1 * scale))))
    if y_mid > y_crown:
        band = rgb[y_crown:y_mid, sh_x0:sh_x1]
        dist_shell = np.linalg.norm(band - shell_bar[None, None, :], axis=2).mean(axis=0)
        hits = np.where(dist_shell < 18.0)[0]
        # Take the tightest contiguous run (the notch triangle itself).
        if len(hits) >= 2:
            groups = np.split(hits, np.where(np.diff(hits) > 2)[0] + 1)
            best = min(groups, key=lambda g: abs((sh_x0 + 0.5 * (g[0] + g[-1])) - (left + width / 2.0)))
            if len(best) >= max(3, int(round(3 * scale))):
                cx = sh_x0 + 0.5 * (float(best[0]) + float(best[-1]))
                if left + 40 * scale <= cx <= left + width - 40 * scale:
                    return round(cx)
    return left + width / 2.0


def _extract_pill_mask_from_flat(
    img_rgb: np.ndarray,
    py0: int,
    py1: int,
    px0: int,
    px1: int,
) -> tuple[np.ndarray, tuple[int, int, int, int]]:
    """Extract a 4-way symmetric capsule alpha mask from a flat-background pill ROI."""
    sub = img_rgb[py0:py1, px0:px1]
    sh, sw = sub.shape[:2]
    border = np.concatenate([sub[0, :], sub[-1, :], sub[:, 0], sub[:, -1]], axis=0)
    bg = np.median(border, axis=0)
    # Sample interior flat pill corners (inside capsule left/right ends, clear of battery).
    probe_x_l = min(sw - 1, max(2, int(round(sw * 0.12))))
    probe_x_r = max(0, min(sw - 3, int(round(sw * 0.88))))
    mid_y0 = int(round(sh * 0.35))
    mid_y1 = max(mid_y0 + 1, int(round(sh * 0.65)))
    pill_samples = np.concatenate([
        sub[mid_y0:mid_y1, probe_x_l:probe_x_l + 3].reshape(-1, 3),
        sub[mid_y0:mid_y1, probe_x_r - 2:probe_x_r + 1].reshape(-1, 3),
    ], axis=0)
    pill_col = np.median(pill_samples, axis=0)

    delta = pill_col - bg
    delta_norm2 = float(np.dot(delta, delta))
    if delta_norm2 < 16.0:
        raise RuntimeError("Background and pill color are too close for flat-pill mask extraction")

    # Project each pixel onto the bg -> pill axis so anti-aliased edges map cleanly to 0..1.
    raw_a = np.clip(np.sum((sub - bg) * delta, axis=2) / delta_norm2, 0.0, 1.0)
    raw_a[np.linalg.norm(sub - bg, axis=2) < 1.2] = 0.0

    # Flood-fill strictly exterior pixels so battery interior digits never punch holes.
    ext = np.zeros((sh, sw), dtype=bool)
    q: deque[tuple[int, int]] = deque()
    for y in range(sh):
        for x in (0, sw - 1):
            if raw_a[y, x] < 0.05 and not ext[y, x]:
                ext[y, x] = True
                q.append((y, x))
    for x in range(sw):
        for y in (0, sh - 1):
            if raw_a[y, x] < 0.05 and not ext[y, x]:
                ext[y, x] = True
                q.append((y, x))
    while q:
        y, x = q.popleft()
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            ny, nx = y + dy, x + dx
            if 0 <= ny < sh and 0 <= nx < sw and not ext[ny, nx] and raw_a[ny, nx] < 0.05:
                ext[ny, nx] = True
                q.append((ny, nx))

    pill_sub = np.ones((sh, sw), dtype=np.float32)
    pill_sub[ext] = 0.0

    rim = np.zeros((sh, sw), dtype=bool)
    for dy in range(-2, 3):
        for dx in range(-2, 3):
            if dy == 0 and dx == 0:
                continue
            shifted = np.zeros_like(ext)
            sy0 = max(0, -dy)
            sy1 = sh - max(0, dy)
            sx0 = max(0, -dx)
            sx1 = sw - max(0, dx)
            shifted[sy0 + dy:sy1 + dy, sx0 + dx:sx1 + dx] = ext[sy0:sy1, sx0:sx1]
            rim |= (~ext) & shifted
    rim_a = raw_a.copy()
    rim_a[rim_a >= 0.93] = 1.0
    pill_sub[rim] = rim_a[rim]

    ys, xs = np.where(pill_sub > 0.02)
    if len(ys) == 0:
        raise RuntimeError("No pill pixels found during flat-background extraction")
    by0, by1 = int(ys.min()), int(ys.max()) + 1
    bx0, bx1 = int(xs.min()), int(xs.max()) + 1
    box = pill_sub[by0:by1, bx0:bx1]
    box_sym = 0.25 * (box + box[:, ::-1] + box[::-1, :] + box[::-1, ::-1])
    return box_sym, (px0 + bx0, py0 + by0, bx1 - bx0, by1 - by0)


def build_analytic_capsule(w: int, h: int, radius: float | None = None, ss: int = 8) -> np.ndarray:
    """Render an 8x-supersampled symmetric rounded capsule mask."""
    r = (min(w, h) / 2.0) if radius is None else min(radius, min(w, h) / 2.0)
    hh, ww = h * ss, w * ss
    rr = r * ss
    yy, xx = np.indices((hh, ww), dtype=np.float32)
    # Distance to inner rounded-rect box centered on canvas.
    cx, cy = (ww - 1) / 2.0, (hh - 1) / 2.0
    hx = max(0.0, ww / 2.0 - rr)
    hy = max(0.0, hh / 2.0 - rr)
    dx = np.maximum(np.abs(xx - cx) - hx, 0.0)
    dy = np.maximum(np.abs(yy - cy) - hy, 0.0)
    dist = np.sqrt(dx * dx + dy * dy)
    hi = (dist <= rr).astype(np.float32)
    # Box-filter down to target resolution.
    out = hi.reshape(h, ss, w, ss).mean(axis=(1, 3))
    return 0.25 * (out + out[:, ::-1] + out[::-1, :] + out[::-1, ::-1])


def detect_pill_box_from_flat(
    img_rgb: np.ndarray,
    shell_rect: tuple[float, float, float, float],
    notch_x: float,
    scale: float,
) -> tuple[int, int, int, int] | None:
    """Return padded search ROI (x, y, w, h) if the strip above the notch is flat enough."""
    h, w = img_rgb.shape[:2]
    max_y = max(1, int(round(shell_rect[1])) - 2)
    if max_y < int(round(20 * scale)):
        return None
    half_search = int(round(28 * scale))
    sx0 = max(0, int(round(notch_x)) - half_search)
    sx1 = min(w, int(round(notch_x)) + half_search)

    # Sample the top margin above the pill (avoids neighboring menu bar icons)
    # plus narrow side strips right outside the capsule.
    top_h = max(3, int(round(3 * scale)))
    samples = [img_rgb[0:top_h, sx0:sx1].reshape(-1, 3)]
    gap = int(round(4 * scale))
    left_s = img_rgb[0:max_y, max(0, sx0 - gap):sx0]
    right_s = img_rgb[0:max_y, sx1:min(w, sx1 + gap)]
    if left_s.size:
        samples.append(left_s.reshape(-1, 3))
    if right_s.size:
        samples.append(right_s.reshape(-1, 3))
    border = np.concatenate(samples, axis=0)
    bg = np.median(border, axis=0)
    mad = float(np.median(np.abs(border - bg)))
    top_std = float(np.std(img_rgb[0:top_h, sx0:sx1], axis=(0, 1)).max())
    # Require a flat/predictable menu bar before trusting auto extraction.
    if mad > 2.5 or top_std > 4.0:
        return None

    sub = img_rgb[0:max_y, sx0:sx1]
    diff = np.linalg.norm(sub - bg, axis=2) > 5.0
    comps = _binary_components(diff)
    min_area = int(round(200 * (scale / 2.0) ** 2))
    center_local = notch_x - sx0
    best = None
    best_dist = float("inf")
    for area, lx0, ly0, lx1, ly1 in comps:
        if area < min_area:
            continue
        cx = 0.5 * (lx0 + lx1)
        dist = abs(cx - center_local)
        if dist < best_dist and (lx1 - lx0) >= int(round(28 * scale)):
            best = (lx0, ly0, lx1, ly1)
            best_dist = dist
    if best is None:
        return None
    lx0, ly0, lx1, ly1 = best
    # Guard against a faint/dark pill touching a notch shadow or neighbor icon.
    if (ly1 - ly0) > int(round(26 * scale)):
        return None
    pad = int(round(2 * scale))
    px0 = max(0, sx0 + lx0 - pad)
    px1 = min(w, sx0 + lx1 + pad)
    py0 = max(0, ly0 - pad)
    py1 = min(max_y, ly1 + pad)
    return (px0, py0, px1 - px0, py1 - py0)


def resolve_pill_mask(
    rgb: np.ndarray,
    shell_rect: tuple[float, float, float, float],
    notch_x: float,
    scale: float,
    args: argparse.Namespace,
) -> tuple[np.ndarray, tuple[int, int, int, int] | None, str]:
    h, w = rgb.shape[:2]
    pill_mask = np.zeros((h, w), dtype=np.float32)
    if args.no_pill:
        return pill_mask, None, "none"

    explicit_box = parse_csv_ints(args.pill_box, 4, "--pill-box") if args.pill_box else None

    if args.pill_from_light:
        light = np.array(Image.open(args.pill_from_light).convert("RGB"), dtype=np.float32)
        if light.shape[:2] != (h, w):
            raise ValueError(
                f"--pill-from-light size {light.shape[1]}x{light.shape[0]} does not match input {w}x{h}"
            )
        if explicit_box is not None:
            bx, by, bw, bh = explicit_box
            pad = 2
            px0, py0 = max(0, bx - pad), max(0, by - pad)
            px1, py1 = min(w, bx + bw + pad), min(h, by + bh + pad)
        else:
            roi = detect_pill_box_from_flat(light, shell_rect, notch_x, scale)
            if roi is None:
                raise RuntimeError(
                    "Could not auto-detect pill box in --pill-from-light; pass --pill-box x,y,w,h"
                )
            px0, py0, rw, rh = roi
            px1, py1 = px0 + rw, py0 + rh
        box_sym, bbox = _extract_pill_mask_from_flat(light, py0, py1, px0, px1)
        bx, by, bw, bh = bbox
        pill_mask[by:by + bh, bx:bx + bw] = box_sym
        return pill_mask, bbox, f"from-light ({os.path.basename(args.pill_from_light)})"

    if not args.analytic_pill:
        if explicit_box is not None:
            bx, by, bw, bh = explicit_box
            pad = 2
            px0, py0 = max(0, bx - pad), max(0, by - pad)
            px1, py1 = min(w, bx + bw + pad), min(h, by + bh + pad)
            # Only auto-extract from explicit box if the surrounding margin is flat.
            try:
                box_sym, bbox = _extract_pill_mask_from_flat(rgb, py0, py1, px0, px1)
                bx, by, bw, bh = bbox
                if bh <= int(round(26 * scale)):
                    pill_mask[by:by + bh, bx:bx + bw] = box_sym
                    return pill_mask, bbox, "from-input"
            except RuntimeError:
                pass
        else:
            roi = detect_pill_box_from_flat(rgb, shell_rect, notch_x, scale)
            if roi is not None:
                px0, py0, rw, rh = roi
                try:
                    box_sym, bbox = _extract_pill_mask_from_flat(rgb, py0, py0 + rh, px0, px0 + rw)
                    bx, by, bw, bh = bbox
                    if bh <= int(round(26 * scale)):
                        pill_mask[by:by + bh, bx:bx + bw] = box_sym
                        return pill_mask, bbox, "from-input (auto flat)"
                except RuntimeError:
                    pass

    # Pure analytic symmetric capsule fallback (works on single busy-wallpaper captures).
    if explicit_box is not None:
        bx, by, bw, bh = explicit_box
    else:
        bw = int(round(46.0 * scale))
        bh = int(round(24.0 * scale))
        bx = int(round(notch_x - bw / 2.0))
        by = int(round(shell_rect[1] - 4.5 * scale - bh))
    bx = max(0, min(w - bw, bx))
    by = max(0, min(h - bh, by))
    cap = build_analytic_capsule(bw, bh, radius=args.pill_radius)
    pill_mask[by:by + bh, bx:bx + bw] = cap
    return pill_mask, (bx, by, bw, bh), "analytic-capsule"


def propagate_edge_rgb(rgb: np.ndarray, alpha: np.ndarray, solid_thresh: float = 0.92, passes: int = 4) -> np.ndarray:
    """Propagate solid interior RGB outward into partial anti-aliased edge pixels."""
    h, w = alpha.shape
    out = rgb.copy()
    solid = alpha >= solid_thresh
    need = (alpha > 0.0) & (~solid)
    for _ in range(passes):
        if not need.any():
            break
        acc = np.zeros_like(out)
        cnt = np.zeros((h, w), dtype=np.float32)
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                if dy == 0 and dx == 0:
                    continue
                sy0 = max(0, -dy)
                sy1 = h - max(0, dy)
                sx0 = max(0, -dx)
                sx1 = w - max(0, dx)
                s = solid[sy0:sy1, sx0:sx1]
                dst = need[sy0 + dy:sy1 + dy, sx0 + dx:sx1 + dx] & s
                acc[sy0 + dy:sy1 + dy, sx0 + dx:sx1 + dx][dst] += out[sy0:sy1, sx0:sx1][dst]
                cnt[sy0 + dy:sy1 + dy, sx0 + dx:sx1 + dx][dst] += 1.0
        fill = need & (cnt > 0)
        for c in range(3):
            out[:, :, c][fill] = acc[:, :, c][fill] / cnt[fill]
        solid |= fill
        need &= ~fill
    return out


def _binary_components(mask: np.ndarray) -> list[tuple[int, int, int, int, int]]:
    """Return list of (area, x0, y0, x1, y1) for 4-connected components."""
    h, w = mask.shape
    seen = np.zeros((h, w), dtype=bool)
    comps = []
    for y0 in range(h):
        for x0 in range(w):
            if not mask[y0, x0] or seen[y0, x0]:
                continue
            q = deque([(y0, x0)])
            seen[y0, x0] = True
            minx = maxx = x0
            miny = maxy = y0
            area = 0
            while q:
                y, x = q.popleft()
                area += 1
                if x < minx:
                    minx = x
                if x > maxx:
                    maxx = x
                if y < miny:
                    miny = y
                if y > maxy:
                    maxy = y
                for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
                    ny, nx = y + dy, x + dx
                    if 0 <= ny < h and 0 <= nx < w and mask[ny, nx] and not seen[ny, nx]:
                        seen[ny, nx] = True
                        q.append((ny, nx))
            comps.append((area, minx, miny, maxx + 1, maxy + 1))
    comps.sort(reverse=True)
    return comps


def _erode(mask: np.ndarray, radius: int = 2) -> np.ndarray:
    h, w = mask.shape
    out = mask.copy()
    for _ in range(radius):
        cur = out.copy()
        nxt = np.zeros_like(cur)
        if h > 2 and w > 2:
            nxt[1:-1, 1:-1] = (
                cur[1:-1, 1:-1]
                & cur[:-2, 1:-1]
                & cur[2:, 1:-1]
                & cur[1:-1, :-2]
                & cur[1:-1, 2:]
                & cur[:-2, :-2]
                & cur[:-2, 2:]
                & cur[2:, :-2]
                & cur[2:, 2:]
            )
        out = nxt
    return out


def sample_src_pill_rgb(src_rgb: np.ndarray, pill_box: tuple[int, int, int, int]) -> np.ndarray:
    """Sample flat pill interior RGB from left/right pill margins away from the battery."""
    bx, by, bw, bh = pill_box
    my0 = by + int(round(bh * 0.30))
    my1 = by + max(int(round(bh * 0.30)) + 1, int(round(bh * 0.70)))
    left_w = max(2, int(round(bw * 0.14)))
    right_w = max(2, int(round(bw * 0.14)))
    left_pad = max(1, int(round(bw * 0.04)))
    samples = np.concatenate([
        src_rgb[my0:my1, bx + left_pad:bx + left_pad + left_w].reshape(-1, 3),
        src_rgb[my0:my1, bx + bw - left_pad - right_w:bx + bw - left_pad].reshape(-1, 3),
    ], axis=0)
    return np.median(samples, axis=0).astype(np.float32)


def _detect_battery_regions(
    src_rgb: np.ndarray,
    pill_box: tuple[int, int, int, int],
    pill_mask: np.ndarray,
    bg_old: np.ndarray,
) -> tuple[tuple[int, int, int, int], tuple[int, int, int, int] | None, np.ndarray]:
    bx, by, bw, bh = pill_box
    sub = src_rgb[by:by + bh, bx:bx + bw]
    inside = _erode(pill_mask[by:by + bh, bx:bx + bw] >= 0.95, radius=1)
    diff = (np.linalg.norm(sub - bg_old[None, None, :], axis=2) > 3.5) & inside
    comps = _binary_components(diff)
    if not comps:
        raise RuntimeError("Could not detect battery icon inside selection pill")
    _, lx0, ly0, lx1, ly1 = comps[0]
    body_roi = (bx + lx0, by + ly0, bx + lx1, by + ly1)
    nub_roi = None
    for area, nx0, ny0, nx1, ny1 in comps[1:]:
        if area >= 4 and nx0 >= lx1 - 1 and (ny0 >= ly0 and ny1 <= ly1):
            nub_roi = (bx + nx0, by + ny0, bx + nx1, by + ny1)
            break
    return body_roi, nub_roi, diff


def _detect_state_and_colors(
    src_rgb: np.ndarray,
    body_roi: tuple[int, int, int, int],
    nub_roi: tuple[int, int, int, int] | None,
    bg_old: np.ndarray,
    requested_state: str,
) -> tuple[str, np.ndarray, np.ndarray, np.ndarray, float, float]:
    """Infer battery state, fill color, old track/nub colors, and white blend alphas."""
    x0, y0, x1, y1 = body_roi
    body = src_rgb[y0:y1, x0:x1]
    flat = body.reshape(-1, 3)
    d_bg = np.linalg.norm(flat - bg_old, axis=1)
    fg = flat[d_bg > 8.0]
    if len(fg) == 0:
        raise RuntimeError("Battery body contains no pixels distinct from pill fill")

    # Saturation proxy: max - min channel.
    sat = fg.max(axis=1) - fg.min(axis=1)
    sat_px = fg[sat > 35.0]
    bg_lum = float(bg_old.mean())
    src_is_dark_bar = bg_lum < 190.0

    if requested_state == "auto":
        if len(sat_px) >= 15:
            fo = np.median(sat_px, axis=0).astype(np.float32)
            r, g, b = fo
            if g > r and g > b:
                state = "charging"
            elif r > 200 and g > 175 and b < 90:
                state = "low-power"
            elif r > 180 and g < 100:
                state = "low-battery"
            else:
                state = "bypass"
        else:
            state = "idle"
            fo = (PAPER_WHITE if src_is_dark_bar else INK_DARK).copy()
    elif requested_state == "idle":
        state = "idle"
        fo = (PAPER_WHITE if src_is_dark_bar else INK_DARK).copy()
    else:
        state = requested_state
        if len(sat_px) >= 10:
            fo = np.median(sat_px, axis=0).astype(np.float32)
        else:
            fo = STATE_SRGB[state].copy()

    # Sample unfilled track pixels (low saturation, clearly brighter than bg_old on dark bar
    # or darker than bg_old on light bar).
    body_h = y1 - y0
    mid = body[max(0, body_h // 4):max(1, body_h - body_h // 4), :].reshape(-1, 3)
    mid_sat = mid.max(axis=1) - mid.min(axis=1)
    if src_is_dark_bar:
        cand_track = mid[(mid_sat < 14.0) & (mid.mean(axis=1) > bg_lum + 12.0)]
    else:
        cand_track = mid[(mid_sat < 14.0) & (mid.mean(axis=1) < bg_lum - 12.0) & (mid.mean(axis=1) > 70.0)]

    default_track_a = (
        DARK_TRACK_OPACITY
        if src_is_dark_bar
        else (LIGHT_COLOURED_TRACK_OPACITY if state != "idle" else LIGHT_IDLE_TRACK_OPACITY)
    )
    if len(cand_track) >= 6:
        # Use mode/median of the brightest cluster inside the right half if possible.
        fg_old = np.median(cand_track, axis=0).astype(np.float32)
        if src_is_dark_bar:
            a_track = float(np.clip((fg_old.mean() - bg_lum) / (255.0 - bg_lum), 0.15, 0.75))
        else:
            a_track = default_track_a
    else:
        a_track = default_track_a
        anchor = PURE_WHITE if src_is_dark_bar else np.array([0.0, 0.0, 0.0], dtype=np.float32)
        fg_old = a_track * anchor + (1.0 - a_track) * bg_old

    # Sample terminal nub pixels to recover exact nub alpha over bg_old.
    a_nub = NUB_OPACITY
    if src_is_dark_bar:
        fn_old = a_nub * PURE_WHITE + (1.0 - a_nub) * bg_old
        if nub_roi is not None:
            nx0, ny0, nx1, ny1 = nub_roi
            nub_px = src_rgb[ny0:ny1, nx0:nx1].reshape(-1, 3)
            nub_sat = nub_px.max(axis=1) - nub_px.min(axis=1)
            cand_nub = nub_px[(nub_sat < 14.0) & (nub_px.mean(axis=1) > bg_lum + 12.0)]
            if len(cand_nub) >= 3:
                fn_old = np.percentile(cand_nub, 80, axis=0).astype(np.float32)
                a_nub = float(np.clip((fn_old.mean() - bg_lum) / (255.0 - bg_lum), 0.25, 0.80))
    else:
        fn_old = a_nub * np.array([0.0, 0.0, 0.0], dtype=np.float32) + (1.0 - a_nub) * bg_old
        if nub_roi is not None:
            nx0, ny0, nx1, ny1 = nub_roi
            nub_px = src_rgb[ny0:ny1, nx0:nx1].reshape(-1, 3)
            nub_sat = nub_px.max(axis=1) - nub_px.min(axis=1)
            cand_nub = nub_px[(nub_sat < 14.0) & (nub_px.mean(axis=1) < bg_lum - 12.0)]
            if len(cand_nub) >= 3:
                fn_old = np.percentile(cand_nub, 20, axis=0).astype(np.float32)
                a_nub = float(np.clip((bg_lum - fn_old.mean()) / max(1.0, bg_lum), 0.25, 0.80))

    return state, fo, fg_old, fn_old, a_track, a_nub


def recolor_pill_with_battery(
    src_rgb: np.ndarray,
    pill_box: tuple[int, int, int, int],
    pill_mask: np.ndarray,
    new_pill_rgb: np.ndarray,
    src_pill_rgb: np.ndarray | None,
    requested_state: str,
) -> tuple[np.ndarray, dict]:
    """Fill the pill with new_pill_rgb and composite the unmixed battery icon cleanly."""
    h, w = src_rgb.shape[:2]
    bg_old = sample_src_pill_rgb(src_rgb, pill_box) if src_pill_rgb is None else src_pill_rgb
    bg_new = new_pill_rgb.astype(np.float32)
    out = np.broadcast_to(bg_new, (h, w, 3)).copy()

    body_roi, nub_roi, diff_mask = _detect_battery_regions(src_rgb, pill_box, pill_mask, bg_old)
    state, fo, fg_old, fn_old, a_track, a_nub = _detect_state_and_colors(
        src_rgb, body_roi, nub_roi, bg_old, requested_state
    )

    # Re-blend translucent white track and nub onto target pill shade (always dark target style
    # when target pill is dark; light ink style when target pill is very bright).
    src_is_dark = float(bg_old.mean()) < 190.0
    target_is_dark = float(bg_new.mean()) < 190.0
    blend_base = PURE_WHITE if target_is_dark else np.array([0.0, 0.0, 0.0], dtype=np.float32)
    if target_is_dark:
        track_alpha_out = a_track if src_is_dark else DARK_TRACK_OPACITY
    else:
        track_alpha_out = LIGHT_COLOURED_TRACK_OPACITY if state != "idle" else LIGHT_IDLE_TRACK_OPACITY
    track_new = track_alpha_out * blend_base + (1.0 - track_alpha_out) * bg_new
    nub_new = a_nub * blend_base + (1.0 - a_nub) * bg_new

    bx, by, _, _ = pill_box
    x0, y0, x1, y1 = body_roi
    # Expand by 1 px so anti-aliased battery fringes are visited.
    px0, py0 = max(0, x0 - 1), max(0, y0 - 1)
    px1, py1 = min(w, x1 + 1), min(h, y1 + 1)

    body_sub_mask = diff_mask[max(0, y0 - by):min(diff_mask.shape[0], y1 - by),
                              max(0, x0 - bx):min(diff_mask.shape[1], x1 - bx)]
    # Interior mask (2 px inside body edge) protects opaque digits and bolt without hardcoded coords.
    interior_sub = _erode(body_sub_mask, radius=2)

    if state == "idle":
        # Idle pill: fill is paper white (dark bar) or dark ink (light bar); digits are knocked out.
        fill_new = PAPER_WHITE if target_is_dark else INK_DARK
        v_fill = fo - bg_old
        v_fill_n2 = float(np.dot(v_fill, v_fill)) + 1e-6
        v_track = fg_old - bg_old
        v_track_n2 = float(np.dot(v_track, v_track)) + 1e-6
        for y in range(py0, py1):
            for x in range(px0, px1):
                obs = src_rgb[y, x]
                d = obs - bg_old
                if np.linalg.norm(d) < 3.5:
                    continue
                is_int = (y0 <= y < y1 and x0 <= x < x1 and interior_sub[y - y0, x - x0])
                if is_int:
                    # Inside solid pill, alpha between paper and bg_old reflects knockout digits;
                    # map linearly onto fill_new over bg_new.
                    t = float(np.clip(np.dot(d, v_fill) / v_fill_n2, 0.0, 1.0))
                    # Distinguish track region (right side) if brightness matches fg_old.
                    if abs(float(obs.mean()) - float(fg_old.mean())) < 14.0:
                        out[y, x] = np.clip(track_new, 0.0, 255.0)
                    else:
                        out[y, x] = np.clip(t * fill_new + (1.0 - t) * bg_new, 0.0, 255.0)
                else:
                    # Edge pixel: pick closer axis between fill and track.
                    if np.linalg.norm(obs - fg_old) < np.linalg.norm(obs - fo):
                        a = float(np.clip(np.dot(d, v_track) / v_track_n2, 0.0, 1.0))
                        out[y, x] = np.clip(a * track_new + (1.0 - a) * bg_new, 0.0, 255.0)
                    else:
                        a = float(np.clip(np.dot(d, v_fill) / v_fill_n2, 0.0, 1.0))
                        out[y, x] = np.clip(a * fill_new + (1.0 - a) * bg_new, 0.0, 255.0)
    else:
        # Coloured state (bypass, charging, low-power, low-battery).
        M = np.stack([fo - bg_old, fg_old - bg_old], axis=1)
        pinv = np.linalg.pinv(M)
        v_it = fg_old - INK_DARK
        v_it_n2 = float(np.dot(v_it, v_it)) + 1e-6

        for y in range(py0, py1):
            for x in range(px0, px1):
                obs = src_rgb[y, x]
                is_int = (y0 <= y < y1 and x0 <= x < x1 and interior_sub[y - y0, x - x0])
                if is_int:
                    sat_o = float(obs.max() - obs.min())
                    lum_o = float(obs.mean())
                    # Pure dark digits/bolt or saturated fill stay untouched.
                    if sat_o >= 25.0:
                        # Check fill/track transition seam inside body.
                        d = obs - bg_old
                        ab = pinv @ d
                        ao = max(0.0, float(ab[0]))
                        ag = max(0.0, float(ab[1]))
                        a = ao + ag
                        if a >= 0.96 and ag > 0.04 and ao > 0.04:
                            wo = ao / a
                            wg = ag / a
                            recon = wo * fo + wg * fg_old
                            # Only reblend true fill/track seam pixels; leave dark digit AA alone.
                            if float(np.linalg.norm(obs - recon)) < 14.0:
                                out[y, x] = np.clip(wo * fo + wg * track_new, 0.0, 255.0)
                            else:
                                out[y, x] = obs
                        else:
                            out[y, x] = obs
                    elif lum_o > float(fg_old.mean()) - 18.0:
                        # Pure track pixel.
                        out[y, x] = np.clip(track_new, 0.0, 255.0)
                    elif lum_o > float(INK_DARK.mean()) + 12.0 and float(bg_old.mean()) < 190.0:
                        # Anti-aliased digit/bolt pixel over the unfilled track.
                        t = float(np.clip(np.dot(obs - INK_DARK, v_it) / v_it_n2, 0.0, 1.0))
                        out[y, x] = np.clip(t * track_new + (1.0 - t) * INK_DARK, 0.0, 255.0)
                    else:
                        # Opaque digit/bolt stroke.
                        out[y, x] = obs
                    continue

                d = obs - bg_old
                if np.linalg.norm(d) < 3.5:
                    continue
                ab = pinv @ d
                ao = max(0.0, float(ab[0]))
                ag = max(0.0, float(ab[1]))
                a = ao + ag
                if a <= 0.0:
                    continue
                if a >= 0.96:
                    wo = ao / a
                    wg = ag / a
                    if wg < 0.02:
                        out[y, x] = obs
                    else:
                        out[y, x] = np.clip(wo * fo + wg * track_new, 0.0, 255.0)
                else:
                    out[y, x] = np.clip(ao * fo + ag * track_new + (1.0 - a) * bg_new, 0.0, 255.0)

    # Terminal nub (translucent white D shape).
    if nub_roi is not None:
        nx0, ny0, nx1, ny1 = nub_roi
        vn = fn_old - bg_old
        vn_norm2 = float(np.dot(vn, vn))
        if vn_norm2 > 1e-3:
            for y in range(max(0, ny0 - 1), min(h, ny1 + 1)):
                for x in range(max(0, nx0 - 1), min(w, nx1 + 1)):
                    obs = src_rgb[y, x]
                    d = obs - bg_old
                    if np.linalg.norm(d) < 3.5:
                        continue
                    a = float(np.clip(np.dot(d, vn) / vn_norm2, 0.0, 1.0))
                    if a >= 0.96:
                        a = 1.0
                    if a > 0.02:
                        out[y, x] = np.clip(a * nub_new + (1.0 - a) * bg_new, 0.0, 255.0)

    info = {
        "state": state,
        "src_pill_rgb": np.round(bg_old, 1).tolist(),
        "target_pill_rgb": np.round(bg_new, 1).tolist(),
        "track_rgb": np.round(track_new, 1).tolist(),
        "nub_rgb": np.round(nub_new, 1).tolist(),
        "a_track": round(track_alpha_out, 3),
        "a_nub": round(a_nub, 3),
        "body_roi": body_roi,
        "nub_roi": nub_roi,
    }
    return out, info


def make_shadow_layer(mask_padded: np.ndarray, layers: list[tuple[float, int, int, float]]) -> np.ndarray:
    sh, sw = mask_padded.shape
    mask_u8 = (np.clip(mask_padded, 0.0, 1.0) * 255.0).astype(np.uint8)
    mask_img = Image.fromarray(mask_u8, mode="L")
    alpha_total = np.zeros((sh, sw), dtype=np.float32)
    for blur_r, ox, oy, opacity in layers:
        blurred = mask_img.filter(ImageFilter.GaussianBlur(radius=blur_r))
        b = np.array(blurred, dtype=np.float32) / 255.0
        shifted = np.zeros_like(b)
        y0_dst = max(0, oy)
        y1_dst = min(sh, sh + oy)
        x0_dst = max(0, ox)
        x1_dst = min(sw, sw + ox)
        y0_src = max(0, -oy)
        y1_src = y0_src + (y1_dst - y0_dst)
        x0_src = max(0, -ox)
        x1_src = x0_src + (x1_dst - x0_dst)
        shifted[y0_dst:y1_dst, x0_dst:x1_dst] = b[y0_src:y1_src, x0_src:x1_src]
        la = shifted * opacity
        alpha_total = la + alpha_total * (1.0 - la)
    rgba = np.zeros((sh, sw, 4), dtype=np.float32)
    rgba[:, :, 3] = alpha_total
    return rgba


def alpha_over(top: np.ndarray, bot: np.ndarray) -> np.ndarray:
    ta = top[:, :, 3:4]
    ba = bot[:, :, 3:4]
    oa = ta + ba * (1.0 - ta)
    out = np.zeros_like(top)
    nonzero = oa[:, :, 0] > 1e-6
    rgb_pre = top[:, :, :3] * ta + bot[:, :, :3] * ba * (1.0 - ta)
    out[nonzero, :3] = rgb_pre[nonzero] / oa[nonzero]
    out[:, :, 3:4] = oa
    return out


def _composite_bg(rgba: np.ndarray, bg: np.ndarray) -> np.ndarray:
    a = rgba[:, :, 3:4]
    return (np.clip(rgba[:, :, :3] * a + bg * (1.0 - a), 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8)


def _checkerboard(h: int, w: int, cell: int = 8) -> np.ndarray:
    yy, xx = np.indices((h, w))
    c = (yy // cell + xx // cell) % 2
    out = np.empty((h, w, 3), dtype=np.float32)
    out[c == 0] = 0.90
    out[c == 1] = 0.75
    return out


def write_debug_zoom(
    comp: np.ndarray,
    shell_rect: tuple[float, float, float, float],
    pill_box: tuple[int, int, int, int] | None,
    offset_xy: tuple[int, int],
    out_path: str,
    zoom: int = 4,
) -> None:
    """Write a 4x zoom verification sheet on white, #0d1117, and checkerboard."""
    ch, cw = comp.shape[:2]
    ox, oy = offset_xy
    sx, sy, sw, sh = [int(round(v)) for v in shell_rect]

    regions: list[tuple[str, int, int, int, int]] = []
    if pill_box is not None:
        px, py, pw, ph = pill_box
        regions.append(("pill", px - 10, py - 9, px + pw + 10, py + ph + 9))
    notch_cx = sx + sw // 2
    regions.extend([
        ("notch", notch_cx - 38, sy - 10, notch_cx + 38, sy + 36),
        ("tr", sx + sw - 34, sy + 8, sx + sw + 14, sy + 54),
        ("br", sx + sw - 56, sy + sh - 50, sx + sw + 14, sy + sh + 14),
        ("bl", sx - 14, sy + sh - 62, sx + 58, sy + sh + 14),
    ])

    dark_bg_col = np.array([13 / 255.0, 17 / 255.0, 23 / 255.0], dtype=np.float32)
    rows = []
    max_w = 0
    for _, x0, y0, x1, y1 in regions:
        cx0 = max(0, x0 + ox)
        cy0 = max(0, y0 + oy)
        cx1 = min(cw, x1 + ox)
        cy1 = min(ch, y1 + oy)
        sub = comp[cy0:cy1, cx0:cx1]
        rh, rw = sub.shape[:2]
        white = Image.fromarray(_composite_bg(sub, np.ones((rh, rw, 3), dtype=np.float32)))
        dark = Image.fromarray(_composite_bg(sub, np.broadcast_to(dark_bg_col, (rh, rw, 3))))
        chk = Image.fromarray(_composite_bg(sub, _checkerboard(rh, rw)))
        tiles = [im.resize((rw * zoom, rh * zoom), Image.NEAREST) for im in (white, dark, chk)]
        max_w = max(max_w, tiles[0].width)
        rows.append(tiles)

    pad = 10
    total_w = max_w * 3 + pad * 4
    total_h = sum(r[0].height + pad for r in rows) + pad
    sheet = Image.new("RGB", (total_w, total_h), (128, 128, 128))
    cur_y = pad
    for tiles in rows:
        for idx, im in enumerate(tiles):
            x = pad + idx * (max_w + pad) + (max_w - im.width) // 2
            sheet.paste(im, (x, cur_y))
        cur_y += tiles[0].height + pad
    sheet.save(out_path)


def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(
        description="Cut out a byper popover screenshot with exact shell mask, #2c2c2c pill, drop shadow, and P3 preservation."
    )
    p.add_argument("input", help="Source screenshot PNG")
    p.add_argument("output", help="Output RGBA cutout PNG")
    p.add_argument("--scale", type=float, default=2.0, help="Backing scale factor (default: 2.0)")
    p.add_argument("--shell-rect", help="Explicit shell rect in px: x,y,w,h (auto-detected if omitted)")
    p.add_argument("--notch-x", type=float, help="Explicit notch tip X in px (auto-detected if omitted)")
    p.add_argument("--shell-width", type=float, default=None, help="Shell width in pt (default: 231, or 244 with --legacy)")
    p.add_argument("--corner-r", type=float, default=26.0, help="Left corner radius in pt (default: 26)")
    p.add_argument("--top-right-r", type=float, default=1.0, help="Top-right corner radius in pt (default: 1)")
    p.add_argument("--bottom-right-r", type=float, default=15.0, help="Bottom-right corner radius in pt (default: 15)")
    p.add_argument("--br-style", choices=("continuous", "circular"), default="continuous")
    p.add_argument("--notch-base-width", type=float, default=23.0, help="Notch base width in pt (default: 23)")
    p.add_argument("--notch-height", type=float, default=10.5, help="Notch caret height in pt (default: 10.5)")
    p.add_argument("--notch-fillet", type=float, default=4.0, help="Notch shoulder fillet in pt (default: 4)")
    p.add_argument("--notch-tip-r", type=float, default=2.0, help="Notch tip radius in pt (default: 2)")
    p.add_argument("--legacy", action="store_true", help="Preset for pre-3.2.6 screenshots (tr=5, br=26 circular)")
    p.add_argument("--pill-from-light", help="Optional flat light-background capture for symmetric pill mask extraction")
    p.add_argument("--pill-box", help="Explicit pill bounding box in px: x,y,w,h")
    p.add_argument("--analytic-pill", action="store_true", help="Use pure analytic supersampled capsule mask")
    p.add_argument("--pill-radius", type=float, help="Optional analytic capsule corner radius in px")
    p.add_argument("--no-pill", action="store_true", help="Output only the popover shell without the menu bar pill")
    p.add_argument("--src-pill-rgb", help="Explicit flat source pill RGB: R,G,B (auto-sampled if omitted)")
    p.add_argument("--target-pill-hex", default="#2c2c2c", help="Target pill hex fill (default: #2c2c2c)")
    p.add_argument("--keep-pill-color", action="store_true", help="Keep the source pill color instead of recoloring")
    p.add_argument(
        "--battery-state",
        choices=("auto", "bypass", "charging", "low-power", "low-battery", "idle"),
        default="auto",
        help="Battery state for icon unmixing (default: auto)",
    )
    p.add_argument("--pad-lr", type=int, default=96, help="Symmetric left/right shadow margin around shell in px (default: 96)")
    p.add_argument("--pad-top", type=int, default=41, help="Top shadow margin above pill/notch in px (default: 41)")
    p.add_argument("--pad-bottom", type=int, default=116, help="Bottom shadow margin below shell in px (default: 116)")
    p.add_argument("--debug-zoom", help="Write a 4x zoom verification sheet on white, #0d1117, and checkerboard")
    return p


def main() -> int:
    args = build_parser().parse_args()

    if args.legacy:
        args.top_right_r = 5.0
        args.bottom_right_r = 26.0
        args.br_style = "circular"
        if args.shell_width is None:
            args.shell_width = 244.0
    elif args.shell_width is None:
        args.shell_width = 231.0

    scale = args.scale
    color_chunks = extract_color_chunks(args.input)
    src = np.array(Image.open(args.input).convert("RGB"), dtype=np.float32)
    h, w = src.shape[:2]

    if args.shell_rect:
        shell_rect = tuple(float(v) for v in parse_csv_floats(args.shell_rect, 4, "--shell-rect"))
    else:
        shell_rect = detect_shell_rect(src, scale, args.shell_width, args.notch_height)

    if args.notch_x is not None:
        notch_x = args.notch_x
    else:
        notch_x = detect_notch_x(src, shell_rect, scale, args.notch_height)

    shell_mask = render_shell_mask(
        w,
        h,
        shell_rect,
        scale,
        args.corner_r,
        args.top_right_r,
        args.bottom_right_r,
        args.br_style,
        args.notch_base_width,
        args.notch_height,
        args.notch_fillet,
        args.notch_tip_r,
        notch_x,
    )

    pill_mask, pill_box, pill_mode = resolve_pill_mask(src, shell_rect, notch_x, scale, args)

    shell_rgb = propagate_edge_rgb(src, shell_mask, solid_thresh=0.92, passes=4)
    shell_rgba = np.zeros((h, w, 4), dtype=np.float32)
    shell_rgba[:, :, :3] = shell_rgb / 255.0
    shell_rgba[:, :, 3] = shell_mask

    pill_info = None
    if pill_box is not None and not args.no_pill:
        src_pill_rgb = (
            np.array(parse_csv_floats(args.src_pill_rgb, 3, "--src-pill-rgb"), dtype=np.float32)
            if args.src_pill_rgb
            else None
        )
        if args.keep_pill_color:
            flat_rgb = sample_src_pill_rgb(src, pill_box) if src_pill_rgb is None else src_pill_rgb
            pill_rgb = propagate_edge_rgb(src, pill_mask, solid_thresh=0.95, passes=2)
            part = (pill_mask > 0.0) & (pill_mask < 0.99)
            pill_rgb[part] = flat_rgb
            pill_info = {"state": "kept", "src_pill_rgb": np.round(flat_rgb, 1).tolist()}
        else:
            target_rgb = parse_hex_rgb(args.target_pill_hex)
            pill_rgb, pill_info = recolor_pill_with_battery(
                src, pill_box, pill_mask, target_rgb, src_pill_rgb, args.battery_state
            )
        pill_rgba = np.zeros((h, w, 4), dtype=np.float32)
        pill_rgba[:, :, :3] = pill_rgb / 255.0
        pill_rgba[:, :, 3] = pill_mask
    else:
        pill_rgba = np.zeros((h, w, 4), dtype=np.float32)

    # Scale shadow geometry relative to 2x Retina defaults.
    sf = scale / 2.0
    shell_layers = [(r * sf, int(round(ox * sf)), int(round(oy * sf)), a) for r, ox, oy, a in SHELL_SHADOW_LAYERS]
    pill_layers = [(r * sf, int(round(ox * sf)), int(round(oy * sf)), a) for r, ox, oy, a in PILL_SHADOW_LAYERS]

    sx, sy, sw, sh = shell_rect
    top_content = min(sy, float(pill_box[1])) if (pill_box is not None and not args.no_pill) else sy
    bot_content = sy + sh
    shell_mid_x = sx + sw / 2.0

    half_out_w = int(round(sw / 2.0)) + args.pad_lr
    # Pad generously beyond the desired crop so Gaussian blur never clips before cropping.
    work_margin = max(64, int(round(96 * sf)))
    target_x0 = int(round(shell_mid_x)) - half_out_w
    target_x1 = int(round(shell_mid_x)) + half_out_w
    target_y0 = int(round(top_content)) - args.pad_top
    target_y1 = int(round(bot_content)) + args.pad_bottom

    pad_l = max(work_margin, -target_x0 + work_margin)
    pad_r = max(work_margin, target_x1 - w + work_margin)
    pad_t = max(work_margin, -target_y0 + work_margin)
    pad_b = max(work_margin, target_y1 - h + work_margin)
    ch, cw = h + pad_t + pad_b, w + pad_l + pad_r

    def pad_arr(a: np.ndarray) -> np.ndarray:
        out = np.zeros((ch, cw) + a.shape[2:], dtype=np.float32)
        out[pad_t:pad_t + h, pad_l:pad_l + w] = a
        return out

    shell_mask_p = pad_arr(shell_mask)
    shell_rgba_p = pad_arr(shell_rgba)
    shell_shadow = make_shadow_layer(shell_mask_p, shell_layers)

    if pill_box is not None and not args.no_pill:
        pill_mask_p = pad_arr(pill_mask)
        pill_rgba_p = pad_arr(pill_rgba)
        pill_shadow = make_shadow_layer(pill_mask_p, pill_layers)
        comp = alpha_over(shell_shadow, pill_shadow)
        comp = alpha_over(pill_rgba_p, comp)
    else:
        comp = shell_shadow
    comp = alpha_over(shell_rgba_p, comp)

    # Crop symmetrically around shell center, expanding if any shadow alpha touches the border.
    cx0 = target_x0 + pad_l
    cx1 = target_x1 + pad_l
    cy0 = target_y0 + pad_t
    cy1 = target_y1 + pad_t
    cropped = comp[cy0:cy1, cx0:cx1]

    def border_max(arr: np.ndarray) -> float:
        return float(max(arr[0, :, 3].max(), arr[-1, :, 3].max(), arr[:, 0, 3].max(), arr[:, -1, 3].max()))

    if border_max(cropped) > 0.0:
        raise AssertionError(
            f"Shadow clipped at border (max_border_alpha={border_max(cropped):.5f}); "
            "increase --pad-lr / --pad-top / --pad-bottom"
        )

    out_dir = os.path.dirname(os.path.abspath(args.output))
    if out_dir:
        os.makedirs(out_dir, exist_ok=True)
    out_u8 = (np.clip(cropped, 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8)
    Image.fromarray(out_u8, mode="RGBA").save(args.output, optimize=True)
    inject_chunks_after_ihdr(args.output, color_chunks)

    # Assert Display P3 / DPI chunks survived byte-for-byte.
    saved_chunks = extract_color_chunks(args.output)
    assert saved_chunks == color_chunks, (
        f"Color chunk mismatch after save: expected {[t for t, _ in color_chunks]}, "
        f"got {[t for t, _ in saved_chunks]}"
    )

    if args.debug_zoom:
        write_debug_zoom(cropped, shell_rect, pill_box, (pad_l - cx0, pad_t - cy0), args.debug_zoom)

    print(
        f"wrote {args.output} ({cropped.shape[1]}x{cropped.shape[0]}) "
        f"shell={tuple(int(round(v)) for v in shell_rect)} notch_x={int(round(notch_x))} "
        f"pill={pill_box} mode={pill_mode} max_border_alpha={border_max(cropped):.5f} "
        f"chunks={[t.decode('ascii') for t, _ in saved_chunks]}"
    )
    if pill_info:
        print(f"pill_info={pill_info}")
    if args.debug_zoom:
        print(f"wrote debug zoom sheet {args.debug_zoom}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
