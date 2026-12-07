import 'package:material_ui/material_ui.dart';

/// Lightweight, dependency-free Markdown renderer for Vaulta AI responses and
/// GitHub release notes (headings, bullets, numbered lists, bold, italic, code).
class VaultaMarkdownText extends StatelessWidget {
  const VaultaMarkdownText({
    super.key,
    required this.text,
    this.baseStyle,
    this.selectable = false,
  });

  final String text;
  final TextStyle? baseStyle;
  final bool selectable;

  static final RegExp _headingRegex = RegExp(r'^#{1,4}\s+(.+)$');
  static final RegExp _bulletRegex = RegExp(r'^[-*•]\s+(.+)$');
  static final RegExp _numberedRegex = RegExp(r'^(\d+\.)\s+(.+)$');
  static final RegExp _inlineRegex = RegExp(
    r'\*\*(.+?)\*\*|__(.+?)__|\*(.+?)\*|`([^`]+)`',
  );

  @override
  Widget build(BuildContext context) {
    final effectiveBase = baseStyle ??
        Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.5);
    final lines = text.split('\n');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final line in lines)
          if (line.trim().isEmpty)
            const SizedBox(height: 6)
          else
            buildLine(context, line, effectiveBase, selectable: selectable),
      ],
    );
  }

  static Widget buildLine(
    BuildContext context,
    String line,
    TextStyle? baseStyle, {
    bool selectable = false,
  }) {
    final trimmed = line.trimLeft();

    final headingMatch = _headingRegex.firstMatch(trimmed);
    if (headingMatch != null) {
      final headingStyle = baseStyle?.copyWith(
        fontWeight: FontWeight.w800,
        fontSize: (baseStyle.fontSize ?? 14) + 1.5,
      );
      return Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 4),
        child: _richText(
          parseInlineSpans(headingMatch.group(1)!, headingStyle),
          selectable: selectable,
        ),
      );
    }

    final bulletMatch = _bulletRegex.firstMatch(trimmed);
    if (bulletMatch != null) {
      return Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('•  ', style: baseStyle?.copyWith(fontWeight: FontWeight.w800)),
            Expanded(
              child: _richText(
                parseInlineSpans(bulletMatch.group(1)!, baseStyle),
                selectable: selectable,
              ),
            ),
          ],
        ),
      );
    }

    final numberedMatch = _numberedRegex.firstMatch(trimmed);
    if (numberedMatch != null) {
      return Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${numberedMatch.group(1)} ',
              style: baseStyle?.copyWith(fontWeight: FontWeight.w700),
            ),
            Expanded(
              child: _richText(
                parseInlineSpans(numberedMatch.group(2)!, baseStyle),
                selectable: selectable,
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: _richText(
        parseInlineSpans(trimmed, baseStyle),
        selectable: selectable,
      ),
    );
  }

  static Widget _richText(List<TextSpan> spans, {required bool selectable}) {
    final root = TextSpan(children: spans);
    return selectable ? SelectableText.rich(root) : Text.rich(root);
  }

  static List<TextSpan> parseInlineSpans(String input, TextStyle? baseStyle) {
    final spans = <TextSpan>[];
    var lastIndex = 0;

    for (final match in _inlineRegex.allMatches(input)) {
      if (match.start > lastIndex) {
        spans.add(
          TextSpan(
            text: input.substring(lastIndex, match.start).replaceAll('**', ''),
            style: baseStyle,
          ),
        );
      }
      if (match.group(1) != null || match.group(2) != null) {
        spans.add(
          TextSpan(
            text: match.group(1) ?? match.group(2),
            style: baseStyle?.copyWith(fontWeight: FontWeight.w800),
          ),
        );
      } else if (match.group(3) != null) {
        spans.add(
          TextSpan(
            text: match.group(3),
            style: baseStyle?.copyWith(fontStyle: FontStyle.italic),
          ),
        );
      } else if (match.group(4) != null) {
        spans.add(
          TextSpan(
            text: match.group(4),
            style: baseStyle?.copyWith(
              fontWeight: FontWeight.w600,
              fontFamily: 'monospace',
            ),
          ),
        );
      }
      lastIndex = match.end;
    }

    if (lastIndex < input.length) {
      spans.add(
        TextSpan(
          text: input.substring(lastIndex).replaceAll('**', ''),
          style: baseStyle,
        ),
      );
    }
    return spans;
  }
}
