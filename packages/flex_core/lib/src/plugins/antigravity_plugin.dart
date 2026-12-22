import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../index_db.dart';
import '../models.dart';
import '../protobuf_lite.dart';
import 'source_plugin.dart';

class _SummaryMeta {
  const _SummaryMeta({
    required this.title,
    required this.agentName,
    required this.parentId,
    required this.workspace,
    required this.lastModified,
  });

  final String title;
  final String agentName;
  final String parentId;
  final String workspace;
  final String lastModified;
}

class _ParsedDb {
  const _ParsedDb({
    required this.stepsTs,
    required this.usage,
    required this.genLookup,
  });

  final Map<int, double> stepsTs;
  final Map<int, _DbUsageStep> usage;
  final Map<(int, int, int), String> genLookup;
}

class _DbUsageStep {
  const _DbUsageStep({
    required this.input,
    required this.output,
    required this.cacheRead,
    required this.thinking,
    required this.stepType,
    required this.ts,
  });

  final int input;
  final int output;
  final int cacheRead;
  final int thinking;
  final int stepType;
  final double? ts;
}

class AntigravityPlugin implements SourcePlugin {
  AntigravityPlugin({
    String? appDir,
    String? ideDir,
    String? accountsFile,
    this.includeIde = true,
  })  : appDir = appDir ?? defaultAppDir(),
        ideDir = ideDir ?? defaultIdeDir(),
        accountsFile = accountsFile ?? defaultAccountsFile();

  final String appDir;
  final String ideDir;
  final String accountsFile;
  bool includeIde;

  Map<String, _SummaryMeta> _summaryCache = {};
  (int, int, int, int)? _summarySig;

  static String _home() =>
      Platform.environment['USERPROFILE'] ??
      Platform.environment['HOME'] ??
      Directory.current.path;

  static String defaultAppDir() => p.join(_home(), '.gemini', 'antigravity');
  static String defaultIdeDir() =>
      p.join(_home(), '.gemini', 'antigravity-ide');
  static String defaultAccountsFile() =>
      p.join(_home(), '.gemini', 'google_accounts.json');

  @override
  String get id => 'antigravity';

  @override
  String get displayName => 'Antigravity';

  @override
  String get colorHex => '#4F8BFF';

  @override
  List<String> watchPaths() {
    final out = <String>[];
    final appConv = p.join(appDir, 'conversations');
    final appBrain = p.join(appDir, 'brain');
    if (Directory(appConv).existsSync()) out.add(appConv);
    if (Directory(appBrain).existsSync()) out.add(appBrain);
    if (includeIde) {
      final ideConv = p.join(ideDir, 'conversations');
      final ideBrain = p.join(ideDir, 'brain');
      if (Directory(ideConv).existsSync()) out.add(ideConv);
      if (Directory(ideBrain).existsSync()) out.add(ideBrain);
    }
    return out;
  }

  @override
  Future<AccountInfo?> currentAccount() async {
    final file = File(accountsFile);
    if (!file.existsSync()) return null;
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is Map) {
        final active = (decoded['active'] ?? '').toString().trim();
        if (active.isNotEmpty) {
          return AccountInfo(
            source: id,
            accountKey: 'antigravity:$active',
            label: active,
            email: active,
          );
        }
      }
    } catch (_) {}
    return null;
  }

  @override
  Future<Detection> detect() async {
    final appDbs = _listConvDbs(appDir);
    final ideDbs = _listConvDbs(ideDir);
    final appBrain = _listTranscripts(appDir);
    final ideBrain = _listTranscripts(ideDir);

    final appIds = {...appDbs.keys, ...appBrain.keys};
    final ideIds = {...ideDbs.keys, ...ideBrain.keys};
    final installed = appIds.isNotEmpty || ideIds.isNotEmpty;
    final ideDetected = ideIds.isNotEmpty;

    final paths = <String>[
      if (Directory(appDir).existsSync()) appDir,
      if (Directory(ideDir).existsSync()) ideDir,
    ];

    final summary = !installed
        ? 'Not found'
        : ideDetected
            ? '${appIds.length} chats · IDE detected (${ideIds.length})'
            : '${appIds.length} chats';

    return Detection(
      sourceId: id,
      displayName: displayName,
      colorHex: colorHex,
      installed: installed,
      itemCount: appIds.length,
      summary: summary,
      paths: paths,
      hasIdeVariant: true,
      ideDetected: ideDetected,
      ideItemCount: ideIds.length,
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
    final defaultAccKey = activeAcc?.accountKey ?? 'antigravity:local';
    final defaultAccLabel = activeAcc?.label ?? 'Local Antigravity';
    final defaultAccEmail = activeAcc?.email ?? '';

    if (activeAcc != null) {
      writer.ensureAccount(
        source: id,
        accountKey: defaultAccKey,
        label: defaultAccLabel,
        email: defaultAccEmail,
      );
    }

    // 1. Load conversation_summaries.db if changed
    final sumPath = p.join(appDir, 'conversation_summaries.db');
    final sumChanged = _refreshSummaries(sumPath);
    if (sumChanged) changed = true;

    // 2. Discover conversations across app root (originMask=1) and optional IDE root (originMask=2)
    final appDbs = _listConvDbs(appDir);
    final appTrs = _listTranscripts(appDir);
    final ideDbs = includeIde ? _listConvDbs(ideDir) : <String, File>{};
    final ideTrs = includeIde ? _listTranscripts(ideDir) : <String, File>{};

    final allCids = <String>{
      ...appDbs.keys,
      ...appTrs.keys,
      ...ideDbs.keys,
      ...ideTrs.keys,
    }.toList()
      ..sort();

    final totalWork = allCids.length;
    var done = 0;

    for (final cid in allCids) {
      final hasApp = appDbs.containsKey(cid) || appTrs.containsKey(cid);
      final hasIde = ideDbs.containsKey(cid) || ideTrs.containsKey(cid);
      var originMask = 0;
      if (hasApp) originMask |= 1;
      if (hasIde) originMask |= 2;

      final existingConv = writer.getConv(id, cid);
      final accKey = (existingConv != null && existingConv.accountKey.isNotEmpty)
          ? existingConv.accountKey
          : defaultAccKey;

      final convChanged = _scanConversation(
        writer: writer,
        cid: cid,
        originMask: originMask,
        accountKey: accKey,
        accountLabel: accKey == defaultAccKey ? defaultAccLabel : accKey,
        accountEmail: accKey == defaultAccKey ? defaultAccEmail : '',
        appDb: appDbs[cid],
        appTr: appTrs[cid],
        ideDb: ideDbs[cid],
        ideTr: ideTrs[cid],
        summary: _summaryCache[cid],
        summaryChanged: sumChanged,
        existingConv: existingConv,
        sessionGapSec: sessionGapSec,
      );
      if (convChanged) changed = true;

      done++;
      if (onProgress != null && (done % 5 == 0 || done == totalWork)) {
        onProgress(
          ScanProgressEvent(
            sourceId: id,
            done: done,
            total: totalWork,
            detail: _summaryCache[cid]?.title ?? cid.substring(0, cid.length.clamp(0, 8)),
          ),
        );
      }
    }

    return changed;
  }

  bool _scanConversation({
    required IndexWriter writer,
    required String cid,
    required int originMask,
    required String accountKey,
    required String accountLabel,
    required String accountEmail,
    required File? appDb,
    required File? appTr,
    required File? ideDb,
    required File? ideTr,
    required _SummaryMeta? summary,
    required bool summaryChanged,
    required ConvRecord? existingConv,
    required double sessionGapSec,
  }) {
    // Check signatures for all files belonging to this conversation
    final appDbSig = appDb != null ? _dbSig(appDb.path) : null;
    final appTrSig = appTr != null ? _fileSig(appTr.path) : null;
    final ideDbSig = ideDb != null ? _dbSig(ideDb.path) : null;
    final ideTrSig = ideTr != null ? _fileSig(ideTr.path) : null;

    final appDbRec = appDb != null ? writer.getFile(appDb.path) : null;
    final appTrRec = appTr != null ? writer.getFile(appTr.path) : null;
    final ideDbRec = ideDb != null ? writer.getFile(ideDb.path) : null;
    final ideTrRec = ideTr != null ? writer.getFile(ideTr.path) : null;

    final appDbDirty = appDb != null && !_matchesDbSig(appDbRec, appDbSig!);
    final appTrDirty = appTr != null && !_matchesFileSig(appTrRec, appTrSig!);
    final ideDbDirty = ideDb != null && !_matchesDbSig(ideDbRec, ideDbSig!);
    final ideTrDirty = ideTr != null && !_matchesFileSig(ideTrRec, ideTrSig!);
    final maskNeedsUpdate =
        existingConv != null && (existingConv.originMask | originMask) != existingConv.originMask;

    if (!appDbDirty &&
        !appTrDirty &&
        !ideDbDirty &&
        !ideTrDirty &&
        !maskNeedsUpdate &&
        !(summaryChanged && summary != null)) {
      return false;
    }

    // Load prior transcript state (models, tools, skills, first_user_text, steps_ts)
    final activeTr = appTr ?? ideTr;
    final activeTrRec = appTr != null ? appTrRec : ideTrRec;
    var trState = _decodeTrState(activeTrRec?.stateJson);
    var trOffset = activeTrRec?.offset ?? 0;

    // Incrementally parse transcript if dirty
    final newTrEvents = <TokenEvent>[];
    final newTrModelUpdates = <(String, String, String?)>[];
    if (activeTr != null && (appTrDirty || ideTrDirty)) {
      final res = _parseTranscriptIncremental(
        file: activeTr,
        cid: cid,
        accountKey: accountKey,
        prevOffset: trOffset,
        state: trState,
      );
      trOffset = res.newOffset;
      trState = res.state;
      newTrEvents.addAll(res.events);
      newTrModelUpdates.addAll(res.modelUpdates);
    }

    // Parse DB(s) if dirty
    _ParsedDb? parsedAppDb;
    if (appDb != null && appDbDirty) {
      try {
        parsedAppDb = _readConvDb(appDb.path);
      } catch (_) {
        // Keep previous cached data on transient SQLite lock error
        return false;
      }
    }

    _ParsedDb? parsedIdeDb;
    if (ideDb != null && ideDbDirty) {
      try {
        parsedIdeDb = _readConvDb(ideDb.path);
      } catch (_) {
        if (parsedAppDb == null) return false;
      }
    }

    // Reconstruct DB step timestamps + events
    final dbEventsToReplace = <TokenEvent>[];
    final dbEventsToIgnore = <TokenEvent>[];
    final trModels = trState.trModels;
    final mergedStepsTs = <int, double>{...trState.stepsTs};

    // Preserve DB timestamps from cached DB state if DB wasn't re-parsed
    if (parsedAppDb == null && appDbRec != null) {
      mergedStepsTs.addAll(_decodeDbTsState(appDbRec.stateJson));
    }
    if (parsedIdeDb == null && ideDbRec != null) {
      mergedStepsTs.addAll(_decodeDbTsState(ideDbRec.stateJson));
    }

    void collectDbEvents(_ParsedDb parsed, {required bool ignoreIfExists}) {
      mergedStepsTs.addAll(parsed.stepsTs);
      final target = ignoreIfExists ? dbEventsToIgnore : dbEventsToReplace;
      for (final entry in parsed.usage.entries) {
        final stepIdx = entry.key;
        final u = entry.value;
        final ts = u.ts ?? trState.stepsTs[stepIdx] ?? 0.0;
        final rawGen = parsed.genLookup[(u.input, u.output, u.cacheRead)];
        final trModel = trModels[stepIdx.toString()];

        String family;
        String? effort;
        if (rawGen != null) {
          final (f, e) = ModelNameParser.parse(rawGen);
          family = f;
          effort = e;
          if (effort == null && trModel != null) {
            final (_, te) = ModelNameParser.parse(trModel);
            effort = te;
          }
        } else if (trModel != null) {
          final (f, e) = ModelNameParser.parse(trModel);
          family = f;
          effort = e;
        } else {
          family = 'Other / system';
          effort = null;
        }

        target.add(
          TokenEvent(
            source: id,
            accountKey: accountKey,
            conv: cid,
            step: stepIdx.toString(),
            ts: ts,
            model: family,
            effort: effort,
            input: u.input,
            cacheRead: u.cacheRead,
            cacheWrite: 0,
            output: u.output,
            thinking: u.thinking,
          ),
        );
      }
    }

    if (parsedAppDb != null) {
      collectDbEvents(parsedAppDb, ignoreIfExists: false);
    }
    if (parsedIdeDb != null) {
      // If conversation also exists in app root, IDE never overwrites app steps
      collectDbEvents(parsedIdeDb, ignoreIfExists: appDb != null);
    }

    // Resolve fallback ts for any event with ts == 0
    final allTs = mergedStepsTs.values.where((t) => t > 0).toList()..sort();
    final fallbackTs = allTs.isNotEmpty ? allTs.last : 0.0;
    final firstTs = allTs.isNotEmpty ? allTs.first : (existingConv?.firstTs ?? 0.0);
    final lastTs = allTs.isNotEmpty ? allTs.last : (existingConv?.lastTs ?? 0.0);

    List<TokenEvent> fixMissingTs(List<TokenEvent> list) {
      if (fallbackTs <= 0) return list;
      return list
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
          .toList();
    }

    final finalDbReplace = fixMissingTs(dbEventsToReplace);
    final finalDbIgnore = fixMissingTs(dbEventsToIgnore);
    final finalTrEvents = fixMissingTs(newTrEvents);

    // Title fallback chain:
    // summary.title (already title -> preview -> raw_summary field 1)
    // -> "<agent_name> subagent"
    // -> transcript first_user_text
    // -> "Chat on <Mon D>"
    final agentName = summary?.agentName ?? existingConv?.agentName ?? '';
    final parentId = summary?.parentId ?? existingConv?.parentId ?? '';
    final workspace = summary?.workspace ?? existingConv?.workspace ?? '';
    final sumTitle = summary?.title ?? '';
    String title;
    if (sumTitle.isNotEmpty) {
      title = sumTitle;
    } else if (agentName.isNotEmpty) {
      title = '$agentName subagent';
    } else if (trState.firstUserText.isNotEmpty) {
      title = trState.firstUserText;
    } else if (firstTs > 0) {
      final dt = DateTime.fromMillisecondsSinceEpoch((firstTs * 1000).round());
      title = 'Chat on ${_monthShort(dt.month)} ${dt.day}';
    } else {
      title = 'Chat ${cid.substring(0, cid.length.clamp(0, 8))}';
    }

    final sessions = computeSessions(allTs, sessionGapSec);

    writer.runInTransaction(() {
      writer.ensureAccount(
        source: id,
        accountKey: accountKey,
        label: accountLabel,
        email: accountEmail,
        activeTs: lastTs > 0 ? lastTs : null,
      );

      // DB steps first (authoritative), then transcript-only steps via INSERT OR IGNORE
      writer.upsertEventsBatch(finalDbReplace, ignoreIfExists: false);
      writer.upsertEventsBatch(finalDbIgnore, ignoreIfExists: true);
      writer.upsertEventsBatch(finalTrEvents, ignoreIfExists: true);

      for (final (stepStr, model, effort) in newTrModelUpdates) {
        writer.updateEventModelIfUnknown(id, cid, stepStr, model, effort);
      }

      writer.upsertConv(
        ConvRecord(
          source: id,
          conv: cid,
          title: title,
          workspace: workspace,
          parentId: parentId,
          agentName: agentName,
          accountKey: accountKey,
          originMask: originMask,
          firstTs: firstTs,
          lastTs: lastTs,
        ),
        mergeOriginMask: true,
      );

      if (allTs.isNotEmpty) {
        writer.replaceConvSessions(id, cid, sessions);
      }

      if (trState.tools.isNotEmpty || trState.skills.isNotEmpty) {
        writer.replaceToolCounts(id, cid, trState.tools, trState.skills);
      }

      if (appDb != null && appDbDirty && parsedAppDb != null) {
        writer.upsertFile(
          FileRecord(
            path: appDb.path,
            source: id,
            mtime: appDbSig.$1,
            size: appDbSig.$2,
            walMtime: appDbSig.$3,
            walSize: appDbSig.$4,
            offset: 0,
            stateJson: _encodeDbTsState(parsedAppDb.stepsTs),
          ),
        );
      }
      if (ideDb != null && ideDbDirty && parsedIdeDb != null) {
        writer.upsertFile(
          FileRecord(
            path: ideDb.path,
            source: id,
            mtime: ideDbSig.$1,
            size: ideDbSig.$2,
            walMtime: ideDbSig.$3,
            walSize: ideDbSig.$4,
            offset: 0,
            stateJson: _encodeDbTsState(parsedIdeDb.stepsTs),
          ),
        );
      }
      if (activeTr != null && (appTrDirty || ideTrDirty)) {
        final sig = appTr != null ? appTrSig! : ideTrSig!;
        writer.upsertFile(
          FileRecord(
            path: activeTr.path,
            source: id,
            mtime: sig.$1,
            size: sig.$2,
            offset: trOffset,
            stateJson: trState.encode(),
          ),
        );
      }
    });

    return true;
  }

  bool _refreshSummaries(String sumPath) {
    final f = File(sumPath);
    if (!f.existsSync()) {
      if (_summaryCache.isNotEmpty) {
        _summaryCache = {};
        _summarySig = null;
        return true;
      }
      return false;
    }
    final sig = _dbSig(sumPath);
    if (_summarySig == sig) return false;

    try {
      final parsed = withReadOnlySqlite<Map<String, _SummaryMeta>>(sumPath, (db) {
        final out = <String, _SummaryMeta>{};
        final rows = db.select('''
          SELECT conversation_id, title, preview, workspace_uris,
                 agent_name, parent_conversation_id, last_modified_time, raw_summary
          FROM conversation_summaries
        ''');
        for (final r in rows) {
          final cid = (r['conversation_id'] ?? '').toString().trim();
          if (cid.isEmpty) continue;
          final titleCol = _collapseWs((r['title'] ?? '').toString());
          final previewCol = _collapseWs((r['preview'] ?? '').toString());
          final rawBlob = r['raw_summary'];
          final rawTitle = rawBlob is Uint8List
              ? _collapseWs(decodeRawSummaryTitle(rawBlob))
              : '';
          final bestTitle = titleCol.isNotEmpty
              ? titleCol
              : (previewCol.isNotEmpty ? previewCol : rawTitle);
          out[cid] = _SummaryMeta(
            title: bestTitle,
            agentName: (r['agent_name'] ?? '').toString().trim(),
            parentId: (r['parent_conversation_id'] ?? '').toString().trim(),
            workspace: _parseWorkspaceName(r['workspace_uris']?.toString()),
            lastModified: (r['last_modified_time'] ?? '').toString().trim(),
          );
        }
        return out;
      });
      _summaryCache = parsed;
      _summarySig = sig;
      return true;
    } catch (_) {
      return false;
    }
  }

  static _ParsedDb _readConvDb(String dbPath) {
    return withReadOnlySqlite<_ParsedDb>(dbPath, (db) {
      final stepsTs = <int, double>{};
      final usage = <int, _DbUsageStep>{};
      final genLookup = <(int, int, int), String>{};

      try {
        final rows = db.select('SELECT idx, step_type, metadata FROM steps');
        for (final r in rows) {
          final meta = r['metadata'];
          if (meta is! Uint8List || meta.isEmpty) continue;
          final idx = (r['idx'] as num).toInt();
          final stepType = (r['step_type'] as num?)?.toInt() ?? 0;
          final (ts, u) = decodeStepMeta(meta);
          if (ts != null) stepsTs[idx] = ts;
          if (u != null) {
            usage[idx] = _DbUsageStep(
              input: u.input,
              output: u.output,
              cacheRead: u.cacheRead,
              thinking: u.thinking,
              stepType: stepType,
              ts: ts,
            );
          }
        }
      } catch (e) {
        if (!e.toString().toLowerCase().contains('no such table')) rethrow;
      }

      try {
        final rows = db.select('SELECT data FROM gen_metadata');
        for (final r in rows) {
          final data = r['data'];
          if (data is! Uint8List || data.isEmpty) continue;
          final (key, display, modelId) = decodeGenMeta(data);
          if (key == null) continue;
          var label = display ?? modelId;
          if (display != null && modelId != null) {
            final (_, effD) = ModelNameParser.parse(display);
            final (_, effM) = ModelNameParser.parse(modelId);
            if (effD == null && effM != null) {
              label = '$display ($effM)';
            }
          }
          if (label != null && label.isNotEmpty) {
            if (!genLookup.containsKey(key) ||
                (display != null && label.contains('('))) {
              genLookup[key] = label;
            }
          }
        }
      } catch (e) {
        if (!e.toString().toLowerCase().contains('no such table')) rethrow;
      }

      return _ParsedDb(stepsTs: stepsTs, usage: usage, genLookup: genLookup);
    });
  }

  static _TrParseResult _parseTranscriptIncremental({
    required File file,
    required String cid,
    required String accountKey,
    required int prevOffset,
    required _TrState state,
  }) {
    final len = file.lengthSync();
    var offset = prevOffset;
    var st = state;
    if (len < offset) {
      offset = 0;
      st = _TrState.empty();
    }
    if (len == offset) {
      return _TrParseResult(
        newOffset: offset,
        state: st,
        events: const [],
        modelUpdates: const [],
      );
    }

    final raf = file.openSync(mode: FileMode.read);
    Uint8List chunk;
    try {
      raf.setPositionSync(offset);
      chunk = raf.readSync(len - offset);
    } finally {
      raf.closeSync();
    }

    // Only advance up to the last complete newline so truncated trailing lines are re-read next time
    var lastLf = -1;
    for (var i = chunk.length - 1; i >= 0; i--) {
      if (chunk[i] == 0x0A) {
        lastLf = i;
        break;
      }
    }

    // If the file has no newline at all yet, try decoding whole chunk only if valid JSON
    Uint8List toParse;
    int newOffset;
    if (lastLf >= 0) {
      toParse = Uint8List.sublistView(chunk, 0, lastLf + 1);
      newOffset = offset + lastLf + 1;
    } else {
      toParse = chunk;
      newOffset = offset;
    }

    final eventsByStep = <int, TokenEvent>{};
    final modelUpdates = <(String, String, String?)>[];
    final text = utf8.decode(toParse, allowMalformed: true);
    final lines = const LineSplitter().convert(text);
    var parsedAllSingle = lastLf < 0;

    for (final rawLine in lines) {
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

      final stepRaw = decoded['step_index'];
      int? stepIdx;
      if (stepRaw is num) {
        stepIdx = stepRaw.toInt();
      } else if (stepRaw is String) {
        stepIdx = int.tryParse(stepRaw);
      }

      final ts = _parseIsoTs(decoded['created_at']);
      if (stepIdx != null && ts != null) {
        st.stepsTs[stepIdx] = ts;
      }

      final rawModel = decoded['model']?.toString();
      if (stepIdx != null && rawModel != null && rawModel.trim().isNotEmpty) {
        st.trModels[stepIdx.toString()] = rawModel.trim();
        final (fam, eff) = ModelNameParser.parse(rawModel);
        modelUpdates.add((stepIdx.toString(), fam, eff));
      }

      if (decoded.containsKey('input_tokens') ||
          decoded.containsKey('output_tokens') ||
          decoded.containsKey('cache_read_tokens')) {
        if (stepIdx != null) {
          final inp = _toInt(decoded['input_tokens']);
          final cr = _toInt(decoded['cache_read_tokens']);
          final out = _toInt(decoded['output_tokens']);
          final (fam, eff) = ModelNameParser.parse(rawModel);
          // Match collector.py: last line for a given step_index wins within transcript
          eventsByStep[stepIdx] = TokenEvent(
            source: 'antigravity',
            accountKey: accountKey,
            conv: cid,
            step: stepIdx.toString(),
            ts: ts ?? 0.0,
            model: fam,
            effort: eff,
            input: inp,
            cacheRead: cr,
            cacheWrite: 0,
            output: out,
            thinking: 0,
          );
        }
      }

      if (st.firstUserText.isEmpty && decoded['type'] == 'USER_INPUT') {
        final cleaned = _cleanUserText((decoded['content'] ?? '').toString());
        if (cleaned.isNotEmpty) st.firstUserText = cleaned;
      }

      final tcs = decoded['tool_calls'];
      if (tcs is List) {
        for (final tc in tcs) {
          if (tc is! Map) continue;
          final tname = tc['name'];
          if (tname is! String || tname.isEmpty) continue;
          st.tools[tname] = (st.tools[tname] ?? 0) + 1;
          if (tname == 'read_file' || tname == 'view_file') {
            final seenInCall = <String>{};
            for (final sval in _iterStrings(tc['args'])) {
              final sname = _extractSkillName(sval);
              if (sname != null && seenInCall.add(sname)) {
                st.skills[sname] = (st.skills[sname] ?? 0) + 1;
              }
            }
          }
        }
      }
    }

    if (lastLf < 0 && parsedAllSingle && lines.isNotEmpty) {
      newOffset = len;
    }

    return _TrParseResult(
      newOffset: newOffset,
      state: st,
      events: eventsByStep.values.toList(),
      modelUpdates: modelUpdates,
    );
  }

  static Map<String, File> _listConvDbs(String rootDir) {
    final out = <String, File>{};
    final d = Directory(p.join(rootDir, 'conversations'));
    if (!d.existsSync()) return out;
    try {
      for (final entity in d.listSync(followLinks: false)) {
        if (entity is File && entity.path.endsWith('.db')) {
          out[p.basenameWithoutExtension(entity.path)] = entity;
        }
      }
    } catch (_) {}
    return out;
  }

  static Map<String, File> _listTranscripts(String rootDir) {
    final out = <String, File>{};
    final d = Directory(p.join(rootDir, 'brain'));
    if (!d.existsSync()) return out;
    try {
      for (final entity in d.listSync(followLinks: false)) {
        if (entity is! Directory) continue;
        final tp = File(
          p.join(entity.path, '.system_generated', 'logs', 'transcript_full.jsonl'),
        );
        if (tp.existsSync()) {
          out[p.basename(entity.path)] = tp;
        }
      }
    } catch (_) {}
    return out;
  }

  static (int, int) _fileSig(String path) {
    try {
      final st = File(path).statSync();
      return (st.modified.microsecondsSinceEpoch, st.size);
    } catch (_) {
      return (0, 0);
    }
  }

  static (int, int, int, int) _dbSig(String path) {
    final mainSig = _fileSig(path);
    final walSig = _fileSig('$path-wal');
    return (mainSig.$1, mainSig.$2, walSig.$1, walSig.$2);
  }

  static bool _matchesDbSig(FileRecord? rec, (int, int, int, int) sig) {
    if (rec == null) return false;
    return rec.mtime == sig.$1 &&
        rec.size == sig.$2 &&
        rec.walMtime == sig.$3 &&
        rec.walSize == sig.$4;
  }

  static bool _matchesFileSig(FileRecord? rec, (int, int) sig) {
    if (rec == null) return false;
    return rec.mtime == sig.$1 && rec.size == sig.$2;
  }

  static String _encodeDbTsState(Map<int, double> stepsTs) {
    return jsonEncode({
      'ts': stepsTs.map((k, v) => MapEntry(k.toString(), v)),
    });
  }

  static Map<int, double> _decodeDbTsState(String jsonStr) {
    try {
      final d = jsonDecode(jsonStr);
      if (d is Map && d['ts'] is Map) {
        final out = <int, double>{};
        (d['ts'] as Map).forEach((k, v) {
          final ki = int.tryParse(k.toString());
          if (ki != null && v is num) out[ki] = v.toDouble();
        });
        return out;
      }
    } catch (_) {}
    return {};
  }

  static _TrState _decodeTrState(String? jsonStr) {
    if (jsonStr == null || jsonStr.isEmpty) return _TrState.empty();
    try {
      final d = jsonDecode(jsonStr);
      if (d is Map) {
        final tools = <String, int>{};
        if (d['tools'] is Map) {
          (d['tools'] as Map).forEach((k, v) {
            if (v is num) tools[k.toString()] = v.toInt();
          });
        }
        final skills = <String, int>{};
        if (d['skills'] is Map) {
          (d['skills'] as Map).forEach((k, v) {
            if (v is num) skills[k.toString()] = v.toInt();
          });
        }
        final trModels = <String, String>{};
        if (d['tr_models'] is Map) {
          (d['tr_models'] as Map).forEach((k, v) {
            trModels[k.toString()] = v.toString();
          });
        }
        final stepsTs = <int, double>{};
        if (d['steps_ts'] is Map) {
          (d['steps_ts'] as Map).forEach((k, v) {
            final ki = int.tryParse(k.toString());
            if (ki != null && v is num) stepsTs[ki] = v.toDouble();
          });
        }
        return _TrState(
          tools: tools,
          skills: skills,
          trModels: trModels,
          stepsTs: stepsTs,
          firstUserText: (d['first_user_text'] ?? '').toString(),
        );
      }
    } catch (_) {}
    return _TrState.empty();
  }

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

  static String _collapseWs(String s) =>
      s.replaceAll(RegExp(r'\s+'), ' ').trim();

  static String _cleanUserText(String content) {
    if (content.isEmpty) return '';
    var text = content;
    final metaIdx = text.indexOf('<ADDITIONAL_METADATA>');
    if (metaIdx != -1) text = text.substring(0, metaIdx);
    text = text
        .replaceAll('<USER_REQUEST>', '')
        .replaceAll('</USER_REQUEST>', '');
    text = _collapseWs(text);
    if (text.length > 60) text = text.substring(0, 60).trimRight();
    return text;
  }

  static Iterable<String> _iterStrings(dynamic obj) sync* {
    if (obj is String) {
      yield obj;
    } else if (obj is Map) {
      for (final v in obj.values) {
        yield* _iterStrings(v);
      }
    } else if (obj is List) {
      for (final item in obj) {
        yield* _iterStrings(item);
      }
    }
  }

  static String? _extractSkillName(String pathStr) {
    final cleaned = pathStr.trim().replaceAll('"', '').replaceAll("'", '');
    if (!cleaned.toLowerCase().endsWith('skill.md')) return null;
    final parts = cleaned.split(RegExp(r'[/\\]+')).where((s) => s.isNotEmpty).toList();
    if (parts.length >= 2 && parts.last.toLowerCase() == 'skill.md') {
      return parts[parts.length - 2];
    }
    return null;
  }

  static String _parseWorkspaceName(String? workspaceUris) {
    if (workspaceUris == null || workspaceUris.trim().isEmpty) return '';
    final uris = <String>[];
    try {
      final parsed = jsonDecode(workspaceUris);
      if (parsed is List) {
        for (final item in parsed) {
          if (item != null && item.toString().isNotEmpty) {
            uris.add(item.toString());
          }
        }
      } else if (parsed is String && parsed.isNotEmpty) {
        uris.add(parsed);
      }
    } catch (_) {
      uris.add(workspaceUris);
    }

    for (final raw in uris) {
      final u = raw.trim();
      if (u.isEmpty) continue;
      final parsedUri = Uri.tryParse(u);
      var pathPart = parsedUri != null && parsedUri.path.isNotEmpty
          ? Uri.decodeComponent(parsedUri.path)
          : Uri.decodeComponent(u);
      pathPart = pathPart.replaceAll(RegExp(r'[/\\]+$'), '');
      final segs =
          pathPart.split(RegExp(r'[/\\]+')).where((s) => s.isNotEmpty).toList();
      if (segs.isNotEmpty) return segs.last;
    }
    return '';
  }

  static String _monthShort(int m) {
    const names = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return names[(m - 1).clamp(0, 11)];
  }
}

class _TrState {
  _TrState({
    required this.tools,
    required this.skills,
    required this.trModels,
    required this.stepsTs,
    required this.firstUserText,
  });

  factory _TrState.empty() => _TrState(
        tools: {},
        skills: {},
        trModels: {},
        stepsTs: {},
        firstUserText: '',
      );

  final Map<String, int> tools;
  final Map<String, int> skills;
  final Map<String, String> trModels;
  final Map<int, double> stepsTs;
  String firstUserText;

  String encode() => jsonEncode({
        'tools': tools,
        'skills': skills,
        'tr_models': trModels,
        'steps_ts': stepsTs.map((k, v) => MapEntry(k.toString(), v)),
        'first_user_text': firstUserText,
      });
}

class _TrParseResult {
  const _TrParseResult({
    required this.newOffset,
    required this.state,
    required this.events,
    required this.modelUpdates,
  });

  final int newOffset;
  final _TrState state;
  final List<TokenEvent> events;
  final List<(String, String, String?)> modelUpdates;
}
