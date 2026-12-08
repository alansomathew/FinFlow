import 'package:finflow/src/features/insights/application/ai_tips_controller.dart';
import 'package:finflow/src/features/legal/domain/legal_document.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('parseLegalMarkdown', () {
    const source =
        '---\n'
        'title: Test\n'
        '---\n'
        '\n'
        '# Title\n'
        '\n'
        'A paragraph that\n'
        'runs over two lines with **bold** text.\n'
        '\n'
        '## 1. Heading\n'
        '\n'
        '- A bullet with a [link](../privacy/)\n'
        '1. First step\n'
        '2. Second step\n';

    final blocks = parseLegalMarkdown(source);

    test('skips front matter and reads each kind of block', () {
      expect(blocks.map((b) => b.kind), [
        LegalBlockKind.title,
        LegalBlockKind.paragraph,
        LegalBlockKind.heading,
        LegalBlockKind.bullet,
        LegalBlockKind.numbered,
        LegalBlockKind.numbered,
      ]);
      expect(blocks.first.plainText, 'Title');
      expect(blocks[2].plainText, '1. Heading');
      expect(blocks[5].number, 2);
    });

    test('joins paragraph lines and finds bold text and links', () {
      expect(
        blocks[1].plainText,
        'A paragraph that runs over two lines with bold text.',
      );
      expect(blocks[1].spans, contains(const LegalSpan('bold', bold: true)));
      expect(
        blocks[3].spans.last,
        const LegalSpan('link', link: '../privacy/'),
      );
    });
  });

  test('links between pages open the right page', () {
    expect(LegalDoc.fromLink('../privacy/'), LegalDoc.privacy);
    expect(LegalDoc.fromLink('terms/'), LegalDoc.terms);
    expect(LegalDoc.fromLink('../delete-account/'), LegalDoc.deleteAccount);
    expect(
      LegalDoc.fromLink('https://alansomathew.github.io/FinFlow/data/'),
      LegalDoc.data,
    );
    expect(LegalDoc.fromLink('https://example.com'), isNull);
    expect(LegalDoc.privacy.url, '${legalSiteUrl}privacy/');
  });

  test('every legal page is bundled and readable', () async {
    for (final doc in LegalDoc.values) {
      final blocks = parseLegalMarkdown(await rootBundle.loadString(doc.asset));
      expect(blocks.first.kind, LegalBlockKind.title, reason: doc.slug);
      expect(blocks.length, greaterThan(5), reason: doc.slug);
    }
  });

  test('the AI coach is for adults only', () {
    expect(isAdultForAi(17), isFalse);
    expect(isAdultForAi(18), isTrue);
    expect(isAdultForAi(null), isTrue);
  });
}
