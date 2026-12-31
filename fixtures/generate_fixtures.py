"""Generate sanitized sample fixtures for StudyEcho end-to-end verification:
1. fixtures/mayuan_two_questions.png   (A01: 2-question screenshot)
2. fixtures/cs408_chart_question.png   (A04: diagram-dependent question)
3. fixtures/maogai_dual_column.pdf     (A09/A10: real 2-column PDF + header/footer + short definition)
"""
from pathlib import Path

import fitz  # PyMuPDF
from PIL import Image, ImageDraw

OUT_DIR = Path(__file__).parent


def make_question_image(path: Path, title: str, lines: list[str], bg: str = "#F8FAFC", accent: str = "#1D4ED8"):
    img = Image.new("RGB", (900, 1200), color=bg)
    draw = ImageDraw.Draw(img)
    draw.rectangle([30, 30, 870, 120], fill=accent)
    draw.text((60, 65), title, fill="#FFFFFF")
    y = 170
    for idx, line in enumerate(lines):
        if line == "---":
            draw.line([50, y + 10, 850, y + 10], fill="#CBD5E1", width=3)
            y += 50
            continue
        draw.rectangle([50, y - 10, 850, y + 150], outline="#94A3B8", width=2)
        draw.text((80, y + 30), line, fill="#0F172A")
        y += 200
    # Simple diagram marker for 408 chart fixture
    if "408" in title:
        cx, cy = 450, 720
        draw.ellipse([cx - 30, cy - 30, cx + 30, cy + 30], outline=accent, width=4)
        draw.line([cx - 20, cy + 25, cx - 120, cy + 120], fill=accent, width=4)
        draw.line([cx + 20, cy + 25, cx + 120, cy + 120], fill=accent, width=4)
        draw.ellipse([cx - 150, cy + 110, cx - 90, cy + 170], outline=accent, width=4)
        draw.ellipse([cx + 90, cy + 110, cx + 150, cy + 170], outline=accent, width=4)
    img.save(path, "PNG")


def make_dual_column_pdf(path: Path):
    doc = fitz.open()
    pw, ph = 595, 842  # A4

    # Page 1: Dual-column layout with distinct header, footer, left col & right col
    p1 = doc.new_page(width=pw, height=ph)
    p1.insert_textbox(fitz.Rect(40, 18, 555, 50), "MaoGai Textbook - Chapter 1 (Header)", fontsize=10)
    # Left column (x: 40..280)
    left_text = (
        "LEFT_COL_MARKER: Practice is the sole criterion for testing truth. "
        "Any theory must be verified through objective social practice rather than majority approval. "
        "This core principle prevents dogmatism and guides continuous innovation."
    )
    p1.insert_textbox(fitz.Rect(40, 100, 275, 420), left_text, fontsize=11)
    # Right column (x: 315..555)
    right_text = (
        "RIGHT_COL_UNSELECTED_MARKER: Industrial modernization requires coordinated urban and rural development. "
        "High-quality growth emphasizes technological self-reliance and sustainable ecological governance."
    )
    p1.insert_textbox(fitz.Rect(315, 100, 555, 420), right_text, fontsize=11)
    # Footer
    p1.insert_textbox(fitz.Rect(40, 795, 555, 825), "Page 1 - Footer Copyright Notice", fontsize=9)

    # Page 2: Very short single-sentence definition (supports A10 shortfall honesty test)
    p2 = doc.new_page(width=pw, height=ph)
    p2.insert_textbox(fitz.Rect(40, 18, 555, 50), "MaoGai Textbook - Chapter 2 (Header)", fontsize=10)
    p2.insert_textbox(
        fitz.Rect(40, 120, 500, 220),
        "Truth is the faithful reflection of objective things and their laws in human consciousness.",
        fontsize=12,
    )
    p2.insert_textbox(fitz.Rect(40, 795, 555, 825), "Page 2 - Footer Copyright Notice", fontsize=9)

    doc.set_toc([
        [1, "Chapter 1: Practice and Truth", 1],
        [1, "Chapter 2: Short Definition", 2],
    ])
    doc.save(path)
    doc.close()


def main():
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    make_question_image(
        OUT_DIR / "mayuan_two_questions.png",
        "Mayuan Two Questions Sample",
        [
            "Q1: Majority agreement proves a belief is truth. (True / False)",
            "---",
            "Q2: Practice is NOT the sole criterion of truth. (True / False)",
        ],
    )
    make_question_image(
        OUT_DIR / "cs408_chart_question.png",
        "408 Binary Tree Diagram Sample",
        ["Q: Which inorder traversal is IMPOSSIBLE for the binary tree shown below?"],
        accent="#0F766E",
    )
    make_dual_column_pdf(OUT_DIR / "maogai_dual_column.pdf")
    print(f"Fixtures generated in {OUT_DIR}")


if __name__ == "__main__":
    main()
