import 'dart:io';

import 'package:app4training/widgets/html_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Worksheets reference their pictures as <img src="files/xyz.png">;
/// HtmlView asks its `images` callback for the picture of each file name.
void main() {
  final hand = MemoryImage(
    File('test/assets-de/html-de-main/files/Hand_1.png').readAsBytesSync(),
  );

  Future<void> pumpPage(
    WidgetTester tester,
    String body, {
    ImageProvider? Function(String name)? images,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HtmlView(
            '<html><body>$body</body></html>',
            TextDirection.ltr,
            images: images,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a picture is shown from the image its file name resolves to', (
    tester,
  ) async {
    await pumpPage(
      tester,
      '<p>Text</p><img alt="Hand 1.png" src="files/Hand_1.png" '
      'width="30" height="37"/>',
      images: (name) => name == 'Hand_1.png' ? hand : null,
    );

    final image = tester.widget<Image>(find.byType(Image));
    expect(image.image, hand);
    expect(image.width, 30);
    expect(image.height, 37);
  });

  testWidgets('a missing picture leaves no trace on the page', (tester) async {
    // e.g. its download failed. The alt text is just the file name, which
    // wouldn't help anybody.
    await pumpPage(
      tester,
      '<p>Before</p><img alt="Hand 5.png" src="files/Hand_5.png" '
      'width="30" height="37"/><p>After</p>',
      images: (name) => null,
    );

    expect(tester.takeException(), isNull);
    expect(find.byType(Image), findsNothing);
    expect(find.textContaining('Hand 5', findRichText: true), findsNothing);
    expect(find.textContaining('Before', findRichText: true), findsOneWidget);
    expect(find.textContaining('After', findRichText: true), findsOneWidget);
  });
}
