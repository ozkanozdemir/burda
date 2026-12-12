import 'package:burda/screens/welcome.dart';
import 'package:burda/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  setUp(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('karşılama ekranı açılır ve e-postayla girişe geçer', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 860));
    await tester.pumpWidget(MaterialApp(theme: burdaTheme(), home: const WelcomeScreen()));
    await tester.pump();
    expect(find.text('Derse gir, yoklamanı tek dokunuşla ver.'), findsOneWidget);
    expect(find.text('Kütahya Dumlupınar Üniversitesi'), findsOneWidget);

    await tester.tap(find.text('E-postayla devam et'));
    await tester.pumpAndSettle();
    expect(find.text('E-postayla giriş'), findsOneWidget);
    await tester.tap(find.text('Hesap aç').first);
    await tester.pumpAndSettle();
    expect(find.text('Hesap aç'), findsWidgets);
  });
}
