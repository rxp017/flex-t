import 'dart:io';

import 'accounts.dart';
import 'index_db.dart';
import 'models.dart';
import 'plugins/antigravity_plugin.dart';
import 'plugins/claude_code_plugin.dart';
import 'plugins/codex_plugin.dart';
import 'plugins/source_plugin.dart';
import 'plugins/web_chats_plugin.dart';
import 'snapshot.dart';
import 'stats_builder.dart';

class ScanResult {
  const ScanResult({
    required this.changed,
    required this.prompts,
    required this.snapshot,
    required this.elapsedMs,
  });

  final bool changed;
  final List<AccountPrompt> prompts;
  final Snapshot snapshot;
  final int elapsedMs;
}

/// Coordinates plugins, incremental indexing, account swap prompts, and snapshot generation.
class FlexEngine {
  FlexEngine({
    required this.indexDb,
    required this.plugins,
    FlexSettings? settings,
  })  : settings = settings ?? FlexSettings(pcName: Platform.localHostname),
        accounts = AccountRegistry(indexDb),
        statsBuilder = StatsBuilder(indexDb);

  factory FlexEngine.defaultDesktop({
    String? dbPath,
    FlexSettings? settings,
  }) {
    final s = settings ?? FlexSettings(pcName: Platform.localHostname);
    final db = FlexIndexDb.open(dbPath ?? FlexIndexDb.defaultWindowsDbPath());
    final plugins = <SourcePlugin>[
      AntigravityPlugin(includeIde: s.includeAntigravityIde),
      CodexPlugin(),
      ClaudeCodePlugin(),
      WebChatsPlugin.chatgpt(),
      WebChatsPlugin.claude(),
      WebChatsPlugin.gemini(),
    ];
    return FlexEngine(indexDb: db, plugins: plugins, settings: s);
  }

  final FlexIndexDb indexDb;
  final List<SourcePlugin> plugins;
  final AccountRegistry accounts;
  final StatsBuilder statsBuilder;
  FlexSettings settings;
  int _version = 0;

  int get version => _version;

  void updateSettings(FlexSettings next) {
    settings = next;
    for (final p in plugins) {
      if (p is AntigravityPlugin) {
        p.includeIde = next.includeAntigravityIde;
      }
    }
    _version++;
  }

  Future<List<Detection>> detectAll() async {
    final out = <Detection>[];
    for (final p in plugins) {
      out.add(await p.detect());
    }
    return out;
  }

  List<String> allWatchPaths() {
    final paths = <String>{};
    for (final p in plugins) {
      if (settings.enabledSources.contains(p.id)) {
        paths.addAll(p.watchPaths());
      }
    }
    return paths.toList();
  }

  Future<ScanResult> scanAll({
    ScanProgressCallback? onProgress,
    double? now,
    bool markInitialDone = true,
  }) async {
    final sw = Stopwatch()..start();
    final knownBefore = accounts.snapshotKnownKeys();
    final hadAgV2 = indexDb.getMeta('antigravity_attribution_v2') == '1';
    var anyChanged = false;
    final gapSec = settings.sessionGapMinutes * 60.0;

    final enabledPlugins =
        plugins.where((p) => settings.enabledSources.contains(p.id)).toList();

    for (final p in enabledPlugins) {
      if (p is AntigravityPlugin) {
        p.includeIde = settings.includeAntigravityIde;
      }
      final changed = await p.scan(
        indexDb,
        onProgress: onProgress,
        sessionGapSec: gapSec,
      );
      if (changed) anyChanged = true;
    }

    if (!hadAgV2 && indexDb.getMeta('antigravity_attribution_v2') == '1') {
      for (final a in indexDb.listAccounts(source: 'antigravity')) {
        knownBefore.add((a.source, a.accountKey));
      }
    }

    final prompts = await accounts.checkForPrompts(
      plugins: enabledPlugins,
      knownBeforeScan: knownBefore,
    );

    if (markInitialDone && !accounts.isInitialScanComplete) {
      accounts.markInitialScanComplete();
    }

    if (anyChanged || _version == 0) {
      _version++;
    }

    final snapshot = buildSnapshot(now: now);
    sw.stop();
    return ScanResult(
      changed: anyChanged,
      prompts: prompts,
      snapshot: snapshot,
      elapsedMs: sw.elapsedMilliseconds,
    );
  }

  Snapshot buildSnapshot({double? now}) {
    final nowTs = now ?? (DateTime.now().millisecondsSinceEpoch / 1000.0);
    final views = <String, StatsView>{
      'all': statsBuilder.buildView(
        settings: settings,
        sourceFilter: null,
        now: nowTs,
      ),
    };
    for (final src in const [
      'antigravity',
      'codex',
      'claude_code',
      'chatgpt_web',
      'claude_web',
      'gemini_web',
    ]) {
      if (settings.enabledSources.contains(src)) {
        views[src] = statsBuilder.buildView(
          settings: settings,
          sourceFilter: src,
          now: nowTs,
        );
      }
    }
    return Snapshot(
      version: _version,
      generatedAt: nowTs,
      pcName: settings.pcName.isNotEmpty
          ? settings.pcName
          : Platform.localHostname,
      profile: settings.profile,
      accounts: accounts.listAccounts(),
      views: views,
    );
  }

  ChatDetail? chatDetail(String source, String convId) =>
      statsBuilder.buildChatDetail(
        source: source,
        convId: convId,
        settings: settings,
      );

  void answerAccountPrompt(
    String source,
    String accountKey, {
    required bool include,
  }) {
    accounts.answerPrompt(source, accountKey, include: include);
    _version++;
  }

  void setAccountIncluded(
    String source,
    String accountKey, {
    required bool included,
  }) {
    accounts.setAccountIncluded(source, accountKey, included: included);
    _version++;
  }

  void renameAccount(String source, String accountKey, String label) {
    accounts.renameAccount(source, accountKey, label);
    _version++;
  }

  void close() => indexDb.close();
}
