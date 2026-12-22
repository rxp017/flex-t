import 'index_db.dart';
import 'models.dart';
import 'plugins/source_plugin.dart';

/// Tracks per-tool accounts and detects account swaps or newly appearing accounts.
class AccountRegistry {
  AccountRegistry(this.indexDb);

  final FlexIndexDb indexDb;

  bool get isInitialScanComplete =>
      indexDb.getMeta('initial_scan_done') == '1';

  void markInitialScanComplete() {
    indexDb.setMeta('initial_scan_done', '1');
  }

  /// Snapshot of known `(source, account_key)` pairs before a scan.
  Set<(String, String)> snapshotKnownKeys() {
    return indexDb
        .listAccounts()
        .map((a) => (a.source, a.accountKey))
        .toSet();
  }

  /// Inspect active accounts across [plugins] and newly discovered accounts after a scan.
  ///
  /// - First run (`!isInitialScanComplete`): all detected accounts remain `included`
  ///   so every token on the PC is counted immediately (onboarding shows a confirmation checklist).
  /// - Subsequent runs:
  ///   - Any brand-new `account_key` seen in events is set to `pending` and prompted.
  ///   - If a tool's `currentAccount()` changes to an account whose status is `pending`,
  ///     or `excluded` with `askAgain == true`, emit an [AccountPrompt].
  Future<List<AccountPrompt>> checkForPrompts({
    required List<SourcePlugin> plugins,
    required Set<(String, String)> knownBeforeScan,
  }) async {
    final initialDone = isInitialScanComplete;
    final prompts = <AccountPrompt>[];
    final promptedKeys = <(String, String)>{};

    // 1. Check for active account swaps on each plugin (supporting multi-slot tools like App + IDE)
    final swappedTo = <(String, String)>{};
    for (final plugin in plugins) {
      Map<String, AccountInfo> slots;
      try {
        slots = await plugin.currentAccountsBySlot();
      } catch (_) {
        slots = const {};
      }
      for (final entry in slots.entries) {
        final slot = entry.key;
        final active = entry.value;
        if (active.accountKey.isEmpty) continue;

        final metaKey = slot == 'default'
            ? 'active_account:${plugin.id}'
            : 'active_account:${plugin.id}:$slot';
        final prevKey = indexDb.getMeta(metaKey);
        final isSwap = prevKey != null && prevKey != active.accountKey;

        indexDb.ensureAccount(
          source: plugin.id,
          accountKey: active.accountKey,
          label: active.label,
          email: active.email,
          defaultStatus:
              initialDone ? AccountStatus.pending : AccountStatus.included,
        );
        indexDb.setMeta(metaKey, active.accountKey);

        if (initialDone && isSwap) {
          swappedTo.add((plugin.id, active.accountKey));
        }
      }
    }

    if (!initialDone) {
      return const [];
    }

    // 2. Mark brand-new accounts discovered during this post-onboarding scan as pending
    final allAfter = indexDb.listAccounts();
    for (final acc in allAfter) {
      final pair = (acc.source, acc.accountKey);
      if (!knownBeforeScan.contains(pair) &&
          acc.status == AccountStatus.included) {
        indexDb.setAccountStatus(
          acc.source,
          acc.accountKey,
          AccountStatus.pending,
          askAgain: true,
        );
      }
    }

    // 3. Re-read with updated statuses and emit prompts for pending or swapped+askAgain accounts
    final refreshed = indexDb.listAccounts();
    for (final acc in refreshed) {
      final pair = (acc.source, acc.accountKey);
      final shouldAsk = acc.status == AccountStatus.pending ||
          (acc.status == AccountStatus.excluded &&
              acc.askAgain &&
              swappedTo.contains(pair));
      if (shouldAsk && promptedKeys.add(pair)) {
        prompts.add(
          AccountPrompt(
            source: acc.source,
            account: acc,
            chats: acc.chatCount,
            tokens: acc.tokens,
          ),
        );
      }
    }

    return prompts;
  }

  /// Record the user's answer to an [AccountPrompt].
  ///
  /// - `include: true` -> `included`, `askAgain: false`
  /// - `include: false` -> `excluded`, `askAgain: true` (will ask again when swapped back)
  void answerPrompt(
    String source,
    String accountKey, {
    required bool include,
  }) {
    if (include) {
      indexDb.setAccountStatus(
        source,
        accountKey,
        AccountStatus.included,
        askAgain: false,
      );
    } else {
      indexDb.setAccountStatus(
        source,
        accountKey,
        AccountStatus.excluded,
        askAgain: true,
      );
    }
  }

  /// Manual toggle in Settings -> Accounts.
  void setAccountIncluded(
    String source,
    String accountKey, {
    required bool included,
    bool askAgain = false,
  }) {
    indexDb.setAccountStatus(
      source,
      accountKey,
      included ? AccountStatus.included : AccountStatus.excluded,
      askAgain: askAgain,
    );
  }

  void renameAccount(String source, String accountKey, String label) {
    indexDb.renameAccount(source, accountKey, label);
  }

  List<AccountInfo> listAccounts({String? source}) =>
      indexDb.listAccounts(source: source);
}
