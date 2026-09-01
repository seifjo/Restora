import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:restora_rider/app.dart';

void main() {
  testWidgets('Rider app gate shows loading', (WidgetTester tester) async {
    await tester.pumpWidget(const RestoraRiderApp());
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });
}
