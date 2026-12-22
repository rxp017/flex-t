import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../index_db.dart';
import '../models.dart';
import 'source_plugin.dart';

class ClaudeCodePlugin implements SourcePlugin {
  ClaudeCodePlugin({
    List<String>? projectRoots,
    String? claudeJsonPath,
  })  : projectRoots = projectRoots ?? defaultProjectRoots(),
        claudeJsonPath = claudeJsonPath ?? defaultClaudeJsonPath();

  final List<String> projectRoots;
  final String claudeJsonPath;

  static String _home() =>
      Platform.environment['USERPROFILE'] ??
      Platform.environment['HOME'] ??
      Directory.current.path;

  static List<String> defaultProjectRoots() {
    final roots = <String>[
      p.join(_home(), '.claude', 'projects'),
      p.join(_home(), '.config', 'claude', 'projects'),
    ];
    final configDir = Platform.environment['CLAUDE_CONFIG_DIR']?.trim() ?? '';
    if (configDir.isNotEmpty) {
      roots.insert(0, p.join(configDir, 'projects'));
    }
    return roots.toSet().toList();
  }

  static String defaultClaudeJsonPath() => p.join(_home(), '.claude.json');

  @override
  String get id => 'claude_code';

  @override
  String get displayName => 'Claude Code';

  @override
  String get colorHex => '#F97316';

  @override
  List<String> watchPaths() =>
      projectRoots.where((r) => Directory(r).existsSync()).toList();

  @override
  Future<AccountInfo?> currentAccount() async {
    final file = File(claudeJsonPath);
    if (!file.existsSync()) return null;
    try {
      final raw = jsonDecode(file.readAsStringSync());
      if (raw is! Map) return null;
      final oauth = raw['oauthAccount'];
      if (oauth is! Map) return null;
      final email = (oauth['emailAddress'] ?? '').toString().trim();
      final uuid = (oauth['accountUuid'] ?? '').toString().trim();
      if (email.isEmpty && uuid.isEmpty) return null;
      final keyId = uuid.isNotEmpty ? uuid : email;
      return AccountInfo(
        source: id,
        accountKey: 'claude_code:$keyId',
        label: email.isNotEmpty ? email : 'Claude ${keyId.substring(0, keyId.length.clamp(0, 8))}',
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

  @override
  Future<Detection> detect() async {
    final files = _listJsonlFiles();
    final installed = files.isNotEmpty;
    return Detection(
      sourceId: id,
      displayName: displayName,
      colorHex: colorHex,
      installed: installed,
      itemCount: files.length,
      summary: installed ? '${files.length} sessions' : 'Not found',
      paths: watchPaths(),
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
    final defaultAccKey = activeAcc?.accountKey ?? 'claude_code:local';
    final defaultAccLabel = activeAcc?.label ?? 'Local Claude Code';
    final defaultAccEmail = activeAcc?.email ?? '';

    if (activeAcc != null) {
      writer.ensureAccount(
        source: id,
        accountKey: defaultAccKey,
        label: defaultAccLabel,
        email: defaultAccEmail,
      );
    }

    final files = _listJsonlFiles();
    final total = files.length;
    var done = 0;

    for (final file in files) {
      final sig = _fileSig(file.path);
      final cached = writer.getFile(file.path);
      if (cached != null && cached.mtime == sig.$1 && cached.size == sig.$2) {
        done++;
        if (onProgress != null && (done % 5 == 0 || done == total)) {
          onProgress(
            ScanProgressEvent(sourceId: id, done: done, total: total),
          );
        }
        continue;
      }

      final fileChanged = _scanFileIncremental(
        writer: writer,
        file: file,
        sig: sig,
        cached: cached,
        defaultAccKey: defaultAccKey,
        defaultAccLabel: defaultAccLabel,
        defaultAccEmail: defaultAccEmail,
        sessionGapSec: sessionGapSec,
      );
      if (fileChanged) changed = true;

      done++;
      if (onProgress != null && (done % 5 == 0 || done == total)) {
        onProgress(
          ScanProgressEvent(
            sourceId: id,
            done: done,
            total: total,
            detail: p.basename(file.path),
          ),
        );
      }
    }

    return changed;
  }

  bool _scanFileIncremental({
    required IndexWriter writer,
    required File file,
    required (int, int) sig,
    required FileRecord? cached,
    required String defaultAccKey,
    required String defaultAccLabel,
    required String defaultAccEmail,
    required double sessionGapSec,
  }) {
    var offset = cached?.offset ?? 0;
    final decodedState = _ClaudeFileState.decode(cached?.stateJson);
    final _ClaudeFileState st;
    if (sig.$2 < offset || decodedState == null) {
      offset = 0;
      st = _ClaudeFileState.empty(
        fallbackConv: p.basenameWithoutExtension(file.path),
      );
    } else {
      st = decodedState;
    }

    if (sig.$2 == offset) {
      writer.upsertFile(
        FileRecord(
          path: file.path,
          source: id,
          mtime: sig.$1,
          size: sig.$2,
          offset: offset,
          stateJson: st.encode(),
        ),
      );
      return false;
    }

    final raf = file.openSync(mode: FileMode.read);
    Uint8List chunk;
    try {
      raf.setPositionSync(offset);
      chunk = raf.readSync(sig.$2 - offset);
    } finally {
      raf.closeSync();
    }

    var lastLf = -1;
    for (var i = chunk.length - 1; i >= 0; i--) {
      if (chunk[i] == 0x0A) {
        lastLf = i;
        break;
      }
    }
    final toParse = lastLf >= 0 ? Uint8List.sublistView(chunk, 0, lastLf + 1) : chunk;
    var newOffset = lastLf >= 0 ? offset + lastLf + 1 : offset;

    final lines =
        const LineSplitter().convert(utf8.decode(toParse, allowMalformed: true));
    var parsedAllSingle = lastLf < 0;

    final events = <TokenEvent>[];
    final newTs = <double>[];

    // Check existing conversation for first-seen account attribution
    for (final rawLine in lines) {
      st.lineNo++;
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      dynamic decoded;
      try {
        decoded = jsonDecode(line);
      } catch (_) {
        parsedAllSingle = false;
        continue;
      }
      if (decoded is! Map) continue;

      final sid = (decoded['sessionId'] ?? '').toString().trim();
      if (sid.isNotEmpty) st.convId = sid;

      final cwd = (decoded['cwd'] ?? '').toString().trim();
      if (cwd.isNotEmpty && st.cwd.isEmpty) st.cwd = cwd;

      if (decoded['isSidechain'] == true) {
        st.isSidechain = true;
      }

      final ts = _parseIsoTs(decoded['timestamp']);
      if (ts != null && ts > 0) newTs.add(ts);

      final type = decoded['type'];
      if (type == 'summary') {
        final summary = _collapseWs((decoded['summary'] ?? '').toString());
        if (summary.isNotEmpty) st.title = summary;
      } else if (type == 'user' && st.firstUserText.isEmpty) {
        final msg = decoded['message'];
        if (msg is Map) {
          final content = msg['content'];
          if (content is String) {
            final clean = _collapseWs(content);
            if (clean.isNotEmpty) {
              st.firstUserText =
                  clean.length > 60 ? clean.substring(0, 60).trimRight() : clean;
            }
          }
        }
      } else if (type == 'assistant') {
        final msg = decoded['message'];
        if (msg is! Map) continue;

        final rawModel = (msg['model'] ?? '').toString().trim();
        if (rawModel.isEmpty || rawModel == '<synthetic>') continue;

        final content = msg['content'];
        if (content is List) {
          for (final block in content) {
            if (block is Map && block['type'] == 'tool_use') {
              final tname = (block['name'] ?? '').toString().trim();
              if (tname.isNotEmpty) {
                st.tools[tname] = (st.tools[tname] ?? 0) + 1;
              }
            }
          }
        }

        final usage = msg['usage'];
        if (usage is! Map) continue;

        final inp = _toInt(usage['input_tokens']);
        final cw = _toInt(usage['cache_creation_input_tokens']);
        final cr = _toInt(usage['cache_read_input_tokens']);
        final out = _toInt(usage['output_tokens']);
        final tot = inp + cr + cw + out;
        if (tot <= 0) continue;

        final msgId = (msg['id'] ?? '').toString().trim();
        final reqId = (decoded['requestId'] ?? '').toString().trim();
        final stepKey = (msgId.isNotEmpty || reqId.isNotEmpty)
            ? '$msgId:$reqId'
            : 'cc:${st.lineNo}';

        final (family, effort) = ModelNameParser.parse(rawModel);

        // Resolve first-seen account key lazily once convId is known
        if (st.accountKey.isEmpty) {
          final existing = writer.getConv(id, st.convId);
          st.accountKey = (existing != null && existing.accountKey.isNotEmpty)
              ? existing.accountKey
              : defaultAccKey;
        }

        events.add(
          TokenEvent(
            source: id,
            accountKey: st.accountKey,
            conv: st.convId,
            step: stepKey,
            ts: ts ?? st.lastTs,
            model: family,
            effort: effort,
            input: inp,
            cacheRead: cr,
            cacheWrite: cw,
            output: out,
            thinking: 0,
          ),
        );
      }
    }

    if (lastLf < 0 && parsedAllSingle && lines.isNotEmpty) {
      newOffset = sig.$2;
    }

    if (st.accountKey.isEmpty) {
      final existing = writer.getConv(id, st.convId);
      st.accountKey = (existing != null && existing.accountKey.isNotEmpty)
          ? existing.accountKey
          : defaultAccKey;
    }

    if (newTs.isNotEmpty) {
      newTs.sort();
      if (st.firstTs <= 0 || newTs.first < st.firstTs) st.firstTs = newTs.first;
      if (newTs.last > st.lastTs) st.lastTs = newTs.last;
      st.sessions = _extendSessions(st.sessions, newTs, sessionGapSec);
    }

    final title = _resolveTitle(st);
    final workspace = _basenameFromPath(st.cwd);

    writer.runInTransaction(() {
      writer.ensureAccount(
        source: id,
        accountKey: st.accountKey,
        label: st.accountKey == defaultAccKey ? defaultAccLabel : st.accountKey,
        email: st.accountKey == defaultAccKey ? defaultAccEmail : '',
        activeTs: st.lastTs > 0 ? st.lastTs : null,
      );
      writer.upsertEventsBatch(events, ignoreIfExists: false);
      writer.upsertConv(
        ConvRecord(
          source: id,
          conv: st.convId,
          title: title,
          workspace: workspace,
          parentId: '',
          agentName: st.isSidechain ? 'sidechain' : '',
          accountKey: st.accountKey,
          originMask: 1,
          firstTs: st.firstTs,
          lastTs: st.lastTs,
        ),
        mergeOriginMask: false,
      );
      if (st.sessions.isNotEmpty) {
        writer.replaceConvSessions(id, st.convId, st.sessions);
      }
      if (st.tools.isNotEmpty) {
        writer.replaceToolCounts(id, st.convId, st.tools, const {});
      }
      writer.upsertFile(
        FileRecord(
          path: file.path,
          source: id,
          mtime: sig.$1,
          size: sig.$2,
          offset: newOffset,
          stateJson: st.encode(),
        ),
      );
    });

    return true;
  }

  List<File> _listJsonlFiles() {
    final seen = <String>{};
    final out = <File>[];
    for (final root in projectRoots) {
      final dir = Directory(root);
      if (!dir.existsSync()) continue;
      try {
        for (final entity in dir.listSync(recursive: true, followLinks: false)) {
          if (entity is File && entity.path.endsWith('.jsonl')) {
            final norm = p.normalize(entity.path);
            if (seen.add(norm)) out.add(entity);
          }
        }
      } catch (_) {}
    }
    out.sort((a, b) => a.path.compareTo(b.path));
    return out;
  }

  static List<(double, double)> _extendSessions(
    List<(double, double)> existing,
    List<double> newSortedTs,
    double gapSec,
  ) {
    final out = List<(double, double)>.from(existing);
    for (final ts in newSortedTs) {
      if (ts <= 0) continue;
      if (out.isEmpty) {
        out.add((ts, ts));
      } else {
        final (s, e) = out.last;
        if (ts - e <= gapSec) {
          out[out.length - 1] = (s, math.max(e, ts));
        } else {
          out.add((ts, ts));
        }
      }
    }
    return out;
  }

  static String _resolveTitle(_ClaudeFileState st) {
    if (st.title.isNotEmpty) return st.title;
    if (st.firstUserText.isNotEmpty) return st.firstUserText;
    if (st.firstTs > 0) {
      final dt = DateTime.fromMillisecondsSinceEpoch((st.firstTs * 1000).round());
      const months = [
        'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
        'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
      ];
      return 'Claude chat on ${months[(dt.month - 1).clamp(0, 11)]} ${dt.day}';
    }
    return 'Claude ${st.convId.substring(0, st.convId.length.clamp(0, 8))}';
  }

  static String _basenameFromPath(String rawPath) {
    final trimmed = rawPath.trim().replaceAll(RegExp(r'[/\\]+$'), '');
    if (trimmed.isEmpty) return '';
    final segs = trimmed.split(RegExp(r'[/\\]+')).where((s) => s.isNotEmpty).toList();
    return segs.isEmpty ? '' : segs.last;
  }

  static String _collapseWs(String s) =>
      s.replaceAll(RegExp(r'\s+'), ' ').trim();

  static int _toInt(dynamic v) {
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v.trim()) ?? 0;
    return 0;
  }

  static double? _parseIsoTs(dynamic v) {
    if (v is! String || v.trim().isEmpty) return null;
    final dt = DateTime.tryParse(v.trim());
    if (dt == null) return null;
    return dt.millisecondsSinceEpoch / 1000.0;
  }

  static (int, int) _fileSig(String path) {
    try {
      final st = File(path).statSync();
      return (st.modified.microsecondsSinceEpoch, st.size);
    } catch (_) {
      return (0, 0);
    }
  }
}

class _ClaudeFileState {
  _ClaudeFileState({
    required this.convId,
    required this.title,
    required this.firstUserText,
    required this.cwd,
    required this.accountKey,
    required this.isSidechain,
    required this.lineNo,
    required this.firstTs,
    required this.lastTs,
    required this.sessions,
    required this.tools,
  });

  factory _ClaudeFileState.empty({required String fallbackConv}) =>
      _ClaudeFileState(
        convId: fallbackConv,
        title: '',
        firstUserText: '',
        cwd: '',
        accountKey: '',
        isSidechain: false,
        lineNo: 0,
        firstTs: 0,
        lastTs: 0,
        sessions: [],
        tools: {},
      );

  String convId;
  String title;
  String firstUserText;
  String cwd;
  String accountKey;
  bool isSidechain;
  int lineNo;
  double firstTs;
  double lastTs;
  List<(double, double)> sessions;
  final Map<String, int> tools;

  String encode() => jsonEncode({
        'conv_id': convId,
        'title': title,
        'first_user_text': firstUserText,
        'cwd': cwd,
        'account_key': accountKey,
        'is_sidechain': isSidechain,
        'line_no': lineNo,
        'first_ts': firstTs,
        'last_ts': lastTs,
        'sessions': sessions.map((e) => [e.$1, e.$2]).toList(),
        'tools': tools,
      });

  static _ClaudeFileState? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final m = jsonDecode(raw);
      if (m is! Map) return null;
      final sessions = <(double, double)>[];
      if (m['sessions'] is List) {
        for (final item in m['sessions'] as List) {
          if (item is List && item.length >= 2) {
            sessions.add(
              ((item[0] as num).toDouble(), (item[1] as num).toDouble()),
            );
          }
        }
      }
      final tools = <String, int>{};
      if (m['tools'] is Map) {
        (m['tools'] as Map).forEach((k, v) {
          if (v is num) tools[k.toString()] = v.toInt();
        });
      }
      return _ClaudeFileState(
        convId: (m['conv_id'] ?? '').toString(),
        title: (m['title'] ?? '').toString(),
        firstUserText: (m['first_user_text'] ?? '').toString(),
        cwd: (m['cwd'] ?? '').toString(),
        accountKey: (m['account_key'] ?? '').toString(),
        isSidechain: m['is_sidechain'] == true,
        lineNo: (m['line_no'] as num?)?.toInt() ?? 0,
        firstTs: (m['first_ts'] as num?)?.toDouble() ?? 0,
        lastTs: (m['last_ts'] as num?)?.toDouble() ?? 0,
        sessions: sessions,
        tools: tools,
      );
    } catch (_) {
      return null;
    }
  }
}
