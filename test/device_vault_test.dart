import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_clock/app/account.dart';
import 'package:zerotrust_clock/app/backup_files.dart';
import 'package:zerotrust_clock/app/clock_gate.dart';
import 'package:zerotrust_clock/app/edition.dart';
import 'package:zerotrust_clock/sync/alarm_sync.dart';
import 'package:zerotrust_clock/sync/alarm_sync_host.dart';
import 'package:zerotrust_clock/sync/settings_sections.dart';
import 'package:zerotrust_clock/ui/alarm_card.dart';
import 'package:zerotrust_clock/ui/settings_page.dart';

import 'account_sync_test.dart' show settleSync;
import 'alarm_sync_test.dart' show FakeVault, Phone, synced;
import 'support/app.dart';
import 'support/fake_engine.dart';

/// A phone with a key store and a screen lock, and the encrypted copy the
/// vault on it holds.
class Device {
  Device({bool keyStore = true, bool lockPasses = true})
    : keys = InMemoryLocalVaultKeyStore(available: keyStore),
      lock = InMemoryLocalDeviceAuth(passes: lockPasses);

  final InMemoryLocalVaultKeyStore keys;
  final InMemoryLocalDeviceAuth lock;
  final copy = FakeVault();

  LocalVault get vault => LocalVault(keyStore: keys, deviceAuth: lock);

  List<Override> get overrides => [
    // The copy is there only while the vault is open, as in the app.
    alarmVaultProvider.overrideWith(
      (ref) async => ref.watch(ztLocalVaultOpenProvider) ? copy : null,
    ),
    settingsVaultProvider.overrideWith((ref) async => null),
    ztDeviceIdProvider.overrideWith((ref) async => 'A'),
  ];
}

/// Lets the key store answer and the vault's key be derived (real work,
/// outside the test's fake clock).
Future<void> settleVault(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
  }
}

ProviderContainer containerOf(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(ClockGate)));

void main() {
  testWidgets(
    'first start without an account: straight to the alarms, copy in a vault',
    (tester) async {
      final device = Device();
      final engine = FakeClockEngine(
        alarms: [
          alarm('a', days: {1}),
        ],
      );
      await tester.pumpWidget(
        testApp(
          engine,
          home: const ClockGate(),
          deviceVault: device.vault,
          overrides: device.overrides,
        ),
      );
      await settleVault(tester);

      // Nothing was asked: no first screen, no lock prompt.
      expect(find.byType(AlarmCard), findsOneWidget);
      expect(find.byType(ZtSignInScreen), findsNothing);
      expect(find.byType(ZtLocalUnlockScreen), findsNothing);
      expect(device.lock.prompts, 0);
      // The key is in the phone's key store and the vault is open.
      expect(device.keys.value, isNotNull);
      expect(containerOf(tester).read(ztLocalVaultOpenProvider), isTrue);
      expect(containerOf(tester).read(ztVaultOwnerProvider), ztLocalOwnerId);

      // The alarm's encrypted copy lands in it.
      await settleSync(tester);
      expect(device.copy.live('a'), isNotNull);
    },
  );

  testWidgets('next start: the phone\'s own lock opens the vault', (
    tester,
  ) async {
    final device = Device();
    await tester.runAsync(() => device.vault.create());
    final engine = FakeClockEngine(
      alarms: [
        alarm('a', days: {1}),
      ],
    );
    await tester.pumpWidget(
      testApp(
        engine,
        home: const ClockGate(),
        deviceVault: device.vault,
        overrides: device.overrides,
      ),
    );
    await settleVault(tester);
    expect(device.lock.prompts, 1);
    expect(find.byType(AlarmCard), findsOneWidget);
    expect(containerOf(tester).read(ztLocalVaultOpenProvider), isTrue);
  });

  testWidgets('lock not passed: the app stays locked, sign-in is offered', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final device = Device(lockPasses: false);
    final key = (await tester.runAsync(() => device.vault.create()))!;
    key.dek.fillRange(0, key.dek.length, 0);
    final stored = device.keys.value;
    await tester.pumpWidget(
      testApp(
        FakeClockEngine(
          alarms: [
            alarm('a', days: {1}),
          ],
        ),
        home: const ClockGate(),
        deviceVault: device.vault,
        overrides: device.overrides,
      ),
    );
    await settleVault(tester);
    expect(find.byType(ZtLocalUnlockScreen), findsOneWidget);
    expect(find.byType(AlarmCard), findsNothing);
    expect(containerOf(tester).read(ztLocalVaultOpenProvider), isFalse);
    // The same vault is still there: no second one was made over it.
    expect(device.keys.value, stored);

    await tester.tap(find.text('Sign in to back up and sync'));
    await tester.pumpAndSettle();
    expect(find.byType(ZtSignInScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(ZtLocalUnlockScreen), findsOneWidget);
  });

  testWidgets('a phone that can keep no key: Clock runs as before, no vault', (
    tester,
  ) async {
    final device = Device(keyStore: false);
    await tester.pumpWidget(
      testApp(
        FakeClockEngine(
          alarms: [
            alarm('a', days: {1}),
          ],
        ),
        home: const ClockGate(),
        deviceVault: device.vault,
        overrides: device.overrides,
      ),
    );
    await settleVault(tester);
    expect(find.byType(AlarmCard), findsOneWidget);
    expect(
      containerOf(tester).read(vaultControllerProvider),
      isA<VaultLocked>(),
    );
  });

  testWidgets('the Offline edition makes no vault', (tester) async {
    final device = Device();
    await tester.pumpWidget(
      testApp(
        FakeClockEngine(
          alarms: [
            alarm('a', days: {1}),
          ],
        ),
        home: const ClockGate(),
        deviceVault: device.vault,
        overrides: [
          ...device.overrides,
          offlineEditionProvider.overrideWithValue(true),
        ],
      ),
    );
    await settleVault(tester);
    expect(find.byType(AlarmCard), findsOneWidget);
    expect(device.keys.value, isNull);
  });

  testWidgets('Settings without an account: on this device, with a backup '
      'file', (tester) async {
    tester.view.physicalSize = const Size(800, 3600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final device = Device();
    await tester.pumpWidget(
      testApp(
        FakeClockEngine(),
        home: const ClockGate(),
        deviceVault: device.vault,
        overrides: [
          ...device.overrides,
          ztBackupFilesProvider.overrideWith(
            (ref) => ref.watch(clockBackupFilesProvider),
          ),
        ],
      ),
    );
    await settleVault(tester);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.byType(ClockSettingsPage), findsOneWidget);

    // The account card says where the data is, above the settings every
    // app shares.
    final onDevice = tester.getRect(find.text('On this device only'));
    final signIn = tester.getRect(find.text('Sign in to back up and sync'));
    final appearance = tester.getRect(find.text('Appearance and language'));
    expect(onDevice.bottom, lessThanOrEqualTo(signIn.top));
    expect(signIn.bottom, lessThanOrEqualTo(appearance.top));
    // The signed-out row is the vault's now, not shown twice.
    expect(find.text('Sign in or create an account'), findsNothing);

    // The backup file is on the Backup page.
    await tester.tap(find.text('Backup, import and export'));
    await tester.pumpAndSettle();
    expect(find.text('Back up this app'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('On this device only'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign in to back up and sync'));
    await tester.pumpAndSettle();
    expect(find.byType(ZtSignInScreen), findsOneWidget);
  });

  testWidgets('backup files are offered only for the vault on this phone', (
    tester,
  ) async {
    final device = Device(keyStore: false);
    await tester.pumpWidget(
      testApp(
        FakeClockEngine(),
        home: const ClockGate(),
        deviceVault: device.vault,
        overrides: device.overrides,
      ),
    );
    await settleVault(tester);
    // No vault open (and so for an account's, which syncs by itself).
    expect(containerOf(tester).read(clockBackupFilesProvider), isNull);
  });

  testWidgets('an account opening removes the vault kept on this phone', (
    tester,
  ) async {
    final device = Device();
    await tester.pumpWidget(
      testApp(
        FakeClockEngine(),
        home: const ClockGate(),
        deviceVault: device.vault,
        overrides: device.overrides,
      ),
    );
    await settleVault(tester);
    final container = containerOf(tester);
    expect(device.keys.value, isNotNull);
    expect(container.read(ztLocalVaultOpenProvider), isTrue);

    await tester.runAsync(() => dropDeviceVault(container));
    expect(device.keys.value, isNull);
    expect(container.read(ztLocalVaultOpenProvider), isFalse);
    expect(await tester.runAsync(() => device.vault.exists()), isFalse);
  });

  group('deleted alarms and the vault on this phone', () {
    test(
      'a deletion is noted for the account and for the device vault',
      () async {
        final prefs = InMemoryPreferencesStore();
        await DeletedAlarms(prefs).add('a');
        expect(await DeletedAlarms(prefs).read(), {'a'});
        expect(await DeletedAlarms(prefs, forDeviceVault: true).read(), {'a'});
      },
    );

    test(
      'telling the device vault keeps the note the account waits for',
      () async {
        final copy = FakeVault()..items['a'] = VaultAlarm.live(synced('a'));
        final phone = Phone('A', copy);
        final sync = AlarmSync(
          engine: phone.engine,
          vault: copy,
          deleted: DeletedAlarms(phone.prefs, forDeviceVault: true),
          device: 'A',
        );
        await sync.run();
        expect(phone.get('a'), isNotNull);

        await phone.deleteHere('a');
        await sync.run();
        // Gone from the copy on the phone, and not brought back.
        expect(copy.live('a'), isNull);
        expect(phone.get('a'), isNull);
        expect(
          await DeletedAlarms(phone.prefs, forDeviceVault: true).read(),
          isEmpty,
        );
        // A later sign-in still tells the account.
        expect(await DeletedAlarms(phone.prefs).read(), {'a'});

        final account = FakeVault()..items['a'] = VaultAlarm.live(synced('a'));
        await AlarmSync(
          engine: phone.engine,
          vault: account,
          deleted: DeletedAlarms(phone.prefs),
          device: 'A',
        ).run();
        expect(account.live('a'), isNull);
        expect(phone.get('a'), isNull);
      },
    );

    test('a restored backup brings back an alarm deleted long ago', () async {
      final copy = FakeVault();
      final phone = Phone('A', copy);
      final sync = AlarmSync(
        engine: phone.engine,
        vault: copy,
        deleted: DeletedAlarms(phone.prefs, forDeviceVault: true),
        device: 'A',
      );
      // Deleted while the copy no longer had it (an account was open).
      await DeletedAlarms(phone.prefs).add('old');
      await sync.run();
      expect(
        await DeletedAlarms(phone.prefs, forDeviceVault: true).read(),
        isEmpty,
      );

      copy.items['old'] = VaultAlarm.live(synced('old', onDevices: {'A'}));
      final result = await sync.run();
      expect(result.added, 1);
      expect(phone.get('old'), isNotNull);
    });
  });
}
