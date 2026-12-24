import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../index_db.dart';
import '../models.dart';
import 'source_plugin.dart';

/// Read-only local ledger plugin for browser-synced web chat platforms
/// (`chatgpt_web`, `claude_web`, `gemini_web`).
///
/// The Flex T. desktop `WebBridgeServer` receives normalized numeric token ledgers
/// (never raw prompt/reply text) from the browser extension on `127.0.0.1` and writes
/// one atomic JSON ledger file per conversation plus `_account.json` into
/// `%APPDATA%\Flex T\web_usage\<provider>\`.
class WebChatsPlugin implements SourcePlugin {
  WebChatsPlugin({
    required this.id,
    required this.displayName,
    required this.colorHex,
    String? storageDir,
  }) : storageDir = storageDir ?? defaultProviderDir(id);

  factory WebChatsPlugin.chatgpt({String? baseDir}) => WebChatsPlugin(
        id: 'chatgpt_web',
        displayName: 'ChatGPT Web',
        colorHex: '#10A37F',
        storageDir: defaultProviderDir('chatgpt_web', baseDir: baseDir),
      );

  factory WebChatsPlugin.claude({String? baseDir}) => WebChatsPlugin(
        id: 'claude_web',
        displayName: 'Claude Web',
        colorHex: '#FF6B4A',
        storageDir: defaultProviderDir('claude_web', baseDir: baseDir),
      );

  factory WebChatsPlugin.gemini({String? baseDir}) => WebChatsPlugin(
        id: 'gemini_web',
        displayName: 'Gemini Web',
        colorHex: '#8E75FF',
        storageDir: defaultProviderDir('gemini_web', baseDir: baseDir),
      );

  @override
  final String id;

  @override
  final String displayName;

  @override
  final String colorHex;

  final String storageDir;

  static String _home() =>
      Platform.environment['USERPROFILE'] ??
      Platform.environment['HOME'] ??
      Directory.current.path;

  static String defaultWebUsageRoot() {
    if (Platform.isWindows) {
      final appData =
          Platform.environment['APPDATA'] ?? p.join(_home(), 'AppData', 'Roaming');
      return p.join(appData, 'Flex T', 'web_usage');
    }
    if (Platform.isMacOS) {
      return p.join(
        _home(),
        'Library',
        'Application Support',
        'Flex T',
        'web_usage',
      );
    }
    final xdg =
        Platform.environment['XDG_CONFIG_HOME'] ?? p.join(_home(), '.config');
    return p.join(xdg, 'flex_t', 'web_usage');
  }

  static String defaultProviderDir(String providerId, {String? baseDir}) =>
      p.join(baseDir ?? defaultWebUsageRoot(), providerId);

  @override
  List<String> watchPaths() {
    if (Directory(storageDir).existsSync()) return [storageDir];
    final parent = p.dirname(storageDir);
    if (Directory(parent).existsSync()) return [parent];
    return const [];
  }

  @override
  Future<AccountInfo?> currentAccount() async {
    final file = File(p.join(storageDir, '_account.json'));
    if (!file.existsSync()) return null;
    try {
      final raw = jsonDecode(file.readAsStringSync());
      if (raw is! Map) return null;
      final key = (raw['account_key'] ?? '').toString().trim();
      final label = (raw['label'] ?? '').toString().trim();
      final email = (raw['email'] ?? '').toString().trim();
      if (key.isEmpty && email.isEmpty && label.isEmpty) return null;
      final normKey = key.isNotEmpty
          ? key
          : '$id:${(email.isNotEmpty ? email : label).toLowerCase()}';
      return AccountInfo(
        source: id,
        accountKey: normKey,
        label: label.isNotEmpty
            ? label
            : (email.isNotEmpty ? email : displayName),
        email: email,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<Map<String, AccountInfo>> currentAccountsBySlot() async {
    final acc = await currentAccount();
    if (acc == null || acc.accountKey.isEmpty) return const {};
    return {'default': acc};
  }

  List<File> _listLedgerFiles() {
    final dir = Directory(storageDir);
    if (!dir.existsSync()) return const [];
    final out = <File>[];
    try {
      for (final ent in dir.listSync(followLinks: false)) {
        if (ent is! File) continue;
        final name = p.basename(ent.path);
        if (name == '_account.json') continue;
        if (!name.endsWith('.json') || name.endsWith('.tmp')) continue;
        out.add(ent);
      }
    } catch (_) {}
    out.sort((a, b) => a.path.compareTo(b.path));
    return out;
  }

  @override
  Future<Detection> detect() async {
    final files = _listLedgerFiles();
    final hasAccount = File(p.join(storageDir, '_account.json')).existsSync();
    final installed = files.isNotEmpty || hasAccount;
    final summary = files.isNotEmpty
        ? '${files.length} web ${files.length == 1 ? 'chat' : 'chats'} synced'
        : hasAccount
            ? 'Extension connected · awaiting chats'
            : 'Install Flex T. Browser Extension to sync';
    return Detection(
      sourceId: id,
      displayName: displayName,
      colorHex: colorHex,
      installed: installed,
      itemCount: files.length,
      summary: summary,
      paths: [if (Directory(storageDir).existsSync()) storageDir],
    );
  }

  @override
  Future<bool> scan(
    IndexWriter writer, {
    ScanProgressCallback? onProgress,
    double sessionGapSec = 900.0,
  }) async {
    var changed = false;

    final activeAcc = await currentAccount();
    final defaultAccKey = activeAcc?.accountKey ?? '$id:default';
    final defaultAccLabel = activeAcc?.label ?? displayName;
    final defaultAccEmail = activeAcc?.email ?? '';

    if (activeAcc != null) {
      writer.ensureAccount(
        source: id,
        accountKey: defaultAccKey,
        label: defaultAccLabel,
        email: defaultAccEmail,
      );
    }

    final files = _listLedgerFiles();
    final total = files.length;
    var done = 0;

    for (final file in files) {
      final sig = _fileSig(file.path);
      final prev = writer.getFile(file.path);
      if (prev != null && prev.mtime == sig.$1 && prev.size == sig.$2) {
        done++;
        continue;
      }

      try {
        final raw = jsonDecode(file.readAsStringSync());
        if (raw is! Map) {
          done++;
          continue;
        }
        final convId = (raw['conv_id'] ?? p.basenameWithoutExtension(file.path))
            .toString()
            .trim();
        if (convId.isEmpty) {
          done++;
          continue;
        }

        final title = _cleanTitle(
          (raw['title'] ?? '').toString(),
          fallback: '$displayName chat',
        );
        final workspace = (raw['workspace'] ?? '').toString().trim();

        final rawAccKey = (raw['account_key'] ?? '').toString().trim();
        final rawAccLabel = (raw['account_label'] ?? '').toString().trim();
        final rawAccEmail = (raw['account_email'] ?? '').toString().trim();

        final accKey = rawAccKey.isNotEmpty
            ? (rawAccKey.contains(':') ? rawAccKey : '$id:$rawAccKey')
            : defaultAccKey;
        final accLabel = rawAccLabel.isNotEmpty
            ? rawAccLabel
            : (rawAccEmail.isNotEmpty
                ? rawAccEmail
                : (accKey == defaultAccKey ? defaultAccLabel : displayName));
        final accEmail = rawAccEmail.isNotEmpty
            ? rawAccEmail
            : (accKey == defaultAccKey ? defaultAccEmail : '');

        final rawTurns = (raw['turns'] as List?) ?? const [];
        final events = <TokenEvent>[];
        final timestamps = <double>[];

        var idx = 0;
        for (final item in rawTurns.whereType<Map>()) {
          final step = (item['step'] ?? 'turn-$idx').toString().trim();
          final ts = (item['ts'] as num?)?.toDouble() ?? 0.0;
          final rawModel = item['model']?.toString();
          final (family, parsedEffort) = ModelNameParser.parse(rawModel);
          final explicitEffort =
              ModelNameParser.normalizeEffort(item['effort']?.toString());
          final effort = explicitEffort ?? parsedEffort;

          final inp = _clampInt(item['input']);
          final cr = _clampInt(item['cache_read']);
          final cw = _clampInt(item['cache_write']);
          final out = _clampInt(item['output']);
          final thk = _clampInt(item['thinking']);

          if (ts > 0) timestamps.add(ts);
          if (inp + cr + cw + out > 0) {
            events.add(
              TokenEvent(
                source: id,
                accountKey: accKey,
                conv: convId,
                step: step.isEmpty ? 'turn-$idx' : step,
                ts: ts,
                model: family,
                effort: effort,
                input: inp,
                cacheRead: cr,
                cacheWrite: cw,
                output: out,
                thinking: thk,
              ),
            );
          }
          idx++;
        }

        final rawFirst = (raw['first_ts'] as num?)?.toDouble() ?? 0.0;
        final rawLast = (raw['last_ts'] as num?)?.toDouble() ?? 0.0;
        if (rawFirst > 0 && timestamps.isEmpty) timestamps.add(rawFirst);
        if (rawLast > 0 && timestamps.isEmpty) timestamps.add(rawLast);
        timestamps.sort();

        final firstTs = timestamps.isNotEmpty ? timestamps.first : rawFirst;
        final lastTs = timestamps.isNotEmpty ? timestamps.last : rawLast;
        final fallbackTs = lastTs > 0 ? lastTs : firstTs;

        final fixedEvents = fallbackTs > 0
            ? events
                .map(
                  (e) => e.ts > 0
                      ? e
                      : TokenEvent(
                          source: e.source,
                          accountKey: e.accountKey,
                          conv: e.conv,
                          step: e.step,
                          ts: fallbackTs,
                          model: e.model,
                          effort: e.effort,
                          input: e.input,
                          cacheRead: e.cacheRead,
                          cacheWrite: e.cacheWrite,
                          output: e.output,
                          thinking: e.thinking,
                        ),
                )
                .toList()
            : events;

        final toolCounts = <String, int>{};
        final rawTools = raw['tool_counts'];
        if (rawTools is Map) {
          rawTools.forEach((k, v) {
            final name = k.toString().trim();
            final cnt = _clampInt(v);
            if (name.isNotEmpty && cnt > 0) {
              toolCounts[name] = cnt;
            }
          });
        }

        final sessions = computeSessions(timestamps, sessionGapSec);

        writer.runInTransaction(() {
          writer.ensureAccount(
            source: id,
            accountKey: accKey,
            label: accLabel,
            email: accEmail,
            activeTs: lastTs > 0 ? lastTs : null,
          );
          writer.deleteEventsForConvByStepPrefix(id, convId, '');
          writer.upsertEventsBatch(fixedEvents, ignoreIfExists: false);
          writer.upsertConv(
            ConvRecord(
              source: id,
              conv: convId,
              title: title,
              workspace: workspace,
              accountKey: accKey,
              originMask: 1,
              firstTs: firstTs,
              lastTs: lastTs,
            ),
            mergeOriginMask: false,
          );
          if (timestamps.isNotEmpty) {
            writer.replaceConvSessions(id, convId, sessions);
          }
          writer.replaceToolCounts(id, convId, toolCounts, const {});
          writer.upsertFile(
            FileRecord(
              path: file.path,
              source: id,
              mtime: sig.$1,
              size: sig.$2,
              offset: 0,
              stateJson: '{}',
            ),
          );
        });

        changed = true;
      } catch (_) {
        // Ignore malformed/in-flight files and retry on next poll
      }

      done++;
      if (onProgress != null && (done % 10 == 0 || done == total)) {
        onProgress(
          ScanProgressEvent(
            sourceId: id,
            done: done,
            total: total,
            detail: p.basenameWithoutExtension(file.path),
          ),
        );
      }
    }

    return changed;
  }

  static (int, int) _fileSig(String path) {
    try {
      final st = File(path).statSync();
      return (st.modified.microsecondsSinceEpoch, st.size);
    } catch (_) {
      return (0, 0);
    }
  }

  static int _clampInt(dynamic v) {
    if (v is num) return v < 0 ? 0 : v.round();
    if (v is String) {
      final parsed = int.tryParse(v.trim()) ?? 0;
      return parsed < 0 ? 0 : parsed;
    }
    return 0;
  }

  static String _cleanTitle(String raw, {required String fallback}) {
    final cleaned = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.isEmpty) return fallback;
    return cleaned.length > 80 ? cleaned.substring(0, 80).trimRight() : cleaned;
  }
}
