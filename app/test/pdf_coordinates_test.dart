import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyecho_app/core/utils/pdf_geometry.dart';

void main() {
  test('A09: normalized [0..1] PDF coordinates stay aligned across phone, tablet, and 2.5x zoom',
      () {
    const tabletPage = Size(800, 1131);
    const leftColRectPx = Rect.fromLTRB(56, 140, 368, 420);

    final norm = PdfGeometry.normalizeRect(leftColRectPx, tabletPage);
    expect(norm.left, greaterThanOrEqualTo(0.0));
    expect(norm.right, lessThan(0.5)); // strictly left column

    // Project onto phone screen and zoomed tablet, then back
    for (final targetSize in const [
      Size(360, 509),
      Size(2000, 2827.5),
      Size(600, 848.25),
    ]) {
      final projected = PdfGeometry.denormalizeRect(norm, targetSize);
      final roundTrip = PdfGeometry.normalizeRect(projected, targetSize);
      final backOnTablet = PdfGeometry.denormalizeRect(roundTrip, tabletPage);
      expect((backOnTablet.left - leftColRectPx.left).abs(), lessThan(1.0));
      expect((backOnTablet.top - leftColRectPx.top).abs(), lessThan(1.0));
      expect((backOnTablet.right - leftColRectPx.right).abs(), lessThan(1.0));
      expect((backOnTablet.bottom - leftColRectPx.bottom).abs(), lessThan(1.0));
    }
  });
}
