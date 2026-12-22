import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flex_core/flex_core.dart';

/// End-to-end verification CLI: reads desktop `sync.json`, fetches the encrypted
/// snapshot from both the local LAN HTTP server and the Cloudflare relay, decrypts
/// both envelopes, and prints lifetime totals.
///
/// Usage:
///   `dart run bin/fetch_snapshot.dart <path-to-sync.json> [relayUrl] [--delete-relay]`
Future<void> main(List<String> args) async {
  final deleteRelay = args.contains('--delete-relay');
  final pos = args.where((a) => !a.startsWith('--')).toList();
  if (pos.isEmpty) {
    stderr.writeln(
      'Usage: dart run bin/fetch_snapshot.dart <path-to-sync.json> [relayUrl] [--delete-relay]',
    );
    exit(2);
  }

  final syncFile = File(pos[0]);
  if (!syncFile.existsSync()) {
    stderr.writeln('sync.json not found: ${syncFile.path}');
    exit(2);
  }

  final raw = jsonDecode(await syncFile.readAsString()) as Map<String, dynamic>;
  final deviceId = (raw['device_id'] ?? '').toString().trim();
  final keyRaw = (raw['key'] ?? '').toString().trim();
  if (deviceId.isEmpty || keyRaw.isEmpty) {
    stderr.writeln('sync.json missing device_id or key');
    exit(2);
  }
  final key = CryptoEnvelope.decodeBase64Url(keyRaw);
  var relayUrl = pos.length >= 2
      ? pos[1].trim()
      : (raw['relay_url'] ?? '').toString().trim();
  while (relayUrl.endsWith('/')) {
    relayUrl = relayUrl.substring(0, relayUrl.length - 1);
  }

  final channel = await CryptoEnvelope.deriveChannel(key, deviceId);
  final writeToken = await CryptoEnvelope.deriveWriteToken(key);

  final client = HttpClient();
  client.connectionTimeout = const Duration(seconds: 3);

  try {
    if (deleteRelay) {
      if (relayUrl.isEmpty) {
        stderr.writeln('No relayUrl provided for --delete-relay');
        exit(2);
      }
      final uri = Uri.parse('$relayUrl/v1/s/$channel');
      final req = await client.deleteUrl(uri);
      req.headers.set('X-Write-Token', writeToken);
      final resp = await req.close().timeout(const Duration(seconds: 10));
      await resp.drain<void>();
      stdout.writeln(
        'DELETE $relayUrl/v1/s/${channel.substring(0, 6)}... -> HTTP ${resp.statusCode}',
      );
      exit(resp.statusCode == 204 ? 0 : 1);
    }

    stdout.writeln('=== Flex T. Snapshot Fetch Verification ===');
    stdout.writeln('Channel prefix: ${channel.substring(0, 8)}...');

    // 1. Discover LAN IPs + 127.0.0.1
    final lanIps = await _localIPv4s();
    final candidates = <String>[...lanIps, '127.0.0.1'];
    final lanRes = await _fetchLan(client, candidates, channel, key);
    if (lanRes == null) {
      stderr.writeln('[FAIL] LAN: could not fetch/decrypt from $candidates');
      exitCode = 1;
    } else {
      _printResult(lanRes);
    }

    // 2. Relay fetch
    if (relayUrl.isEmpty) {
      stderr.writeln('[FAIL] Relay: no relayUrl configured');
      exitCode = 1;
    } else {
      final relayRes = await _fetchUrl(
        client,
        via: 'relay ($relayUrl)',
        uri: Uri.parse('$relayUrl/v1/s/$channel'),
        key: key,
        timeout: const Duration(seconds: 10),
      );
      if (relayRes == null) {
        stderr.writeln('[FAIL] Relay: could not fetch/decrypt from $relayUrl');
        exitCode = 1;
      } else {
        _printResult(relayRes);
      }

      if (lanRes != null && relayRes != null) {
        final delta = (lanRes.lifetimeTokens - relayRes.lifetimeTokens).abs();
        stdout.writeln(
          'Compare LAN vs Relay: LAN=${_fmtInt(lanRes.lifetimeTokens)} | Relay=${_fmtInt(relayRes.lifetimeTokens)} | delta=${_fmtInt(delta)}',
        );
      }
    }
  } finally {
    client.close(force: true);
  }
}

class _FetchResult {
  const _FetchResult({
    required this.via,
    required this.envelopeBytes,
    required this.generatedAt,
    required this.lifetimeTokens,
    required this.sources,
  });

  final String via;
  final int envelopeBytes;
  final double generatedAt;
  final int lifetimeTokens;
  final List<SourceStat> sources;
}

Future<_FetchResult?> _fetchLan(
  HttpClient client,
  List<String> ips,
  String channel,
  List<int> key,
) async {
  for (final ip in ips) {
    for (var port = 47615; port <= 47620; port++) {
      final res = await _fetchUrl(
        client,
        via: 'lan ($ip:$port)',
        uri: Uri.parse('http://$ip:$port/v1/snapshot?c=$channel'),
        key: key,
        timeout: const Duration(seconds: 4),
      );
      if (res != null) return res;
    }
  }
  return null;
}

Future<_FetchResult?> _fetchUrl(
  HttpClient client, {
  required String via,
  required Uri uri,
  required List<int> key,
  required Duration timeout,
}) async {
  try {
    final req = await client.getUrl(uri).timeout(timeout);
    final resp = await req.close().timeout(timeout);
    final bodyBytes = await resp.fold<List<int>>(
      <int>[],
      (acc, chunk) => acc..addAll(chunk),
    );
    if (resp.statusCode != 200) {
      return null;
    }
    final envJson = jsonDecode(utf8.decode(bodyBytes));
    if (envJson is! Map<String, dynamic>) return null;
    final payload = await CryptoEnvelope.openJson(
      envJson,
      key is Uint8List ? key : Uint8List.fromList(key),
    );
    if (payload['kind'] != 'flext.snapshot') return null;
    final snapMap = payload['snapshot'];
    if (snapMap is! Map) return null;
    final snap = Snapshot.fromJson(Map<String, dynamic>.from(snapMap));
    final allView = snap.viewFor('all');
    return _FetchResult(
      via: via,
      envelopeBytes: bodyBytes.length,
      generatedAt: snap.generatedAt,
      lifetimeTokens: allView.totals.tokens,
      sources: allView.sources,
    );
  } catch (_) {
    return null;
  }
}

Future<List<String>> _localIPv4s() async {
  try {
    final ifaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
      includeLinkLocal: false,
    );
    final out = <String>[];
    final seen = <String>{};
    for (final iface in ifaces) {
      for (final addr in iface.addresses) {
        final ip = addr.address.trim();
        if (ip.isEmpty ||
            ip == '0.0.0.0' ||
            ip.startsWith('127.') ||
            ip.startsWith('169.254.')) {
          continue;
        }
        if (seen.add(ip)) out.add(ip);
      }
    }
    return out;
  } catch (_) {
    return const [];
  }
}

void _printResult(_FetchResult r) {
  final srcStr = r.sources
      .map((s) => '${s.id}=${_fmtInt(s.tokens)}')
      .join(', ');
  stdout.writeln(
    '[OK] via=${r.via} | envelope_bytes=${r.envelopeBytes} | generated_at=${r.generatedAt.toStringAsFixed(3)} | lifetime=${_fmtInt(r.lifetimeTokens)} ($srcStr)',
  );
}

String _fmtInt(int n) {
  final s = n.toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    final rem = s.length - i;
    if (i > 0 && rem % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  return buf.toString();
}
