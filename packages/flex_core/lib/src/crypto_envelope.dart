import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// End-to-end encrypted snapshot envelope using AES-256-GCM over gzipped JSON.
///
/// Format: `{"v": 1, "n": "<b64 nonce>", "c": "<b64 ciphertext+mac>", "t": <epochSec>}`
class CryptoEnvelope {
  static final AesGcm _aesGcm = AesGcm.with256bits();
  static final Sha256 _sha256 = Sha256();
  static final Hmac _hmacSha256 = Hmac.sha256();

  static Uint8List generateKey() {
    final rng = Random.secure();
    return Uint8List.fromList(List<int>.generate(32, (_) => rng.nextInt(256)));
  }

  static String generateDeviceId() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0F) | 0x40;
    bytes[8] = (bytes[8] & 0x3F) | 0x80;
    String hex(int start, int end) => bytes
        .sublist(start, end)
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
  }

  static String encodeBase64UrlNoPad(List<int> bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');

  static Uint8List decodeBase64Url(String input) {
    var s = input.trim();
    final mod = s.length % 4;
    if (mod == 2) s += '==';
    if (mod == 3) s += '=';
    return Uint8List.fromList(base64Url.decode(s));
  }

  /// Relay channel ID = base64url(SHA-256(key || deviceId))[0..32].
  static Future<String> deriveChannel(Uint8List key, String deviceId) async {
    final combined = <int>[...key, ...utf8.encode(deviceId)];
    final digest = await _sha256.hash(combined);
    return encodeBase64UrlNoPad(digest.bytes).substring(0, 32);
  }

  /// Relay write token = base64url(HMAC-SHA256(key, "write")).
  static Future<String> deriveWriteToken(Uint8List key) async {
    final mac = await _hmacSha256.calculateMac(
      utf8.encode('write'),
      secretKey: SecretKey(key),
    );
    return encodeBase64UrlNoPad(mac.bytes);
  }

  /// Compress JSON with gzip and encrypt with AES-256-GCM.
  static Future<Map<String, dynamic>> sealJson(
    Map<String, dynamic> payload,
    Uint8List key, {
    int? updatedAtSec,
  }) async {
    if (key.length != 32) {
      throw ArgumentError('Encryption key must be exactly 32 bytes');
    }
    final plainJson = utf8.encode(jsonEncode(payload));
    final compressed = gzip.encode(plainJson);
    final nonce = _aesGcm.newNonce();
    final box = await _aesGcm.encrypt(
      compressed,
      secretKey: SecretKey(key),
      nonce: nonce,
    );
    final combinedCipher = Uint8List(box.cipherText.length + box.mac.bytes.length)
      ..setAll(0, box.cipherText)
      ..setAll(box.cipherText.length, box.mac.bytes);

    return {
      'v': 1,
      'n': base64Encode(nonce),
      'c': base64Encode(combinedCipher),
      't': updatedAtSec ?? (DateTime.now().millisecondsSinceEpoch ~/ 1000),
    };
  }

  /// Decrypt AES-256-GCM envelope and gunzip JSON payload.
  static Future<Map<String, dynamic>> openJson(
    Map<String, dynamic> envelope,
    Uint8List key,
  ) async {
    if (key.length != 32) {
      throw ArgumentError('Decryption key must be exactly 32 bytes');
    }
    final version = (envelope['v'] as num?)?.toInt();
    if (version != 1) {
      throw FormatException('Unsupported envelope version: $version');
    }
    final nonce = base64Decode(envelope['n'] as String);
    final combined = base64Decode(envelope['c'] as String);
    if (combined.length < 16) {
      throw const FormatException('Ciphertext too short');
    }
    final cipherText = combined.sublist(0, combined.length - 16);
    final macBytes = combined.sublist(combined.length - 16);

    final box = SecretBox(cipherText, nonce: nonce, mac: Mac(macBytes));
    final compressed = await _aesGcm.decrypt(box, secretKey: SecretKey(key));
    final plainBytes = gzip.decode(compressed);
    final decoded = jsonDecode(utf8.decode(plainBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Decrypted snapshot is not a JSON object');
    }
    return decoded;
  }
}

/// Pairing payload encoded into QR / text code (`flext://pair?...`).
class PairingConfig {
  const PairingConfig({
    required this.deviceId,
    required this.key,
    this.lanIps = const [],
    this.port = 47615,
    this.relayUrl = '',
    this.pcName = '',
  });

  final String deviceId;
  final Uint8List key;
  final List<String> lanIps;
  final int port;
  final String relayUrl;
  final String pcName;

  String toUriString() {
    final params = <String, String>{
      'v': '1',
      'id': deviceId,
      'k': CryptoEnvelope.encodeBase64UrlNoPad(key),
      'port': port.toString(),
    };
    if (lanIps.isNotEmpty) params['lan'] = lanIps.join(',');
    if (relayUrl.isNotEmpty) params['relay'] = relayUrl;
    if (pcName.isNotEmpty) params['pc'] = pcName;
    return Uri(scheme: 'flext', host: 'pair', queryParameters: params)
        .toString();
  }

  static PairingConfig parseUri(String raw) {
    final uri = Uri.parse(raw.trim());
    if (uri.scheme != 'flext' || uri.host != 'pair') {
      throw const FormatException('Invalid Flex T. pairing code');
    }
    final id = (uri.queryParameters['id'] ?? '').trim();
    final kRaw = (uri.queryParameters['k'] ?? '').trim();
    if (id.isEmpty || kRaw.isEmpty) {
      throw const FormatException('Missing pairing id or key');
    }
    final key = CryptoEnvelope.decodeBase64Url(kRaw);
    if (key.length != 32) {
      throw const FormatException('Invalid pairing key length');
    }
    final lanRaw = (uri.queryParameters['lan'] ?? '').trim();
    final lanIps = lanRaw.isEmpty
        ? <String>[]
        : lanRaw.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    final port = int.tryParse(uri.queryParameters['port'] ?? '') ?? 47615;
    final relayUrl = (uri.queryParameters['relay'] ?? '').trim();
    final pcName = (uri.queryParameters['pc'] ?? '').trim();
    return PairingConfig(
      deviceId: id,
      key: key,
      lanIps: lanIps,
      port: port,
      relayUrl: relayUrl,
      pcName: pcName,
    );
  }

  Map<String, dynamic> toJson() => {
        'device_id': deviceId,
        'key': CryptoEnvelope.encodeBase64UrlNoPad(key),
        'lan_ips': lanIps,
        'port': port,
        'relay_url': relayUrl,
        'pc_name': pcName,
      };

  factory PairingConfig.fromJson(Map<String, dynamic> m) => PairingConfig(
        deviceId: (m['device_id'] ?? '').toString(),
        key: CryptoEnvelope.decodeBase64Url((m['key'] ?? '').toString()),
        lanIps: ((m['lan_ips'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
        port: (m['port'] as num?)?.toInt() ?? 47615,
        relayUrl: (m['relay_url'] ?? '').toString(),
        pcName: (m['pc_name'] ?? '').toString(),
      );
}
