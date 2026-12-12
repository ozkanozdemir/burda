import 'package:burda/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('test ekranı açılır', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const BurdaApp());
    await tester.pumpAndSettle();
    expect(find.text('Yoklama ver'), findsOneWidget);
    expect(find.text('Telefonda bekleyen makbuz: 0'), findsOneWidget);
  });
}
