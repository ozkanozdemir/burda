import 'dart:io';
import 'dart:ui' as ui;

import 'package:burda/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake.dart';

export '../fake.dart';

// Her ekranı ve hâlini sahte veriyle çizer: taşma ve hata yakalar. Aynı ekranlar küçük telefonda ve büyük yazıyla
// da çizilir. Görüntüleri görmek için:  SHOTS=/tmp/burda fvm flutter test test/ekran

final _out = Platform.environment['SHOTS'];
final _root = GlobalKey();

Future<void> settle(WidgetTester t, {int rounds = 6}) async {
  for (var i = 0; i < rounds; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 8)));
    await t.pump(const Duration(milliseconds: 250));
  }
}

/// Bir ekranı açar. [act]: çizimden önce yapılacaklar (dokunma, sayfa açma).
void screen(
  String name,
  Widget Function() build, {
  Future<World> Function()? world,
  Future<void> Function(WidgetTester t, BuildContext context)? act,
  double tall = 844,
}) {
  for (final (suffix, size, scale) in [
    ('', Size(390, tall), 1.0),
    ('-kucuk', const Size(360, 640), 1.3),
  ]) {
    testWidgets('$name$suffix', (t) async {
      debugDisableShadows = false;
      t.view.physicalSize = size * 2;
      t.view.devicePixelRatio = 2;
      t.view.padding = suffix.isEmpty
          ? const FakeViewPadding(top: 47 * 2, bottom: 34 * 2)
          : const FakeViewPadding(top: 24 * 2);
      t.view.viewPadding = t.view.padding;
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.runAsync(() async {
        await (world ?? setUpWorld)();
      });
      await t.pumpWidget(
        RepaintBoundary(
          key: _root,
          child: BurdaApp(home: build()),
        ),
      );
      await settle(t);
      if (act != null) {
        await act(t, t.element(find.byType(Scaffold).first));
        await settle(t);
      }
      if (_out case final dir?) {
        await t.runAsync(() async {
          final b =
              _root.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final img = await b.toImage(pixelRatio: 2);
          final png = await img.toByteData(format: ui.ImageByteFormat.png);
          File('$dir/$name$suffix.png')
            ..createSync(recursive: true)
            ..writeAsBytesSync(png!.buffer.asUint8List());
        });
      }
      await t.pumpWidget(const SizedBox());
      tearDownWorld();
      await t.pump(
        const Duration(seconds: 15),
      ); // makbuzu yeniden gönderme beklemeleri bitsin
      await settle(t, rounds: 2);
      debugDisableShadows = true;
    });
  }
}

/// Sekmeye geçer (gezinme düğmesinin etiketiyle).
Future<void> Function(WidgetTester, BuildContext) tab(String label) =>
    (t, _) async => t.tap(find.bySemanticsLabel(label).last);

/// Yazı tipleri testte elle yüklenir; her ekran testinin başında çağrılır.
void loadFonts() {
  setUpAll(() async {
    for (final (family, files) in [
      ('Manrope', ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']),
      ('Caveat', ['Bold']),
    ]) {
      final l = FontLoader(family);
      for (final f in files) {
        l.addFont(rootBundle.load('assets/fonts/$family-$f.ttf'));
      }
      await l.load();
    }
  });
}
