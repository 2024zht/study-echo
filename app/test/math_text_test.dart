import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:studyecho_app/core/ui/echo_math_text.dart';

void main() {
  test('parseMathSegments extracts inline and block math while preserving text', () {
    const input =
        r'计算定积分 $\int_0^1 (3x^2 + 2x)\,dx$ 与矩阵 $$\begin{pmatrix} 1 & 0 \\ p & 1-p \end{pmatrix}$$ 的值。';
    final segs = parseMathSegments(input);
    final formulas = extractMathFormulas(input);

    expect(formulas.length, 2);
    expect(formulas[0].isBlock, isFalse);
    expect(formulas[0].content, contains(r'\int_0^1'));
    expect(formulas[1].isBlock, isTrue);
    expect(formulas[1].content, contains('pmatrix'));
    // Re-joining raw segments reproduces the exact original string
    expect(segs.map((s) => s.raw).join(), input);
  });

  testWidgets('EchoMathText renders mixed Chinese + LaTeX without errors', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: EchoMathText(
            r'【例 6.4】若极限 $\lim_{\substack{x \to 0 \\ y \to 0}} \frac{f(x,y)}{x^2+y^2}$ 存在，则 $f(x,y)$ 在 $(0,0)$ 可微。',
          ),
        ),
      ),
    );
    expect(find.byType(EchoMathText), findsOneWidget);
  });

  test('normalizeAnswerForMath wraps bare LaTeX answers cleanly', () {
    expect(normalizeAnswerForMath(r'a_n = n^2 \pi'), r'$a_n = n^2 \pi$');
    expect(normalizeAnswerForMath(r'\frac{1}{3}'), r'$\frac{1}{3}$');
    expect(normalizeAnswerForMath(r'\ln 2 - \frac{1}{2}'), r'$\ln 2 - \frac{1}{2}$');
    expect(normalizeAnswerForMath('A'), 'A');
    expect(normalizeAnswerForMath('3'), '3');
    expect(normalizeAnswerForMath(r'$a_n = n^2 \pi$'), r'$a_n = n^2 \pi$');
  });
}
