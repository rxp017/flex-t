import 'dart:convert';
import 'dart:io';

import 'package:flex_core/flex_core.dart';
import 'package:flex_t/sync/web_bridge_server.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  HttpOverrides? prevOverrides;

  setUpAll(() {
    prevOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
  });

  tearDownAll(() {
    HttpOverrides.global = prevOverrides;
  });

  group('WebBridgeServer security & ingestion', () {
    late Directory tmpDir;
    late WebBridgeServer bridge;
    late HttpClient client;
    var ingestCallbackCount = 0;

    setUp(() async {
      tmpDir = await Directory.systemTemp.createTemp('flex_t_web_bridge_test_');
      ingestCallbackCount = 0;
      bridge = await WebBridgeServer.start(
        port: 0,
        webUsageRoot: p.join(tmpDir.path, 'web_usage'),
        onIngested: () => ingestCallbackCount++,
      );
      client = HttpClient();
    });

    tearDown(() async {
      client.close(force: true);
      await bridge.close();
      if (tmpDir.existsSync()) {
        try {
          tmpDir.deleteSync(recursive: true);
        } catch (_) {}
      }
    });

    Future<(int, Map<String, dynamic>)> sendReq(
      String method,
      String path, {
      Map<String, String> headers = const {},
      Object? jsonBody,
    }) async {
      final uri = Uri.parse('http://127.0.0.1:${bridge.actualPort}$path');
      final req = await client.openUrl(method, uri);
      headers.forEach((k, v) => req.headers.set(k, v));
      if (jsonBody != null) {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(jsonBody));
      }
      final res = await req.close();
      final bodyStr = await utf8.decoder.bind(res).join();
      final decoded = bodyStr.trim().isEmpty
          ? <String, dynamic>{}
          : Map<String, dynamic>.from(jsonDecode(bodyStr) as Map);
      return (res.statusCode, decoded);
    }

    test('rejects http/https page Origin with 403', () async {
      final (code, body) = await sendReq(
        'GET',
        '/v1/ext/status',
        headers: {
          'Origin': 'https://evil.example',
          'X-FlexT-Extension': '1',
        },
      );
      expect(code, HttpStatus.forbidden);
      expect(body['error'], 'origin_forbidden');
    });

    test('rejects missing X-FlexT-Extension header with 403', () async {
      final (code, body) = await sendReq(
        'GET',
        '/v1/ext/status',
        headers: {
          'Origin': 'chrome-extension://abcdefghijklmnop',
        },
      );
      expect(code, HttpStatus.forbidden);
      expect(body['error'], 'extension_header_required');
    });

    test('accepts extension status, strips raw text on ingest, updates watermarks & feeds WebChatsPlugin', () async {
      final extHeaders = {
        'Origin': 'chrome-extension://abcdefghijklmnop',
        'X-FlexT-Extension': '1',
      };

      final (statusCode, statusBody) = await sendReq(
        'GET',
        '/v1/ext/status',
        headers: extHeaders,
      );
      expect(statusCode, HttpStatus.ok);
      expect(statusBody['ok'], true);
      expect(statusBody['app'], 'flex_t');
      expect(bridge.extensionSeen, true);

      // Ingest a ChatGPT conversation payload that maliciously/accidentally
      // includes extra raw prompt/reply text fields; server MUST strip them!
      const secretPrompt = 'SUPER_SECRET_USER_PROMPT_NEVER_PERSIST';
      const secretReply = 'SUPER_SECRET_ASSISTANT_REPLY_NEVER_PERSIST';
      final (ingestCode, ingestBody) = await sendReq(
        'POST',
        '/v1/ext/ingest',
        headers: extHeaders,
        jsonBody: {
          'provider': 'chatgpt_web',
          'account': {
            'key': 'demo@example.com',
            'email': 'demo@example.com',
            'label': 'demo@example.com',
          },
          'conversations': [
            {
              'conv_id': 'gpt-conv-42',
              'title': 'Hero render & script',
              'raw_prompt': secretPrompt,
              'first_ts': 1797000000,
              'last_ts': 1797000120,
              'updated_at': 1797000120,
              'turns': [
                {
                  'step': 'msg-1',
                  'ts': 1797000030,
                  'model': 'o3',
                  'effort': 'High',
                  'input': 420,
                  'cache_read': 0,
                  'output': 2850,
                  'thinking': 1100,
                  'user_text': secretPrompt,
                  'assistant_text': secretReply,
                },
                {
                  'step': 'msg-2',
                  'ts': 1797000120,
                  'model': 'gpt-4o',
                  'input': 180,
                  'cache_read': 1600,
                  'output': 640,
                  'thinking': 0,
                },
              ],
              'tool_counts': {
                'Images generated': 1,
                'Code blocks generated': 2,
                'Files generated': 1,
              },
            },
          ],
        },
      );

      expect(ingestCode, HttpStatus.ok);
      expect(ingestBody['ok'], true);
      expect(ingestBody['accepted'], 1);
      expect(bridge.totalSyncedChats, 1);
      expect(bridge.connectedProviders, contains('chatgpt_web'));

      // Verify watermark endpoint reports updated_at for gpt-conv-42
      final (wmCode, wmBody) = await sendReq(
        'GET',
        '/v1/ext/watermarks?provider=chatgpt_web',
        headers: extHeaders,
      );
      expect(wmCode, HttpStatus.ok);
      expect((wmBody['watermarks'] as Map)['gpt-conv-42'], 1797000120);

      // Verify zero raw text exists anywhere on disk in web_usage/
      final ledgerFile = File(
        p.join(tmpDir.path, 'web_usage', 'chatgpt_web', 'gpt-conv-42.json'),
      );
      expect(ledgerFile.existsSync(), true);
      final diskContents = ledgerFile.readAsStringSync();
      expect(diskContents.contains(secretPrompt), false);
      expect(diskContents.contains(secretReply), false);

      // Verify debounce triggers onIngested callback
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(ingestCallbackCount, greaterThanOrEqualTo(1));

      // Verify WebChatsPlugin + FlexEngine reads the exact ingested tokens & tools
      final plugin = WebChatsPlugin.chatgpt(
        baseDir: p.join(tmpDir.path, 'web_usage'),
      );
      final db = FlexIndexDb.openInMemory();
      addTearDown(db.close);
      final engine = FlexEngine(
        indexDb: db,
        plugins: [plugin],
        settings: const FlexSettings(enabledSources: {'chatgpt_web'}),
      );
      final res = await engine.scanAll();
      final view = res.snapshot.viewFor('chatgpt_web');
      expect(view.totals.tokens, 420 + 2850 + 180 + 1600 + 640);
      expect(view.chats.length, 1);
      expect(
        view.tools.any((t) => t.name == 'Images generated' && t.count == 1),
        true,
      );
    });
  });
}
