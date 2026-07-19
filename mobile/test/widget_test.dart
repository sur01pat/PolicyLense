import 'package:flutter_test/flutter_test.dart';

import 'package:policylens/main.dart';

void main() {
  testWidgets('renders the policy upload screen', (WidgetTester tester) async {
    await tester.pumpWidget(
      PolicyLensApp(apiBaseUri: Uri.parse('http://localhost:8000')),
    );

    expect(find.text('Add insurance policy'), findsOneWidget);
    expect(find.text('Upload and analyse'), findsOneWidget);
  });
}
