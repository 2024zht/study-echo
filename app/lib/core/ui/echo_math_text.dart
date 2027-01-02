import 'package:flutter_math_fork/flutter_math.dart';
import 'package:material_ui/material_ui.dart';
import 'package:studyecho_app/core/ui/echo_ui.dart';

/// A single parsed segment from mixed prose + LaTeX text.
class MathSegment {
  final bool isMath;
  final bool isBlock;

  /// Original substring (including `$` / `$$` delimiters for math segments).
  final String raw;

  /// Inner TeX string (without delimiters) when [isMath] is true; otherwise plain text.
  final String content;

  const MathSegment({
    required this.isMath,
    required this.isBlock,
    required this.raw,
    required this.content,
  });
}

/// Regex matching `$$...$$`, `$...$`, `\[...\]`, and `\(...\)`.
final _mathTokenRegex = RegExp(
  r'(\$\$[\s\S]+?\$\$|\\\[[\s\S]+?\\\]|(?<!\\)\$(?!\s)(?:\\.|[^$\n])+?(?<!\s)\$|\\\([\s\S]+?\\\))',
);

/// Clean up common over-escaped or control-char-mangled LaTeX client-side (defense in depth).
String sanitizeTex(String tex) {
  var out = tex.trim();
  // Repair control characters if any legacy DB item was saved with unescaped JSON \b/\f/\t/\n/\r
  out = out
      .replaceAll('\x08egin', r'\begin')
      .replaceAll('\x08ar', r'\bar')
      .replaceAll('\x0crac', r'\frac')
      .replaceAll('\text', r'\text')
      .replaceAll('\times', r'\times')
      .replaceAll('\notin', r'\notin')
      .replaceAll('\neq', r'\neq');
  // Repair malformed `extoverlineA` / `egin{pmatrix}` from earlier scans
  out = out.replaceAllMapped(
    RegExp(r'(?:\\?t?ext\{?overline\}?)\s*([A-Za-z])'),
    (m) => r'\overline{' '${m.group(1)}}',
  );
  out = out.replaceAllMapped(
    RegExp(r'^egin\{'),
    (_) => r'\begin{',
  );
  // Repair double-escaped multi-letter commands like `\\frac` -> `\frac` while keeping matrix `\\ `
  out = out.replaceAllMapped(
    RegExp(r'\\\\([A-Za-z]{2,})'),
    (m) => '\\${m.group(1)}',
  );
  // flutter_math_fork supports \le / \ge better than \leqslant / \geqslant in some edge cases
  out = out.replaceAll(r'\leqslant', r'\le').replaceAll(r'\geqslant', r'\ge');
  return out;
}

/// Splits [input] into alternating plain text and LaTeX math segments.
List<MathSegment> parseMathSegments(String input) {
  if (input.isEmpty) return const [];
  final result = <MathSegment>[];
  var cursor = 0;

  for (final m in _mathTokenRegex.allMatches(input)) {
    if (m.start > cursor) {
      final plain = input.substring(cursor, m.start);
      result.add(
        MathSegment(
          isMath: false,
          isBlock: false,
          raw: plain,
          content: plain,
        ),
      );
    }
    final raw = m.group(0)!;
    bool isBlock = false;
    String inner;
    if (raw.startsWith(r'$$') && raw.endsWith(r'$$') && raw.length >= 4) {
      isBlock = true;
      inner = raw.substring(2, raw.length - 2);
    } else if (raw.startsWith(r'\[') && raw.endsWith(r'\]') && raw.length >= 4) {
      isBlock = true;
      inner = raw.substring(2, raw.length - 2);
    } else if (raw.startsWith(r'\(') && raw.endsWith(r'\)') && raw.length >= 4) {
      inner = raw.substring(2, raw.length - 2);
    } else if (raw.startsWith(r'$') && raw.endsWith(r'$') && raw.length >= 2) {
      inner = raw.substring(1, raw.length - 1);
    } else {
      inner = raw;
    }

    final cleaned = sanitizeTex(inner);
    if (cleaned.isEmpty) {
      result.add(
        MathSegment(isMath: false, isBlock: false, raw: raw, content: raw),
      );
    } else {
      result.add(
        MathSegment(
          isMath: true,
          isBlock: isBlock,
          raw: raw,
          content: cleaned,
        ),
      );
    }
    cursor = m.end;
  }

  if (cursor < input.length) {
    final tail = input.substring(cursor);
    result.add(
      MathSegment(isMath: false, isBlock: false, raw: tail, content: tail),
    );
  }
  return result;
}

/// Returns true if [input] contains at least one `$...$` / `$$...$$` math expression.
bool containsMathFormula(String input) =>
    parseMathSegments(input).any((s) => s.isMath);

final _bareLatexCmdRegex = RegExp(
  r'\\(frac|dfrac|tfrac|sqrt|pi|ln|log|sin|cos|tan|cot|sec|csc|lim|sum|int|oint|prod|infty|le|ge|leqslant|geqslant|neq|approx|equiv|pm|mp|cdot|times|div|alpha|beta|gamma|delta|theta|lambda|mu|sigma|omega|phi|psi|vec|overline|bar|hat|tilde|left|right|begin|text|mathrm|boldsymbol|to|rightarrow|Rightarrow)\b',
);
final _bareSubSupRegex = RegExp(r'[A-Za-z0-9\)\}]\s*[\^_]\s*(\{[^}]+\}|[A-Za-z0-9+\-]+)');
final _cjkRegex = RegExp(r'[\u4e00-\u9fff]');

/// Wraps bare LaTeX math answers (e.g. `a_n = n^2 \pi`, `\frac{1}{3}`,
/// `\ln 2 - \frac{1}{2}`) in `$...$` so `EchoMathText` renders them as real math
/// even if the LLM omitted dollar delimiters.
String normalizeAnswerForMath(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return trimmed;
  if (containsMathFormula(trimmed)) return trimmed;

  final hasLatexCmd = _bareLatexCmdRegex.hasMatch(trimmed);
  final hasSubSup = _bareSubSupRegex.hasMatch(trimmed);
  if (!hasLatexCmd && !hasSubSup) return trimmed;

  // If pure math (no Chinese characters), wrap entire expression cleanly
  if (!_cjkRegex.hasMatch(trimmed)) {
    return '\$$trimmed\$';
  }

  // If mixed Chinese + bare math (e.g. "充要条件" won't match above; e.g. "答案：\frac{1}{3}"),
  // wrap contiguous non-Chinese math runs containing commands/subscripts
  return trimmed.replaceAllMapped(
    RegExp(r'[^\u4e00-\u9fff，。；：、（）\n]+'),
    (m) {
      final seg = m.group(0)!.trim();
      if (seg.isEmpty) return m.group(0)!;
      if (_bareLatexCmdRegex.hasMatch(seg) || _bareSubSupRegex.hasMatch(seg)) {
        return ' \$$seg\$ ';
      }
      return m.group(0)!;
    },
  ).trim();
}

/// Returns true if [input] contains either explicit `$...$` or bare LaTeX math.
bool containsAnyMath(String input) =>
    containsMathFormula(normalizeAnswerForMath(input));

/// Extracts all math formula segments from [input] in order.
List<MathSegment> extractMathFormulas(String input) =>
    parseMathSegments(input).where((s) => s.isMath).toList();

/// Renders mixed Chinese/English text with inline `$...$` and block `$$...$$`
/// LaTeX formulas cleanly via `flutter_math_fork`, with graceful fallback.
class EchoMathText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow overflow;

  const EchoMathText(
    this.text, {
    super.key,
    this.style,
    this.maxLines,
    this.overflow = TextOverflow.clip,
  });

  @override
  Widget build(BuildContext context) {
    final baseStyle = style ?? DefaultTextStyle.of(context).style;
    final segments = parseMathSegments(text);

    if (segments.isEmpty || !segments.any((s) => s.isMath)) {
      return _buildInlineParagraph(context, segments, baseStyle);
    }

    final hasBlock = segments.any((s) => s.isBlock) && maxLines == null;
    if (!hasBlock) {
      return _buildInlineParagraph(context, segments, baseStyle);
    }

    // Split around block equations so wide display formulas get horizontal scroll.
    final children = <Widget>[];
    final inlineBuf = <MathSegment>[];

    void flushInline() {
      if (inlineBuf.isEmpty) return;
      final joinedPlain = inlineBuf.map((e) => e.raw).join();
      if (joinedPlain.trim().isNotEmpty) {
        children.add(_buildInlineParagraph(context, List.of(inlineBuf), baseStyle));
      }
      inlineBuf.clear();
    }

    for (final seg in segments) {
      if (seg.isMath && seg.isBlock) {
        flushInline();
        children.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: _MathFormulaWidget(
                tex: seg.content,
                rawFallback: seg.raw,
                style: baseStyle.copyWith(
                  fontSize: (baseStyle.fontSize ?? 15) + 1.5,
                ),
                mathStyle: MathStyle.display,
              ),
            ),
          ),
        );
      } else {
        inlineBuf.add(seg);
      }
    }
    flushInline();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }

  /// Parses lightweight `**bold**` markers and `* ` list prefixes cleanly
  /// so users never see raw Markdown syntax.
  /// Parses lightweight Markdown (`**bold**`, `### headings`, `* ` / `- ` bullets,
  /// escaped `\_`, and `->` arrows) so users NEVER see raw Markdown syntax.
  List<InlineSpan> _buildStyledPlainSpans(String raw, TextStyle baseStyle) {
    final normalized = raw
        .replaceAll(r'\_', '_')
        .replaceAllMapped(
          RegExp(r'(^|\n)[ \t]*#{1,4}[ \t]+'),
          (m) => '${m.group(1)}',
        )
        .replaceAllMapped(
          RegExp(r'(^|\n)[ \t]*[\*\-][ \t]+'),
          (m) => '${m.group(1)}• ',
        );
    final boldRegex = RegExp(r'\*\*(.+?)\*\*');
    if (!boldRegex.hasMatch(normalized)) {
      return [TextSpan(text: normalized, style: baseStyle)];
    }
    final out = <InlineSpan>[];
    var cursor = 0;
    for (final m in boldRegex.allMatches(normalized)) {
      if (m.start > cursor) {
        out.add(TextSpan(
          text: normalized.substring(cursor, m.start),
          style: baseStyle,
        ));
      }
      out.add(TextSpan(
        text: m.group(1),
        style: baseStyle.copyWith(fontWeight: FontWeight.w700),
      ));
      cursor = m.end;
    }
    if (cursor < normalized.length) {
      out.add(TextSpan(
        text: normalized.substring(cursor),
        style: baseStyle,
      ));
    }
    return out;
  }

  Widget _buildInlineParagraph(
    BuildContext context,
    List<MathSegment> segments,
    TextStyle baseStyle,
  ) {
    final mathFontSize = (baseStyle.fontSize ?? 15) * 1.04;
    final spans = <InlineSpan>[];
    for (final seg in segments) {
      if (!seg.isMath) {
        spans.addAll(_buildStyledPlainSpans(seg.content, baseStyle));
      } else {
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
              child: _MathFormulaWidget(
                tex: seg.content,
                rawFallback: seg.raw,
                style: baseStyle.copyWith(fontSize: mathFontSize),
                mathStyle: MathStyle.text,
              ),
            ),
          ),
        );
      }
    }
    return Text.rich(
      TextSpan(children: spans, style: baseStyle),
      maxLines: maxLines,
      overflow: maxLines != null ? overflow : TextOverflow.visible,
    );
  }
}

/// Standalone rendered formula widget with safe error fallback.
class EchoFormulaView extends StatelessWidget {
  final String rawOrTex;
  final TextStyle? style;
  final bool displayMode;

  const EchoFormulaView(
    this.rawOrTex, {
    super.key,
    this.style,
    this.displayMode = false,
  });

  @override
  Widget build(BuildContext context) {
    final baseStyle = style ??
        TextStyle(
          fontSize: 15,
          color: EchoPalette.of(context).ink,
        );
    var inner = rawOrTex.trim();
    if (inner.startsWith(r'$$') && inner.endsWith(r'$$') && inner.length >= 4) {
      inner = inner.substring(2, inner.length - 2);
    } else if (inner.startsWith(r'$') &&
        inner.endsWith(r'$') &&
        inner.length >= 2) {
      inner = inner.substring(1, inner.length - 1);
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: _MathFormulaWidget(
        tex: sanitizeTex(inner),
        rawFallback: rawOrTex,
        style: baseStyle,
        mathStyle: displayMode ? MathStyle.display : MathStyle.text,
      ),
    );
  }
}

class _MathFormulaWidget extends StatelessWidget {
  final String tex;
  final String rawFallback;
  final TextStyle style;
  final MathStyle mathStyle;

  const _MathFormulaWidget({
    required this.tex,
    required this.rawFallback,
    required this.style,
    required this.mathStyle,
  });

  @override
  Widget build(BuildContext context) {
    final pal = EchoPalette.of(context);
    return Math.tex(
      tex,
      mathStyle: mathStyle,
      textStyle: style,
      onErrorFallback: (_) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(
          color: pal.surfaceMuted,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(
          rawFallback,
          style: style.copyWith(
            fontFamily: 'monospace',
            fontSize: (style.fontSize ?? 14) - 1,
          ),
        ),
      ),
    );
  }
}
