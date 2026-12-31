import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flex_core/flex_core.dart';
import 'package:flex_t/sync/web_export_importer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('WebExportImporter offline .zip / .json archive import', () {
    test('imports ChatGPT export .zip cleanly with zero raw text persisted and ingests via WebChatsPlugin', () async {
      final tmp = Directory.systemTemp.createTempSync('flex_export_gpt_');
      addTearDown(() => tmp.deleteSync(recursive: true));

      final webRoot = p.join(tmp.path, 'web_usage');
      final conversations = [
        {
          'conversation_id': 'gpt-exp-1',
          'title': 'Secret Roadmap Chat',
          'create_time': 1797100000,
          'update_time': 1797100400,
          'default_model_slug': 'gpt-4o',
          'mapping': {
            'root': {'id': 'root', 'parent': null, 'children': ['u1'], 'message': null},
            'u1': {
              'id': 'u1',
              'parent': 'root',
              'children': ['a1'],
              'message': {
                'author': {'role': 'user'},
                'create_time': 1797100010,
                'content': {
                  'content_type': 'text',
                  'parts': ['CONFIDENTIAL_PROMPT_TEXT_NEVER_SAVE_TO_DISK'],
                },
                'metadata': {},
              },
            },
            'a1': {
              'id': 'a1',
              'parent': 'u1',
              'children': ['u2'],
              'message': {
                'author': {'role': 'assistant'},
                'create_time': 1797100020,
                'content': {
                  'content_type': 'text',
                  'parts': [
                    'CONFIDENTIAL_REPLY_BODY\n```python\nprint("hello")\n```',
                  ],
                },
                'metadata': {'model_slug': 'o3', 'finished_duration_sec': 10},
              },
            },
            'u2': {
              'id': 'u2',
              'parent': 'a1',
              'children': ['a2'],
              'message': {
                'author': {'role': 'user'},
                'create_time': 1797100300,
                'content': {'content_type': 'text', 'parts': ['Follow up question']},
                'metadata': {},
              },
            },
            'a2': {
              'id': 'a2',
              'parent': 'u2',
              'children': [],
              'message': {
                'author': {'role': 'assistant'},
                'create_time': 1797100350,
                'content': {'content_type': 'text', 'parts': ['Short follow-up answer.']},
                'metadata': {'model_slug': 'gpt-4o'},
              },
            },
          },
        },
      ];

      final archive = Archive()
        ..addFile(ArchiveFile.string('conversations.json', jsonEncode(conversations)));
      final zipFile = File(p.join(tmp.path, 'chatgpt_export.zip'))
        ..writeAsBytesSync(ZipEncoder().encode(archive));

      final result = await WebExportImporter.importFile(
        zipFile.path,
        webUsageRoot: webRoot,
      );

      expect(result.provider, 'chatgpt_web');
      expect(result.importedChats, 1);
      expect(result.totalTokens, greaterThan(850));

      // Verify zero raw prompt or assistant reply text leaked to disk
      final ledgerFile = File(p.join(webRoot, 'chatgpt_web', 'gpt-exp-1.json'));
      expect(ledgerFile.existsSync(), isTrue);
      final written = ledgerFile.readAsStringSync();
      expect(written.contains('CONFIDENTIAL_PROMPT_TEXT'), isFalse);
      expect(written.contains('CONFIDENTIAL_REPLY_BODY'), isFalse);

      // Verify WebChatsPlugin ingests the imported ledger cleanly into FlexEngine
      final db = FlexIndexDb.openInMemory();
      addTearDown(db.close);
      final engine = FlexEngine(
        indexDb: db,
        plugins: [WebChatsPlugin.chatgpt(baseDir: webRoot)],
        settings: const FlexSettings(enabledSources: {'chatgpt_web'}),
      );
      final scan = await engine.scanAll(now: 1797101000);
      final view = scan.snapshot.viewFor('chatgpt_web');
      expect(view.totals.tokens, result.totalTokens);
      expect(view.chats.length, 1);
      expect(view.models.map((m) => m.name), containsAll(['OpenAI o3', 'GPT-4o']));
      expect(view.tools.any((t) => t.name == 'Code blocks generated' && t.count >= 1), isTrue);
    });

    test('imports Claude conversations.json with Extended Thinking & Artifacts and zero raw text', () async {
      final tmp = Directory.systemTemp.createTempSync('flex_export_claude_');
      addTearDown(() => tmp.deleteSync(recursive: true));

      final webRoot = p.join(tmp.path, 'web_usage');
      final claudeExport = [
        {
          'uuid': 'claude-exp-1',
          'name': 'Architecture Review',
          'model': 'claude-sonnet-4-5-20250929',
          'created_at': '2026-12-20T10:00:00Z',
          'updated_at': '2026-12-20T10:05:00Z',
          'chat_messages': [
            {
              'uuid': 'm1',
              'sender': 'human',
              'created_at': '2026-12-20T10:00:00Z',
              'text': 'PRIVATE_CLAUDE_PROMPT_DO_NOT_PERSIST',
              'attachments': [
                {'file_name': 'spec.md', 'file_size': 1200, 'extracted_content': 'PRIVATE_SPEC_DATA'},
              ],
            },
            {
              'uuid': 'm2',
              'sender': 'assistant',
              'created_at': '2026-12-20T10:01:00Z',
              'content': [
                {'type': 'thinking', 'thinking': 'PRIVATE_THINKING_TRACE_HERE'},
                {
                  'type': 'tool_use',
                  'name': 'artifacts',
                  'input': {'content': 'export function Diagram() { return null; }'},
                },
                {'type': 'text', 'text': 'PRIVATE_ASSISTANT_RESPONSE_TEXT'},
              ],
            },
          ],
        },
      ];

      final jsonFile = File(p.join(tmp.path, 'conversations.json'))
        ..writeAsStringSync(jsonEncode(claudeExport));

      final result = await WebExportImporter.importFile(
        jsonFile.path,
        webUsageRoot: webRoot,
      );

      expect(result.provider, 'claude_web');
      expect(result.importedChats, 1);
      expect(result.totalTokens, greaterThan(40));

      final written = File(p.join(webRoot, 'claude_web', 'claude-exp-1.json')).readAsStringSync();
      expect(written.contains('PRIVATE_CLAUDE_PROMPT'), isFalse);
      expect(written.contains('PRIVATE_THINKING_TRACE'), isFalse);
      expect(written.contains('PRIVATE_ASSISTANT_RESPONSE'), isFalse);
      expect(written.contains('PRIVATE_SPEC_DATA'), isFalse);

      final db = FlexIndexDb.openInMemory();
      addTearDown(db.close);
      final engine = FlexEngine(
        indexDb: db,
        plugins: [WebChatsPlugin.claude(baseDir: webRoot)],
        settings: const FlexSettings(enabledSources: {'claude_web'}),
      );
      final scan = await engine.scanAll();
      final view = scan.snapshot.viewFor('claude_web');
      expect(view.totals.tokens, result.totalTokens);
      expect(view.totals.thinking, greaterThan(0));
      expect(view.tools.any((t) => t.name == 'Files generated' && t.count == 1), isTrue);
    });
  });
}
