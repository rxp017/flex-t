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

class _RoamingState {
  const _RoamingState({
    this.account,
    this.trajectoryIds = const {},
    this.appLayoutIds = const {},
  });

  final AccountInfo? account;
  final Set<String> trajectoryIds;
  final Set<String> appLayoutIds;
}

class AntigravityPlugin implements SourcePlugin {
  AntigravityPlugin({
    String? appDir,
    String? ideDir,
    String? accountsFile,
    String? appRoamingDir,
    String? ideRoamingDir,
    this.includeIde = true,
  })  : appDir = appDir ?? defaultAppDir(),
        ideDir = ideDir ?? defaultIdeDir(),
        accountsFile = accountsFile ??
            (appDir == null
                ? defaultAccountsFile()
                : p.join(appDir, '_google_accounts.json')),
        appRoamingDir = appRoamingDir ??
            (appDir == null
                ? defaultAppRoamingDir()
                : p.join(appDir, '_roaming_app')),
        ideRoamingDir = ideRoamingDir ??
            (ideDir == null
                ? defaultIdeRoamingDir()
                : p.join(ideDir, '_roaming_ide'));

  final String appDir;
  final String ideDir;
  final String accountsFile;
  final String appRoamingDir;
  final String ideRoamingDir;
  bool includeIde;

  Map<String, _SummaryMeta> _summaryCache = {};
  (int, int, int, int)? _summarySig;

  final Map<String, (((int, int, int, int), (int, int)), _RoamingState)>
      _roamingCache = {};
  ((int, int), AccountInfo?)? _cliAccCache;

  static final RegExp _emailRe = RegExp(
    r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}',
  );
  static final RegExp _strictEmailRe = RegExp(
    r'^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$',
  );
  static final RegExp _uuidRe = RegExp(
    r'[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}',
    caseSensitive: false,
  );
  static final RegExp _b64ChunkRe = RegExp(r'[A-Za-z0-9+/]{24,}={0,2}');

  static String _home() =>
      Platform.environment['USERPROFILE'] ??
      Platform.environment['HOME'] ??
      Directory.current.path;

  static String _appData() {
    if (Platform.isWindows) {
      return Platform.environment['APPDATA'] ??
          p.join(_home(), 'AppData', 'Roaming');
    }
    if (Platform.isMacOS) {
      return p.join(_home(), 'Library', 'Application Support');
    }
    return Platform.environment['XDG_CONFIG_HOME'] ??
        p.join(_home(), '.config');
  }

  static String defaultAppDir() => p.join(_home(), '.gemini', 'antigravity');
  static String defaultIdeDir() =>
      p.join(_home(), '.gemini', 'antigravity-ide');
  static String defaultAccountsFile() =>
      p.join(_home(), '.gemini', 'google_accounts.json');
  static String defaultAppRoamingDir() => p.join(_appData(), 'Antigravity');
  static String defaultIdeRoamingDir() => p.join(_appData(), 'Antigravity IDE');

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

  AccountInfo? _makeAccount(String? rawEmail) {
    if (rawEmail == null) return null;
    final email = rawEmail.trim().toLowerCase();
    if (!_strictEmailRe.hasMatch(email)) return null;
    return AccountInfo(
      source: id,
      accountKey: 'antigravity:$email',
      label: email,
      email: email,
    );
  }

  AccountInfo? _readCliAccountsFile() {
    final file = File(accountsFile);
    if (!file.existsSync()) {
      _cliAccCache = null;
      return null;
    }
    final sig = _fileSig(accountsFile);
    final cached = _cliAccCache;
    if (cached != null && cached.$1 == sig) return cached.$2;
    AccountInfo? acc;
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is Map) {
        acc = _makeAccount(decoded['active']?.toString());
      }
    } catch (_) {}
    _cliAccCache = (sig, acc);
    return acc;
  }

  static Uint8List? _tryDecodeBase64(String raw) {
    final clean = raw.replaceAll(RegExp(r'\s+'), '');
    if (clean.length < 4) return null;
    final rem = clean.length % 4;
    final padded = rem == 0 ? clean : clean + ('=' * (4 - rem));
    try {
      return base64.decode(padded);
    } catch (_) {
      return null;
    }
  }

  String? _extractEmailFromUserStatusBase64(String raw) {
    final outer = _tryDecodeBase64(raw);
    if (outer == null) return _emailRe.firstMatch(raw)?.group(0);
    final outerStr = latin1.decode(outer, allowInvalid: true);
    final direct = _emailRe.firstMatch(outerStr)?.group(0);
    if (direct != null) return direct;
    for (final m in _b64ChunkRe.allMatches(outerStr)) {
      final inner = _tryDecodeBase64(m.group(0)!);
      if (inner == null) continue;
      final innerStr = latin1.decode(inner, allowInvalid: true);
      final hit = _emailRe.firstMatch(innerStr)?.group(0);
      if (hit != null) return hit;
    }
    return null;
  }

  _RoamingState _readRoamingState(String roamingDir) {
    final vscPath = p.join(roamingDir, 'User', 'globalStorage', 'state.vscdb');
    final storagePath = p.join(roamingDir, 'app_storage.json');
    final vscExists = File(vscPath).existsSync();
    final storageExists = File(storagePath).existsSync();
    if (!vscExists && !storageExists) return const _RoamingState();

    final vscSig = vscExists ? _dbSig(vscPath) : (0, 0, 0, 0);
    final storageSig = storageExists ? _fileSig(storagePath) : (0, 0);
    final sig = (vscSig, storageSig);
    final cached = _roamingCache[roamingDir];
    if (cached != null && cached.$1 == sig) return cached.$2;

    AccountInfo? account;
    final trajectoryIds = <String>{};
    final appLayoutIds = <String>{};

    if (vscExists) {
      try {
        withReadOnlySqlite<void>(vscPath, (db) {
          String? readKey(String key) {
            final rows = db.select(
              'SELECT value FROM ItemTable WHERE key = ? LIMIT 1',
              [key],
            );
            if (rows.isEmpty) return null;
            final val = rows.first['value'];
            if (val is Uint8List) return utf8.decode(val, allowMalformed: true);
            return val?.toString();
          }

          final userStatus = readKey('antigravityUnifiedStateSync.userStatus');
          if (userStatus != null && userStatus.isNotEmpty) {
            account = _makeAccount(_extractEmailFromUserStatusBase64(userStatus));
          }
          if (account == null) {
            final extAuth = readKey('google.google-antigravity');
            if (extAuth != null && extAuth.isNotEmpty) {
              account = _makeAccount(_emailRe.firstMatch(extAuth)?.group(0));
            }
          }
          final traj = readKey('antigravityUnifiedStateSync.trajectorySummaries');
          if (traj != null && traj.isNotEmpty) {
            final decoded = _tryDecodeBase64(traj);
            final text = decoded != null
                ? latin1.decode(decoded, allowInvalid: true)
                : traj;
            for (final m in _uuidRe.allMatches(text)) {
              trajectoryIds.add(m.group(0)!.toLowerCase());
            }
          }
        });
      } catch (_) {}
    }

    if (storageExists) {
      try {
        final raw = jsonDecode(File(storagePath).readAsStringSync());
        if (raw is Map) {
          account ??=
              _makeAccount(raw['agy.onboarding.lastLoginUsername']?.toString());
          for (final entry in raw.entries) {
            final k = entry.key.toString();
            if (k.startsWith('antigravity-multi-conversation-layout-') ||
                k.startsWith('queued-messages-card-expanded-')) {
              for (final m in _uuidRe.allMatches(k)) {
                appLayoutIds.add(m.group(0)!.toLowerCase());
              }
            } else if (k == 'aux-pane-session' || k == 'aux-pane-v2-session') {
              final v = entry.value?.toString() ?? '';
              for (final m in _uuidRe.allMatches(v)) {
                appLayoutIds.add(m.group(0)!.toLowerCase());
              }
            }
          }
        }
      } catch (_) {}
    }

    final result = _RoamingState(
      account: account,
      trajectoryIds: trajectoryIds,
      appLayoutIds: appLayoutIds,
    );
    _roamingCache[roamingDir] = (sig, result);
    return result;
  }

  @override
  Future<Map<String, AccountInfo>> currentAccountsBySlot() async {
    final appState = _readRoamingState(appRoamingDir);
    final ideState = _readRoamingState(ideRoamingDir);
    final slots = <String, AccountInfo>{};
    if (appState.account != null) {
      slots['app'] = appState.account!;
    }
    if (includeIde && ideState.account != null) {
      slots['ide'] = ideState.account!;
    }
    if (slots.isEmpty) {
      final cli = _readCliAccountsFile();
      if (cli != null) slots['default'] = cli;
    }
    return slots;
  }

  @override
  Future<AccountInfo?> currentAccount() async {
    final slots = await currentAccountsBySlot();
    return slots['app'] ?? slots['ide'] ?? slots['default'];
  }

  @override
  Future<Detection> detect() async {
    final appDbs = _listConvDbs(appDir);
    final ideDbs = _listConvDbs(ideDir);
    final appBrain = _listTranscripts(appDir);
    final ideBrain = _listTranscripts(ideDir);
    final ideDone = _listIdeDoneMarkers(ideDir);
    final ideState = _readRoamingState(ideRoamingDir);

    final rawAppIds = {...appDbs.keys, ...appBrain.keys};
    final ideIds = {
      ...ideDbs.keys,
      ...ideBrain.keys,
      ...ideDone.where(rawAppIds.contains),
      ...ideState.trajectoryIds.where(rawAppIds.contains),
    };
    final uniqueIds = {...rawAppIds, ...ideIds};
    final overlapCount = rawAppIds.intersection(ideIds).length;
    final installed = uniqueIds.isNotEmpty;
    final ideDetected = ideIds.isNotEmpty;

    final paths = <String>[
      if (Directory(appDir).existsSync()) appDir,
      if (Directory(ideDir).existsSync()) ideDir,
    ];

    final summary = !installed
        ? 'Not found'
        : ideDetected && overlapCount > 0
            ? '${uniqueIds.length} unique chats · IDE (${ideIds.length}, $overlapCount deduplicated)'
            : ideDetected
                ? '${uniqueIds.length} unique chats · IDE (${ideIds.length})'
                : '${uniqueIds.length} chats';

    return Detection(
      sourceId: id,
      displayName: displayName,
      colorHex: colorHex,
      installed: installed,
      itemCount: uniqueIds.length,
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

    final appState = _readRoamingState(appRoamingDir);
    final ideState = _readRoamingState(ideRoamingDir);
    final cliAcc = (appState.account == null && ideState.account == null)
        ? _readCliAccountsFile()
        : null;

    const localFallback = AccountInfo(
      source: 'antigravity',
      accountKey: 'antigravity:local',
      label: 'Local Antigravity',
      email: '',
    );
    final appAcc = appState.account ?? cliAcc ?? ideState.account ?? localFallback;
    final ideAcc = ideState.account ?? appAcc;

    if (appState.account != null || cliAcc != null) {
      writer.ensureAccount(
        source: id,
        accountKey: appAcc.accountKey,
        label: appAcc.label,
        email: appAcc.email,
      );
    }
    if (includeIde && ideState.account != null) {
      writer.ensureAccount(
        source: id,
        accountKey: ideAcc.accountKey,
        label: ideAcc.label,
        email: ideAcc.email,
      );
    }

    // 1. Load conversation_summaries.db if changed
    final sumPath = p.join(appDir, 'conversation_summaries.db');
    final sumChanged = _refreshSummaries(sumPath);
    if (sumChanged) changed = true;

    // 2. Always discover both App and IDE metadata so .ide_migration copies in appDir
    //    are accurately classified as IDE origin (originMask=2) even when includeIde is false.
    final appDbs = _listConvDbs(appDir);
    final appTrs = _listTranscripts(appDir);
    final rawIdeDbs = _listConvDbs(ideDir);
    final rawIdeTrs = _listTranscripts(ideDir);
    final ideDone = _listIdeDoneMarkers(ideDir);
    final ideTrajectories = ideState.trajectoryIds;
    final appLayouts = appState.appLayoutIds;

    final needsV2Migration = writer.getMeta('antigravity_attribution_v2') != '1';
    final needsOrchestratorV4 =
        writer.getMeta('antigravity_orchestrator_v4') != '1';
    final convsNeedingModelReparse = needsOrchestratorV4
        ? writer.listConvsWithUnresolvedOrOrchestratorModels(id)
        : const <String>{};

    final allCids = <String>{
      ...appDbs.keys,
      ...appTrs.keys,
      ...rawIdeDbs.keys,
      ...rawIdeTrs.keys,
    }.toList()
      ..sort();

    final totalWork = allCids.length;
    var done = 0;

    for (final cid in allCids) {
      final cidLower = cid.toLowerCase();
      final appDb = appDbs[cid];
      final appTr = appTrs[cid];
      final ideDb = rawIdeDbs[cid];
      final ideTr = rawIdeTrs[cid];

      final inIdeFiles =
          ideDb != null || ideTr != null || ideDone.contains(cid);
      final inIdeSyncOnly = !inIdeFiles &&
          ideTrajectories.contains(cidLower) &&
          !appLayouts.contains(cidLower);
      final isIdeKnown = inIdeFiles || inIdeSyncOnly;
      final inAppFiles = appDb != null || appTr != null;

      var isPureOrMigratedIde = false;
      if (isIdeKnown) {
        if (!inAppFiles || inIdeSyncOnly) {
          isPureOrMigratedIde = true;
        } else if (appTr != null) {
          // App created its own brain transcript -> genuine cross-surface conversation
          isPureOrMigratedIde = false;
        } else if (appDb != null && ideDb != null) {
          final appSize = _fileSig(appDb.path).$2;
          final ideSize = _fileSig(ideDb.path).$2;
          if (ideDone.contains(cid) && appSize == ideSize) {
            isPureOrMigratedIde = true;
          } else {
            final appCount = _quickStepCount(appDb.path);
            final ideCount = _quickStepCount(ideDb.path);
            isPureOrMigratedIde = appCount <= ideCount;
          }
        } else {
          isPureOrMigratedIde = appDb == null;
        }
      }

      final int originMask;
      if (!isIdeKnown) {
        originMask = 1;
      } else if (isPureOrMigratedIde) {
        originMask = 2;
      } else {
        originMask = 3;
      }

      final existingConv = writer.getConv(id, cid);
      final preferredAcc = originMask == 2 ? ideAcc : appAcc;
      final preserveExisting = !needsV2Migration &&
          existingConv != null &&
          existingConv.accountKey.isNotEmpty &&
          existingConv.accountKey != localFallback.accountKey;

      final convAcc = preserveExisting
          ? AccountInfo(
              source: id,
              accountKey: existingConv.accountKey,
              label: existingConv.accountKey == appAcc.accountKey
                  ? appAcc.label
                  : existingConv.accountKey == ideAcc.accountKey
                      ? ideAcc.label
                      : existingConv.accountKey,
              email: existingConv.accountKey == appAcc.accountKey
                  ? appAcc.email
                  : existingConv.accountKey == ideAcc.accountKey
                      ? ideAcc.email
                      : '',
            )
          : preferredAcc;

      // When includeIde is false, skip scanning pure/migrated IDE chats,
      // but still repair stale v0.1.0 origin_mask/account_key so _SqlFilter hides them immediately.
      if (!includeIde && originMask == 2) {
        if (needsV2Migration && existingConv != null) {
          writer.runInTransaction(() {
            writer.ensureAccount(
              source: id,
              accountKey: ideAcc.accountKey,
              label: ideAcc.label,
              email: ideAcc.email,
            );
            writer.reassignConvAccountAndOrigin(
              source: id,
              conv: cid,
              accountKey: ideAcc.accountKey,
              originMask: 2,
            );
          });
          changed = true;
        }
        done++;
        continue;
      }

      // Always stamp newly parsed steps with the currently active surface account;
      // existing historical steps keep their original account_key via upsertEventsBatchPreservingAccount.
      final stepAppAcc = originMask == 2 ? ideAcc : appAcc;
      final stepIdeAcc = ideAcc;

      final convChanged = _scanConversation(
        writer: writer,
        cid: cid,
        originMask: originMask,
        convAccount: convAcc,
        appStepAccount: stepAppAcc,
        ideStepAccount: stepIdeAcc,
        appDb: appDb,
        appTr: appTr,
        ideDb: ideDb,
        ideTr: ideTr,
        summary: _summaryCache[cid],
        summaryChanged: sumChanged,
        existingConv: existingConv,
        forceCrossSurfaceReparse: (needsV2Migration && originMask == 3) ||
            convsNeedingModelReparse.contains(cid),
        sessionGapSec: sessionGapSec,
      );
      if (convChanged) {
        changed = true;
      } else if (needsV2Migration &&
          existingConv != null &&
          (existingConv.accountKey != convAcc.accountKey ||
              existingConv.originMask != originMask)) {
        writer.runInTransaction(() {
          writer.ensureAccount(
            source: id,
            accountKey: convAcc.accountKey,
            label: convAcc.label,
            email: convAcc.email,
          );
          writer.reassignConvAccountAndOrigin(
            source: id,
            conv: cid,
            accountKey: convAcc.accountKey,
            originMask: originMask,
          );
        });
        changed = true;
      }

      done++;
      if (onProgress != null && (done % 5 == 0 || done == totalWork)) {
        onProgress(
          ScanProgressEvent(
            sourceId: id,
            done: done,
            total: totalWork,
            detail: _summaryCache[cid]?.title ??
                cid.substring(0, cid.length.clamp(0, 8)),
          ),
        );
      }
    }

    if (needsV2Migration) {
      writer.runInTransaction(() {
        writer.pruneEmptyAccounts(
          id,
          keepAccountKeys: {
            if (appState.account != null) appState.account!.accountKey,
            if (ideState.account != null) ideState.account!.accountKey,
          },
        );
        writer.setMeta('antigravity_attribution_v2', '1');
      });
      changed = true;
    }

    if (needsOrchestratorV4) {
      writer.setMeta('antigravity_orchestrator_v4', '1');
      changed = true;
    }

    if (writer.migrateCanonicalModelsAndAntigravityAccounts(
      activeAppAccountKey: appState.account?.accountKey,
    )) {
      changed = true;
    }

    return changed;
  }

  bool _scanConversation({
    required IndexWriter writer,
    required String cid,
    required int originMask,
    required AccountInfo convAccount,
    required AccountInfo appStepAccount,
    required AccountInfo ideStepAccount,
    required File? appDb,
    required File? appTr,
    required File? ideDb,
    required File? ideTr,
    required _SummaryMeta? summary,
    required bool summaryChanged,
    required ConvRecord? existingConv,
    required bool forceCrossSurfaceReparse,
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

    final appDbDirty =
        appDb != null && (forceCrossSurfaceReparse || !_matchesDbSig(appDbRec, appDbSig!));
    final appTrDirty = appTr != null && !_matchesFileSig(appTrRec, appTrSig!);
    final ideDbDirty =
        ideDb != null && (forceCrossSurfaceReparse || !_matchesDbSig(ideDbRec, ideDbSig!));
    final ideTrDirty = ideTr != null && !_matchesFileSig(ideTrRec, ideTrSig!);
    final maskNeedsUpdate =
        existingConv != null && existingConv.originMask != originMask;

    if (!appDbDirty &&
        !appTrDirty &&
        !ideDbDirty &&
        !ideTrDirty &&
        !maskNeedsUpdate &&
        !(summaryChanged && summary != null)) {
      return false;
    }

    // Track App and IDE transcripts independently so neither corrupts the other's offset
    var appTrState = _decodeTrState(appTrRec?.stateJson);
    var appTrOffset = appTrRec?.offset ?? 0;
    var ideTrState = _decodeTrState(ideTrRec?.stateJson);
    var ideTrOffset = ideTrRec?.offset ?? 0;

    final newTrEvents = <TokenEvent>[];
    final newTrModelUpdates = <(String, String, String?)>[];

    if (ideTr != null && ideTrDirty) {
      final res = _parseTranscriptIncremental(
        file: ideTr,
        cid: cid,
        accountKey: ideStepAccount.accountKey,
        prevOffset: ideTrOffset,
        state: ideTrState,
      );
      ideTrOffset = res.newOffset;
      ideTrState = res.state;
      newTrEvents.addAll(res.events);
      newTrModelUpdates.addAll(res.modelUpdates);
    }

    if (appTr != null && appTrDirty) {
      final res = _parseTranscriptIncremental(
        file: appTr,
        cid: cid,
        accountKey: appStepAccount.accountKey,
        prevOffset: appTrOffset,
        state: appTrState,
      );
      appTrOffset = res.newOffset;
      appTrState = res.state;
      newTrEvents.addAll(res.events);
      newTrModelUpdates.addAll(res.modelUpdates);
    }

    // Parse DB(s) if dirty.
    // For originMask == 2 with both ideDb and .ide_migration copy appDb, parse ideDb once
    // so identical mirrored DBs are never double-read or double-counted.
    final isMirroredIdeCopy = originMask == 2 && ideDb != null && appDb != null;

    _ParsedDb? parsedIdeDb;
    if (ideDb != null && (ideDbDirty || (isMirroredIdeCopy && appDbDirty))) {
      try {
        parsedIdeDb = _readConvDb(ideDb.path);
      } catch (_) {
        if (appDb == null || isMirroredIdeCopy) return false;
      }
    }

    _ParsedDb? parsedAppDb;
    if (!isMirroredIdeCopy && appDb != null && appDbDirty) {
      try {
        parsedAppDb = _readConvDb(appDb.path);
      } catch (_) {
        if (parsedIdeDb == null) return false;
      }
    }

    // Reconstruct DB step timestamps + events
    final dbEventsToReplace = <TokenEvent>[];
    final dbEventsToIgnore = <TokenEvent>[];
    final trModels = <String, String>{
      ...ideTrState.trModels,
      ...appTrState.trModels,
    };
    final mergedStepsTs = <int, double>{
      ...ideTrState.stepsTs,
      ...appTrState.stepsTs,
    };

    // Preserve DB timestamps from cached DB state if DB wasn't re-parsed
    if (parsedAppDb == null && appDbRec != null) {
      mergedStepsTs.addAll(_decodeDbTsState(appDbRec.stateJson));
    }
    if (parsedIdeDb == null && ideDbRec != null) {
      mergedStepsTs.addAll(_decodeDbTsState(ideDbRec.stateJson));
    }

    void collectDbEvents(
      _ParsedDb parsed, {
      required String accountKey,
      required bool ignoreIfExists,
    }) {
      mergedStepsTs.addAll(parsed.stepsTs);
      final target = ignoreIfExists ? dbEventsToIgnore : dbEventsToReplace;
      final sortedEntries = parsed.usage.entries.toList()
        ..sort((a, b) => a.key.compareTo(b.key));

      String? lastConcreteFamily;
      String? lastConcreteEffort;

      for (final entry in sortedEntries) {
        final stepIdx = entry.key;
        final u = entry.value;
        final ts = u.ts ?? mergedStepsTs[stepIdx] ?? 0.0;
        final rawGen = parsed.genLookup[(u.input, u.output, u.cacheRead)];
        final trModel = trModels[stepIdx.toString()];

        final genUsable =
            rawGen != null && !ModelNameParser.isUnresolvedOrOrchestrator(rawGen);
        final trUsable =
            trModel != null && !ModelNameParser.isUnresolvedOrOrchestrator(trModel);

        String family;
        String? effort;
        if (genUsable) {
          final (f, e) = ModelNameParser.parse(rawGen);
          family = f;
          effort = e;
          if (effort == null && trUsable) {
            final (_, te) = ModelNameParser.parse(trModel);
            effort = te;
          }
        } else if (trUsable) {
          final (f, e) = ModelNameParser.parse(trModel);
          family = f;
          effort = e;
        } else if (lastConcreteFamily != null) {
          family = lastConcreteFamily;
          effort = lastConcreteEffort;
        } else {
          family = 'Other / system';
          effort = null;
        }

        if (family != 'Other / system') {
          lastConcreteFamily = family;
          lastConcreteEffort = effort;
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

    if (originMask == 2) {
      final dbData = parsedIdeDb ?? parsedAppDb;
      if (dbData != null) {
        collectDbEvents(
          dbData,
          accountKey: ideStepAccount.accountKey,
          ignoreIfExists: false,
        );
      }
    } else if (originMask == 3 && ideDb != null) {
      // Cross-surface chat: IDE steps carry ideStepAccount (authoritative for shared steps);
      // App-only steps carry appStepAccount via INSERT OR IGNORE so repeating steps count ONCE.
      if (parsedIdeDb != null) {
        collectDbEvents(
          parsedIdeDb,
          accountKey: ideStepAccount.accountKey,
          ignoreIfExists: false,
        );
      }
      if (parsedAppDb != null) {
        collectDbEvents(
          parsedAppDb,
          accountKey: appStepAccount.accountKey,
          ignoreIfExists: true,
        );
      }
    } else {
      if (parsedAppDb != null) {
        collectDbEvents(
          parsedAppDb,
          accountKey: appStepAccount.accountKey,
          ignoreIfExists: false,
        );
      }
      if (parsedIdeDb != null) {
        collectDbEvents(
          parsedIdeDb,
          accountKey: ideStepAccount.accountKey,
          ignoreIfExists: appDb != null,
        );
      }
    }

    // Resolve fallback ts for any event with ts == 0
    final allTs = mergedStepsTs.values.where((t) => t > 0).toList()..sort();
    final fallbackTs = allTs.isNotEmpty ? allTs.last : 0.0;
    final firstTs =
        allTs.isNotEmpty ? allTs.first : (existingConv?.firstTs ?? 0.0);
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

    final firstUserText = appTrState.firstUserText.isNotEmpty
        ? appTrState.firstUserText
        : ideTrState.firstUserText;

    // Merge tool/skill counts without double-counting overlapping transcripts
    final overlappingTr = appTrState.stepsTs.keys.any(ideTrState.stepsTs.containsKey);
    final mergedTools = <String, int>{};
    final mergedSkills = <String, int>{};
    if (overlappingTr && appTrState.tools.isNotEmpty) {
      mergedTools.addAll(appTrState.tools);
      mergedSkills.addAll(appTrState.skills);
    } else {
      mergedTools.addAll(ideTrState.tools);
      appTrState.tools.forEach((k, v) {
        mergedTools[k] = (mergedTools[k] ?? 0) + v;
      });
      mergedSkills.addAll(ideTrState.skills);
      appTrState.skills.forEach((k, v) {
        mergedSkills[k] = (mergedSkills[k] ?? 0) + v;
      });
    }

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
    } else if (firstUserText.isNotEmpty) {
      title = firstUserText;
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
        accountKey: convAccount.accountKey,
        label: convAccount.label,
        email: convAccount.email,
        activeTs: lastTs > 0 ? lastTs : null,
      );
      if (ideStepAccount.accountKey != convAccount.accountKey) {
        writer.ensureAccount(
          source: id,
          accountKey: ideStepAccount.accountKey,
          label: ideStepAccount.label,
          email: ideStepAccount.email,
          activeTs: lastTs > 0 ? lastTs : null,
        );
      }
      if (appStepAccount.accountKey != convAccount.accountKey) {
        writer.ensureAccount(
          source: id,
          accountKey: appStepAccount.accountKey,
          label: appStepAccount.label,
          email: appStepAccount.email,
          activeTs: lastTs > 0 ? lastTs : null,
        );
      }

      // DB steps first (preserving historical step accounts while crediting new steps to active account),
      // then transcript-only steps via INSERT OR IGNORE.
      writer.upsertEventsBatchPreservingAccount(finalDbReplace);
      writer.upsertEventsBatch(finalDbIgnore, ignoreIfExists: true);
      writer.upsertEventsBatch(finalTrEvents, ignoreIfExists: true);

      for (final (stepStr, model, effort) in newTrModelUpdates) {
        writer.updateEventModelIfUnknown(id, cid, stepStr, model, effort);
      }

      final hasNewActivity =
          existingConv != null && lastTs > existingConv.lastTs + 0.5;
      final activeConvAccountKey = hasNewActivity
          ? (originMask == 2
              ? ideStepAccount.accountKey
              : appStepAccount.accountKey)
          : convAccount.accountKey;

      writer.upsertConv(
        ConvRecord(
          source: id,
          conv: cid,
          title: title,
          workspace: workspace,
          parentId: parentId,
          agentName: agentName,
          accountKey: activeConvAccountKey,
          originMask: originMask,
          firstTs: firstTs,
          lastTs: lastTs,
        ),
        mergeOriginMask: false,
        updateAccountKey: hasNewActivity,
      );

      if (allTs.isNotEmpty) {
        writer.replaceConvSessions(id, cid, sessions);
      }

      if (mergedTools.isNotEmpty || mergedSkills.isNotEmpty) {
        writer.replaceToolCounts(id, cid, mergedTools, mergedSkills);
      }

      if (appDb != null && appDbDirty) {
        final tsForRec = parsedAppDb?.stepsTs ?? parsedIdeDb?.stepsTs ?? const <int, double>{};
        writer.upsertFile(
          FileRecord(
            path: appDb.path,
            source: id,
            mtime: appDbSig!.$1,
            size: appDbSig.$2,
            walMtime: appDbSig.$3,
            walSize: appDbSig.$4,
            offset: 0,
            stateJson: _encodeDbTsState(tsForRec),
          ),
        );
      }
      if (ideDb != null && (ideDbDirty || (isMirroredIdeCopy && appDbDirty)) && parsedIdeDb != null) {
        writer.upsertFile(
          FileRecord(
            path: ideDb.path,
            source: id,
            mtime: ideDbSig!.$1,
            size: ideDbSig.$2,
            walMtime: ideDbSig.$3,
            walSize: ideDbSig.$4,
            offset: 0,
            stateJson: _encodeDbTsState(parsedIdeDb.stepsTs),
          ),
        );
      }
      if (appTr != null && appTrDirty) {
        writer.upsertFile(
          FileRecord(
            path: appTr.path,
            source: id,
            mtime: appTrSig.$1,
            size: appTrSig.$2,
            offset: appTrOffset,
            stateJson: appTrState.encode(),
          ),
        );
      }
      if (ideTr != null && ideTrDirty) {
        writer.upsertFile(
          FileRecord(
            path: ideTr.path,
            source: id,
            mtime: ideTrSig.$1,
            size: ideTrSig.$2,
            offset: ideTrOffset,
            stateJson: ideTrState.encode(),
          ),
        );
      }
    });

    return true;
  }

  static int _quickStepCount(String dbPath) {
    try {
      return withReadOnlySqlite<int>(dbPath, (db) {
        final rows = db.select('SELECT COUNT(*) AS c FROM steps');
        return rows.isEmpty ? 0 : ((rows.first['c'] as num?)?.toInt() ?? 0);
      });
    } catch (_) {
      return 0;
    }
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
          final dispUsable = display != null &&
              !ModelNameParser.isUnresolvedOrOrchestrator(display);
          final idUsable = modelId != null &&
              !ModelNameParser.isUnresolvedOrOrchestrator(modelId);
          String? label;
          if (dispUsable) {
            label = display;
            if (idUsable) {
              final (_, effD) = ModelNameParser.parse(display);
              final (_, effM) = ModelNameParser.parse(modelId);
              if (effD == null && effM != null) {
                label = '$display ($effM)';
              }
            }
          } else if (idUsable) {
            label = modelId;
          } else {
            label = display ?? modelId;
          }
          if (label != null && label.isNotEmpty) {
            final existing = genLookup[key];
            final existingUsable = existing != null &&
                !ModelNameParser.isUnresolvedOrOrchestrator(existing);
            final thisUsable =
                !ModelNameParser.isUnresolvedOrOrchestrator(label);
            if (!genLookup.containsKey(key) ||
                (!existingUsable && thisUsable) ||
                (dispUsable && label.contains('('))) {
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

  static Set<String> _listIdeDoneMarkers(String ideRoot) {
    final out = <String>{};
    final d = Directory(p.join(ideRoot, 'conversations'));
    if (!d.existsSync()) return out;
    try {
      for (final entity in d.listSync(followLinks: false)) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        if (name.startsWith('.') && name.endsWith('.done') && name.length > 6) {
          out.add(name.substring(1, name.length - 5));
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
        final logsDir = p.join(entity.path, '.system_generated', 'logs');
        final fullTp = File(p.join(logsDir, 'transcript_full.jsonl'));
        if (fullTp.existsSync()) {
          out[p.basename(entity.path)] = fullTp;
        } else {
          final subTp = File(p.join(logsDir, 'transcript.jsonl'));
          if (subTp.existsSync()) {
            out[p.basename(entity.path)] = subTp;
          }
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
