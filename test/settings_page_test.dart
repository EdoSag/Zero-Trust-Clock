import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_clock/app/clock_config.dart';
import 'package:zerotrust_clock/engine/clock_engine.dart';
import 'package:zerotrust_clock/main.dart';
import 'package:zerotrust_clock/ui/alarm_check_page.dart';
import 'package:zerotrust_clock/ui/alarms_page.dart';
import 'package:zerotrust_clock/ui/settings_page.dart';

import 'support/app.dart';
import 'support/fake_engine.dart';

void main() {
  testWidgets('settings without an account: the suite rows that need none', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final engine = FakeClockEngine();
    await tester.pumpWidget(testApp(engine, home: const AlarmsPage()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.byType(ClockSettingsPage), findsOneWidget);

    // Nothing to sign out of, lock or delete: Clock rings without an account.
    for (final gone in [
      'Sign out',
      'Change password',
      'Auto-lock',
      'Lock now',
      'New recovery key',
      'Delete account',
      'Not signed in',
    ]) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
    // Clock's own section comes first, then the settings every app shares,
    // in groups: language and theme, then About.
    final section = tester.getTopLeft(find.text('Zero-Trust Clock').first).dy;
    final check = tester.getTopLeft(find.text('Alarm check')).dy;
    final appearance = tester
        .getTopLeft(find.text('Appearance and language'))
        .dy;
    final about = tester.getTopLeft(find.text('About and help')).dy;
    expect(section, lessThan(check));
    expect(check, lessThan(appearance));
    expect(appearance, lessThan(about));
    expect(find.text('What can stop an alarm on this phone'), findsOneWidget);

    await tester.tap(find.text('Appearance and language'));
    await tester.pumpAndSettle();
    expect(find.text('Language'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('About and help'));
    await tester.pumpAndSettle();
    expect(find.text('Privacy policy'), findsOneWidget);
    expect(find.text('Open-source licences'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Alarm check'));
    await tester.pumpAndSettle();
    expect(find.byType(AlarmCheckPage), findsOneWidget);
    expect(find.text('Everything looks right'), findsOneWidget);
  });

  testWidgets('the app tells the engine its language, also when it changes', (
    tester,
  ) async {
    final engine = FakeClockEngine(
      alarms: [
        alarm('a', days: {1}),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          clockEngineProvider.overrideWithValue(engine),
          ztAppConfigProvider.overrideWithValue(clockAppConfig),
          ztPreferencesStoreProvider.overrideWithValue(
            InMemoryPreferencesStore(),
          ),
          accountServiceProvider.overrideWithValue(
            AccountService(SignedOutBackend()),
          ),
          // A phone with no key store: no vault on the device to wait for.
          ztLocalVaultProvider.overrideWithValue(
            LocalVault(keyStore: InMemoryLocalVaultKeyStore(available: false)),
          ),
        ],
        child: const ZeroTrustClockApp(),
      ),
    );
    await tester.pumpAndSettle();
    // English until another language is picked.
    expect(engine.language, 'en');
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('Alarms')),
      findsOneWidget,
    );
    expect(find.text('7:00 AM'), findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(AlarmsPage)),
    );
    await container.read(ztLanguageProvider.notifier).set(const Locale('he'));
    await tester.pumpAndSettle();
    expect(engine.language, 'he');
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('שעונים מעוררים'),
      ),
      findsOneWidget,
    );

    // "Phone language": the ring screen follows the phone too.
    await container.read(ztLanguageProvider.notifier).set(null);
    await tester.pumpAndSettle();
    expect(engine.language, isNull);
  });

  testWidgets('the night clock: under Alarm check, opens Android, dims red', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final engine = FakeClockEngine();
    await tester.pumpWidget(testApp(engine, home: const ClockSettingsPage()));
    await tester.pumpAndSettle();
    final check = tester.getRect(find.text('Alarm check'));
    final saver = tester.getRect(find.text('Night clock screensaver'));
    final dim = find.byKey(const ValueKey('screensaverNight'));
    expect(saver.top, greaterThan(check.bottom));
    expect(tester.getRect(dim).top, greaterThanOrEqualTo(saver.bottom));
    expect(tester.widget<SwitchListTile>(dim).value, isTrue);

    await tester.tap(find.text('Night clock screensaver'));
    await tester.pumpAndSettle();
    expect(engine.calls, contains('openSettings screensaver'));
    await tester.tap(dim);
    await tester.pumpAndSettle();
    expect(engine.calls, contains('setScreensaverNight false'));
    expect(tester.widget<SwitchListTile>(dim).value, isFalse);
  });
}
