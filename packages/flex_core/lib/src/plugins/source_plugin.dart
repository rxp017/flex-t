import '../index_db.dart';
import '../models.dart';

/// Interface implemented by every AI tool source plugin in Flex T.
abstract class SourcePlugin {
  String get id;
  String get displayName;
  String get colorHex;

  /// Directories on disk that should be watched for live updates.
  List<String> watchPaths();

  /// Fast probe checking whether this tool has data on the machine.
  Future<Detection> detect();

  /// Incrementally index new/changed data into [writer].
  /// Returns `true` if any events, conversations, or metadata changed.
  Future<bool> scan(
    IndexWriter writer, {
    ScanProgressCallback? onProgress,
    double sessionGapSec = 900.0,
  });

  /// Returns the currently signed-in account for this tool, if detectable.
  Future<AccountInfo?> currentAccount();

  /// Active accounts keyed by surface slot (e.g. `'default'`, or `'app'` / `'ide'`).
  Future<Map<String, AccountInfo>> currentAccountsBySlot() async {
    final acc = await currentAccount();
    if (acc == null || acc.accountKey.isEmpty) return const {};
    return {'default': acc};
  }
}
