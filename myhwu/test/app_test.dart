import 'package:flutter_test/flutter_test.dart';
import 'package:myhwu/app.dart';
import 'package:myhwu/core/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('first launch shows Welcome, Skip opens Home', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(await SharedPreferences.getInstance());
    await tester.pumpWidget(MyHwuApp(state: state));
    await tester.pumpAndSettle();
    expect(find.text('Get started'), findsOneWidget);

    await tester.tap(find.text('Skip, just show me the links'));
    await tester.pumpAndSettle();
    expect(find.text('Sign in to Canvas'), findsOneWidget);
    expect(find.text('Shortcuts'), findsOneWidget);
    expect(state.onboarded, isTrue);
  });
}
