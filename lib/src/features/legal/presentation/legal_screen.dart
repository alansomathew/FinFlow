import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../constants/app_sizes.dart';
import '../../../constants/app_theme.dart';
import '../domain/legal_document.dart';

/// Opens one of the legal pages.
Future<void> openLegal(BuildContext context, LegalDoc doc) =>
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => LegalScreen(doc: doc)),
    );

/// A legal page, read from the Markdown bundled with the app.
class LegalScreen extends StatefulWidget {
  const LegalScreen({super.key, required this.doc});

  final LegalDoc doc;

  @override
  State<LegalScreen> createState() => _LegalScreenState();
}

class _LegalScreenState extends State<LegalScreen> {
  late final Future<List<LegalBlock>> _blocks = DefaultAssetBundle.of(
    context,
  ).loadString(widget.doc.asset).then(parseLegalMarkdown);

  final _recognizers = <TapGestureRecognizer>[];

  @override
  void dispose() {
    for (final r in _recognizers) {
      r.dispose();
    }
    super.dispose();
  }

  void _openLink(String href) {
    final doc = LegalDoc.fromLink(href);
    if (doc != null) {
      openLegal(context, doc);
      return;
    }
    Clipboard.setData(ClipboardData(text: href));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Link copied: $href')),
    );
  }

  TapGestureRecognizer _tap(String href) {
    final r = TapGestureRecognizer()..onTap = () => _openLink(href);
    _recognizers.add(r);
    return r;
  }

  TextSpan _spans(List<LegalSpan> spans, TextStyle base, Color linkColor) {
    return TextSpan(
      style: base,
      children: [
        for (final s in spans)
          if (s.link != null)
            TextSpan(
              text: s.text,
              style: TextStyle(
                color: linkColor,
                decoration: TextDecoration.underline,
              ),
              recognizer: _tap(s.link!),
            )
          else
            TextSpan(
              text: s.text,
              style: s.bold
                  ? const TextStyle(fontWeight: FontWeight.bold)
                  : null,
            ),
      ],
    );
  }

  Widget _block(LegalBlock b, AppColorExtension colors) {
    final body = TextStyle(
      color: colors.textPrimary,
      fontSize: 14,
      height: 1.5,
    );
    switch (b.kind) {
      case LegalBlockKind.title:
        return Padding(
          padding: const EdgeInsets.only(bottom: AppSizes.sm),
          child: Text.rich(
            _spans(
              b.spans,
              body.copyWith(fontSize: 22, fontWeight: FontWeight.bold),
              colors.primary,
            ),
          ),
        );
      case LegalBlockKind.heading:
        return Padding(
          padding: const EdgeInsets.only(top: AppSizes.lg, bottom: AppSizes.sm),
          child: Text.rich(
            _spans(
              b.spans,
              body.copyWith(fontSize: 17, fontWeight: FontWeight.bold),
              colors.primary,
            ),
          ),
        );
      case LegalBlockKind.subheading:
        return Padding(
          padding: const EdgeInsets.only(top: AppSizes.md, bottom: 4),
          child: Text.rich(
            _spans(
              b.spans,
              body.copyWith(fontSize: 15, fontWeight: FontWeight.w600),
              colors.primary,
            ),
          ),
        );
      case LegalBlockKind.bullet:
      case LegalBlockKind.numbered:
        return Padding(
          padding: const EdgeInsets.only(left: AppSizes.sm, bottom: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 22,
                child: Text(
                  b.kind == LegalBlockKind.bullet ? '•' : '${b.number}.',
                  style: body,
                ),
              ),
              Expanded(child: Text.rich(_spans(b.spans, body, colors.primary))),
            ],
          ),
        );
      case LegalBlockKind.paragraph:
        return Padding(
          padding: const EdgeInsets.only(bottom: AppSizes.sm),
          child: Text.rich(_spans(b.spans, body, colors.primary)),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(title: Text(widget.doc.title)),
      body: FutureBuilder<List<LegalBlock>>(
        future: _blocks,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSizes.lg),
                child: Text(
                  'Couldn\'t open this page. Read it online at '
                  '${widget.doc.url}',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colors.textSecondary),
                ),
              ),
            );
          }
          final blocks = snap.data;
          if (blocks == null) {
            return const Center(child: CircularProgressIndicator());
          }
          return SelectionArea(
            child: ListView(
              padding: const EdgeInsets.all(AppSizes.md),
              children: [
                for (final b in blocks) _block(b, colors),
                AppSizes.h24,
                Text(
                  'Also online: ${widget.doc.url}',
                  style: TextStyle(color: colors.textMuted, fontSize: 12),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
