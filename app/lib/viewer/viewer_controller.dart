import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flex_core/flex_core.dart';
import 'package:flutter/foundation.dart';

import '../state/app_controller.dart';
import '../state/settings_store.dart';
import 'viewer_store.dart';

enum ViewerState { unpaired, loading, ready, error }

/// Companion mobile/viewer controller: handles pairing, LAN-first -> relay fallback
/// encrypted snapshot fetching, local caching, and offline degradation.
class ViewerController extends ChangeNotifier {
  ViewerController({
    required ViewerStore store,
    required this.dashboardController,
    bool autoInit = true,
  })  : _store = store,
        _fixtureMode = false {
    if (autoInit) {
      unawaited(initialize());
    }
  }

  /// Deterministic constructor for mobile golden & widget tests.
  factory ViewerController.forFixture({
    required AppController dashboardController,
    ViewerState state = ViewerState.ready,
    PairingConfig? pairing,
    DateTime? fetchedAt,
    String via = 'wifi',
    bool offline = false,
    String? errorMessage,
    String pcName = 'STUDIO-PC',
  }) {
    final c = ViewerController._fixture(dashboardController);
    c._state = state;
    c._pairing = pairing;
    c._fetchedAt = fetchedAt;
    c._via = via;
    c._isOffline = offline;
    c._errorMessage = errorMessage;
    c._pcName = pcName;
    return c;
  }

  ViewerController._fixture(this.dashboardController)
      : _store = null,
        _fixtureMode = true;

  final ViewerStore? _store;
  final AppController dashboardController;
  final bool _fixtureMode;

  ViewerState _state = ViewerState.unpaired;
  PairingConfig? _pairing;
  Map<String, dynamic>? _cachedPayload;
  DateTime? _fetchedAt;
  String _via = '';
  String _pcName = '';
  bool _isRefreshing = false;
  bool _isOffline = false;
  String? _errorMessage;
  bool _disposed = false;
  Timer? _pollTimer;

  // Getters
  ViewerState get state => _state;
  PairingConfig? get pairing => _pairing;
  DateTime? get fetchedAt => _fetchedAt;
  String get via => _via;
  String get pcName => _pcName.isNotEmpty ? _pcName : (_pairing?.pcName ?? 'your PC');
  bool get isRefreshing => _isRefreshing;
  bool get isOffline => _isOffline;
  String? get errorMessage => _errorMessage;

  static Future<ViewerController> createDefault({
    Directory? directoryOverride,
  }) async {
    final store = ViewerStore(directoryOverride: directoryOverride);
    final settingsPath = await store.settingsFilePath();
    final dashboard = AppController.viewer(
      settingsStore: SettingsStore(filePath: settingsPath),
    );
    await dashboard.loadViewerPreferences();
    final ctrl = ViewerController(
      store: store,
      dashboardController: dashboard,
      autoInit: false,
    );
    await ctrl.initialize();
    if (directoryOverride == null) {
      const demoEnv = String.fromEnvironment('FLEXT_DEMO');
      if (demoEnv != '1' && demoEnv.toLowerCase() != 'true') {
        dashboard.updateService.startAutoCheck();
      }
    }
    return ctrl;
  }

  Future<void> initialize() async {
    if (_fixtureMode || _disposed) return;
    final data = await _store!.load();
    _pairing = data.pairing;
    _cachedPayload = data.cachedPayload;
    _fetchedAt = data.fetchedAt;
    _via = data.via;

    if (_pairing == null) {
      _state = ViewerState.unpaired;
      _notify();
      return;
    }

    _pcName = _pairing!.pcName;
    if (_cachedPayload != null && _applyPayload(_cachedPayload!, _fetchedAt)) {
      _state = ViewerState.ready;
      _notify();
      startForegroundPolling();
      unawaited(refresh());
    } else {
      _state = ViewerState.loading;
      _notify();
      await refresh();
      startForegroundPolling();
    }
  }

  /// Parses a `flext://pair?...` URI, saves it, and immediately fetches the snapshot.
  Future<String?> pair(String rawCode) async {
    final trimmed = rawCode.trim();
    if (trimmed.isEmpty) {
      return 'Paste a Flex T. pairing code or scan the QR from your PC.';
    }
    PairingConfig parsed;
    try {
      parsed = PairingConfig.parseUri(trimmed);
    } on FormatException catch (e) {
      return e.message;
    } catch (_) {
      return 'That does not look like a valid Flex T. pairing code.';
    }

    _pairing = parsed;
    _pcName = parsed.pcName;
    _cachedPayload = null;
    _fetchedAt = null;
    _via = '';
    _isOffline = false;
    _errorMessage = null;
    _state = ViewerState.loading;
    _notify();

    if (!_fixtureMode) {
      await _store!.save(ViewerData(pairing: parsed));
    }

    await refresh();
    startForegroundPolling();
    return _state == ViewerState.ready ? null : _errorMessage;
  }

  /// Tries each LAN IP (600ms connect, 4s total), then falls back to the relay (8s total).
  Future<void> refresh() async {
    if (_fixtureMode || _disposed || _isRefreshing) return;
    final p = _pairing;
    if (p == null) {
      _state = ViewerState.unpaired;
      _notify();
      return;
    }

    _isRefreshing = true;
    if (_cachedPayload == null) {
      _state = ViewerState.loading;
    }
    _notify();

    try {
      final channel = await CryptoEnvelope.deriveChannel(p.key, p.deviceId);
      Map<String, dynamic>? payload;
      String? viaTransport;

      // 1. Try each LAN IP in turn (600ms connect, 4s total)
      for (final ip in p.lanIps) {
        final uri = Uri.parse('http://$ip:${p.port}/v1/snapshot?c=$channel');
        final opened = await _fetchAndOpen(
          uri,
          key: p.key,
          connectTimeout: const Duration(milliseconds: 600),
          totalTimeout: const Duration(seconds: 4),
        );
        if (opened != null) {
          payload = opened;
          viaTransport = 'wifi';
          break;
        }
      }

      // 2. Fallback to E2E encrypted relay (8s total)
      if (payload == null && p.relayUrl.trim().isNotEmpty) {
        var base = p.relayUrl.trim();
        while (base.endsWith('/')) {
          base = base.substring(0, base.length - 1);
        }
        final uri = Uri.parse('$base/v1/s/$channel');
        final opened = await _fetchAndOpen(
          uri,
          key: p.key,
          connectTimeout: const Duration(seconds: 5),
          totalTimeout: const Duration(seconds: 8),
        );
        if (opened != null) {
          payload = opened;
          viaTransport = 'internet';
        }
      }

      if (payload != null && viaTransport != null) {
        final now = DateTime.now();
        if (!_applyPayload(payload, now)) {
          throw const FormatException('Snapshot payload could not be parsed');
        }

        // Update saved pairing LAN IPs & port from the fresh decrypted payload
        final rawIps = payload['lan_ips'];
        final freshIps = rawIps is List
            ? rawIps
                .map((e) => e.toString().trim())
                .where((s) => s.isNotEmpty)
                .toList()
            : p.lanIps;
        final freshPort = (payload['port'] as num?)?.toInt() ?? p.port;
        final freshPc = (payload['pc'] ?? p.pcName).toString().trim();

        final updatedPairing = PairingConfig(
          deviceId: p.deviceId,
          key: p.key,
          lanIps: freshIps.isNotEmpty ? freshIps : p.lanIps,
          port: freshPort > 0 ? freshPort : p.port,
          relayUrl: p.relayUrl,
          pcName: freshPc.isNotEmpty ? freshPc : p.pcName,
        );

        _pairing = updatedPairing;
        _pcName = updatedPairing.pcName;
        _cachedPayload = payload;
        _fetchedAt = now;
        _via = viaTransport;
        _isOffline = false;
        _errorMessage = null;
        _state = ViewerState.ready;

        await _store!.save(
          ViewerData(
            pairing: updatedPairing,
            cachedPayload: payload,
            fetchedAt: now,
            via: viaTransport,
          ),
        );
      } else {
        // Both LAN and relay failed
        if (_cachedPayload != null && dashboardController.snapshot != null) {
          _isOffline = true;
          _errorMessage = 'Offline — showing last sync';
          _state = ViewerState.ready;
        } else {
          _isOffline = true;
          _errorMessage =
              'Could not reach your PC over Wi-Fi or relay. Make sure Flex T. is open on your PC and try again.';
          _state = ViewerState.error;
        }
      }
    } catch (e) {
      debugPrint('[FlexT Viewer] Refresh error: $e');
      if (_cachedPayload != null && dashboardController.snapshot != null) {
        _isOffline = true;
        _errorMessage = 'Offline — showing last sync';
        _state = ViewerState.ready;
      } else {
        _isOffline = true;
        _errorMessage = 'Could not sync snapshot. Check your connection and retry.';
        _state = ViewerState.error;
      }
    } finally {
      _isRefreshing = false;
      _notify();
    }
  }

  bool _applyPayload(Map<String, dynamic> payload, DateTime? fetchedAt) {
    if (payload['kind'] != 'flext.snapshot') return false;
    final rawSnap = payload['snapshot'];
    if (rawSnap is! Map) return false;
    try {
      final snap = Snapshot.fromJson(Map<String, dynamic>.from(rawSnap));
      final pc = (payload['pc'] ?? '').toString().trim();
      if (pc.isNotEmpty) _pcName = pc;
      dashboardController.applyExternalSnapshot(snap, fetchedAt: fetchedAt);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>?> _fetchAndOpen(
    Uri uri, {
    required Uint8List key,
    required Duration connectTimeout,
    required Duration totalTimeout,
  }) async {
    final client = HttpClient();
    client.connectionTimeout = connectTimeout;
    try {
      final req = await client.getUrl(uri).timeout(totalTimeout);
      req.headers.set('Accept', 'application/json');
      final resp = await req.close().timeout(totalTimeout);
      final bytes = await resp
          .fold<List<int>>(<int>[], (acc, chunk) => acc..addAll(chunk))
          .timeout(totalTimeout);
      if (resp.statusCode != HttpStatus.ok) {
        return null;
      }
      final env = jsonDecode(utf8.decode(bytes));
      if (env is! Map<String, dynamic>) return null;
      final opened = await CryptoEnvelope.openJson(env, key);
      if (opened['kind'] != 'flext.snapshot') return null;
      return opened;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  void startForegroundPolling() {
    if (_fixtureMode || _disposed || _pairing == null) return;
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(
      const Duration(minutes: 2),
      (_) => unawaited(refresh()),
    );
  }

  void stopForegroundPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  Future<void> unpair() async {
    stopForegroundPolling();
    _pairing = null;
    _cachedPayload = null;
    _fetchedAt = null;
    _via = '';
    _pcName = '';
    _isOffline = false;
    _errorMessage = null;
    _state = ViewerState.unpaired;
    dashboardController.clearExternalSnapshot();
    if (!_fixtureMode) {
      await _store!.clear();
    }
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    stopForegroundPolling();
    super.dispose();
  }
}
