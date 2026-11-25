import 'package:app4training/design/theme.dart';
import 'package:app4training/l10n/generated/app_localizations.dart';
import 'package:app4training/widgets/html_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Rendering a worksheet with flutter_html is expensive (hundreds of ms on
/// slow devices), so things that don't change the page - switching the app
/// language, the frames of the dark mode animation - must not render it
/// again.
void main() {
  const worksheet =
      '<html><body><h2>Heading</h2><p>First paragraph</p>'
      '<p>Second paragraph</p></body></html>';

  /// Like the real app: the route builder creates a new HtmlView whenever
  /// the route rebuilds (e.g. on a locale change).
  Widget app({
    ThemeMode themeMode = ThemeMode.light,
    Locale locale = const Locale('en'),
    TextDirection direction = TextDirection.ltr,
  }) => MaterialApp(
    theme: lightTheme,
    darkTheme: darkTheme,
    themeMode: themeMode,
    locale: locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    home: Scaffold(body: HtmlView(worksheet, direction)),
  );

  /// The text spans flutter_html built for the page. Every time flutter_html
  /// renders the page, it builds new ones (equal in value, but not the same
  /// objects).
  List<InlineSpan> renderedSpans(WidgetTester tester) =>
      tester
          .widgetList<Text>(
            find.descendant(
              of: find.byType(HtmlView),
              matching: find.byType(Text),
            ),
          )
          .map((text) => text.textSpan!)
          .toList();

  bool sameRender(List<InlineSpan> a, List<InlineSpan> b) =>
      a.length == b.length &&
      [
        for (var i = 0; i < a.length; i++) identical(a[i], b[i]),
      ].every((s) => s);

  testWidgets('switching the app language does not render the page again', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    final before = renderedSpans(tester);
    expect(before, isNotEmpty);

    await tester.pumpWidget(app(locale: const Locale('de')));
    await tester.pumpAndSettle();

    expect(sameRender(renderedSpans(tester), before), isTrue);
  });

  testWidgets('switching to dark mode renders the page once, '
      'not on every frame of the theme animation', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    var current = renderedSpans(tester);
    var renders = 0;

    await tester.pumpWidget(app(themeMode: ThemeMode.dark));
    // Step through the theme animation frame by frame
    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      final spans = renderedSpans(tester);
      if (!sameRender(spans, current)) renders++;
      current = spans;
    }
    await tester.pumpAndSettle();
    if (!sameRender(renderedSpans(tester), current)) renders++;

    expect(renders, 1);
  });

  /// The color the text [needle] is drawn with: the innermost color set on
  /// the way down to its span (the RichText root carries DefaultTextStyle).
  Color? textColor(WidgetTester tester, String needle) {
    Color? found;
    void visit(InlineSpan span, Color? inherited) {
      final color = span.style?.color ?? inherited;
      if (span is TextSpan) {
        if (span.text?.contains(needle) ?? false) found ??= color;
        for (final child in span.children ?? const <InlineSpan>[]) {
          visit(child, color);
        }
      }
    }

    for (final richText in tester.widgetList<RichText>(
      find.descendant(
        of: find.byType(HtmlView),
        matching: find.byType(RichText),
      ),
    )) {
      visit(richText.text, null);
    }
    return found;
  }

  testWidgets('a new text size still reaches the page', (tester) async {
    // flutter_html applies the text scale once, at the page's root (and
    // switches it off below), so check the effect: the page gets taller
    final page = find.descendant(
      of: find.byType(HtmlView),
      matching: find.byType(Column),
    );
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    final double height = tester.getSize(page).height;

    // Like the system's font size setting
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    await tester.pumpAndSettle();

    expect(tester.getSize(page).height, greaterThan(height * 1.5));
  });

  testWidgets('a new text direction still reaches the page', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    await tester.pumpWidget(app(direction: TextDirection.rtl));
    await tester.pumpAndSettle();

    final directions = tester
        .renderObjectList<RenderParagraph>(
          find.descendant(
            of: find.byType(HtmlView),
            matching: find.byType(RichText),
          ),
        )
        .map((paragraph) => paragraph.textDirection);
    expect(directions, isNotEmpty);
    expect(directions, everyElement(TextDirection.rtl));
  });

  testWidgets('after switching to dark mode the page has the dark theme\'s '
      'text color', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(
      textColor(tester, 'First paragraph'),
      lightTheme.textTheme.bodyMedium!.color,
    );

    await tester.pumpWidget(app(themeMode: ThemeMode.dark));
    await tester.pumpAndSettle();

    expect(
      textColor(tester, 'First paragraph'),
      darkTheme.textTheme.bodyMedium!.color,
    );
  });

  testWidgets('a page covered by another screen renders again only once it '
      'is shown', (tester) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    Widget appWithNavigator(ThemeMode themeMode) => MaterialApp(
      navigatorKey: navigatorKey,
      theme: lightTheme,
      darkTheme: darkTheme,
      themeMode: themeMode,
      home: const Scaffold(body: HtmlView(worksheet, TextDirection.ltr)),
    );
    // The covered page is offstage, so finders have to look there too
    List<InlineSpan> coveredSpans() =>
        tester
            .widgetList<Text>(
              find.descendant(
                of: find.byType(HtmlView, skipOffstage: false),
                matching: find.byType(Text, skipOffstage: false),
              ),
            )
            .map((text) => text.textSpan!)
            .toList();

    await tester.pumpWidget(appWithNavigator(ThemeMode.light));
    await tester.pumpAndSettle();
    navigatorKey.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Settings')),
      ),
    );
    await tester.pumpAndSettle();
    final before = coveredSpans();

    // Dark mode while the worksheet is covered: no work for it yet
    await tester.pumpWidget(appWithNavigator(ThemeMode.dark));
    await tester.pumpAndSettle();
    expect(sameRender(coveredSpans(), before), isTrue);

    // Back to the worksheet: now it gets the dark theme
    navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(sameRender(renderedSpans(tester), before), isFalse);
    expect(
      textColor(tester, 'First paragraph'),
      darkTheme.textTheme.bodyMedium!.color,
    );
  });
}
