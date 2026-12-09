import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

/// Saves and opens a backup file through the system's own picker, for
/// "Back up this app" and "Restore from a backup" in Settings.
///
/// Offered for the vault kept on this phone only: with no account there is
/// no other copy, so a file is the one way to carry the alarms and
/// settings to a new phone. (An account syncs them by itself.)
final clockBackupFilesProvider = Provider<ZtBackupFiles?>((ref) {
  if (!ref.watch(ztLocalVaultOpenProvider)) return null;
  // The picker covers the app: the vault must not auto-lock under it.
  final vault = ref.read(vaultControllerProvider.notifier);
  return ZtBackupFiles(
    save: (name, bytes) => vault.whileShowingSystemUi(
      () async =>
          await FilePicker.saveFile(fileName: name, bytes: bytes) != null,
    ),
    pick: () => vault.whileShowingSystemUi(
      () async => (await FilePicker.pickFile())?.readAsBytes(),
    ),
  );
});
