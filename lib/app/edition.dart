import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Which edition this build is. The Offline edition
/// (`flutter build apk --flavor offline`) is the same clock with no
/// INTERNET permission: no account, no sync, no downloads. It installs as
/// its own app (`dev.sagron.zerotrustclock.offline`).
const bool offlineEdition =
    String.fromEnvironment('FLUTTER_APP_FLAVOR') == 'offline';

/// [offlineEdition], for the screens. Tests override it.
final offlineEditionProvider = Provider<bool>((ref) => offlineEdition);
