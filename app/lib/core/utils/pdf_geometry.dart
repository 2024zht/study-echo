import 'dart:ui';

/// Normalized [0.0, 1.0] PDF coordinate transforms ensuring zero drift
/// across phone/tablet aspect ratios, rotation, and zoom levels (F06 / A09).
class PdfGeometry {
  const PdfGeometry._();

  static Rect normalizeRect(Rect pixelRect, Size pageRenderSize) {
    final w = pageRenderSize.width <= 0 ? 1.0 : pageRenderSize.width;
    final h = pageRenderSize.height <= 0 ? 1.0 : pageRenderSize.height;
    return Rect.fromLTRB(
      (pixelRect.left / w).clamp(0.0, 1.0),
      (pixelRect.top / h).clamp(0.0, 1.0),
      (pixelRect.right / w).clamp(0.0, 1.0),
      (pixelRect.bottom / h).clamp(0.0, 1.0),
    );
  }

  static Rect denormalizeRect(Rect normRect, Size pageRenderSize) {
    return Rect.fromLTRB(
      normRect.left * pageRenderSize.width,
      normRect.top * pageRenderSize.height,
      normRect.right * pageRenderSize.width,
      normRect.bottom * pageRenderSize.height,
    );
  }

  static Offset normalizePoint(Offset pt, Size pageRenderSize) {
    final w = pageRenderSize.width <= 0 ? 1.0 : pageRenderSize.width;
    final h = pageRenderSize.height <= 0 ? 1.0 : pageRenderSize.height;
    return Offset(
      (pt.dx / w).clamp(0.0, 1.0),
      (pt.dy / h).clamp(0.0, 1.0),
    );
  }

  static Offset denormalizePoint(Offset normPt, Size pageRenderSize) {
    return Offset(
      normPt.dx * pageRenderSize.width,
      normPt.dy * pageRenderSize.height,
    );
  }

  static List<double> rectToList(Rect r) => [r.left, r.top, r.right, r.bottom];

  static Rect rectFromList(List<double> coords) {
    if (coords.length < 4) return Rect.zero;
    return Rect.fromLTRB(coords[0], coords[1], coords[2], coords[3]);
  }
}
