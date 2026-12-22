import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flex_core/flex_core.dart';
import 'package:flex_t/demo/demo_data.dart';
import 'package:flex_t/sync/lan_server.dart';
import 'package:flex_t/sync/sync_service.dart';
import 'package:flex_t/sync/sync_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final snap = buildDemoSnapshot();
  final fixedKey = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
  final identity = SyncIdentity(
    deviceId: '11111111-2222-4333-8444-555555555555',
    key: fixedKey,
    relayUrl: 'https://relay.example.test',
    relayEnabled: true,
    createdAt: 1797900000,
  );

  test('sync payload seal -> open roundtrip preserves lifetime and metadata',
      () async {
    final sealedJson = await SyncService.buildSealedEnvelope(
      snapshot: snap,
      identity: identity,
      lanIps: const ['192.168.1.42'],
      port: 47615,
      pcName: 'TEST-PC',
    );

    final envelope = jsonDecode(sealedJson) as Map<String, dynamic>;
    expect(envelope['v'], 1);
    expect(envelope['n'], isA<String>());
    expect(envelope['c'], isA<String>());

    final opened = await CryptoEnvelope.openJson(envelope, fixedKey);
    expect(opened['kind'], 'flext.snapshot');
    expect(opened['v'], 1);
    expect(opened['pc'], 'TEST-PC');
    expect(opened['port'], 47615);
    expect(opened['lan_ips'], ['192.168.1.42']);

    final restored = Snapshot.fromJson(
      Map<String, dynamic>.from(opened['snapshot'] as Map),
    );
    expect(restored.viewFor('all').totals.tokens, 2486913507);
    expect(restored.viewFor('antigravity').totals.tokens, 1604382915);
    final codexSrc = restored
        .viewFor('all')
        .sources
        .firstWhere((s) => s.id == 'codex');
    expect(codexSrc.tokens, 731055240);
    final claudeSrc = restored
        .viewFor('all')
        .sources
        .firstWhere((s) => s.id == 'claude_code');
    expect(claudeSrc.tokens, 151475352);
  });

  test(
      'LanServer serves 503 without envelope, 404 on wrong channel, 200 with decryptable envelope',
      () async {
    final prevOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = prevOverrides);

    var servedCount = 0;
    final server = await LanServer.start(
      port: 0,
      bindAddress: InternetAddress.loopbackIPv4,
      onServed: () => servedCount++,
    );
    addTearDown(() => server.close());

    final port = server.actualPort;
    expect(port, greaterThan(0));

    final channel = await CryptoEnvelope.deriveChannel(
      identity.key,
      identity.deviceId,
    );
    server.setChannel(channel);

    final client = HttpClient();
    addTearDown(() => client.close(force: true));

    Future<(int, String)> getPath(String path) async {
      final req = await client.getUrl(Uri.parse('http://127.0.0.1:$port$path'));
      final resp = await req.close();
      final body = await utf8.decodeStream(resp);
      return (resp.statusCode, body);
    }

    // 1. Ping -> 200
    final (pingCode, pingBody) = await getPath('/v1/ping');
    expect(pingCode, 200);
    final pingJson = jsonDecode(pingBody) as Map<String, dynamic>;
    expect(pingJson['app'], 'flex_t');

    // 2. No envelope yet -> 503
    final (noEnvCode, _) = await getPath('/v1/snapshot?c=$channel');
    expect(noEnvCode, 503);

    // 3. Wrong channel -> 404
    final (wrongCode, _) = await getPath('/v1/snapshot?c=wrongchannel');
    expect(wrongCode, 404);

    // 4. Missing channel -> 404
    final (missingCode, _) = await getPath('/v1/snapshot');
    expect(missingCode, 404);

    // 5. Publish sealed envelope -> 200 and decrypts cleanly
    final sealed = await SyncService.buildSealedEnvelope(
      snapshot: snap,
      identity: identity,
      lanIps: const ['127.0.0.1'],
      port: port,
      pcName: 'UNIT-PC',
    );
    server.updateEnvelope(channel: channel, envelopeJson: sealed);

    final (okCode, okBody) = await getPath('/v1/snapshot?c=$channel');
    expect(okCode, 200);
    expect(servedCount, 1);

    final env = jsonDecode(okBody) as Map<String, dynamic>;
    final opened = await CryptoEnvelope.openJson(env, fixedKey);
    final restored = Snapshot.fromJson(
      Map<String, dynamic>.from(opened['snapshot'] as Map),
    );
    expect(restored.viewFor('all').totals.tokens, 2486913507);

    // 6. Wrong channel still -> 404 even when envelope exists
    final (wrongCode2, _) = await getPath('/v1/snapshot?c=stillwrong');
    expect(wrongCode2, 404);
  });
}
