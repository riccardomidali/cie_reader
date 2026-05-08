import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('placeholder widget test', (WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());

    expect(find.byType(SizedBox), findsOneWidget);
  });
}
