import 'package:cricket_scorer/cloud/cloud_service.dart';
import 'package:cricket_scorer/screens/club_screen.dart';
import 'package:cricket_scorer/services/device_code.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'scoring_screen_test.dart' show seededState, wrap;

void main() {
  test('each phone gets one lasting verification code (a UUID)', () async {
    SharedPreferences.setMockInitialValues({});
    DeviceCode.value = null;
    final a = await DeviceCode.load();
    expect(
      RegExp(
        r'^[0-9A-F]{8}-[0-9A-F]{4}-4[0-9A-F]{3}-[89AB][0-9A-F]{3}-[0-9A-F]{12}$',
      ).hasMatch(a),
      isTrue,
    );
    DeviceCode.value = null; // as after a restart
    expect(await DeviceCode.load(), a);
  });

  test('join requests show a name, else the email', () {
    expect(const JoinRequest('u', 'Ann', 'a@x.com').label, 'Ann');
    expect(const JoinRequest('u', '', 'a@x.com').label, 'a@x.com');
  });

  testWidgets('an unapproved account is told how to get approved', (
    tester,
  ) async {
    final s = await seededState();
    late BuildContext ctx;
    await tester.pumpWidget(
      wrap(
        s,
        Builder(
          builder: (c) {
            ctx = c;
            return const SizedBox();
          },
        ),
      ),
    );
    final cloud = Provider.of<CloudService>(ctx, listen: false);
    expect(cloud.canCreateClubs, isFalse);
    final done = createClubFlow(ctx, cloud);
    await tester.pumpAndSettle();
    expect(find.text('Ask to create clubs'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(await done, isFalse);
  });
}
