import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flex_core/flex_core.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../state/app_controller.dart';
import 'lan_server.dart';
import 'sync_config.dart';
import 'sync_store.dart';

/// Desktop sync coordinator owning pairing identity, local Wi-Fi server, and E2E encrypted relay pushes.
class SyncService extends ChangeNotifier {
  SyncService({
    SyncStore? store,
    http.Client? httpClient,
    int initialLanPort = kLanPort,
  })  : _store = store ?? SyncStore(),
        _http = httpClient ?? http.Client(),
        _initialLanPort = initialLanPort,
        _fixtureMode = false;

  /// Deterministic constructor for PhoneScreen golden & widget tests (never opens sockets or network).
  factory SyncService.forFixture({
    required PairingConfig pairing,
    bool lanRunning = true,
    DateTime? lastPhoneFetchAt,
    DateTime? lastRelayPushAt,
    String? lastRelayError,
    bool relayEnabled = true,
    int latestEnvelopeBytes = 48210,
  }) {
    final s = SyncService._fixture();
    s._identity = SyncIdentity(
      deviceId: pairing.deviceId,
      key: pairing.key,
      relayUrl:
          pairing.relayUrl.isEmpty ? kDefaultRelayUrl : pairing.relayUrl,
      relayEnabled: relayEnabled,
      createdAt: 1797900000,
    );
    s._fixtureLanRunning = lanRunning;
    s._actualLanPort = pairing.port;
    s._lanIps = List<String>.from(pairing.lanIps);
    s._pcName = pairing.pcName.isEmpty ? 'STUDIO-PC' : pairing.pcName;
    s._lastPhoneFetchAt = lastPhoneFetchAt;
    s._lastRelayPushAt = lastRelayPushAt;
    s._lastRelayError = lastRelayError;
    s._latestEnvelopeBytes = latestEnvelopeBytes;
    return s;
  }

  SyncService._fixture()
      : _store = null,
        _http = null,
        _initialLanPort = kLanPort,
        _fixtureMode = true;

  final SyncStore? _store;
  final http.Client? _http;
  final int _initialLanPort;
  final bool _fixtureMode;

  AppController? _controller;
  LanServer? _lanServer;
  SyncIdentity? _identity;
  String? _channel;
  String? _writeToken;

  String _pcName = Platform.localHostname;
  bool _fixtureLanRunning = false;
  int _actualLanPort = kLanPort;
  List<String> _lanIps = const [];
  String? _latestEnvelopeJson;
  int _latestEnvelopeBytes = 0;
  double? _lastSealedGeneratedAt;
  bool _envelopeDirty = false;
  bool _didInitialPush = false;
  bool _pushing = false;
  bool _disposed = false;

  DateTime? _lastPhoneFetchAt;
  DateTime? _lastRelayPushAt;
  String? _lastRelayError;

  Timer? _debounceTimer;
  Timer? _relayCheckTimer;

  // Status getters
  bool get lanRunning =>
      _fixtureMode ? _fixtureLanRunning : (_lanServer?.isRunning ?? false);
  int get lanPort => _lanServer?.actualPort ?? _actualLanPort;
  List<String> get lanIps => List.unmodifiable(_lanIps);
  DateTime? get lastPhoneFetchAt => _lastPhoneFetchAt;
  DateTime? get lastRelayPushAt => _lastRelayPushAt;
  String? get lastRelayError => _lastRelayError;
  bool get isPushing => _pushing;
  bool get relayEnabled => _identity?.relayEnabled ?? true;
  String get relayUrl => _identity?.relayUrl ?? kDefaultRelayUrl;
  int get latestEnvelopeBytes => _latestEnvelopeBytes;
  String? get latestEnvelopeJson => _latestEnvelopeJson;
  String get pcName => _pcName;

  String get pairingUri {
    final id = _identity;
    if (id == null) return '';
    return PairingConfig(
      deviceId: id.deviceId,
      key: id.key,
      lanIps: _lanIps,
      port: lanPort,
      relayUrl: id.relayEnabled ? id.relayUrl : '',
      pcName: _pcName,
    ).toUriString();
  }

  /// Starts the LAN server, loads identity, and attaches to [controller] snapshot updates.
  Future<void> attach(AppController controller) async {
    if (_fixtureMode || _disposed) return;
    _controller = controller;
    _pcName = Platform.localHostname;

    final id = await _store!.load();
    _identity = id;
    await _deriveTokens(id);
    _lanIps = await LanServer.lanIPv4s();

    try {
      _lanServer = await LanServer.start(
        port: _initialLanPort,
        onServed: _onPhoneFetched,
      );
      _actualLanPort = _lanServer!.actualPort;
      if (_channel != null) {
        _lanServer!.setChannel(_channel!);
      }
    } catch (e) {
      debugPrint('[FlexT Sync] Failed to start LAN server: $e');
    }

    controller.addListener(_onControllerChanged);
    _relayCheckTimer?.cancel();
    _relayCheckTimer = Timer.periodic(
      const Duration(seconds: 60),
      (_) => _maybeScheduledPush(),
    );

    _notify();

    // Seal immediately if a snapshot is already loaded
    if (controller.snapshot != null) {
      _scheduleSeal(controller.snapshot!);
    }
  }

  Future<void> _deriveTokens(SyncIdentity id) async {
    _channel = await CryptoEnvelope.deriveChannel(id.key, id.deviceId);
    _writeToken = await CryptoEnvelope.deriveWriteToken(id.key);
  }

  void _onPhoneFetched() {
    _lastPhoneFetchAt = DateTime.now();
    _notify();
  }

  void _onControllerChanged() {
    final snap = _controller?.snapshot;
    if (snap == null) return;
    if (_lastSealedGeneratedAt != null &&
        snap.generatedAt == _lastSealedGeneratedAt) {
      return;
    }
    _scheduleSeal(snap);
  }

  void _scheduleSeal(Snapshot snap) {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(seconds: 3), () {
      unawaited(_sealSnapshot(snap));
    });
  }

  /// Builds the sync payload, seals with AES-256-GCM, and trims chats to 100 if > 900 KB.
  static Future<String> buildSealedEnvelope({
    required Snapshot snapshot,
    required SyncIdentity identity,
    required List<String> lanIps,
    required int port,
    String? pcName,
  }) async {
    final snapMap = snapshot.toJson();
    final payload = <String, dynamic>{
      'kind': 'flext.snapshot',
      'v': 1,
      'pc': pcName ?? Platform.localHostname,
      'lan_ips': lanIps,
      'port': port,
      'snapshot': snapMap,
    };

    var envelope = await CryptoEnvelope.sealJson(payload, identity.key);
    var encoded = jsonEncode(envelope);
    var byteLen = utf8.encode(encoded).length;

    if (byteLen > kMaxEnvelopeSoftBytes) {
      final rawViews = snapMap['views'];
      if (rawViews is Map) {
        for (final entry in rawViews.entries) {
          final v = entry.value;
          if (v is Map && v['chats'] is List) {
            final list = v['chats'] as List;
            if (list.length > 100) {
              v['chats'] = list.take(100).toList();
            }
          }
        }
      }
      envelope = await CryptoEnvelope.sealJson(payload, identity.key);
      encoded = jsonEncode(envelope);
    }
    return encoded;
  }

  Future<void> _sealSnapshot(Snapshot snap) async {
    final id = _identity;
    if (id == null || _disposed) return;

    final freshIps = await LanServer.lanIPv4s();
    if (freshIps.isNotEmpty) {
      _lanIps = freshIps;
    }

    try {
      final encoded = await buildSealedEnvelope(
        snapshot: snap,
        identity: id,
        lanIps: _lanIps,
        port: lanPort,
        pcName: _pcName,
      );
      final bytes = utf8.encode(encoded).length;
      _latestEnvelopeJson = encoded;
      _latestEnvelopeBytes = bytes;
      _lastSealedGeneratedAt = snap.generatedAt;
      _envelopeDirty = true;

      if (_channel != null) {
        _lanServer?.updateEnvelope(channel: _channel!, envelopeJson: encoded);
      }

      debugPrint('[FlexT Sync] Sealed snapshot envelope: $bytes bytes');
      _notify();

      if (!_didInitialPush && id.relayEnabled) {
        _didInitialPush = true;
        unawaited(_pushToRelay());
      }
    } catch (e) {
      debugPrint('[FlexT Sync] Failed to seal snapshot: $e');
    }
  }

  void _maybeScheduledPush() {
    final id = _identity;
    if (id == null || !id.relayEnabled || !_envelopeDirty) return;
    if (_latestEnvelopeJson == null || _pushing) return;
    final last = _lastRelayPushAt;
    if (last == null ||
        DateTime.now().difference(last) >= const Duration(minutes: 5)) {
      unawaited(_pushToRelay());
    }
  }

  Future<void> _pushToRelay({
    Duration timeout = const Duration(seconds: 12),
  }) async {
    if (_fixtureMode || _disposed || _pushing) return;
    final id = _identity;
    final body = _latestEnvelopeJson;
    final ch = _channel;
    final tok = _writeToken;
    if (id == null || !id.relayEnabled || body == null || ch == null || tok == null) {
      return;
    }

    final base = _normalizeRelayBase(id.relayUrl);
    if (base.isEmpty) return;

    _pushing = true;
    _notify();
    try {
      final uri = Uri.parse('$base/v1/s/$ch');
      final resp = await _http!
          .put(
            uri,
            headers: {
              'Content-Type': 'application/json; charset=utf-8',
              'X-Write-Token': tok,
            },
            body: body,
          )
          .timeout(timeout);
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        _lastRelayPushAt = DateTime.now();
        _lastRelayError = null;
        _envelopeDirty = false;
      } else {
        _lastRelayError = 'Relay error (HTTP ${resp.statusCode})';
      }
    } catch (e) {
      _lastRelayError = 'Relay unreachable';
      debugPrint('[FlexT Sync] Relay push failed: $e');
    } finally {
      _pushing = false;
      _notify();
    }
  }

  Future<void> syncNow() async {
    if (_fixtureMode) {
      _lastRelayPushAt = DateTime.now();
      _lastRelayError = null;
      _notify();
      return;
    }
    final freshIps = await LanServer.lanIPv4s();
    if (freshIps.isNotEmpty) {
      _lanIps = freshIps;
    }
    final snap = _controller?.snapshot;
    if (snap != null &&
        (_latestEnvelopeJson == null ||
            _lastSealedGeneratedAt != snap.generatedAt)) {
      await _sealSnapshot(snap);
    }
    await _pushToRelay();
  }

  /// Best-effort push before app exit with a 3-second cap.
  Future<void> pushBeforeQuit() async {
    if (_fixtureMode || _disposed) return;
    final id = _identity;
    if (id == null || !id.relayEnabled || !_envelopeDirty) return;
    try {
      await _pushToRelay(timeout: const Duration(seconds: 3));
    } catch (_) {}
  }

  Future<void> setRelayEnabled(bool enabled) async {
    final id = _identity;
    if (id == null) return;
    final updated = id.copyWith(relayEnabled: enabled);
    _identity = updated;
    if (!enabled) {
      _lastRelayError = null;
    }
    _notify();
    if (_fixtureMode) return;
    await _store!.save(updated);
    if (enabled && _latestEnvelopeJson != null) {
      unawaited(_pushToRelay());
    }
  }

  Future<void> setRelayUrl(String rawUrl) async {
    final id = _identity;
    if (id == null) return;
    final clean = _normalizeRelayBase(rawUrl);
    final effective = clean.isEmpty ? kDefaultRelayUrl : clean;
    final updated = id.copyWith(relayUrl: effective);
    _identity = updated;
    _lastRelayError = null;
    _notify();
    if (_fixtureMode) return;
    await _store!.save(updated);
  }

  Future<void> resetPairing() async {
    if (_fixtureMode) return;
    final oldId = _identity;
    final oldChannel = _channel;
    final oldToken = _writeToken;

    // Best-effort delete of the old relay channel
    if (oldId != null && oldChannel != null && oldToken != null) {
      final base = _normalizeRelayBase(oldId.relayUrl);
      if (base.isNotEmpty) {
        try {
          await _http!
              .delete(
                Uri.parse('$base/v1/s/$oldChannel'),
                headers: {'X-Write-Token': oldToken},
              )
              .timeout(const Duration(seconds: 5));
        } catch (_) {}
      }
    }

    final fresh = await _store!.regenerate(
      relayUrl: oldId?.relayUrl,
      relayEnabled: oldId?.relayEnabled,
    );
    _identity = fresh;
    await _deriveTokens(fresh);
    _latestEnvelopeJson = null;
    _latestEnvelopeBytes = 0;
    _lastSealedGeneratedAt = null;
    _lastPhoneFetchAt = null;
    _lastRelayPushAt = null;
    _lastRelayError = null;
    _envelopeDirty = false;
    _didInitialPush = false;

    if (_channel != null) {
      _lanServer?.clearEnvelope();
      _lanServer?.setChannel(_channel!);
    }
    _notify();

    final snap = _controller?.snapshot;
    if (snap != null) {
      await _sealSnapshot(snap);
      if (fresh.relayEnabled) {
        await _pushToRelay();
      }
    }
  }

  static String _normalizeRelayBase(String raw) {
    var s = raw.trim();
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _debounceTimer?.cancel();
    _relayCheckTimer?.cancel();
    _controller?.removeListener(_onControllerChanged);
    unawaited(_lanServer?.close());
    _http?.close();
    super.dispose();
  }
}
