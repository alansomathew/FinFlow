/// FinFlow's legal pages. The same Markdown files (repo folder `legal/`)
/// are bundled in the app and published on GitHub Pages, so the app and
/// the public URLs never disagree.
enum LegalDoc {
  privacy('Privacy Policy', 'privacy'),
  terms('Terms of Use', 'terms'),
  data('Data Policy', 'data'),
  deleteAccount('Delete your account', 'delete-account');

  const LegalDoc(this.title, this.slug);

  final String title;
  final String slug;

  String get asset => 'legal/$slug.md';

  /// The public copy (Google Play needs the privacy policy and account
  /// deletion URLs).
  String get url => '$legalSiteUrl$slug/';

  /// The page a link in another legal page points at ('../privacy/',
  /// 'privacy/', 'https://…/terms/'), or null for any other link.
  static LegalDoc? fromLink(String href) {
    final parts = href.split('/').where((p) => p.isNotEmpty && p != '..');
    final last = parts.isEmpty ? '' : parts.last.replaceAll('.md', '');
    for (final d in values) {
      if (d.slug == last) return d;
    }
    return null;
  }
}

/// Where GitHub Pages publishes the `legal/` folder.
const legalSiteUrl = 'https://alansomathew.github.io/FinFlow/';

/// A piece of text in a block: plain, bold, or a link.
class LegalSpan {
  const LegalSpan(this.text, {this.bold = false, this.link});

  final String text;
  final bool bold;
  final String? link;

  @override
  bool operator ==(Object other) =>
      other is LegalSpan &&
      other.text == text &&
      other.bold == bold &&
      other.link == link;

  @override
  int get hashCode => Object.hash(text, bold, link);

  @override
  String toString() => 'LegalSpan($text, bold: $bold, link: $link)';
}

enum LegalBlockKind { title, heading, subheading, paragraph, bullet, numbered }

class LegalBlock {
  const LegalBlock(this.kind, this.spans, {this.number});

  final LegalBlockKind kind;
  final List<LegalSpan> spans;

  /// For numbered items.
  final int? number;

  String get plainText => spans.map((s) => s.text).join();
}

final _bullet = RegExp(r'^[-*]\s+');
final _numbered = RegExp(r'^(\d+)\.\s+');
final _inline = RegExp(r'\*\*(.+?)\*\*|\[([^\]]+)\]\(([^)]+)\)');

/// Splits **bold** and [links](href) out of a line of text.
List<LegalSpan> parseInline(String text) {
  final spans = <LegalSpan>[];
  var at = 0;
  for (final m in _inline.allMatches(text)) {
    if (m.start > at) spans.add(LegalSpan(text.substring(at, m.start)));
    if (m.group(1) != null) {
      spans.add(LegalSpan(m.group(1)!, bold: true));
    } else {
      spans.add(LegalSpan(m.group(2)!, link: m.group(3)));
    }
    at = m.end;
  }
  if (at < text.length) spans.add(LegalSpan(text.substring(at)));
  return spans;
}

/// Reads the small Markdown subset the legal pages use: front matter
/// (skipped), `#`/`##`/`###` headings, `-` bullets, `1.` numbered items
/// and paragraphs (lines joined until a blank line).
List<LegalBlock> parseLegalMarkdown(String source) {
  var lines = source.replaceAll('\r\n', '\n').split('\n');
  if (lines.isNotEmpty && lines.first.trim() == '---') {
    final end = lines.indexWhere((l) => l.trim() == '---', 1);
    if (end > 0) lines = lines.sublist(end + 1);
  }

  final blocks = <LegalBlock>[];
  final paragraph = <String>[];
  void flush() {
    if (paragraph.isEmpty) return;
    blocks.add(
      LegalBlock(LegalBlockKind.paragraph, parseInline(paragraph.join(' '))),
    );
    paragraph.clear();
  }

  for (final raw in lines) {
    final line = raw.trim();
    if (line.isEmpty) {
      flush();
      continue;
    }
    LegalBlock? block;
    if (line.startsWith('### ')) {
      block = LegalBlock(
        LegalBlockKind.subheading,
        parseInline(line.substring(4)),
      );
    } else if (line.startsWith('## ')) {
      block = LegalBlock(
        LegalBlockKind.heading,
        parseInline(line.substring(3)),
      );
    } else if (line.startsWith('# ')) {
      block = LegalBlock(LegalBlockKind.title, parseInline(line.substring(2)));
    } else if (_bullet.hasMatch(line)) {
      block = LegalBlock(
        LegalBlockKind.bullet,
        parseInline(line.replaceFirst(_bullet, '')),
      );
    } else if (_numbered.firstMatch(line) case final m?) {
      block = LegalBlock(
        LegalBlockKind.numbered,
        parseInline(line.substring(m.end)),
        number: int.parse(m.group(1)!),
      );
    }
    if (block != null) {
      flush();
      blocks.add(block);
    } else {
      paragraph.add(line);
    }
  }
  flush();
  return blocks;
}
