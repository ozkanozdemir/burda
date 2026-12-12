import 'package:burda/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('test ekranı açılır', (tester) async {
    await tester.pumpWidget(const BurdaApp());
    expect(find.text('Yoklama ver'), findsOneWidget);
    expect(find.text('Öğrenci numarası'), findsOneWidget);
  });
}
