"""Unit and API tests for Feature #3: Exam Paper Handwriting Eraser."""

from __future__ import annotations

import io
import numpy as np
from PIL import Image, ImageDraw
import pytest
from httpx import AsyncClient

from app.services.ink_eraser_service import erase_handwriting_bytes
from tests.conftest import register_and_auth


def _make_synthetic_exam_image(
    width: int = 420,
    height: int = 300,
    include_pencil: bool = False,
) -> tuple[bytes, dict[str, np.ndarray]]:
    """Build a synthetic exam paper PNG with black print + red/blue handwritten marks.

    Returns (png_bytes, region_masks) where region_masks has boolean masks for
    printed black bars, red pen strokes, blue pen strokes, and optional pencil strokes.
    """
    # Slightly warm white exam paper background
    paper_rgb = (248, 246, 240)
    im = Image.new("RGB", (width, height), paper_rgb)
    draw = ImageDraw.Draw(im)

    # Printed black text-like bars & geometric math-like strokes (clean dark neutral gray/black)
    black_mask_img = Image.new("L", (width, height), 0)
    black_draw = ImageDraw.Draw(black_mask_img)
    for y in (40, 72, 104, 210, 242):
        draw.rectangle([30, y, 360, y + 10], fill=(22, 22, 24))
        black_draw.rectangle([30, y, 360, y + 10], fill=255)
    # Vertical printed fraction / bracket strokes
    for x in (60, 140, 220, 300):
        draw.rectangle([x, 128, x + 8, 178], fill=(18, 20, 22))
        black_draw.rectangle([x, 128, x + 8, 178], fill=255)

    # Bright red pen handwritten checkmarks / circles / underlines (separated from black bars)
    red_mask_img = Image.new("L", (width, height), 0)
    red_draw = ImageDraw.Draw(red_mask_img)
    draw.line([(40, 192), (180, 192)], fill=(225, 32, 32), width=6)
    red_draw.line([(40, 192), (180, 192)], fill=255, width=6)
    draw.ellipse([245, 130, 285, 170], outline=(215, 25, 40), width=5)
    red_draw.ellipse([245, 130, 285, 170], outline=255, width=5)

    # Blue pen handwritten notes & slashes
    blue_mask_img = Image.new("L", (width, height), 0)
    blue_draw = ImageDraw.Draw(blue_mask_img)
    draw.line([(200, 192), (355, 192)], fill=(28, 72, 215), width=6)
    blue_draw.line([(200, 192), (355, 192)], fill=255, width=6)
    draw.line([(88, 136), (124, 172)], fill=(35, 85, 220), width=5)
    blue_draw.line([(88, 136), (124, 172)], fill=255, width=5)

    # Optional faint light-gray pencil strokes (for all_handwriting mode)
    pencil_mask_img = Image.new("L", (width, height), 0)
    pencil_draw = ImageDraw.Draw(pencil_mask_img)
    if include_pencil:
        draw.line([(40, 272), (320, 272)], fill=(182, 182, 182), width=6)
        pencil_draw.line([(40, 272), (320, 272)], fill=255, width=6)

    buf = io.BytesIO()
    im.save(buf, format="PNG")
    masks = {
        "black": np.asarray(black_mask_img) > 128,
        "red": np.asarray(red_mask_img) > 128,
        "blue": np.asarray(blue_mask_img) > 128,
        "pencil": np.asarray(pencil_mask_img) > 128,
    }
    return buf.getvalue(), masks


def test_color_pen_eraser_removes_red_blue_and_preserves_black_print():
    raw_png, masks = _make_synthetic_exam_image()
    result = erase_handwriting_bytes(raw_png, mode="color_pen")

    assert result.mode == "color_pen"
    assert result.erased_pixel_ratio > 0.0
    assert result.image_bytes[:2] == b"\xff\xd8"  # Valid JPEG header

    cleaned = np.asarray(Image.open(io.BytesIO(result.image_bytes)).convert("RGB"), dtype=np.float32)

    # Red pixels should now be neutral bright paper (no strong red channel dominance)
    red_pixels = cleaned[masks["red"]]
    red_still_colored = (red_pixels[:, 0] - red_pixels[:, 1]) > 22.0
    red_removed_ratio = 1.0 - float(np.mean(red_still_colored))
    assert red_removed_ratio > 0.85, f"Expected >85% red removed, got {red_removed_ratio:.3f}"

    # Blue pixels should now be neutral bright paper (no strong blue channel dominance)
    blue_pixels = cleaned[masks["blue"]]
    blue_still_colored = (blue_pixels[:, 2] - blue_pixels[:, 0]) > 22.0
    blue_removed_ratio = 1.0 - float(np.mean(blue_still_colored))
    assert blue_removed_ratio > 0.85, f"Expected >85% blue removed, got {blue_removed_ratio:.3f}"

    # Printed black bars must remain dark & crisp (>90% preserved)
    black_pixels = cleaned[masks["black"]]
    black_luma = (
        0.299 * black_pixels[:, 0]
        + 0.587 * black_pixels[:, 1]
        + 0.114 * black_pixels[:, 2]
    )
    black_preserved_ratio = float(np.mean(black_luma < 90.0))
    assert black_preserved_ratio > 0.90, (
        f"Expected >90% black printed pixels preserved, got {black_preserved_ratio:.3f}"
    )


def test_all_handwriting_mode_suppresses_pencil_and_preserves_black_print():
    raw_png, masks = _make_synthetic_exam_image(include_pencil=True)
    result = erase_handwriting_bytes(raw_png, mode="all_handwriting")

    assert result.mode == "all_handwriting"
    assert result.erased_pixel_ratio > 0.0
    cleaned = np.asarray(Image.open(io.BytesIO(result.image_bytes)).convert("RGB"), dtype=np.float32)

    # Pencil stroke brightness should lift close to paper background (>225)
    pencil_pixels = cleaned[masks["pencil"]]
    pencil_luma = (
        0.299 * pencil_pixels[:, 0]
        + 0.587 * pencil_pixels[:, 1]
        + 0.114 * pencil_pixels[:, 2]
    )
    assert float(np.mean(pencil_luma > 225.0)) > 0.85

    # Printed black text remains crisp
    black_pixels = cleaned[masks["black"]]
    black_luma = (
        0.299 * black_pixels[:, 0]
        + 0.587 * black_pixels[:, 1]
        + 0.114 * black_pixels[:, 2]
    )
    assert float(np.mean(black_luma < 95.0)) > 0.90


@pytest.mark.asyncio
async def test_ink_eraser_api_clean_upload_and_item_clean_image(client: AsyncClient):
    auth = await register_and_auth(client)
    h = auth["headers"]
    raw_png, _ = _make_synthetic_exam_image()

    # 1. Test POST /api/v1/ink-eraser/clean-upload
    upload_clean = await client.post(
        "/api/v1/ink-eraser/clean-upload",
        files={"file": ("exam_page.png", raw_png, "image/png")},
        data={"mode": "color_pen"},
        headers=h,
    )
    assert upload_clean.status_code == 200, upload_clean.text
    assert upload_clean.headers["content-type"].startswith("image/jpeg")
    assert "x-erased-ratio" in upload_clean.headers
    assert float(upload_clean.headers["x-erased-ratio"]) > 0.0
    assert upload_clean.content[:2] == b"\xff\xd8"

    # 2. Upload image as SourceAsset & run mock OCR to produce linked StudyItems
    up = await client.post(
        "/api/v1/assets/upload-image",
        files={"file": ("math_exam_sheet.png", raw_png, "image/png")},
        headers=h,
    )
    assert up.status_code == 200, up.text
    asset_id = up.json()["asset"]["id"]

    ocr = await client.post(f"/api/v1/assets/{asset_id}/ocr/retry", headers=h)
    assert ocr.status_code == 200, ocr.text
    items = ocr.json()["items"]
    assert len(items) >= 1
    item_id = items[0]["id"]

    # 3. Test GET /api/v1/ink-eraser/items/{item_id}/clean-image (cropped, cache miss then hit)
    first = await client.get(
        f"/api/v1/ink-eraser/items/{item_id}/clean-image",
        params={"full": False, "mode": "color_pen"},
        headers=h,
    )
    assert first.status_code == 200, first.text
    assert first.headers["content-type"].startswith("image/jpeg")
    assert "x-erased-ratio" in first.headers
    assert first.headers.get("x-ink-eraser-cache") == "miss"
    assert first.content[:2] == b"\xff\xd8"

    second = await client.get(
        f"/api/v1/ink-eraser/items/{item_id}/clean-image",
        params={"full": False, "mode": "color_pen"},
        headers=h,
    )
    assert second.status_code == 200
    assert second.headers.get("x-ink-eraser-cache") == "hit"
    assert second.content == first.content

    # 4. Test full=true & all_handwriting mode
    full_resp = await client.get(
        f"/api/v1/ink-eraser/items/{item_id}/clean-image",
        params={"full": True, "mode": "all_handwriting"},
        headers=h,
    )
    assert full_resp.status_code == 200, full_resp.text
    assert full_resp.headers["content-type"].startswith("image/jpeg")
    assert full_resp.headers.get("x-ink-eraser-mode") == "all_handwriting"
    assert full_resp.content[:2] == b"\xff\xd8"
