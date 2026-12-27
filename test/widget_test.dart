import 'package:flutter_test/flutter_test.dart';
import 'package:tweaker_vs_zombie/main.dart';

void main() {
  testWidgets('title screen shows play', (tester) async {
    await tester.pumpWidget(const TweakerVsZombieApp());
    await tester.pump();
    expect(find.text('PLAY'), findsOneWidget);
  });
}
