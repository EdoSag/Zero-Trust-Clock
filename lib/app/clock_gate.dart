import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import '../engine/clock_engine.dart';
import '../linked/linked_apps.dart';
import '../sync/alarm_sync_host.dart';
import '../ui/clock_home.dart';
import 'account.dart';
import 'edition.dart';

/// What the app opens on. Unlike the other apps, Clock needs no account
/// and never asks which way to use it: it goes straight to the alarms.
///
/// Either way there is a vault. Signed in (from Settings) it is the
/// account's, with encrypted backup and sync, unlocked with the password.
/// Without an account it is one kept on this phone only, made silently on
/// the first start: its key sits in the phone's key store and it unlocks
/// with the phone's own screen lock (or the app passcode from Settings).
/// It holds the encrypted copy of the alarms and settings that the account
/// would hold, which is what a backup file is made from.
///
/// The alarms ring either way: they are in the engine, not behind the
/// lock. The Offline edition has no vault yet.
class ClockGate extends ConsumerStatefulWidget {
  const ClockGate({super.key, this.home = const ClockHome()});

  /// The app's tabs; tests pass their own.
  final Widget home;

  @override
  ConsumerState<ClockGate> createState() => _ClockGateState();
}

class _ClockGateState extends ConsumerState<ClockGate>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  bool _makingDeviceVault = false;

  /// The phone can't keep a key (no key store): Clock runs as it did
  /// before it had a device vault, with nothing to unlock.
  bool _noDeviceVault = false;

  /// Makes the vault kept on this phone and opens it. Nothing is asked:
  /// the first start goes straight to the alarms.
  Future<void> _makeDeviceVault() async {
    if (_makingDeviceVault || !mounted) return;
    _makingDeviceVault = true;
    try {
      final result = await ztCreateLocalVault(ref);
      if (!mounted) {
        result.dek.fillRange(0, result.dek.length, 0);
        return;
      }
      openDeviceVault(ref, result);
    } on Object {
      if (mounted) setState(() => _noDeviceVault = true);
    } finally {
      _makingDeviceVault = false;
    }
  }

  /// A key still waiting behind the recovery-key screen is zeroed when the
  /// app leaves the foreground, so coming back asks for the password.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      ref.read(pendingRecoveryKeyProvider.notifier).drop();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(vaultControllerProvider, (prev, next) {
      // Auto-lock: don't leave a page (settings, an alarm) open over it.
      if (prev is VaultUnlocked && next is VaultLocked) {
        Navigator.of(context).popUntil((r) => r.isFirst);
      }
    });
    ref.listen(signedInProvider, (was, now) {
      if (was == true && !now) {
        // Here, not in DayAheadHost: signing out from the unlock screen
        // happens while the host isn't mounted. The morning screen
        // forgets the day it knew (names included).
        unawaited(
          ref
              .read(clockEngineProvider)
              .setMorningBrief(null)
              .catchError((_) {}),
        );
        ref.read(vaultControllerProvider.notifier).lock();
      }
    });

    final pending = ref.watch(pendingRecoveryKeyProvider);
    if (pending != null) {
      return ZtRecoveryKeyScreen(
        recoveryKey: pending.newRecoveryKey!,
        onDone: () {
          ref.read(pendingRecoveryKeyProvider.notifier).set(null);
          unlockVault(ref, pending.dek, legacyDek: pending.legacyDek);
        },
      );
    }

    // A reset link from an account email (the core's ZtEmailLinks), also
    // one that signed in before this screen was built.
    if (ref.watch(ztPasswordRecoveryProvider)) {
      return ZtResetPasswordScreen(
        onUnlocked: (result) {
          ref.read(ztPasswordRecoveryProvider.notifier).done();
          openVault(ref, result);
        },
      );
    }

    final signedIn = ref.watch(signedInProvider);
    if (signedIn && ref.watch(vaultControllerProvider) is VaultLocked) {
      final account = ref.read(accountServiceProvider);
      return ZtUnlockScreen(
        email: account.currentEmail,
        onUnlocked: (result) => openVault(ref, result),
        onSignOut: () => account.signOut(),
        onForgotPassword: () => openForgotPassword(context),
      );
    }

    if (!signedIn &&
        !_noDeviceVault &&
        !ref.watch(offlineEditionProvider) &&
        ref.watch(vaultControllerProvider) is VaultLocked) {
      final exists = ref.watch(ztLocalVaultExistsProvider);
      if (exists.value == true) {
        return ZtLocalUnlockScreen(
          onUnlocked: (result) => openDeviceVault(ref, result),
          onSignIn: () => Navigator.of(context).push<void>(
            MaterialPageRoute(builder: (_) => const ClockSignInPage()),
          ),
        );
      }
      if (exists.hasValue) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _makeDeviceVault());
      }
      // A moment, while the phone's key store answers.
      return const Scaffold(body: SizedBox.shrink());
    }

    return AlarmSyncHost(child: DayAheadHost(child: widget.home));
  }
}
