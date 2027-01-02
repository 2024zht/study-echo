"""Zero-token local exam paper handwriting & pen-mark eraser using Pillow + NumPy.

Vectorized HSV/chroma detection removes colored handwritten marks (red/pink/orange
corrections, blue/cyan/purple pen strokes, green marks, bright highlighters) and
optionally faint light-gray pencil/watermark strokes while keeping dark printed
black text and mathematical formulas razor-sharp.
"""

from __future__ import annotations

from dataclasses import dataclass
import io
from typing import Literal

import numpy as np
from PIL import Image, ImageFilter, ImageOps

EraseMode = Literal["color_pen", "all_handwriting"]
VALID_ERASE_MODES: tuple[str, ...] = ("color_pen", "all_handwriting")


@dataclass(frozen=True)
class EraseResult:
    """Output of local handwriting erasure."""

    image_bytes: bytes
    erased_pixel_ratio: float
    mode: EraseMode
    width: int
    height: int

    @property
    def metadata(self) -> dict[str, float | int | str]:
        return {
            "erased_pixel_ratio": self.erased_pixel_ratio,
            "mode": self.mode,
            "width": self.width,
            "height": self.height,
        }


def _dilate_3x3(mask: np.ndarray) -> np.ndarray:
    """Fast 1-pixel morphological dilation (3x3 neighborhood) using pure NumPy."""
    padded = np.pad(mask, ((1, 1), (1, 1)), mode="edge")
    return (
        padded[:-2, :-2]
        | padded[:-2, 1:-1]
        | padded[:-2, 2:]
        | padded[1:-1, :-2]
        | padded[1:-1, 1:-1]
        | padded[1:-1, 2:]
        | padded[2:, :-2]
        | padded[2:, 1:-1]
        | padded[2:, 2:]
    )


def _open_rgb_image(raw_bytes: bytes) -> Image.Image:
    """Decode image bytes, fix EXIF rotation, and flatten alpha onto white paper."""
    try:
        with Image.open(io.BytesIO(raw_bytes)) as opened:
            im = ImageOps.exif_transpose(opened)
            if im.mode in ("RGBA", "LA") or (
                im.mode == "P" and "transparency" in im.info
            ):
                rgba = im.convert("RGBA")
                white_bg = Image.new("RGBA", rgba.size, (255, 255, 255, 255))
                return Image.alpha_composite(white_bg, rgba).convert("RGB")
            return im.convert("RGB")
    except Exception as exc:
        raise ValueError("Invalid or unsupported image data") from exc


def _estimate_local_paper_rgb(
    rgb: np.ndarray,
    paper_mask: np.ndarray,
) -> np.ndarray:
    """Estimate smooth local paper background RGB without ink/pen contamination.

    Non-paper pixels (printed ink + detected handwriting) are replaced by the
    global paper median before coarse downsampling + median/box filtering and
    bilinear upsampling, preventing dark bleed near text or color bleed near ink.
    """
    h, w, _ = rgb.shape
    if np.any(paper_mask):
        # Stride-sample paper pixels for fast exact-enough median on large photos
        paper_pixels = rgb[paper_mask]
        if paper_pixels.shape[0] > 40_000:
            step = max(1, paper_pixels.shape[0] // 40_000)
            paper_pixels = paper_pixels[::step]
        global_paper = np.median(paper_pixels, axis=0).astype(np.float32)
    else:
        global_paper = np.array([248.0, 248.0, 248.0], dtype=np.float32)

    filled = np.where(paper_mask[:, :, None], rgb, global_paper[None, None, :])
    filled_u8 = np.clip(filled, 0.0, 255.0).astype(np.uint8)

    grid_w = max(1, min(w, max(16, w // 16)))
    grid_h = max(1, min(h, max(16, h // 16)))
    pil_small = Image.fromarray(filled_u8, mode="RGB").resize(
        (grid_w, grid_h), Image.Resampling.BILINEAR
    )
    if grid_w >= 3 and grid_h >= 3:
        pil_small = pil_small.filter(ImageFilter.MedianFilter(size=3))
    pil_small = pil_small.filter(ImageFilter.BoxBlur(radius=1.5))
    local_bg = pil_small.resize((w, h), Image.Resampling.BILINEAR)
    return np.asarray(local_bg, dtype=np.float32)


def _detect_color_pen_mask(
    rgb: np.ndarray,
) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """Vectorized RGB -> HSV/chroma detection of colored pen & highlighter marks.

    Returns (color_mask, core_black_mask, luma, chroma).
    """
    r = rgb[:, :, 0]
    g = rgb[:, :, 1]
    b = rgb[:, :, 2]

    max_c = np.maximum(np.maximum(r, g), b)
    min_c = np.minimum(np.minimum(r, g), b)
    chroma = max_c - min_c
    sat = chroma / np.maximum(max_c, 1.0)
    val = max_c / 255.0
    luma = 0.299 * r + 0.587 * g + 0.114 * b

    # Core neutral dark printed ink (black text, math symbols, grid lines)
    core_black = (max_c < 105.0) & (chroma < 22.0)

    # Strong channel-dominance cues for red/pink/orange, blue/cyan/purple, and green pens
    red_dom = (r - g >= 26.0) & (r - b >= 14.0)
    pink_magenta_dom = (r - g >= 24.0) & (b - g >= 16.0)
    blue_purple_dom = (b - r >= 24.0) & (chroma >= 24.0)
    cyan_dom = (b - r >= 22.0) & (g - r >= 20.0)
    green_dom = (g - r >= 24.0) & (g - b >= 16.0)

    # General high-saturation strokes (catches orange/yellow highlighters & vivid ink)
    vivid_chroma = (sat >= 0.24) & (chroma >= 28.0)
    bright_highlighter = (val >= 0.50) & (sat >= 0.20) & (chroma >= 30.0)

    color_mask = (
        red_dom
        | pink_magenta_dom
        | blue_purple_dom
        | cyan_dom
        | green_dom
        | vivid_chroma
        | bright_highlighter
    ) & (~core_black)

    return color_mask, core_black, luma, chroma


def erase_handwriting_bytes(
    raw_bytes: bytes,
    *,
    mode: str = "color_pen",
    jpeg_quality: int = 92,
) -> EraseResult:
    """Erase handwritten pen marks from an exam paper image locally (0 tokens).

    Args:
        raw_bytes: Encoded source image bytes (JPEG/PNG/WEBP/etc.).
        mode:
            - "color_pen": removes red/pink/orange/blue/cyan/purple/green pen
              and highlighter marks with 1px anti-aliased halo cleanup while
              preserving black printed glyphs razor-sharp.
            - "all_handwriting": color_pen plus faint light-gray pencil and
              watermark stroke suppression with light paper normalization.
        jpeg_quality: Output JPEG quality (1-95).

    Returns:
        EraseResult containing clean JPEG bytes and erasure metadata.
    """
    if mode not in VALID_ERASE_MODES:
        raise ValueError(
            f"Unsupported ink eraser mode '{mode}'. Expected one of {VALID_ERASE_MODES}."
        )
    if not raw_bytes:
        raise ValueError("Empty image bytes")

    im = _open_rgb_image(raw_bytes)
    w, h = im.size
    rgb = np.asarray(im, dtype=np.float32)

    color_mask, core_black, luma, _chroma = _detect_color_pen_mask(rgb)

    # Dilate color mask by 1px to clean colored anti-aliased halos without eating black print
    dilated_color = _dilate_3x3(color_mask) & (~core_black)
    halo_only = dilated_color & (~color_mask)

    # Estimate clean local paper background using pixels that are neither ink nor dark print
    paper_seed_mask = (~dilated_color) & (luma > 140.0)
    local_paper = _estimate_local_paper_rgb(rgb, paper_seed_mask)
    bg_luma = (
        0.299 * local_paper[:, :, 0]
        + 0.587 * local_paper[:, :, 1]
        + 0.114 * local_paper[:, :, 2]
    )

    # Build smooth replacement alpha map (1.0 on core strokes, 0.85 on 1px halo)
    alpha = np.zeros((h, w), dtype=np.float32)
    alpha[halo_only] = 0.85
    alpha[color_mask] = 1.0

    erased_mask = dilated_color.copy()

    if mode == "all_handwriting":
        # Protect dark printed glyphs AND their 1px anti-aliased fringe
        dark_thresh = np.minimum(120.0, bg_luma * 0.58)
        dark_print = (~dilated_color) & (luma <= dark_thresh)
        protected_print = _dilate_3x3(dark_print)

        # Suppress faint light-gray pencil / watermark strokes away from printed text
        faint_pencil = (
            (~dilated_color)
            & (~protected_print)
            & (luma < (bg_luma - 12.0))
            & (luma >= np.minimum(125.0, bg_luma * 0.56))
        )
        faint_dilated = _dilate_3x3(faint_pencil) & (~protected_print)
        alpha[faint_dilated] = np.maximum(alpha[faint_dilated], 0.78)
        alpha[faint_pencil] = 1.0
        erased_mask |= faint_pencil

    # Blend masked regions smoothly with local paper background
    out_rgb = rgb * (1.0 - alpha[:, :, None]) + local_paper * alpha[:, :, None]

    if mode == "all_handwriting":
        # Light paper illumination normalization while keeping dark printed text crisp
        gain = np.clip(248.0 / np.maximum(local_paper, 80.0), 0.95, 1.32)
        normalized = np.clip(out_rgb * gain, 0.0, 255.0)
        # Keep dark printed strokes deep dark while evening out paper background
        paper_weight = np.clip((luma - 85.0) / 85.0, 0.0, 1.0)[:, :, None]
        out_rgb = out_rgb * (1.0 - 0.7 * paper_weight) + normalized * (
            0.7 * paper_weight
        )

    out_u8 = np.clip(np.rint(out_rgb), 0.0, 255.0).astype(np.uint8)
    out_img = Image.fromarray(out_u8, mode="RGB")
    buf = io.BytesIO()
    out_img.save(buf, format="JPEG", quality=jpeg_quality, optimize=True)

    total_pixels = max(1, h * w)
    erased_ratio = round(float(np.count_nonzero(erased_mask)) / total_pixels, 6)

    return EraseResult(
        image_bytes=buf.getvalue(),
        erased_pixel_ratio=erased_ratio,
        mode=mode,  # type: ignore[arg-type]
        width=w,
        height=h,
    )
