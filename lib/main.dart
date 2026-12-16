import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import 'app/backup_files.dart';
import 'app/clock_config.dart';
import 'app/clock_gate.dart';
import 'app/edition.dart';
import 'engine/clock_engine.dart';
import 'l10n/l10n.dart';

/// The core's start (ztRunApp): the language picked in Settings, then the
/// account server and the links in account emails (ZtEmailLinks), before
/// the first screen.
///
/// The Zero-Trust account is optional here: alarms live on the phone and
/// ring without it. Signing in (Settings) adds encrypted backup and sync;
/// without it their encrypted copy is a vault kept on this phone only. A
/// failure to reach the account's set-up must not keep the alarms away
/// (`needsServer: false`). The Offline edition has no INTERNET permission
/// and no account at all: no server, so no email links to wait for.
Future<void> main() => ztRunApp(
  config: clockAppConfig,
  needsServer: false,
  beforeStart: offlineEdition
      ? null
      : () async {
          try {
            await dotenv.load(fileName: '.env');
          } on Object catch (e) {
            debugPrint('Account setup failed: $e');
          }
        },
  server: offlineEdition ? null : () => ZtServer.fromEnv(dotenv.env),
  overrides: [
    ztBackupFilesProvider.overrideWith(
      (ref) => ref.watch(clockBackupFilesProvider),
    ),
  ],
  app: const ZeroTrustClockApp(),
);

class ZeroTrustClockApp extends ConsumerStatefulWidget {
  const ZeroTrustClockApp({super.key, this.home = const ClockGate()});

  final Widget home;

  @override
  ConsumerState<ZeroTrustClockApp> createState() => _ZeroTrustClockAppState();
}

class _ZeroTrustClockAppState extends ConsumerState<ZeroTrustClockApp> {
  @override
  void initState() {
    super.initState();
    _tellEngine(ref.read(ztLanguageProvider));
  }

  /// The ring screen and the notifications are native, so the engine has
  /// to know the app's language too.
  void _tellEngine(Locale? language) {
    ref
        .read(clockEngineProvider)
        .setLanguage(language?.languageCode)
        .catchError((Object _) {});
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(ztLanguageProvider, (_, next) => _tellEngine(next));
    return ZtAppFrame(
      // On-device task switcher label; the store name is Zero-Trust Clock.
      title: 'ZT Clock',
      localizationsDelegates: const [AppL10n.delegate],
      home: widget.home,
    );
  }
}
