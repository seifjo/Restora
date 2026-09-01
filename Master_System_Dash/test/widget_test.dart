import 'package:flutter_test/flutter_test.dart';
import 'package:master_system_dash/app.dart';

void main() {
  testWidgets('Master dash app builds', (WidgetTester tester) async {
    await tester.pumpWidget(const MasterDashApp());
    expect(find.text('Restora Master'), findsOneWidget);
  });
}
