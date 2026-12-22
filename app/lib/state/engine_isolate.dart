import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flex_core/flex_core.dart';

import 'settings_store.dart';

/// Host-side client communicating with the long-lived FlexEngine background isolate.
class EngineIsolateClient {
  EngineIsolateClient._(
    this._isolate,
    this._sendPort,
    this._receivePort,
    this._eventsController,
  );

  final Isolate _isolate;
  final SendPort _sendPort;
  final ReceivePort _receivePort;
  final StreamController<Map<String, dynamic>> _eventsController;
  final Map<int, Completer<Map<String, dynamic>>> _pending = {};
  int _nextReqId = 1;
  bool _disposed = false;

  Stream<Map<String, dynamic>> get events => _eventsController.stream;

  static Future<EngineIsolateClient> start({
    required AppSettingsData initialSettings,
    String? dbPath,
  }) async {
    final receivePort = ReceivePort();
    final eventsController = StreamController<Map<String, dynamic>>.broadcast();
    final readyCompleter = Completer<SendPort>();

    final isolate = await Isolate.spawn(
      _engineIsolateEntry,
      {
        'replyPort': receivePort.sendPort,
        'settings': initialSettings.toJson(),
        'dbPath': dbPath,
      },
      debugName: 'flex-t-engine',
    );

    late EngineIsolateClient client;
    receivePort.listen((msg) {
      if (msg is SendPort) {
        if (!readyCompleter.isCompleted) {
          readyCompleter.complete(msg);
        }
        return;
      }
      if (msg is Map) {
        final map = Map<String, dynamic>.from(msg);
        final reqId = map['req_id'];
        if (reqId is int && client._pending.containsKey(reqId)) {
          final completer = client._pending.remove(reqId)!;
          if (!completer.isCompleted) {
            completer.complete(map);
          }
          return;
        }
        if (!eventsController.isClosed) {
          eventsController.add(map);
        }
      }
    });

    final sendPort = await readyCompleter.future;
    client = EngineIsolateClient._(
      isolate,
      sendPort,
      receivePort,
      eventsController,
    );
    return client;
  }

  Future<Map<String, dynamic>> _request(
    String cmd, [
    Map<String, dynamic>? payload,
  ]) {
    if (_disposed) {
      return Future.error(StateError('Engine isolate is disposed'));
    }
    final id = _nextReqId++;
    final completer = Completer<Map<String, dynamic>>();
    _pending[id] = completer;
    _sendPort.send({
      'req_id': id,
      'cmd': cmd,
      ...?payload,
    });
    return completer.future;
  }

  Future<List<Detection>> detect() async {
    final res = await _request('detect');
    final raw = (res['detections'] as List?) ?? const [];
    return raw.whereType<Map>().map((m) {
      final d = Map<String, dynamic>.from(m);
      return Detection(
        sourceId: (d['source_id'] ?? '').toString(),
        displayName: (d['display_name'] ?? '').toString(),
        colorHex: (d['color_hex'] ?? '#4F8BFF').toString(),
        installed: d['installed'] == true,
        itemCount: (d['item_count'] as num?)?.toInt() ?? 0,
        summary: (d['summary'] ?? '').toString(),
        paths: ((d['paths'] as List?) ?? const []).map((e) => e.toString()).toList(),
        hasIdeVariant: d['has_ide_variant'] == true,
        ideDetected: d['ide_detected'] == true,
        ideItemCount: (d['ide_item_count'] as num?)?.toInt() ?? 0,
      );
    }).toList();
  }

  Future<void> triggerScan({bool markInitialDone = true}) async {
    await _request('scan', {'mark_initial_done': markInitialDone});
  }

  Future<void> startWatching() async {
    await _request('startWatching');
  }

  Future<void> setSettings(AppSettingsData settings) async {
    await _request('setSettings', {'settings': settings.toJson()});
  }

  Future<void> answerPrompt(
    String source,
    String accountKey, {
    required bool include,
  }) async {
    await _request('answerPrompt', {
      'source': source,
      'account_key': accountKey,
      'include': include,
    });
  }

  Future<void> setAccountIncluded(
    String source,
    String accountKey, {
    required bool included,
  }) async {
    await _request('setAccountIncluded', {
      'source': source,
      'account_key': accountKey,
      'included': included,
    });
  }

  Future<void> renameAccount(
    String source,
    String accountKey,
    String label,
  ) async {
    await _request('renameAccount', {
      'source': source,
      'account_key': accountKey,
      'label': label,
    });
  }

  Future<void> rebuildSnapshot() async {
    await _request('rebuildSnapshot');
  }

  Future<ChatDetail?> chatDetail(String source, String convId) async {
    final res = await _request('chatDetail', {
      'source': source,
      'conv_id': convId,
    });
    final raw = res['detail'];
    if (raw is! Map) return null;
    final m = Map<String, dynamic>.from(raw);
    final chat = ChatSummary.fromJson(
      Map<String, dynamic>.from(m['chat'] as Map),
    );
    final events = ((m['events'] as List?) ?? const []).whereType<Map>().map((e) {
      return ChatEventPoint(
        ts: (e['ts'] as num?)?.toDouble() ?? 0,
        tokens: (e['tokens'] as num?)?.toInt() ?? 0,
        tokensNoCache: (e['tokens_nocache'] as num?)?.toInt() ?? 0,
        model: (e['model'] ?? '').toString(),
      );
    }).toList();
    final models = ((m['models'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => ModelStat.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    return ChatDetail(chat: chat, events: events, models: models);
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    try {
      _sendPort.send({'cmd': 'shutdown'});
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 120));
    _isolate.kill(priority: Isolate.immediate);
    _receivePort.close();
    await _eventsController.close();
  }
}

/// Entrypoint running inside the background isolate (owns FlexIndexDb & sqlite3).
Future<void> _engineIsolateEntry(Map<String, dynamic> initMsg) async {
  final replyPort = initMsg['replyPort'] as SendPort;
  final cmdPort = ReceivePort();
  replyPort.send(cmdPort.sendPort);

  final initSettings = AppSettingsData.fromJson(
    Map<String, dynamic>.from(initMsg['settings'] as Map),
  );
  final dbPath = initMsg['dbPath'] as String?;

  final engine = FlexEngine.defaultDesktop(
    dbPath: dbPath,
    settings: initSettings.toFlexSettings(),
  );

  final watchers = <StreamSubscription<FileSystemEvent>>[];
  Timer? debounceTimer;
  Timer? pollTimer;
  var scanning = false;
  var scanQueued = false;

  void emitSnapshot(Snapshot snap, {List<AccountPrompt> prompts = const []}) {
    replyPort.send({
      'type': 'snapshot',
      'snapshot': snap.toJson(),
      'prompts': prompts.map((p) => p.toJson()).toList(),
    });
  }

  Future<void> runScan({
    bool emitProgress = false,
    bool markInitialDone = true,
  }) async {
    if (scanning) {
      scanQueued = true;
      return;
    }
    scanning = true;
    Timer? periodicSnap;
    if (emitProgress) {
      // Refresh dashboard every 2 seconds while first index runs
      periodicSnap = Timer.periodic(const Duration(seconds: 2), (_) {
        try {
          emitSnapshot(engine.buildSnapshot());
        } catch (_) {}
      });
    }
    try {
      final res = await engine.scanAll(
        markInitialDone: markInitialDone,
        onProgress: emitProgress
            ? (ev) {
                replyPort.send({
                  'type': 'progress',
                  'source_id': ev.sourceId,
                  'done': ev.done,
                  'total': ev.total,
                  'detail': ev.detail,
                });
              }
            : null,
      );
      emitSnapshot(res.snapshot, prompts: res.prompts);
      if (emitProgress) {
        replyPort.send({
          'type': 'scan_complete',
          'elapsed_ms': res.elapsedMs,
        });
      }
    } catch (e) {
      replyPort.send({'type': 'error', 'message': e.toString()});
    } finally {
      periodicSnap?.cancel();
      scanning = false;
      if (scanQueued) {
        scanQueued = false;
        unawaited(runScan(emitProgress: false, markInitialDone: true));
      }
    }
  }

  void scheduleDebouncedScan() {
    debounceTimer?.cancel();
    debounceTimer = Timer(const Duration(milliseconds: 1500), () {
      unawaited(runScan(emitProgress: false, markInitialDone: true));
    });
  }

  void setupWatchers() {
    for (final sub in watchers) {
      unawaited(sub.cancel());
    }
    watchers.clear();
    for (final dirPath in engine.allWatchPaths()) {
      final dir = Directory(dirPath);
      if (!dir.existsSync()) continue;
      try {
        final sub = dir.watch(recursive: true).listen(
              (_) => scheduleDebouncedScan(),
              onError: (_) {},
            );
        watchers.add(sub);
      } catch (_) {}
    }
    pollTimer?.cancel();
    pollTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      unawaited(runScan(emitProgress: false, markInitialDone: true));
    });
  }

  await for (final raw in cmdPort) {
    if (raw is! Map) continue;
    final msg = Map<String, dynamic>.from(raw);
    final cmd = msg['cmd'] as String?;
    final reqId = msg['req_id'] as int?;

    void ack([Map<String, dynamic>? body]) {
      if (reqId != null) {
        replyPort.send({'req_id': reqId, 'ok': true, ...?body});
      }
    }

    try {
      switch (cmd) {
        case 'detect':
          final dets = await engine.detectAll();
          ack({
            'detections': dets
                .map(
                  (d) => {
                    'source_id': d.sourceId,
                    'display_name': d.displayName,
                    'color_hex': d.colorHex,
                    'installed': d.installed,
                    'item_count': d.itemCount,
                    'summary': d.summary,
                    'paths': d.paths,
                    'has_ide_variant': d.hasIdeVariant,
                    'ide_detected': d.ideDetected,
                    'ide_item_count': d.ideItemCount,
                  },
                )
                .toList(),
          });

        case 'scan':
          final markDone = msg['mark_initial_done'] != false;
          ack();
          await runScan(emitProgress: true, markInitialDone: markDone);

        case 'startWatching':
          setupWatchers();
          ack();

        case 'setSettings':
          final next = AppSettingsData.fromJson(
            Map<String, dynamic>.from(msg['settings'] as Map),
          );
          engine.updateSettings(next.toFlexSettings());
          setupWatchers();
          emitSnapshot(engine.buildSnapshot());
          ack();

        case 'answerPrompt':
          engine.answerAccountPrompt(
            msg['source'] as String,
            msg['account_key'] as String,
            include: msg['include'] == true,
          );
          emitSnapshot(engine.buildSnapshot());
          ack();

        case 'setAccountIncluded':
          engine.setAccountIncluded(
            msg['source'] as String,
            msg['account_key'] as String,
            included: msg['included'] == true,
          );
          emitSnapshot(engine.buildSnapshot());
          ack();

        case 'renameAccount':
          engine.renameAccount(
            msg['source'] as String,
            msg['account_key'] as String,
            msg['label'] as String,
          );
          emitSnapshot(engine.buildSnapshot());
          ack();

        case 'rebuildSnapshot':
          emitSnapshot(engine.buildSnapshot());
          ack();

        case 'chatDetail':
          final detail = engine.chatDetail(
            msg['source'] as String,
            msg['conv_id'] as String,
          );
          if (detail == null) {
            ack({'detail': null});
          } else {
            ack({
              'detail': {
                'chat': detail.chat.toJson(),
                'events': detail.events
                    .map(
                      (e) => {
                        'ts': e.ts,
                        'tokens': e.tokens,
                        'tokens_nocache': e.tokensNoCache,
                        'model': e.model,
                      },
                    )
                    .toList(),
                'models': detail.models.map((m) => m.toJson()).toList(),
              },
            });
          }

        case 'shutdown':
          debounceTimer?.cancel();
          pollTimer?.cancel();
          for (final sub in watchers) {
            await sub.cancel();
          }
          engine.close();
          cmdPort.close();
          return;
      }
    } catch (e) {
      if (reqId != null) {
        replyPort.send({'req_id': reqId, 'ok': false, 'error': e.toString()});
      }
    }
  }
}
