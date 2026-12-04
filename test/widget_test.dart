import 'package:flutter_test/flutter_test.dart';

import 'package:camiguin_market/main.dart';

void main() {
  testWidgets('App builds and shows Home screen', (WidgetTester tester) async {
    await tester.pumpWidget(const CamiguinMarketApp());
    await tester.pumpAndSettle();
    expect(find.text('Camiguin Market'), findsOneWidget);
  });
}