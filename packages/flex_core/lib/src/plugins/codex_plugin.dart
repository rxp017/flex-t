import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:zstd_neo/zstd_neo.dart';

import '../crypto_envelope.dart';
import '../index_db.dart';
import '../models.dart';
import 'source_plugin.dart';

class _CodexThreadMeta {
  const _CodexThreadMeta({
    required this.id,
    required this.title,
    required this.firstUserMessage,
    required this.cwd,
    required this.model,
    required this.reasoningEffort,
    required this.creatorAccountId,
    required this.parentId,
  });

  final String id;
  final String title;
  final String firstUserMessage;
  final String cwd;
  final String model;
  final String reasoningEffort;
  final String creatorAccountId;
  final String parentId;
}

class CodexPlugin implements SourcePlugin {
  CodexPlugin({String? codexDir}) : codexDir = codexDir ?? defaultCodexDir();

  final String codexDir;

  Map<String, _CodexThreadMeta> _threadsCache = {};
  (int, int, int, int)? _threadsSig;

  static const ZstdCodec _zstd = ZstdCodec();

  static String _home() =>
      Platform.environment['USERPROFILE'] ??
      Platform.environment['HOME'] ??
      Directory.current.path;

  static String defaultCodexDir() => p.join(_home(), '.codex');

  /// Public helper for verifying zstd decompression byte-length parity.
  static Uint8List decompressZstd(Uint8List compressed) =>
      _zstd.decode(compressed);

  @override
  String get id => 'codex';

  @override
  String get displayName => 'Codex';

  @override
  String get colorHex => '#10B981';

  @override
  List<String> watchPaths() {
    final out = <String>[];
    final sessions = p.join(codexDir, 'sessions');
    final archived = p.join(codexDir, 'archived_sessions');
    if (Directory(sessions).existsSync()) out.add(sessions);
    if (Directory(archived).existsSync()) out.add(archived);
    if (Directory(codexDir).existsSync()) out.add(codexDir);
    return out;
  }

  /// Reads ONLY `tokens.account_id` and the JWT `email` claim from `auth.json`.
  /// Never stores, returns, or logs access_token / refresh_token / id_token / API keys.
  @override
  Future<AccountInfo?> currentAccount() async {
    final authFile = File(p.join(codexDir, 'auth.json'));
    if (!authFile.existsSync()) return null;
    try {
      final raw = jsonDecode(authFile.readAsStringSync());
      if (raw is! Map) return null;
      final tokens = raw['tokens'];
      if (tokens is! Map) return null;
      final accountId = (tokens['account_id'] ?? '').toString().trim();
      if (accountId.isEmpty) return null;
      final email = _extractJwtEmailOnly(tokens['id_token']?.toString());
      final shortId =
          accountId.length > 8 ? accountId.substring(0, 8) : accountId;
      return AccountInfo(
        source: id,
        accountKey: 'codex:$accountId',
        label: email.isNotEmpty ? email : 'Codex $shortId',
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

  static String _extractJwtEmailOnly(String? jwt) {
    if (jwt == null || jwt.isEmpty) return '';
    final segments = jwt.split('.');
    if (segments.length < 2) return '';
    try {
      final payloadBytes = CryptoEnvelope.decodeBase64Url(segments[1]);
      final payload = jsonDecode(utf8.decode(payloadBytes, allowMalformed: true));
      if (payload is Map) {
        final email = (payload['email'] ?? '').toString().trim();
        if (email.isNotEmpty) return email;
      }
    } catch (_) {}
    return '';
  }

  @override
  Future<Detection> detect() async {
    final files = _listRolloutFiles();
    final installed = files.isNotEmpty;
    return Detection(
      sourceId: id,
      displayName: displayName,
      colorHex: colorHex,
      installed: installed,
      itemCount: files.length,
      summary: installed ? '${files.length} sessions' : 'Not found',
      paths: Directory(codexDir).existsSync() ? [codexDir] : const [],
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
    if (activeAcc != null) {
      writer.ensureAccount(
        source: id,
        accountKey: activeAcc.accountKey,
        label: activeAcc.label,
        email: activeAcc.email,
      );
    }

    final threadsChanged = _refreshThreads();
    if (threadsChanged) changed = true;

    final files = _listRolloutFiles();
    final totalWork = files.length;
    var done = 0;

    // Load newest known rate_limits timestamp
    double newestRlTs = -1.0;
    Map<String, dynamic>? newestRl;
    final storedLimits = writer.getMeta('codex_limits');
    if (storedLimits != null && storedLimits.isNotEmpty) {
      try {
        final parsed = jsonDecode(storedLimits);
        if (parsed is Map<String, dynamic>) {
          newestRlTs = (parsed['ts'] as num?)?.toDouble() ?? -1.0;
          if (parsed['limits'] is Map<String, dynamic>) {
            newestRl = parsed['limits'] as Map<String, dynamic>;
          }
        }
      } catch (_) {}
    }

    final seenResponseIdsInScan = <String>{};

    for (final file in files) {
      final sig = _fileSig(file.path);
      final cached = writer.getFile(file.path);
      final isZst = file.path.endsWith('.zst');

      if (cached != null && cached.mtime == sig.$1 && cached.size == sig.$2) {
        done++;
        if (onProgress != null && (done % 5 == 0 || done == totalWork)) {
          onProgress(
            ScanProgressEvent(
              sourceId: id,
              done: done,
              total: totalWork,
              detail: p.basename(file.path),
            ),
          );
        }
        continue;
      }

      if (isZst) {
        final fileChanged = _scanFullRollout(
          writer: writer,
          file: file,
          sig: sig,
          isZst: true,
          activeAcc: activeAcc,
          seenResponseIds: seenResponseIdsInScan,
          sessionGapSec: sessionGapSec,
          onRateLimits: (ts, rl) {
            if (ts >= newestRlTs) {
              newestRlTs = ts;
              newestRl = rl;
            }
          },
        );
        if (fileChanged) changed = true;
      } else {
        final fileChanged = _scanPlainIncremental(
          writer: writer,
          file: file,
          sig: sig,
          cached: cached,
          activeAcc: activeAcc,
          seenResponseIds: seenResponseIdsInScan,
          sessionGapSec: sessionGapSec,
          onRateLimits: (ts, rl) {
            if (ts >= newestRlTs) {
              newestRlTs = ts;
              newestRl = rl;
            }
          },
        );
        if (fileChanged) changed = true;
      }

      done++;
      if (onProgress != null && (done % 3 == 0 || done == totalWork)) {
        onProgress(
          ScanProgressEvent(
            sourceId: id,
            done: done,
            total: totalWork,
            detail: p.basename(file.path),
          ),
        );
      }
    }

    if (newestRl != null) {
      final encoded = jsonEncode({'ts': newestRlTs, 'limits': newestRl});
      if (encoded != storedLimits) {
        writer.setMeta('codex_limits', encoded);
        changed = true;
      }
    }

    return changed;
  }

  bool _scanFullRollout({
    required IndexWriter writer,
    required File file,
    required (int, int) sig,
    required bool isZst,
    required AccountInfo? activeAcc,
    required Set<String> seenResponseIds,
    required double sessionGapSec,
    required void Function(double ts, Map<String, dynamic> rl) onRateLimits,
  }) {
    Uint8List rawBytes;
    try {
      rawBytes = file.readAsBytesSync();
      if (isZst) {
        rawBytes = decompressZstd(rawBytes);
      }
    } catch (_) {
      return false;
    }

    final text = utf8.decode(rawBytes, allowMalformed: true);
    final rawLines = const LineSplitter().convert(text);
    final parsedLines = <(int, Map<String, dynamic>)>[];
    var hasRecords = false;

    for (var i = 0; i < rawLines.length; i++) {
      final line = rawLines[i].trim();
      if (line.isEmpty) continue;
      try {
        final obj = jsonDecode(line);
        if (obj is Map<String, dynamic>) {
          parsedLines.add((i + 1, obj));
          if (obj['type'] == 'token_usage_record') {
            hasRecords = true;
          }
        }
      } catch (_) {
        continue;
      }
    }

    var convId = '';
    var metaAccount = '';
    var metaCwd = '';
    var provModel = '';
    double? metaTs;

    for (final (_, obj) in parsedLines) {
      if (obj['type'] == 'session_meta') {
        final payload = obj['payload'];
        if (payload is Map) {
          convId = (payload['id'] ?? payload['session_id'] ?? '').toString().trim();
          metaAccount = (payload['creator_account_id'] ?? '').toString().trim();
          metaCwd = (payload['cwd'] ?? '').toString().trim();
          final bi = payload['base_instructions'];
          if (bi is Map && bi['provenance'] is Map) {
            provModel = (bi['provenance']['model'] ?? '').toString().trim();
          }
          metaTs = _parseIsoTs(payload['timestamp'] ?? obj['timestamp']);
        }
        break;
      }
    }

    if (convId.isEmpty) {
      convId = p
          .basename(file.path)
          .replaceAll('.jsonl.zst', '')
          .replaceAll('.jsonl', '');
    }

    final th = _threadsCache[convId];
    final accId = metaAccount.isNotEmpty
        ? metaAccount
        : (th?.creatorAccountId ?? '');
    final accountKey = accId.isNotEmpty ? 'codex:$accId' : 'codex:legacy';
    final accountLabel = _accountLabel(accountKey, accId, activeAcc);
    final accountEmail =
        (activeAcc != null && activeAcc.accountKey == accountKey)
            ? activeAcc.email
            : '';

    var latestTcModel = '';
    var latestTcEffort = '';
    final events = <TokenEvent>[];
    final allTs = <double>[];
    if (metaTs != null && metaTs > 0) allTs.add(metaTs);
    final tools = <String, int>{};

    // Pass for rate limits, tools, and line timestamps
    for (final (_, obj) in parsedLines) {
      final lineTs = _parseIsoTs(obj['timestamp']);
      if (lineTs != null && lineTs > 0) allTs.add(lineTs);
      final payload = obj['payload'];
      if (payload is Map) {
        if (payload['type'] == 'token_count' &&
            payload['rate_limits'] is Map<String, dynamic>) {
          onRateLimits(
            lineTs ?? 0.0,
            payload['rate_limits'] as Map<String, dynamic>,
          );
        }
        if (obj['type'] == 'response_item' &&
            (payload['type'] == 'custom_tool_call' ||
                payload['type'] == 'function_call')) {
          final tname = (payload['name'] ?? '').toString().trim();
          if (tname.isNotEmpty) {
            tools[tname] = (tools[tname] ?? 0) + 1;
          }
        }
      }
    }

    _CodexCumulative? prevTot;

    if (hasRecords) {
      for (final (lineNo, obj) in parsedLines) {
        final t = obj['type'];
        final payload = obj['payload'];
        if (payload is! Map) continue;
        if (t == 'turn_context') {
          final m = (payload['model'] ?? '').toString().trim();
          if (m.isNotEmpty) latestTcModel = m;
          final eff =
              (payload['effort'] ?? payload['reasoning_effort'] ?? '').toString().trim();
          if (eff.isNotEmpty) latestTcEffort = eff;
        } else if (t == 'token_usage_record') {
          final rid = (payload['response_id'] ?? 'rec:$lineNo').toString();
          if (!seenResponseIds.add(rid)) continue;
          final u = payload['usage'];
          if (u is! Map) continue;
          final rawIn = _toInt(u['input_tokens']);
          final cr = _toInt(u['cached_input_tokens']);
          final cw = _toInt(u['cache_write_input_tokens']);
          final out = _toInt(u['output_tokens']);
          final thk = _toInt(u['reasoning_output_tokens']);
          final inp = math.max(0, rawIn - cr - cw);
          final tot = inp + cr + cw + out;
          if (tot <= 0) continue;

          final rawModel = _firstNonEmpty([
            (payload['model'] ?? '').toString(),
            latestTcModel,
            th?.model ?? '',
            provModel,
            'Codex',
          ]);
          final (family, modelEff) = ModelNameParser.parse(rawModel);
          final effort = ModelNameParser.normalizeEffort(
            _firstNonEmpty([latestTcEffort, th?.reasoningEffort ?? '']),
          ) ?? modelEff;
          final ts = _parseIsoTs(obj['timestamp']) ?? metaTs ?? 0.0;

          events.add(
            TokenEvent(
              source: id,
              accountKey: accountKey,
              conv: convId,
              step: rid,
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
      }
    } else {
      for (final (lineNo, obj) in parsedLines) {
        final t = obj['type'];
        final payload = obj['payload'];
        if (payload is! Map) continue;
        if (t == 'turn_context') {
          final m = (payload['model'] ?? '').toString().trim();
          if (m.isNotEmpty) latestTcModel = m;
          final eff =
              (payload['effort'] ?? payload['reasoning_effort'] ?? '').toString().trim();
          if (eff.isNotEmpty) latestTcEffort = eff;
        } else if (t == 'event_msg' && payload['type'] == 'token_count') {
          final info = payload['info'];
          if (info is! Map) continue;
          final ttu = info['total_token_usage'];
          final ltu = info['last_token_usage'];
          if (ttu is! Map) continue;

          final cur = _CodexCumulative(
            input: _toInt(ttu['input_tokens']),
            cacheRead: _toInt(ttu['cached_input_tokens']),
            cacheWrite: _toInt(ttu['cache_write_input_tokens']),
            output: _toInt(ttu['output_tokens']),
            thinking: _toInt(ttu['reasoning_output_tokens']),
          );

          final delta = _computeDelta(prevTot, cur, ltu is Map ? ltu : null);
          prevTot = cur;

          final inp = math.max(0, delta.input - delta.cacheRead - delta.cacheWrite);
          final tot = inp + delta.cacheRead + delta.cacheWrite + delta.output;
          if (tot <= 0) continue;

          final rawModel = _firstNonEmpty([
            latestTcModel,
            th?.model ?? '',
            provModel,
            'Codex',
          ]);
          final (family, modelEff) = ModelNameParser.parse(rawModel);
          final effort = ModelNameParser.normalizeEffort(
            _firstNonEmpty([latestTcEffort, th?.reasoningEffort ?? '']),
          ) ?? modelEff;
          final ts = _parseIsoTs(obj['timestamp']) ?? metaTs ?? 0.0;

          events.add(
            TokenEvent(
              source: id,
              accountKey: accountKey,
              conv: convId,
              step: 'tc:$lineNo',
              ts: ts,
              model: family,
              effort: effort,
              input: inp,
              cacheRead: delta.cacheRead,
              cacheWrite: delta.cacheWrite,
              output: delta.output,
              thinking: delta.thinking,
            ),
          );
        }
      }
    }

    allTs.sort();
    final firstTs = allTs.isNotEmpty ? allTs.first : 0.0;
    final lastTs = allTs.isNotEmpty ? allTs.last : 0.0;
    final sessions = computeSessions(allTs, sessionGapSec);

    final title = _resolveTitle(th, convId, firstTs);
    final workspace = _basenameFromPath(
      (th?.cwd.isNotEmpty ?? false) ? th!.cwd : metaCwd,
    );

    final stateObj = _CodexFileState(
      convId: convId,
      accountKey: accountKey,
      cwd: metaCwd,
      provModel: provModel,
      hasRecords: hasRecords,
      latestModel: latestTcModel,
      latestEffort: latestTcEffort,
      prevTotal: prevTot,
      lineNo: rawLines.length,
      firstTs: firstTs,
      lastTs: lastTs,
      sessions: sessions,
      tools: tools,
    );

    writer.runInTransaction(() {
      writer.ensureAccount(
        source: id,
        accountKey: accountKey,
        label: accountLabel,
        email: accountEmail,
        activeTs: lastTs > 0 ? lastTs : null,
      );
      if (hasRecords) {
        writer.deleteEventsForConvByStepPrefix(id, convId, 'tc:');
      }
      writer.upsertEventsBatch(events, ignoreIfExists: false);
      writer.upsertConv(
        ConvRecord(
          source: id,
          conv: convId,
          title: title,
          workspace: workspace,
          parentId: th?.parentId ?? '',
          agentName: (th?.parentId.isNotEmpty ?? false) ? 'subagent' : '',
          accountKey: accountKey,
          originMask: 1,
          firstTs: firstTs,
          lastTs: lastTs,
        ),
        mergeOriginMask: false,
      );
      if (sessions.isNotEmpty) {
        writer.replaceConvSessions(id, convId, sessions);
      }
      if (tools.isNotEmpty) {
        writer.replaceToolCounts(id, convId, tools, const {});
      }
      writer.upsertFile(
        FileRecord(
          path: file.path,
          source: id,
          mtime: sig.$1,
          size: sig.$2,
          offset: isZst ? sig.$2 : rawBytes.length,
          stateJson: stateObj.encode(),
        ),
      );
    });

    return true;
  }

  bool _scanPlainIncremental({
    required IndexWriter writer,
    required File file,
    required (int, int) sig,
    required FileRecord? cached,
    required AccountInfo? activeAcc,
    required Set<String> seenResponseIds,
    required double sessionGapSec,
    required void Function(double ts, Map<String, dynamic> rl) onRateLimits,
  }) {
    if (cached == null || cached.offset <= 0 || sig.$2 < cached.offset) {
      return _scanFullRollout(
        writer: writer,
        file: file,
        sig: sig,
        isZst: false,
        activeAcc: activeAcc,
        seenResponseIds: seenResponseIds,
        sessionGapSec: sessionGapSec,
        onRateLimits: onRateLimits,
      );
    }

    if (sig.$2 == cached.offset) {
      // Only mtime changed; update file signature
      writer.upsertFile(
        FileRecord(
          path: file.path,
          source: id,
          mtime: sig.$1,
          size: sig.$2,
          offset: cached.offset,
          stateJson: cached.stateJson,
        ),
      );
      return false;
    }

    final st = _CodexFileState.decode(cached.stateJson);
    if (st == null || st.convId.isEmpty) {
      return _scanFullRollout(
        writer: writer,
        file: file,
        sig: sig,
        isZst: false,
        activeAcc: activeAcc,
        seenResponseIds: seenResponseIds,
        sessionGapSec: sessionGapSec,
        onRateLimits: onRateLimits,
      );
    }

    final raf = file.openSync(mode: FileMode.read);
    Uint8List chunk;
    try {
      raf.setPositionSync(cached.offset);
      chunk = raf.readSync(sig.$2 - cached.offset);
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
    if (lastLf < 0) return false;

    final toParse = Uint8List.sublistView(chunk, 0, lastLf + 1);
    final newOffset = cached.offset + lastLf + 1;
    final lines =
        const LineSplitter().convert(utf8.decode(toParse, allowMalformed: true));

    final parsedNew = <(int, Map<String, dynamic>)>[];
    var sawRecordInChunk = false;
    var lineNo = st.lineNo;

    for (final rawLine in lines) {
      lineNo++;
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      try {
        final obj = jsonDecode(line);
        if (obj is Map<String, dynamic>) {
          parsedNew.add((lineNo, obj));
          if (obj['type'] == 'token_usage_record') sawRecordInChunk = true;
        }
      } catch (_) {
        continue;
      }
    }

    // If file transitioned from token_count-only to having token_usage_record, re-parse cleanly from start
    if (!st.hasRecords && sawRecordInChunk) {
      return _scanFullRollout(
        writer: writer,
        file: file,
        sig: sig,
        isZst: false,
        activeAcc: activeAcc,
        seenResponseIds: seenResponseIds,
        sessionGapSec: sessionGapSec,
        onRateLimits: onRateLimits,
      );
    }

    final th = _threadsCache[st.convId];
    final events = <TokenEvent>[];
    final newTs = <double>[];

    for (final (ln, obj) in parsedNew) {
      final lineTs = _parseIsoTs(obj['timestamp']);
      if (lineTs != null && lineTs > 0) newTs.add(lineTs);
      final t = obj['type'];
      final payload = obj['payload'];
      if (payload is! Map) continue;

      if (payload['type'] == 'token_count' &&
          payload['rate_limits'] is Map<String, dynamic>) {
        onRateLimits(
          lineTs ?? 0.0,
          payload['rate_limits'] as Map<String, dynamic>,
        );
      }

      if (t == 'response_item' &&
          (payload['type'] == 'custom_tool_call' ||
              payload['type'] == 'function_call')) {
        final tname = (payload['name'] ?? '').toString().trim();
        if (tname.isNotEmpty) {
          st.tools[tname] = (st.tools[tname] ?? 0) + 1;
        }
      }

      if (t == 'turn_context') {
        final m = (payload['model'] ?? '').toString().trim();
        if (m.isNotEmpty) st.latestModel = m;
        final eff =
            (payload['effort'] ?? payload['reasoning_effort'] ?? '').toString().trim();
        if (eff.isNotEmpty) st.latestEffort = eff;
      } else if (st.hasRecords && t == 'token_usage_record') {
        final rid = (payload['response_id'] ?? 'rec:$ln').toString();
        if (!seenResponseIds.add(rid) || writer.hasEventStep(id, rid)) continue;
        final u = payload['usage'];
        if (u is! Map) continue;
        final rawIn = _toInt(u['input_tokens']);
        final cr = _toInt(u['cached_input_tokens']);
        final cw = _toInt(u['cache_write_input_tokens']);
        final out = _toInt(u['output_tokens']);
        final thk = _toInt(u['reasoning_output_tokens']);
        final inp = math.max(0, rawIn - cr - cw);
        final tot = inp + cr + cw + out;
        if (tot <= 0) continue;

        final rawModel = _firstNonEmpty([
          (payload['model'] ?? '').toString(),
          st.latestModel,
          th?.model ?? '',
          st.provModel,
          'Codex',
        ]);
        final (family, modelEff) = ModelNameParser.parse(rawModel);
        final effort = ModelNameParser.normalizeEffort(
          _firstNonEmpty([st.latestEffort, th?.reasoningEffort ?? '']),
        ) ?? modelEff;
        events.add(
          TokenEvent(
            source: id,
            accountKey: st.accountKey,
            conv: st.convId,
            step: rid,
            ts: lineTs ?? st.lastTs,
            model: family,
            effort: effort,
            input: inp,
            cacheRead: cr,
            cacheWrite: cw,
            output: out,
            thinking: thk,
          ),
        );
      } else if (!st.hasRecords &&
          t == 'event_msg' &&
          payload['type'] == 'token_count') {
        final info = payload['info'];
        if (info is! Map) continue;
        final ttu = info['total_token_usage'];
        final ltu = info['last_token_usage'];
        if (ttu is! Map) continue;
        final cur = _CodexCumulative(
          input: _toInt(ttu['input_tokens']),
          cacheRead: _toInt(ttu['cached_input_tokens']),
          cacheWrite: _toInt(ttu['cache_write_input_tokens']),
          output: _toInt(ttu['output_tokens']),
          thinking: _toInt(ttu['reasoning_output_tokens']),
        );
        final delta = _computeDelta(st.prevTotal, cur, ltu is Map ? ltu : null);
        st.prevTotal = cur;

        final inp = math.max(0, delta.input - delta.cacheRead - delta.cacheWrite);
        final tot = inp + delta.cacheRead + delta.cacheWrite + delta.output;
        if (tot <= 0) continue;

        final rawModel = _firstNonEmpty([
          st.latestModel,
          th?.model ?? '',
          st.provModel,
          'Codex',
        ]);
        final (family, modelEff) = ModelNameParser.parse(rawModel);
        final effort = ModelNameParser.normalizeEffort(
          _firstNonEmpty([st.latestEffort, th?.reasoningEffort ?? '']),
        ) ?? modelEff;
        events.add(
          TokenEvent(
            source: id,
            accountKey: st.accountKey,
            conv: st.convId,
            step: 'tc:$ln',
            ts: lineTs ?? st.lastTs,
            model: family,
            effort: effort,
            input: inp,
            cacheRead: delta.cacheRead,
            cacheWrite: delta.cacheWrite,
            output: delta.output,
            thinking: delta.thinking,
          ),
        );
      }
    }

    st.lineNo = lineNo;
    if (newTs.isNotEmpty) {
      newTs.sort();
      if (st.firstTs <= 0 || newTs.first < st.firstTs) st.firstTs = newTs.first;
      if (newTs.last > st.lastTs) st.lastTs = newTs.last;
      st.sessions = _extendSessions(st.sessions, newTs, sessionGapSec);
    }

    final accId = st.accountKey.startsWith('codex:')
        ? st.accountKey.substring('codex:'.length)
        : '';
    final title = _resolveTitle(th, st.convId, st.firstTs);
    final workspace = _basenameFromPath(
      (th?.cwd.isNotEmpty ?? false) ? th!.cwd : st.cwd,
    );

    writer.runInTransaction(() {
      writer.ensureAccount(
        source: id,
        accountKey: st.accountKey,
        label: _accountLabel(st.accountKey, accId == 'legacy' ? '' : accId, activeAcc),
        email: (activeAcc != null && activeAcc.accountKey == st.accountKey)
            ? activeAcc.email
            : '',
        activeTs: st.lastTs > 0 ? st.lastTs : null,
      );
      writer.upsertEventsBatch(events, ignoreIfExists: false);
      writer.upsertConv(
        ConvRecord(
          source: id,
          conv: st.convId,
          title: title,
          workspace: workspace,
          parentId: th?.parentId ?? '',
          agentName: (th?.parentId.isNotEmpty ?? false) ? 'subagent' : '',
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

  bool _refreshThreads() {
    final dbPath = p.join(codexDir, 'state_5.sqlite');
    if (!File(dbPath).existsSync()) return false;
    final mainSig = _fileSig(dbPath);
    final walSig = _fileSig('$dbPath-wal');
    final sig = (mainSig.$1, mainSig.$2, walSig.$1, walSig.$2);
    if (_threadsSig == sig) return false;

    try {
      final parsed = withReadOnlySqlite<Map<String, _CodexThreadMeta>>(dbPath, (db) {
        final out = <String, _CodexThreadMeta>{};
        final rows = db.select('''
          SELECT id, title, first_user_message, cwd, model, reasoning_effort,
                 creator_account_id, attached_thread_parent_id
          FROM threads
        ''');
        for (final r in rows) {
          final tid = (r['id'] ?? '').toString().trim();
          if (tid.isEmpty) continue;
          out[tid] = _CodexThreadMeta(
            id: tid,
            title: _collapseWs((r['title'] ?? '').toString()),
            firstUserMessage: _collapseWs((r['first_user_message'] ?? '').toString()),
            cwd: (r['cwd'] ?? '').toString().trim(),
            model: (r['model'] ?? '').toString().trim(),
            reasoningEffort: (r['reasoning_effort'] ?? '').toString().trim(),
            creatorAccountId: (r['creator_account_id'] ?? '').toString().trim(),
            parentId: (r['attached_thread_parent_id'] ?? '').toString().trim(),
          );
        }
        return out;
      });
      _threadsCache = parsed;
      _threadsSig = sig;
      return true;
    } catch (_) {
      return false;
    }
  }

  List<File> _listRolloutFiles() {
    final out = <File>[];
    for (final sub in const ['sessions', 'archived_sessions']) {
      final dir = Directory(p.join(codexDir, sub));
      if (!dir.existsSync()) continue;
      try {
        for (final entity in dir.listSync(recursive: true, followLinks: false)) {
          if (entity is File &&
              (entity.path.endsWith('.jsonl') ||
                  entity.path.endsWith('.jsonl.zst'))) {
            out.add(entity);
          }
        }
      } catch (_) {}
    }
    out.sort((a, b) => a.path.compareTo(b.path));
    return out;
  }

  static _CodexCumulative _computeDelta(
    _CodexCumulative? prev,
    _CodexCumulative cur,
    Map? lastTokenUsage,
  ) {
    if (prev == null) return cur;
    final dIn = cur.input - prev.input;
    final dCr = cur.cacheRead - prev.cacheRead;
    final dCw = cur.cacheWrite - prev.cacheWrite;
    final dOut = cur.output - prev.output;
    final dThk = cur.thinking - prev.thinking;
    if (dIn < 0 || dCr < 0 || dCw < 0 || dOut < 0 || dThk < 0) {
      if (lastTokenUsage != null) {
        return _CodexCumulative(
          input: _toInt(lastTokenUsage['input_tokens']),
          cacheRead: _toInt(lastTokenUsage['cached_input_tokens']),
          cacheWrite: _toInt(lastTokenUsage['cache_write_input_tokens']),
          output: _toInt(lastTokenUsage['output_tokens']),
          thinking: _toInt(lastTokenUsage['reasoning_output_tokens']),
        );
      }
      return _CodexCumulative(
        input: math.max(0, dIn),
        cacheRead: math.max(0, dCr),
        cacheWrite: math.max(0, dCw),
        output: math.max(0, dOut),
        thinking: math.max(0, dThk),
      );
    }
    return _CodexCumulative(
      input: dIn,
      cacheRead: dCr,
      cacheWrite: dCw,
      output: dOut,
      thinking: dThk,
    );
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

  static String _accountLabel(
    String accountKey,
    String accId,
    AccountInfo? activeAcc,
  ) {
    if (accountKey == 'codex:legacy' || accId.isEmpty) {
      return 'Older sessions';
    }
    if (activeAcc != null && activeAcc.accountKey == accountKey) {
      return activeAcc.label;
    }
    final shortId = accId.length > 8 ? accId.substring(0, 8) : accId;
    return 'Codex $shortId';
  }

  static String _resolveTitle(
    _CodexThreadMeta? th,
    String convId,
    double firstTs,
  ) {
    if (th != null && th.title.isNotEmpty) return th.title;
    if (th != null && th.firstUserMessage.isNotEmpty) {
      final msg = th.firstUserMessage;
      return msg.length > 60 ? msg.substring(0, 60).trimRight() : msg;
    }
    if (firstTs > 0) {
      final dt = DateTime.fromMillisecondsSinceEpoch((firstTs * 1000).round());
      const months = [
        'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
        'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
      ];
      return 'Codex chat on ${months[(dt.month - 1).clamp(0, 11)]} ${dt.day}';
    }
    return 'Codex ${convId.substring(0, convId.length.clamp(0, 8))}';
  }

  static String _basenameFromPath(String rawPath) {
    final trimmed = rawPath.trim().replaceAll(RegExp(r'[/\\]+$'), '');
    if (trimmed.isEmpty) return '';
    final segs = trimmed.split(RegExp(r'[/\\]+')).where((s) => s.isNotEmpty).toList();
    return segs.isEmpty ? '' : segs.last;
  }

  static String _firstNonEmpty(List<String> items) {
    for (final s in items) {
      final t = s.trim();
      if (t.isNotEmpty) return t;
    }
    return '';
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

class _CodexCumulative {
  const _CodexCumulative({
    required this.input,
    required this.cacheRead,
    required this.cacheWrite,
    required this.output,
    required this.thinking,
  });

  final int input;
  final int cacheRead;
  final int cacheWrite;
  final int output;
  final int thinking;

  Map<String, dynamic> toJson() => {
        'in': input,
        'cr': cacheRead,
        'cw': cacheWrite,
        'out': output,
        'thk': thinking,
      };

  static _CodexCumulative? fromJson(dynamic m) {
    if (m is! Map) return null;
    return _CodexCumulative(
      input: (m['in'] as num?)?.toInt() ?? 0,
      cacheRead: (m['cr'] as num?)?.toInt() ?? 0,
      cacheWrite: (m['cw'] as num?)?.toInt() ?? 0,
      output: (m['out'] as num?)?.toInt() ?? 0,
      thinking: (m['thk'] as num?)?.toInt() ?? 0,
    );
  }
}

class _CodexFileState {
  _CodexFileState({
    required this.convId,
    required this.accountKey,
    required this.cwd,
    required this.provModel,
    required this.hasRecords,
    required this.latestModel,
    required this.latestEffort,
    required this.prevTotal,
    required this.lineNo,
    required this.firstTs,
    required this.lastTs,
    required this.sessions,
    required this.tools,
  });

  final String convId;
  final String accountKey;
  final String cwd;
  final String provModel;
  final bool hasRecords;
  String latestModel;
  String latestEffort;
  _CodexCumulative? prevTotal;
  int lineNo;
  double firstTs;
  double lastTs;
  List<(double, double)> sessions;
  final Map<String, int> tools;

  String encode() => jsonEncode({
        'conv_id': convId,
        'account_key': accountKey,
        'cwd': cwd,
        'prov_model': provModel,
        'has_records': hasRecords,
        'latest_model': latestModel,
        'latest_effort': latestEffort,
        'prev_total': prevTotal?.toJson(),
        'line_no': lineNo,
        'first_ts': firstTs,
        'last_ts': lastTs,
        'sessions': sessions.map((e) => [e.$1, e.$2]).toList(),
        'tools': tools,
      });

  static _CodexFileState? decode(String raw) {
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
      return _CodexFileState(
        convId: (m['conv_id'] ?? '').toString(),
        accountKey: (m['account_key'] ?? 'codex:legacy').toString(),
        cwd: (m['cwd'] ?? '').toString(),
        provModel: (m['prov_model'] ?? '').toString(),
        hasRecords: m['has_records'] == true,
        latestModel: (m['latest_model'] ?? '').toString(),
        latestEffort: (m['latest_effort'] ?? '').toString(),
        prevTotal: _CodexCumulative.fromJson(m['prev_total']),
        lineNo: (m['line_no'] as num?)?.toInt() ?? 0,
        firstTs: (m['first_ts'] as num?)?.toDouble() ?? 0.0,
        lastTs: (m['last_ts'] as num?)?.toDouble() ?? 0.0,
        sessions: sessions,
        tools: tools,
      );
    } catch (_) {
      return null;
    }
  }
}
