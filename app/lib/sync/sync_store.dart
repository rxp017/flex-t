import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flex_core/flex_core.dart';
import 'package:path/path.dart' as p;

import 'sync_config.dart';

/// Persistent sync identity stored in `%APPDATA%\Flex T\sync.json`.
class SyncIdentity {
  const SyncIdentity({
    required this.deviceId,
    required this.key,
    required this.relayUrl,
    this.relayEnabled = true,
    required this.createdAt,
  });

  final String deviceId;
  final Uint8List key;
  final String relayUrl;
  final bool relayEnabled;
  final int createdAt;

  SyncIdentity copyWith({
    String? deviceId,
    Uint8List? key,
    String? relayUrl,
    bool? relayEnabled,
    int? createdAt,
  }) =>
      SyncIdentity(
        deviceId: deviceId ?? this.deviceId,
        key: key ?? this.key,
        relayUrl: relayUrl ?? this.relayUrl,
        relayEnabled: relayEnabled ?? this.relayEnabled,
        createdAt: createdAt ?? this.createdAt,
      );

  Map<String, dynamic> toJson() => {
        'device_id': deviceId,
        'key': CryptoEnvelope.encodeBase64UrlNoPad(key),
        'relay_url': relayUrl,
        'relay_enabled': relayEnabled,
        'created_at': createdAt,
      };

  static SyncIdentity generate({
    String relayUrl = kDefaultRelayUrl,
    bool relayEnabled = true,
  }) =>
      SyncIdentity(
        deviceId: CryptoEnvelope.generateDeviceId(),
        key: CryptoEnvelope.generateKey(),
        relayUrl: relayUrl.trim().isEmpty ? kDefaultRelayUrl : relayUrl.trim(),
        relayEnabled: relayEnabled,
        createdAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      );

  factory SyncIdentity.fromJson(Map<String, dynamic> m) {
    final deviceId = (m['device_id'] ?? '').toString().trim();
    final keyRaw = (m['key'] ?? '').toString().trim();
    if (deviceId.isEmpty || keyRaw.isEmpty) {
      throw const FormatException('Missing device_id or key in sync.json');
    }
    final key = CryptoEnvelope.decodeBase64Url(keyRaw);
    if (key.length != 32) {
      throw const FormatException('Invalid sync key length in sync.json');
    }
    final rawRelay = (m['relay_url'] ?? kDefaultRelayUrl).toString().trim();
    return SyncIdentity(
      deviceId: deviceId,
      key: key,
      relayUrl: rawRelay.isEmpty ? kDefaultRelayUrl : rawRelay,
      relayEnabled: m['relay_enabled'] != false,
      createdAt: (m['created_at'] as num?)?.toInt() ??
          (DateTime.now().millisecondsSinceEpoch ~/ 1000),
    );
  }
}

/// Atomically loads and persists `%APPDATA%\Flex T\sync.json`.
class SyncStore {
  SyncStore({String? filePath}) : filePath = filePath ?? defaultSyncPath();

  final String filePath;

  static String defaultSyncPath() {
    final appData = Platform.environment['APPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.current.path;
    return p.join(appData, 'Flex T', 'sync.json');
  }

  Future<SyncIdentity> load() async {
    final file = File(filePath);
    if (file.existsSync()) {
      try {
        final raw = jsonDecode(await file.readAsString());
        if (raw is Map<String, dynamic>) {
          return SyncIdentity.fromJson(raw);
        }
      } catch (_) {}
    }
    final created = SyncIdentity.generate();
    await save(created);
    return created;
  }

  Future<void> save(SyncIdentity identity) async {
    final file = File(filePath);
    final dir = file.parent;
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    final tmp = File('$filePath.tmp');
    await tmp.writeAsString(
      '${const JsonEncoder.withIndent('  ').convert(identity.toJson())}\n',
    );
    if (file.existsSync()) {
      try {
        await file.delete();
      } catch (_) {}
    }
    await tmp.rename(filePath);
  }

  Future<SyncIdentity> regenerate({
    String? relayUrl,
    bool? relayEnabled,
  }) async {
    SyncIdentity? existing;
    try {
      final file = File(filePath);
      if (file.existsSync()) {
        final raw = jsonDecode(await file.readAsString());
        if (raw is Map<String, dynamic>) {
          existing = SyncIdentity.fromJson(raw);
        }
      }
    } catch (_) {}

    final fresh = SyncIdentity.generate(
      relayUrl: relayUrl ?? existing?.relayUrl ?? kDefaultRelayUrl,
      relayEnabled: relayEnabled ?? existing?.relayEnabled ?? true,
    );
    await save(fresh);
    return fresh;
  }
}
