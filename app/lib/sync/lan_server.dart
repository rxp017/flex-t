import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'sync_config.dart';

/// Local Wi-Fi HTTP server serving the AES-256-GCM encrypted Flex T. snapshot envelope.
class LanServer {
  LanServer._(this._server, {this.onServed}) {
    _sub = _server.listen(_handleRequest);
  }

  final HttpServer _server;
  final VoidCallback? onServed;
  StreamSubscription<HttpRequest>? _sub;

  String? _channel;
  String? _envelopeJson;
  bool _closed = false;

  int get actualPort => _server.port;
  bool get isRunning => !_closed;

  static final RegExp _virtualAdapterRe = RegExp(
    r'vethernet|virtualbox|vmware|wsl|hyper-v|loopback',
    caseSensitive: false,
  );

  /// Starts the LAN server on [port] (falling back through [maxFallbackPort] if busy).
  /// Passing `port: 0` binds an ephemeral OS port (used in tests).
  static Future<LanServer> start({
    int port = kLanPort,
    int maxFallbackPort = kLanFallbackMaxPort,
    VoidCallback? onServed,
    InternetAddress? bindAddress,
  }) async {
    final addr = bindAddress ?? InternetAddress.anyIPv4;
    if (port == 0) {
      final server = await HttpServer.bind(addr, 0);
      return LanServer._(server, onServed: onServed);
    }

    SocketException? lastError;
    final endPort = maxFallbackPort >= port ? maxFallbackPort : port;
    for (var candidate = port; candidate <= endPort; candidate++) {
      try {
        final server = await HttpServer.bind(addr, candidate);
        return LanServer._(server, onServed: onServed);
      } on SocketException catch (e) {
        lastError = e;
      }
    }
    throw lastError ??
        SocketException('Unable to bind LAN server on ports $port..$endPort');
  }

  void setChannel(String channel) {
    _channel = channel;
  }

  void updateEnvelope({
    required String channel,
    required String envelopeJson,
  }) {
    _channel = channel;
    _envelopeJson = envelopeJson;
  }

  void clearEnvelope() {
    _envelopeJson = null;
  }

  Future<void> _handleRequest(HttpRequest req) async {
    final res = req.response;
    res.headers.set('Cache-Control', 'no-store');
    res.headers.contentType = ContentType.json;

    try {
      if (req.method != 'GET') {
        res.statusCode = HttpStatus.notFound;
        res.write(jsonEncode({'error': 'not_found'}));
        await res.close();
        return;
      }

      final path = req.uri.path;
      if (path == '/v1/ping') {
        res.statusCode = HttpStatus.ok;
        res.write(
          jsonEncode({
            'app': 'flex_t',
            'v': 1,
            'pc': Platform.localHostname,
          }),
        );
        await res.close();
        return;
      }

      if (path == '/v1/snapshot') {
        final reqChannel = (req.uri.queryParameters['c'] ?? '').trim();
        if (reqChannel.isEmpty || _channel == null || reqChannel != _channel) {
          res.statusCode = HttpStatus.notFound;
          res.write(jsonEncode({'error': 'not_found'}));
          await res.close();
          return;
        }
        final body = _envelopeJson;
        if (body == null || body.isEmpty) {
          res.statusCode = HttpStatus.serviceUnavailable;
          res.write(jsonEncode({'error': 'not_ready'}));
          await res.close();
          return;
        }
        res.statusCode = HttpStatus.ok;
        res.write(body);
        onServed?.call();
        await res.close();
        return;
      }

      res.statusCode = HttpStatus.notFound;
      res.write(jsonEncode({'error': 'not_found'}));
      await res.close();
    } catch (_) {
      try {
        await res.close();
      } catch (_) {}
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _sub?.cancel();
    await _server.close(force: true);
  }

  /// Returns up to 3 prioritized local IPv4 addresses (non-virtual adapters first).
  static Future<List<String>> lanIPv4s() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
        includeLinkLocal: false,
      );
      final primary = <String>[];
      final secondary = <String>[];
      final seen = <String>{};

      for (final iface in interfaces) {
        final isVirtual = _virtualAdapterRe.hasMatch(iface.name);
        for (final addr in iface.addresses) {
          final ip = addr.address.trim();
          if (ip.isEmpty ||
              ip == '0.0.0.0' ||
              ip.startsWith('127.') ||
              ip.startsWith('169.254.')) {
            continue;
          }
          if (!seen.add(ip)) continue;
          if (isVirtual) {
            secondary.add(ip);
          } else {
            primary.add(ip);
          }
        }
      }
      return [...primary, ...secondary].take(3).toList();
    } catch (_) {
      return const [];
    }
  }
}
