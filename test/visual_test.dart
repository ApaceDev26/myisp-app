import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:apace_isp/main.dart';

void main() {
  testWidgets('Render four reference screens', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
    final bengali = FontLoader('Nirmala')
      ..addFont(
        Future.value(
          ByteData.sublistView(
            File('C:/Windows/Fonts/Nirmala.ttf').readAsBytesSync(),
          ),
        ),
      );
    await bengali.load();
    final font = FontLoader('Roboto')
      ..addFont(
        Future.value(
          ByteData.sublistView(
            File('C:/Windows/Fonts/arial.ttf').readAsBytesSync(),
          ),
        ),
      );
    await font.load();
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(key: key, child: const ApaceApp(demoMode: true)),
    );
    await tester.runAsync(
      () => precacheImage(
        const AssetImage('assets/images/my_isp_logo.png'),
        key.currentContext!,
      ),
    );
    await tester.pumpAndSettle();
    Future<void> capture(String name) async {
      await tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await Directory('artifacts/screenshots').create(recursive: true);
        await File('artifacts/screenshots/$name.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }

    await capture('01-login');
    await tester.enterText(find.byType(TextFormField).at(0), '01712345678');
    await tester.enterText(find.byType(TextFormField).at(1), 'sample123');
    await tester.ensureVisible(find.text('Sign In  →'));
    await tester.tap(find.text('Sign In  →'));
    await tester.pumpAndSettle();
    await capture('02-home');
    await tester.tap(find.text('Bills').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Pay Bill  →'));
    await tester.tap(find.text('Pay Bill  →'));
    await tester.pumpAndSettle();
    await capture('03-payment');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Support').last);
    await tester.pumpAndSettle();
    await capture('04-support');
    expect(tester.takeException(), isNull);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  }, skip: !Platform.isWindows);
}
