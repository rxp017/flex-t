import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flex_core/flex_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../update/app_version.dart';

const int kWebBridgePort = 47616;
const int kWebBridgeFallbackMaxPort = 47625;

/// Strict loopback-only (`127.0.0.1`) HTTP bridge receiving privacy-safe numeric
/// token ledgers from the Flex T. Chrome/Edge Manifest V3 Browser Extension.
///
/// Security invariants:
/// - Bound strictly to `127.0.0.1` (never exposed to Wi-Fi/LAN).
/// - Rejects any `http://` or `https://` `Origin` header with `403 Forbidden`.
/// - Requires `X-FlexT-Extension: 1` header on every endpoint (triggers CORS preflight
///   if any web page attempts cross-origin calls).
/// - Strips all unknown fields so raw user prompts/replies are NEVER saved to disk.
class WebBridgeServer extends ChangeNotifier {
  WebBridgeServer._(
    HttpServer server, {
    required this.webUsageRoot,
    this.onIngested,
  })  : _server = server,
        _fixturePort = kWebBridgePort {
    _hydrateWatermarksFromDisk();
    _sub = server.listen(_handleRequest);
  }

  /// Deterministic fixture instance for widget & golden tests (opens no sockets).
  factory WebBridgeServer.forFixture({
    int port = kWebBridgePort,
    bool extensionSeen = false,
    Set<String> connectedProviders = const {},
    int totalSyncedChats = 0,
  }) {
    return WebBridgeServer._fixture(
      port: port,
      extensionSeen: extensionSeen,
      connectedProviders: connectedProviders,
      totalSyncedChats: totalSyncedChats,
    );
  }

  WebBridgeServer._fixture({
    required int port,
    required bool extensionSeen,
    required Set<String> connectedProviders,
    required int totalSyncedChats,
  })  : _server = null,
        webUsageRoot = '',
        onIngested = null,
        _fixturePort = port,
        _extensionSeen = extensionSeen,
        _totalSyncedChats = totalSyncedChats {
    _connectedProviders.addAll(connectedProviders);
  }

  static const Set<String> allowedProviders = {
    'chatgpt_web',
    'claude_web',
    'gemini_web',
  };

  static const int _maxBodyBytes = 10 * 1024 * 1024; // 10 MB safety cap

  final HttpServer? _server;
  final String webUsageRoot;
  final VoidCallback? onIngested;
  final int _fixturePort;

  StreamSubscription<HttpRequest>? _sub;
  Timer? _debounceTimer;
  bool _closed = false;
  bool _disposed = false;
  bool _extensionSeen = false;
  DateTime? _lastIngestAt;
  int _totalSyncedChats = 0;
  final Set<String> _connectedProviders = {};
  final Map<String, Map<String, num>> _watermarks = {
    'chatgpt_web': {},
    'claude_web': {},
    'gemini_web': {},
  };

  int get actualPort => _server?.port ?? _fixturePort;
  bool get isRunning => _server != null ? !_closed : true;
  bool get extensionSeen => _extensionSeen;
  DateTime? get lastIngestAt => _lastIngestAt;
  int get totalSyncedChats => _totalSyncedChats;
  Set<String> get connectedProviders => Set.unmodifiable(_connectedProviders);

  /// Starts the loopback-only extension bridge on `127.0.0.1`.
  /// Passing `port: 0` binds an ephemeral OS port (used in tests).
  static Future<WebBridgeServer> start({
    int port = kWebBridgePort,
    int maxFallbackPort = kWebBridgeFallbackMaxPort,
    String? webUsageRoot,
    VoidCallback? onIngested,
  }) async {
    final root = webUsageRoot ?? WebChatsPlugin.defaultWebUsageRoot();
    final rootDir = Directory(root);
    if (!rootDir.existsSync()) {
      rootDir.createSync(recursive: true);
    }

    if (port == 0) {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      return WebBridgeServer._(
        server,
        webUsageRoot: root,
        onIngested: onIngested,
      );
    }

    SocketException? lastErr;
    final endPort = maxFallbackPort >= port ? maxFallbackPort : port;
    for (var candidate = port; candidate <= endPort; candidate++) {
      try {
        final server =
            await HttpServer.bind(InternetAddress.loopbackIPv4, candidate);
        return WebBridgeServer._(
          server,
          webUsageRoot: root,
          onIngested: onIngested,
        );
      } on SocketException catch (e) {
        lastErr = e;
      }
    }
    throw lastErr ??
        SocketException(
          'Unable to bind WebBridgeServer on 127.0.0.1:$port..$endPort',
        );
  }

  /// Extracts the bundled MV3 browser extension from Flutter assets to
  /// `%LOCALAPPDATA%\Flex T\WebExtension` and returns the directory path.
  static Future<String> extractBundledExtension({String? targetDir}) async {
    final dirPath = targetDir ?? defaultExtensionExtractDir();
    final dir = Directory(dirPath);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    final manifestJson =
        await rootBundle.loadString('assets/web_extension/manifest_files.json');
    final decoded = jsonDecode(manifestJson);
    final files = (decoded is List)
        ? decoded.map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
        : const <String>[];
    for (final name in files) {
      final safeName = p.basename(name);
      final data = await rootBundle.load('assets/web_extension/$safeName');
      final outFile = File(p.join(dirPath, safeName));
      await outFile.writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        flush: true,
      );
    }
    return dirPath;
  }

  static String defaultExtensionExtractDir() {
    if (Platform.isWindows) {
      final local = Platform.environment['LOCALAPPDATA'] ??
          Platform.environment['APPDATA'] ??
          Directory.systemTemp.path;
      return p.join(local, 'Flex T', 'WebExtension');
    }
    final home = Platform.environment['HOME'] ?? Directory.systemTemp.path;
    return p.join(home, 'FlexT-WebExtension');
  }

  void _hydrateWatermarksFromDisk() {
    var total = 0;
    for (final provider in allowedProviders) {
      final dir = Directory(p.join(webUsageRoot, provider));
      if (!dir.existsSync()) continue;
      final wm = _watermarks[provider]!;
      try {
        for (final ent in dir.listSync(followLinks: false)) {
          if (ent is! File) continue;
          final name = p.basename(ent.path);
          if (name == '_account.json' ||
              !name.endsWith('.json') ||
              name.endsWith('.tmp')) {
            continue;
          }
          try {
            final raw = jsonDecode(ent.readAsStringSync());
            if (raw is Map) {
              final cid = (raw['conv_id'] ?? '').toString().trim();
              final updated = (raw['updated_at'] as num?) ??
                  (raw['last_ts'] as num?) ??
                  0;
              if (cid.isNotEmpty) {
                wm[cid] = updated;
                total++;
              }
            }
          } catch (_) {}
        }
        if (wm.isNotEmpty) _connectedProviders.add(provider);
      } catch (_) {}
    }
    _totalSyncedChats = total;
  }

  Future<void> _handleRequest(HttpRequest req) async {
    final res = req.response;
    res.headers.set('Cache-Control', 'no-store');
    res.headers.contentType = ContentType.json;

    try {
      final origin = (req.headers.value('origin') ?? '').trim();
      final originLow = origin.toLowerCase();

      // Block ALL regular web pages (http:// or https:// origins) from talking to localhost
      if (origin.isNotEmpty) {
        final isAllowedExtOrigin =
            originLow.startsWith('chrome-extension://') ||
                originLow.startsWith('moz-extension://') ||
                originLow.startsWith('edge-extension://');
        if (!isAllowedExtOrigin) {
          res.statusCode = HttpStatus.forbidden;
          res.write(jsonEncode({'ok': false, 'error': 'origin_forbidden'}));
          await res.close();
          return;
        }
        res.headers.set('Access-Control-Allow-Origin', origin);
        res.headers.set('Vary', 'Origin');
        res.headers.set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
        res.headers.set(
          'Access-Control-Allow-Headers',
          'Content-Type, X-FlexT-Extension',
        );
      }

      if (req.method == 'OPTIONS') {
        res.statusCode = HttpStatus.noContent;
        await res.close();
        return;
      }

      // Require explicit extension header on all requests
      if ((req.headers.value('x-flext-extension') ?? '').trim() != '1') {
        res.statusCode = HttpStatus.forbidden;
        res.write(jsonEncode({'ok': false, 'error': 'extension_header_required'}));
        await res.close();
        return;
      }

      final path = req.uri.path;

      if (req.method == 'GET' && path == '/v1/ext/status') {
        if (!_extensionSeen) {
          _extensionSeen = true;
          _notify();
        }
        res.statusCode = HttpStatus.ok;
        res.write(
          jsonEncode({
            'ok': true,
            'app': 'flex_t',
            'version': kFlexTVersion,
            'pc': Platform.localHostname,
            'port': actualPort,
            'providers': allowedProviders.toList()..sort(),
            'synced_chats': _totalSyncedChats,
          }),
        );
        await res.close();
        return;
      }

      if (req.method == 'GET' && path == '/v1/ext/watermarks') {
        final provider = (req.uri.queryParameters['provider'] ?? '').trim();
        if (!allowedProviders.contains(provider)) {
          res.statusCode = HttpStatus.badRequest;
          res.write(jsonEncode({'ok': false, 'error': 'invalid_provider'}));
          await res.close();
          return;
        }
        if (!_extensionSeen) {
          _extensionSeen = true;
          _notify();
        }
        res.statusCode = HttpStatus.ok;
        res.write(
          jsonEncode({
            'ok': true,
            'provider': provider,
            'watermarks': _watermarks[provider] ?? const <String, num>{},
          }),
        );
        await res.close();
        return;
      }

      if (req.method == 'POST' && path == '/v1/ext/ingest') {
        final bytes = await _readBodyBounded(req, _maxBodyBytes);
        if (bytes == null) {
          res.statusCode = HttpStatus.requestEntityTooLarge;
          res.write(jsonEncode({'ok': false, 'error': 'payload_too_large'}));
          await res.close();
          return;
        }

        final decoded = jsonDecode(utf8.decode(bytes, allowMalformed: true));
        if (decoded is! Map) {
          res.statusCode = HttpStatus.badRequest;
          res.write(jsonEncode({'ok': false, 'error': 'invalid_json'}));
          await res.close();
          return;
        }

        final provider = (decoded['provider'] ?? '').toString().trim();
        if (!allowedProviders.contains(provider)) {
          res.statusCode = HttpStatus.badRequest;
          res.write(jsonEncode({'ok': false, 'error': 'invalid_provider'}));
          await res.close();
          return;
        }

        final written = await _persistIngestBatch(
          provider: provider,
          accountRaw: decoded['account'] is Map
              ? Map<String, dynamic>.from(decoded['account'] as Map)
              : null,
          conversationsRaw: (decoded['conversations'] as List?) ?? const [],
        );

        _extensionSeen = true;
        _connectedProviders.add(provider);
        _lastIngestAt = DateTime.now();
        _totalSyncedChats = _watermarks.values
            .fold<int>(0, (acc, m) => acc + m.length);
        _notify();

        if (written > 0 || decoded['account'] is Map) {
          _scheduleRescan();
        }

        res.statusCode = HttpStatus.ok;
        res.write(
          jsonEncode({
            'ok': true,
            'provider': provider,
            'accepted': written,
            'total_provider_chats': _watermarks[provider]?.length ?? 0,
          }),
        );
        await res.close();
        return;
      }

      res.statusCode = HttpStatus.notFound;
      res.write(jsonEncode({'ok': false, 'error': 'not_found'}));
      await res.close();
    } catch (e) {
      debugPrint('[FlexT WebBridge] Request error: $e');
      try {
        res.statusCode = HttpStatus.internalServerError;
        res.write(jsonEncode({'ok': false, 'error': 'internal_error'}));
        await res.close();
      } catch (_) {}
    }
  }

  Future<int> _persistIngestBatch({
    required String provider,
    required Map<String, dynamic>? accountRaw,
    required List<dynamic> conversationsRaw,
  }) async {
    final provDir = Directory(p.join(webUsageRoot, provider));
    if (!provDir.existsSync()) {
      provDir.createSync(recursive: true);
    }

    String accKey = '';
    String accLabel = '';
    String accEmail = '';
    if (accountRaw != null) {
      final rawKey = (accountRaw['key'] ??
              accountRaw['account_key'] ??
              accountRaw['email'] ??
              '')
          .toString()
          .trim();
      accEmail = (accountRaw['email'] ?? '').toString().trim().toLowerCase();
      accLabel = (accountRaw['label'] ?? accEmail).toString().trim();
      if (rawKey.isNotEmpty) {
        final normRaw = rawKey.toLowerCase();
        accKey = normRaw.startsWith('$provider:') ? normRaw : '$provider:$normRaw';
        if (accLabel.isEmpty) accLabel = rawKey;
        await _writeJsonAtomic(
          p.join(provDir.path, '_account.json'),
          {
            'account_key': accKey,
            'label': accLabel,
            'email': accEmail,
            'updated_at': DateTime.now().millisecondsSinceEpoch / 1000.0,
          },
        );
      }
    }

    final wm = _watermarks[provider]!;
    var accepted = 0;

    for (final rawItem in conversationsRaw.whereType<Map>()) {
      final item = Map<String, dynamic>.from(rawItem);
      final convId = (item['conv_id'] ?? item['id'] ?? '').toString().trim();
      if (convId.isEmpty) continue;

      final rawTitle = (item['title'] ?? '').toString().replaceAll(RegExp(r'\s+'), ' ').trim();
      final safeTitle = rawTitle.length > 80
          ? rawTitle.substring(0, 80).trimRight()
          : rawTitle;
      final workspace = (item['workspace'] ?? '').toString().trim();

      final rawTurns = (item['turns'] as List?) ?? const [];
      final cleanTurns = <Map<String, dynamic>>[];
      var idx = 0;
      for (final t in rawTurns.whereType<Map>()) {
        final step = (t['step'] ?? 'turn-$idx').toString().trim();
        final ts = (t['ts'] as num?)?.toDouble() ?? 0.0;
        final model = (t['model'] ?? '').toString().trim();
        final effort = t['effort']?.toString().trim();
        final inp = _nonNegInt(t['input']);
        final cr = _nonNegInt(t['cache_read']);
        final cw = _nonNegInt(t['cache_write']);
        final out = _nonNegInt(t['output']);
        final thk = _nonNegInt(t['thinking']);
        if (inp + cr + cw + out <= 0) {
          idx++;
          continue;
        }
        cleanTurns.add({
          'step': step.isEmpty ? 'turn-$idx' : step,
          'ts': ts,
          'model': model,
          if (effort != null && effort.isNotEmpty) 'effort': effort,
          'input': inp,
          'cache_read': cr,
          if (cw > 0) 'cache_write': cw,
          'output': out,
          if (thk > 0) 'thinking': thk,
        });
        idx++;
      }

      if (cleanTurns.isEmpty) continue;

      final cleanTools = <String, int>{};
      final rawTools = item['tool_counts'];
      if (rawTools is Map) {
        rawTools.forEach((k, v) {
          final name = k.toString().trim();
          final count = _nonNegInt(v);
          if (name.isNotEmpty && count > 0) {
            cleanTools[name] = count;
          }
        });
      }

      final firstTs = (item['first_ts'] as num?)?.toDouble() ?? 0.0;
      final lastTs = (item['last_ts'] as num?)?.toDouble() ?? 0.0;
      final updatedAt = (item['updated_at'] as num?) ?? lastTs;

      final convAccKey = (item['account_key'] ?? '').toString().trim();
      final effectiveAccKey = convAccKey.isNotEmpty
          ? (convAccKey.contains(':') ? convAccKey : '$provider:$convAccKey')
          : accKey;
      final effectiveAccLabel =
          (item['account_label'] ?? '').toString().trim().isNotEmpty
              ? item['account_label'].toString().trim()
              : accLabel;
      final effectiveAccEmail =
          (item['account_email'] ?? '').toString().trim().isNotEmpty
              ? item['account_email'].toString().trim().toLowerCase()
              : accEmail;

      // Strictly sanitized privacy-safe ledger: zero raw prompt/reply text persisted
      final sanitized = <String, dynamic>{
        'conv_id': convId,
        'title': safeTitle,
        if (workspace.isNotEmpty) 'workspace': workspace,
        if (effectiveAccKey.isNotEmpty) 'account_key': effectiveAccKey,
        if (effectiveAccLabel.isNotEmpty) 'account_label': effectiveAccLabel,
        if (effectiveAccEmail.isNotEmpty) 'account_email': effectiveAccEmail,
        'first_ts': firstTs,
        'last_ts': lastTs,
        'updated_at': updatedAt,
        'turns': cleanTurns,
        if (cleanTools.isNotEmpty) 'tool_counts': cleanTools,
      };

      final fileName = '${_safeFileName(convId)}.json';
      await _writeJsonAtomic(p.join(provDir.path, fileName), sanitized);
      wm[convId] = updatedAt;
      accepted++;
    }

    return accepted;
  }

  void _scheduleRescan() {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 450), () {
      if (!_disposed) {
        onIngested?.call();
      }
    });
  }

  static Future<List<int>?> _readBodyBounded(
    HttpRequest req,
    int maxBytes,
  ) async {
    final buf = BytesBuilder(copy: false);
    var total = 0;
    await for (final chunk in req) {
      total += chunk.length;
      if (total > maxBytes) return null;
      buf.add(chunk);
    }
    return buf.takeBytes();
  }

  static Future<void> _writeJsonAtomic(
    String path,
    Map<String, dynamic> data,
  ) async {
    final tmp = File('$path.tmp');
    await tmp.writeAsString(jsonEncode(data));
    final target = File(path);
    if (target.existsSync()) {
      try {
        await target.delete();
      } catch (_) {}
    }
    await tmp.rename(path);
  }

  static String _safeFileName(String convId) {
    final safe = convId.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    if (safe.length <= 96) return safe;
    return '${safe.substring(0, 80)}_${convId.hashCode.toRadixString(16)}';
  }

  static int _nonNegInt(dynamic v) {
    if (v is num) return v < 0 ? 0 : v.round();
    if (v is String) {
      final n = int.tryParse(v.trim()) ?? 0;
      return n < 0 ? 0 : n;
    }
    return 0;
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _debounceTimer?.cancel();
    await _sub?.cancel();
    await _server?.close(force: true);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(close());
    super.dispose();
  }
}
