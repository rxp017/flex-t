import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flex_core/flex_core.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';
import 'package:zstd_neo/zstd_neo.dart';

Uint8List encodeVarint(int n) {
  final out = <int>[];
  var v = n;
  while (true) {
    final b = v & 0x7F;
    v >>= 7;
    if (v != 0) {
      out.add(b | 0x80);
    } else {
      out.add(b);
      break;
    }
  }
  return Uint8List.fromList(out);
}

Uint8List encodeVarintField(int fieldNum, int val) {
  final b = BytesBuilder()
    ..add(encodeVarint((fieldNum << 3) | 0))
    ..add(encodeVarint(val));
  return b.toBytes();
}

Uint8List encodeBytesField(int fieldNum, List<int> data) {
  final b = BytesBuilder()
    ..add(encodeVarint((fieldNum << 3) | 2))
    ..add(encodeVarint(data.length))
    ..add(data);
  return b.toBytes();
}

Uint8List makeStepMeta(
  int tsSec, {
  int? inp,
  int? out,
  int? cache,
  int? visible,
  int? thinking,
}) {
  final tsBlob = BytesBuilder()
    ..add(encodeVarintField(1, tsSec))
    ..add(encodeVarintField(2, 0));
  final parts = BytesBuilder()..add(encodeBytesField(1, tsBlob.toBytes()));
  if (inp != null || out != null || cache != null) {
    final u = BytesBuilder();
    if (inp != null) u.add(encodeVarintField(2, inp));
    if (out != null) u.add(encodeVarintField(3, out));
    if (cache != null) u.add(encodeVarintField(5, cache));
    if (visible != null) u.add(encodeVarintField(9, visible));
    if (thinking != null) u.add(encodeVarintField(10, thinking));
    parts.add(encodeBytesField(9, u.toBytes()));
  }
  return parts.toBytes();
}

Uint8List makeGenMeta(
  int inp,
  int out,
  int cache, {
  String? modelId,
  String? displayName,
}) {
  final u = BytesBuilder()
    ..add(encodeVarintField(2, inp))
    ..add(encodeVarintField(3, out))
    ..add(encodeVarintField(5, cache));
  final inner = BytesBuilder()..add(encodeBytesField(4, u.toBytes()));
  if (modelId != null) {
    inner.add(encodeBytesField(19, utf8.encode(modelId)));
  }
  if (displayName != null) {
    inner.add(encodeBytesField(21, utf8.encode(displayName)));
  }
  return encodeBytesField(1, inner.toBytes());
}

void createAgConvDb(
  String dbPath,
  List<(int, int, Uint8List)> steps,
  List<Uint8List> gens,
) {
  final db = sqlite3.open(dbPath);
  try {
    db.execute(
      'CREATE TABLE steps (idx INTEGER PRIMARY KEY, step_type INTEGER, status INTEGER, metadata BLOB)',
    );
    db.execute(
      'CREATE TABLE gen_metadata (idx INTEGER PRIMARY KEY, data BLOB, size INTEGER)',
    );
    for (final (idx, st, meta) in steps) {
      db.execute(
        'INSERT INTO steps (idx, step_type, status, metadata) VALUES (?, ?, 0, ?)',
        [idx, st, meta],
      );
    }
    for (var i = 0; i < gens.length; i++) {
      db.execute(
        'INSERT INTO gen_metadata (idx, data, size) VALUES (?, ?, ?)',
        [i, gens[i], gens[i].length],
      );
    }
  } finally {
    db.close();
  }
}

void createAgSummariesDb(String dbPath, List<List<Object?>> rows) {
  final db = sqlite3.open(dbPath);
  try {
    db.execute('''
      CREATE TABLE conversation_summaries (
        conversation_id TEXT,
        title TEXT,
        preview TEXT,
        workspace_uris TEXT,
        agent_name TEXT,
        parent_conversation_id TEXT,
        last_modified_time TEXT,
        raw_summary BLOB
      )
    ''');
    for (final r in rows) {
      db.execute(
        'INSERT INTO conversation_summaries VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        r,
      );
    }
  } finally {
    db.close();
  }
}

void createCodexStateDb(String dbPath, List<List<Object?>> rows) {
  final db = sqlite3.open(dbPath);
  try {
    db.execute('''
      CREATE TABLE threads (
        id TEXT PRIMARY KEY,
        title TEXT,
        first_user_message TEXT,
        cwd TEXT,
        model TEXT,
        reasoning_effort TEXT,
        creator_account_id TEXT,
        attached_thread_parent_id TEXT
      )
    ''');
    for (final r in rows) {
      db.execute(
        'INSERT INTO threads VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        r,
      );
    }
  } finally {
    db.close();
  }
}

void main() {
  group('ModelNameParser & ProtobufLite', () {
    test('parses display names, Antigravity IDs, Codex IDs, and Claude IDs', () {
      expect(ModelNameParser.parse('Gemini 4 Carbon (High)'), ('Gemini Carbon', 'High'));
      expect(ModelNameParser.parse('claude-opus-5-5-high'), ('Claude Opus 5.5', 'High'));
      expect(ModelNameParser.parse('gemini-4-neon-xhigh'), ('Gemini Neon', 'XHigh'));
      expect(
        ModelNameParser.parse('gemini-4-hydrogen-tiered-high'),
        ('Gemini Hydrogen', 'High'),
      );
      expect(ModelNameParser.parse('Gemini Helium (Extra High)'), ('Gemini Helium', 'XHigh'));
      expect(ModelNameParser.parse('Gemini NeonHigh'), ('Gemini Neon', 'High'));
      expect(ModelNameParser.parse('Geminihelium'), ('Gemini Helium', null));
      expect(ModelNameParser.parse('GPT-6 T Mini Mini'), ('GPT-6 T Mini', null));
      expect(ModelNameParser.parse('MODEL_PLACEHOLDER_M535'), ('Other / system', null));
      expect(ModelNameParser.parse('gpt-6.1-sol'), ('GPT-6.1 Sol', null));
      expect(ModelNameParser.parse('claude-sonnet-4-5-20250929'), ('Claude Sonnet 4.5', null));
      expect(ModelNameParser.parse(null), ('Other / system', null));
    });

    test('computes verified 2026 API pricing across Gemini, Claude 4/5, and GPT-5/6 families', () {
      double oneM(String m, {int inp = 1000000, int cr = 0, int cw = 0, int out = 0}) =>
          PricingRule.costUsd(
            model: m,
            input: inp,
            cacheRead: cr,
            cacheWrite: cw,
            output: out,
          );

      // Gemini elemental & 3.8 Flash
      expect(oneM('Gemini Neon', inp: 1000000, cr: 1000000, out: 1000000), closeTo(18.15, 1e-6));
      expect(oneM('Gemini Carbon', inp: 1000000, cr: 1000000, out: 1000000), closeTo(24.20, 1e-6));
      expect(oneM('Gemini Helium', inp: 1000000, cr: 1000000, out: 1000000), closeTo(9.075, 1e-6));
      expect(oneM('Gemini 3.8 Flash', inp: 1000000, cr: 1000000, out: 1000000), closeTo(4.575, 1e-6));

      // Claude 5.x vs 4.x differentiation
      expect(oneM('Claude Opus 5.5', inp: 1000000, cr: 1000000, cw: 1000000, out: 1000000), closeTo(29.20, 1e-6));
      expect(oneM('Claude Opus 4.5', inp: 1000000, cr: 1000000, cw: 1000000, out: 1000000), closeTo(36.75, 1e-6));
      expect(oneM('Claude Sonnet 5.5', inp: 1000000, cr: 1000000, cw: 1000000, out: 1000000), closeTo(14.60, 1e-6));
      expect(oneM('Claude Sonnet 4.6', inp: 1000000, cr: 1000000, cw: 1000000, out: 1000000), closeTo(22.05, 1e-6));

      // GPT-6 / GPT-5.6 families
      expect(oneM('GPT-6.3 Astra', inp: 1000000, cr: 1000000, out: 1000000), closeTo(48.40, 1e-6));
      expect(oneM('GPT-6.1 Sol', inp: 1000000, cr: 1000000, out: 1000000), closeTo(12.10, 1e-6));
      expect(oneM('GPT-5.6 Sol', inp: 1000000, cr: 1000000, out: 1000000), closeTo(24.40, 1e-6));
      expect(oneM('GPT-5.6 Terra', inp: 1000000, cr: 1000000, out: 1000000), closeTo(14.20, 1e-6));
      expect(oneM('GPT-6 Luna', inp: 1000000, cr: 1000000, out: 1000000), closeTo(0.61, 1e-6));
      expect(oneM('GPT-5.6 T Mini', inp: 1000000, cr: 1000000, out: 1000000), closeTo(2.275, 1e-6));
    });

    test('throws ProtoException on invalid wire type and safely skips in decoders', () {
      final bad = Uint8List.fromList([(1 << 3) | 3]);
      expect(() => parseFields(bad), throwsA(isA<ProtoException>()));
      expect(decodeStepMeta(bad), (null, null));
      expect(decodeGenMeta(bad), (null, null, null));
    });
  });

  group('Antigravity plugin + IDE deduplication', () {
    test('merges DB+transcript, dedupes App+IDE shared conv, filters IDE-only conv', () async {
      final tmp = Directory.systemTemp.createTempSync('flex_ag_test_');
      addTearDown(() => tmp.deleteSync(recursive: true));

      final appDir = p.join(tmp.path, 'antigravity');
      final ideDir = p.join(tmp.path, 'antigravity-ide');
      Directory(p.join(appDir, 'conversations')).createSync(recursive: true);
      Directory(p.join(appDir, 'brain', 'conv-1', '.system_generated', 'logs'))
          .createSync(recursive: true);
      Directory(p.join(ideDir, 'conversations')).createSync(recursive: true);

      final accFile = File(p.join(tmp.path, 'google_accounts.json'));
      accFile.writeAsStringSync(jsonEncode({'active': 'dev@example.com', 'old': []}));

      final day1 = DateTime(2026, 12, 18, 10, 0).millisecondsSinceEpoch ~/ 1000;
      final day2 = DateTime(2026, 12, 19, 14, 0).millisecondsSinceEpoch ~/ 1000;
      final day3 = DateTime(2026, 12, 20, 2, 0).millisecondsSinceEpoch ~/ 1000;
      final nowTs = DateTime(2026, 12, 21, 12, 0).millisecondsSinceEpoch / 1000.0;

      // Conv 1: DB + transcript + session gap split (10m session + 25m session = 1500s)
      final t0 = day1;
      final t1 = day1 + 600;
      final t2 = day1 + 2400;
      final t2b = day1 + 3120;
      final t3 = day1 + 3900;

      createAgConvDb(
        p.join(appDir, 'conversations', 'conv-1.db'),
        [
          (1, 15, makeStepMeta(t0, inp: 1000, out: 500, cache: 5000, visible: 200, thinking: 300)),
          (2, 15, makeStepMeta(t1, inp: 2000, out: 400, cache: 0, visible: 400, thinking: 0)),
          (4, 14, makeStepMeta(t2b)),
          (5, 14, makeStepMeta(t3)),
        ],
        [
          makeGenMeta(1000, 500, 5000, modelId: 'gemini-4-carbon', displayName: 'Gemini 4 Carbon (High)'),
        ],
      );

      // Duplicate copy of conv-1 in IDE root -> MUST NOT double count!
      File(p.join(appDir, 'conversations', 'conv-1.db'))
          .copySync(p.join(ideDir, 'conversations', 'conv-1.db'));

      // IDE-only conversation -> only counted when includeAntigravityIde == true
      createAgConvDb(
        p.join(ideDir, 'conversations', 'ide-only.db'),
        [(1, 15, makeStepMeta(day2, inp: 5000, out: 1000, cache: 4000))],
        [makeGenMeta(5000, 1000, 4000, modelId: 'gemini-4-neon', displayName: 'Gemini 4 Neon (High)')],
      );

      // Conv 2 on day 3 (2M tokens, Night Owl, raw_summary title fallback)
      createAgConvDb(
        p.join(appDir, 'conversations', 'conv-2.db'),
        [(1, 15, makeStepMeta(day3, inp: 500000, out: 100000, cache: 1400000))],
        [makeGenMeta(500000, 100000, 1400000, modelId: 'claude-opus-5-5-medium')],
      );

      String isoUtc(int s) =>
          DateTime.fromMillisecondsSinceEpoch(s * 1000, isUtc: true).toIso8601String();

      final trFile = File(
        p.join(appDir, 'brain', 'conv-1', '.system_generated', 'logs', 'transcript_full.jsonl'),
      );
      trFile.writeAsStringSync([
        jsonEncode({
          'step_index': 0,
          'type': 'USER_INPUT',
          'created_at': isoUtc(t0),
          'content': '<USER_REQUEST>Build app</USER_REQUEST><ADDITIONAL_METADATA>x</ADDITIONAL_METADATA>',
        }),
        jsonEncode({
          'step_index': 1,
          'type': 'PLANNER_RESPONSE',
          'created_at': isoUtc(t0),
          'model': 'gemini-4-carbon-high',
          'input_tokens': '1000',
          'cache_read_tokens': '5000',
          'output_tokens': '500',
          'tool_calls': [
            {'name': 'read_file', 'args': {'Path': r'C:\skills\flutter-expert\SKILL.md'}},
            {'name': 'view_file', 'args': {'Path': '/skills/frontend-design/skill.md'}},
          ],
        }),
        jsonEncode({
          'step_index': 2,
          'type': 'PLANNER_RESPONSE',
          'created_at': isoUtc(t1),
          'model': 'claude-opus-5-5-high',
          'input_tokens': 2000,
          'cache_read_tokens': 0,
          'output_tokens': 400,
        }),
        jsonEncode({
          'step_index': 3,
          'type': 'PLANNER_RESPONSE',
          'created_at': isoUtc(t2),
          'model': 'gemini-4-neon-xhigh',
          'input_tokens': 3000,
          'cache_read_tokens': 1000,
          'output_tokens': 600,
        }),
        '{"step_index": 99, "truncated',
      ].join('\n'));

      createAgSummariesDb(p.join(appDir, 'conversation_summaries.db'), [
        ['conv-1', 'Main Project Chat', '', '["file:///c%3A/Users/me/Speedometer"]', '', '', '2026-12-18', Uint8List(0)],
        ['conv-2', '', '', '["file:///c%3A/Users/me/Other"]', '', '', '2026-12-20', encodeBytesField(1, utf8.encode('Raw Proto Title'))],
      ]);

      final db = FlexIndexDb.openInMemory();
      addTearDown(db.close);
      final plugin = AntigravityPlugin(
        appDir: appDir,
        ideDir: ideDir,
        accountsFile: accFile.path,
        includeIde: true,
      );
      final engine = FlexEngine(
        indexDb: db,
        plugins: [plugin],
        settings: const FlexSettings(
          includeAntigravityIde: true,
          enabledSources: {'antigravity'},
        ),
      );

      final res = await engine.scanAll(now: nowTs);
      final viewWithIde = res.snapshot.viewFor('antigravity');

      // conv-1: 6500 + 2400 + 4600 = 13500 (shared in IDE -> NOT doubled!)
      // conv-2: 2000000
      // ide-only: 10000
      expect(viewWithIde.totals.tokens, 13500 + 2000000 + 10000);
      expect(viewWithIde.totals.thinking, 300); // thinking preserved, not added
      expect(viewWithIde.headline.longestStreak, 3);
      expect(viewWithIde.headline.currentStreak, 3);
      expect(viewWithIde.headline.longestSessionSec, 1500);
      expect(viewWithIde.skills.explored, 2);
      expect(viewWithIde.skills.used, 2);

      final c1 = viewWithIde.chats.firstWhere((c) => c.id == 'conv-1');
      expect(c1.originMask, 3); // both app (1) and ide (2)
      expect(c1.tokens, 13500);

      final c2 = viewWithIde.chats.firstWhere((c) => c.id == 'conv-2');
      expect(c2.title, 'Raw Proto Title');

      // Now turn OFF IDE toggle -> ide-only excluded, shared conv-1 stays intact!
      engine.updateSettings(engine.settings.copyWith(includeAntigravityIde: false));
      final viewNoIde = engine.buildSnapshot(now: nowTs).viewFor('antigravity');
      expect(viewNoIde.totals.tokens, 13500 + 2000000);
      expect(viewNoIde.chats.any((c) => c.id == 'ide-only'), isFalse);
      expect(viewNoIde.chats.any((c) => c.id == 'conv-1'), isTrue);
    });

    test(
      'detects separate App and IDE accounts, dedupes .ide_migration copies, repairs v1 DB, and prompts on per-slot swap',
      () async {
        final tmp = Directory.systemTemp.createTempSync('flex_ag_dual_test_');
        addTearDown(() => tmp.deleteSync(recursive: true));

        final appDir = p.join(tmp.path, 'antigravity');
        final ideDir = p.join(tmp.path, 'antigravity-ide');
        final appRoaming = p.join(tmp.path, 'roaming_app');
        final ideRoaming = p.join(tmp.path, 'roaming_ide');

        Directory(p.join(appDir, 'conversations')).createSync(recursive: true);
        Directory(p.join(ideDir, 'conversations')).createSync(recursive: true);
        Directory(p.join(ideDir, 'brain', 'conv-migrated', '.system_generated', 'logs'))
            .createSync(recursive: true);
        Directory(appRoaming).createSync(recursive: true);
        Directory(p.join(ideRoaming, 'User', 'globalStorage'))
            .createSync(recursive: true);

        // Antigravity App roaming storage -> alice@example.com
        final appStorage = File(p.join(appRoaming, 'app_storage.json'));
        appStorage.writeAsStringSync(
          jsonEncode({
            'agy.onboarding.lastLoginUsername': 'alice@example.com',
          }),
        );

        // Antigravity IDE state.vscdb -> nested base64 userStatus protobuf for bob@example.com
        void writeIdeVscdb(String email, List<String> trajIds) {
          final vscPath = p.join(ideRoaming, 'User', 'globalStorage', 'state.vscdb');
          final vdb = sqlite3.open(vscPath);
          try {
            vdb.execute(
              'CREATE TABLE IF NOT EXISTS ItemTable (key TEXT PRIMARY KEY, value BLOB)',
            );
            final inner = encodeBytesField(1, utf8.encode('Bob Builder')) +
                encodeBytesField(2, utf8.encode(email));
            final innerB64 = base64.encode(inner);
            final outer = encodeBytesField(1, utf8.encode('userStatusSentinelKey')) +
                encodeBytesField(2, utf8.encode(innerB64));
            vdb.execute(
              'INSERT OR REPLACE INTO ItemTable (key, value) VALUES (?, ?)',
              ['antigravityUnifiedStateSync.userStatus', base64.encode(outer)],
            );
            final trajRaw = utf8.encode(trajIds.join(' '));
            vdb.execute(
              'INSERT OR REPLACE INTO ItemTable (key, value) VALUES (?, ?)',
              [
                'antigravityUnifiedStateSync.trajectorySummaries',
                base64.encode(trajRaw),
              ],
            );
          } finally {
            vdb.close();
          }
        }

        writeIdeVscdb('bob@example.com', ['conv-migrated', 'conv-shared']);

        final day1 = DateTime(2026, 12, 18, 10, 0).millisecondsSinceEpoch ~/ 1000;
        final nowTs = DateTime(2026, 12, 21, 12, 0).millisecondsSinceEpoch / 1000.0;

        // 1) Pure App chat: 10,000 tokens -> alice@example.com, originMask=1
        createAgConvDb(
          p.join(appDir, 'conversations', 'conv-app.db'),
          [(1, 15, makeStepMeta(day1, inp: 4000, out: 1000, cache: 5000))],
          [makeGenMeta(4000, 1000, 5000, modelId: 'gemini-4-neon-high')],
        );

        // 2) Migrated IDE chat (.ide_migration copied DB to appDir + .done marker, transcript only in ideDir):
        //    20,000 tokens -> MUST count strictly ONCE, originMask=2, attributed to bob@example.com
        createAgConvDb(
          p.join(ideDir, 'conversations', 'conv-migrated.db'),
          [(1, 15, makeStepMeta(day1 + 100, inp: 8000, out: 2000, cache: 10000))],
          [makeGenMeta(8000, 2000, 10000, modelId: 'gemini-4-carbon-high')],
        );
        File(p.join(ideDir, 'conversations', 'conv-migrated.db'))
            .copySync(p.join(appDir, 'conversations', 'conv-migrated.db'));
        File(p.join(ideDir, 'conversations', '.conv-migrated.done'))
            .writeAsStringSync('');
        File(
          p.join(ideDir, 'brain', 'conv-migrated', '.system_generated', 'logs', 'transcript_full.jsonl'),
        ).writeAsStringSync(
          '${jsonEncode({'step_index': 0, 'type': 'USER_INPUT', 'content': 'IDE task'})}\n',
        );

        // 3) Cross-surface chat: started in IDE (step 1 = 3,000) and continued in App (step 2 = 7,000):
        //    Step 1 repeats in both DBs -> MUST count ONCE (bob@example.com), step 2 counts ONCE (alice@example.com)
        createAgConvDb(
          p.join(ideDir, 'conversations', 'conv-shared.db'),
          [(1, 15, makeStepMeta(day1 + 200, inp: 1000, out: 500, cache: 1500))],
          [makeGenMeta(1000, 500, 1500, modelId: 'gemini-4-neon-high')],
        );
        createAgConvDb(
          p.join(appDir, 'conversations', 'conv-shared.db'),
          [
            (1, 15, makeStepMeta(day1 + 200, inp: 1000, out: 500, cache: 1500)),
            (2, 15, makeStepMeta(day1 + 400, inp: 2000, out: 1000, cache: 4000)),
          ],
          [
            makeGenMeta(1000, 500, 1500, modelId: 'gemini-4-neon-high'),
            makeGenMeta(2000, 1000, 4000, modelId: 'claude-opus-5-5-high'),
          ],
        );

        final db = FlexIndexDb.openInMemory();
        addTearDown(db.close);

        // Simulate an upgraded v0.1.0 DB where initial scan was done and everything was stamped under bob@example.com with origin_mask=3
        db.setMeta('initial_scan_done', '1');
        db.ensureAccount(
          source: 'antigravity',
          accountKey: 'antigravity:bob@example.com',
          label: 'bob@example.com',
          email: 'bob@example.com',
        );
        db.ensureAccount(
          source: 'antigravity',
          accountKey: 'antigravity:stale-cli@example.com',
          label: 'stale-cli@example.com',
          email: 'stale-cli@example.com',
        );

        final plugin = AntigravityPlugin(
          appDir: appDir,
          ideDir: ideDir,
          appRoamingDir: appRoaming,
          ideRoamingDir: ideRoaming,
          includeIde: true,
        );
        final engine = FlexEngine(
          indexDb: db,
          plugins: [plugin],
          settings: const FlexSettings(
            includeAntigravityIde: true,
            enabledSources: {'antigravity'},
          ),
        );

        final det = await plugin.detect();
        expect(det.itemCount, 3);
        expect(det.ideDetected, isTrue);
        expect(det.ideItemCount, 2);
        expect(det.summary, contains('2 deduplicated'));

        final res = await engine.scanAll(now: nowTs);
        // v2 attribution migration auto-includes both existing laptop accounts without blocking on a pending prompt
        expect(res.prompts, isEmpty);

        final viewAll = res.snapshot.viewFor('antigravity');
        // Total = 10,000 (app) + 20,000 (migrated IDE, counted ONCE) + 3,000 (shared step 1, ONCE) + 7,000 (shared step 2) = 40,000
        expect(viewAll.totals.tokens, 40000);

        final accs = {for (final a in res.snapshot.accounts) a.accountKey: a};
        expect(accs.containsKey('antigravity:stale-cli@example.com'), isFalse);
        expect(accs['antigravity:alice@example.com']?.tokens, 17000); // 10k + 7k
        expect(accs['antigravity:alice@example.com']?.status, AccountStatus.included);
        expect(accs['antigravity:bob@example.com']?.tokens, 23000); // 20k + 3k
        expect(accs['antigravity:bob@example.com']?.status, AccountStatus.included);

        final cMigrated = viewAll.chats.firstWhere((c) => c.id == 'conv-migrated');
        expect(cMigrated.originMask, 2);
        final cShared = viewAll.chats.firstWhere((c) => c.id == 'conv-shared');
        expect(cShared.originMask, 3);
        expect(cShared.tokens, 10000);

        // Toggling "Include Antigravity IDE" OFF cleanly excludes .ide_migration-mirrored IDE chat!
        engine.updateSettings(engine.settings.copyWith(includeAntigravityIde: false));
        final viewNoIde = engine.buildSnapshot(now: nowTs).viewFor('antigravity');
        expect(viewNoIde.totals.tokens, 20000); // 10k (app) + 10k (shared continued in App)
        expect(viewNoIde.chats.any((c) => c.id == 'conv-migrated'), isFalse);

        // Re-enable IDE and verify no false swap prompts on a steady rescan
        engine.updateSettings(engine.settings.copyWith(includeAntigravityIde: true));
        final steady = await engine.scanAll(now: nowTs);
        expect(steady.prompts, isEmpty);

        // Now swap Antigravity App account alice -> charlie; verify prompt fires ONLY for charlie!
        appStorage.writeAsStringSync(
          jsonEncode({
            'agy.onboarding.lastLoginUsername': 'charlie@example.com',
          }),
        );
        // Bump file mtime/size so cache invalidates immediately
        appStorage.setLastModifiedSync(DateTime.now().add(const Duration(seconds: 5)));
        final swapped = await engine.scanAll(now: nowTs);
        expect(swapped.prompts.length, 1);
        expect(swapped.prompts.first.account.accountKey, 'antigravity:charlie@example.com');
      },
    );
  });

  group('Codex plugin (records, token_count-only, zstd, incremental, auth)', () {
    test('extracts records + tc-only deltas + zstd + JWT email without storing tokens', () async {
      final tmp = Directory.systemTemp.createTempSync('flex_codex_test_');
      addTearDown(() => tmp.deleteSync(recursive: true));

      final sessDir = p.join(tmp.path, 'sessions', '2026', '12', '20');
      Directory(sessDir).createSync(recursive: true);

      // Fake auth.json with base64url JWT payload containing ONLY email
      final jwtHeader = CryptoEnvelope.encodeBase64UrlNoPad(utf8.encode('{"alg":"none"}'));
      final jwtPayload = CryptoEnvelope.encodeBase64UrlNoPad(
        utf8.encode('{"email":"alice@example.com","sub":"123"}'),
      );
      File(p.join(tmp.path, 'auth.json')).writeAsStringSync(
        jsonEncode({
          'tokens': {
            'account_id': 'acc-1111-2222',
            'id_token': '$jwtHeader.$jwtPayload.sig',
            'access_token': 'SECRET_NEVER_STORE',
          },
        }),
      );

      createCodexStateDb(p.join(tmp.path, 'state_5.sqlite'), [
        ['sess-rec', 'Codex Records Chat', 'first msg', r'C:\proj\Alpha', 'gpt-6.1-sol', 'high', 'acc-1111-2222', ''],
        ['sess-tc', 'Codex Legacy TC Chat', 'old msg', r'C:\proj\Beta', 'gpt-5.6-terra', 'medium', '', ''],
      ]);

      // 1. Plain rollout with token_usage_record (including duplicate response_id)
      final recLines = [
        jsonEncode({
          'timestamp': '2026-12-20T10:00:00Z',
          'type': 'session_meta',
          'payload': {
            'id': 'sess-rec',
            'timestamp': '2026-12-20T10:00:00Z',
            'cwd': r'C:\proj\Alpha',
            'creator_account_id': 'acc-1111-2222',
          },
        }),
        jsonEncode({
          'timestamp': '2026-12-20T10:00:10Z',
          'type': 'turn_context',
          'payload': {'model': 'gpt-6.1-sol', 'effort': 'high'},
        }),
        jsonEncode({
          'timestamp': '2026-12-20T10:00:20Z',
          'type': 'token_usage_record',
          'payload': {
            'response_id': 'resp_1',
            'model': null,
            'usage': {
              'input_tokens': 10000, // includes 7000 cached -> fresh input = 3000
              'cached_input_tokens': 7000,
              'cache_write_input_tokens': 0,
              'output_tokens': 500, // includes 200 reasoning
              'reasoning_output_tokens': 200,
              'total_tokens': 10500,
            },
          },
        }),
        // Duplicate response_id -> must be deduped!
        jsonEncode({
          'timestamp': '2026-12-20T10:00:20Z',
          'type': 'token_usage_record',
          'payload': {
            'response_id': 'resp_1',
            'usage': {
              'input_tokens': 10000,
              'cached_input_tokens': 7000,
              'cache_write_input_tokens': 0,
              'output_tokens': 500,
              'reasoning_output_tokens': 200,
              'total_tokens': 10500,
            },
          },
        }),
      ];
      final recFile = File(p.join(sessDir, 'rollout-rec.jsonl'));
      recFile.writeAsStringSync('${recLines.join('\n')}\n');

      // 2. Zstd-compressed rollout with token_count only (dup + negative reset + legacy account + rate_limits)
      final tcLines = [
        jsonEncode({
          'timestamp': '2026-12-19T08:00:00Z',
          'type': 'session_meta',
          'payload': {'id': 'sess-tc', 'timestamp': '2026-12-19T08:00:00Z', 'cwd': r'C:\proj\Beta'},
        }),
        // Event 1: total 1000 (in=800 incl 300 cached, out=200)
        jsonEncode({
          'timestamp': '2026-12-19T08:01:00Z',
          'type': 'event_msg',
          'payload': {
            'type': 'token_count',
            'info': {
              'total_token_usage': {
                'input_tokens': 800,
                'cached_input_tokens': 300,
                'cache_write_input_tokens': 0,
                'output_tokens': 200,
                'reasoning_output_tokens': 50,
              },
              'last_token_usage': {
                'input_tokens': 800,
                'cached_input_tokens': 300,
                'cache_write_input_tokens': 0,
                'output_tokens': 200,
                'reasoning_output_tokens': 50,
              },
            },
          },
        }),
        // Event 2: duplicate unchanged total -> zero delta, skipped
        jsonEncode({
          'timestamp': '2026-12-19T08:01:05Z',
          'type': 'event_msg',
          'payload': {
            'type': 'token_count',
            'info': {
              'total_token_usage': {
                'input_tokens': 800,
                'cached_input_tokens': 300,
                'cache_write_input_tokens': 0,
                'output_tokens': 200,
                'reasoning_output_tokens': 50,
              },
            },
          },
        }),
        // Event 3: counter reset lower -> uses last_token_usage (400 in incl 100 cached, 100 out = 500)
        jsonEncode({
          'timestamp': '2026-12-19T08:02:00Z',
          'type': 'event_msg',
          'payload': {
            'type': 'token_count',
            'info': {
              'total_token_usage': {
                'input_tokens': 400,
                'cached_input_tokens': 100,
                'cache_write_input_tokens': 0,
                'output_tokens': 100,
                'reasoning_output_tokens': 0,
              },
              'last_token_usage': {
                'input_tokens': 400,
                'cached_input_tokens': 100,
                'cache_write_input_tokens': 0,
                'output_tokens': 100,
                'reasoning_output_tokens': 0,
              },
            },
            'rate_limits': {
              'plan_type': 'plus',
              'primary': {'used_percent': 42.5, 'window_minutes': 300},
            },
          },
        }),
      ];
      final compressed = const ZstdCodec().encode(
        Uint8List.fromList(utf8.encode('${tcLines.join('\n')}\n')),
      );
      File(p.join(sessDir, 'rollout-tc.jsonl.zst')).writeAsBytesSync(compressed);

      final db = FlexIndexDb.openInMemory();
      addTearDown(db.close);
      final plugin = CodexPlugin(codexDir: tmp.path);
      final acc = await plugin.currentAccount();
      expect(acc?.accountKey, 'codex:acc-1111-2222');
      expect(acc?.email, 'alice@example.com');

      final engine = FlexEngine(
        indexDb: db,
        plugins: [plugin],
        settings: const FlexSettings(enabledSources: {'codex'}),
      );

      final res1 = await engine.scanAll();
      final v1 = res1.snapshot.viewFor('codex');
      // rec: 10500 (in=3000, cr=7000, out=500); tc: 1000 + 500 = 1500 -> total 12000
      expect(v1.totals.tokens, 12000);
      expect(v1.totals.input, 3000 + 500 + 300);
      expect(v1.totals.cacheRead, 7000 + 300 + 100);
      expect(v1.totals.output, 500 + 200 + 100);
      expect(v1.totals.thinking, 250);
      expect(v1.codexLimits?['limits']?['plan_type'], 'plus');

      // Append a new record incrementally to plain .jsonl and rescan
      recFile.writeAsStringSync(
        '${jsonEncode({
          'timestamp': '2026-12-20T10:01:00Z',
          'type': 'token_usage_record',
          'payload': {
            'response_id': 'resp_2',
            'model': 'gpt-6.3-astra',
            'usage': {
              'input_tokens': 2000,
              'cached_input_tokens': 500,
              'cache_write_input_tokens': 0,
              'output_tokens': 300,
              'reasoning_output_tokens': 0,
              'total_tokens': 2300,
            },
          },
        })}\n',
        mode: FileMode.append,
      );

      final res2 = await engine.scanAll();
      expect(res2.changed, isTrue);
      expect(res2.snapshot.viewFor('codex').totals.tokens, 12000 + 2300);
    });
  });

  group('Claude Code plugin', () {
    test('dedupes message.id:requestId, skips synthetic, reads summary and sidechain', () async {
      final tmp = Directory.systemTemp.createTempSync('flex_claude_test_');
      addTearDown(() => tmp.deleteSync(recursive: true));

      final projDir = p.join(tmp.path, 'projects', 'demo');
      Directory(projDir).createSync(recursive: true);

      final claudeJson = File(p.join(tmp.path, '.claude.json'));
      claudeJson.writeAsStringSync(
        jsonEncode({
          'oauthAccount': {
            'emailAddress': 'bob@example.com',
            'accountUuid': 'uuid-bob',
          },
        }),
      );

      final lines = [
        jsonEncode({
          'type': 'summary',
          'sessionId': 'cc-sess-1',
          'summary': 'Refactor Payment Pipeline',
          'timestamp': '2026-12-20T09:00:00Z',
          'cwd': r'C:\code\Payments',
        }),
        jsonEncode({
          'type': 'assistant',
          'sessionId': 'cc-sess-1',
          'requestId': 'req_1',
          'timestamp': '2026-12-20T09:01:00Z',
          'cwd': r'C:\code\Payments',
          'isSidechain': true,
          'message': {
            'id': 'msg_1',
            'model': 'claude-sonnet-4-5-20250929',
            'content': [
              {'type': 'tool_use', 'name': 'Bash'},
            ],
            'usage': {
              'input_tokens': 1000,
              'cache_creation_input_tokens': 2000,
              'cache_read_input_tokens': 5000,
              'output_tokens': 400,
            },
          },
        }),
        // Duplicate msg_1:req_1 -> deduped
        jsonEncode({
          'type': 'assistant',
          'sessionId': 'cc-sess-1',
          'requestId': 'req_1',
          'timestamp': '2026-12-20T09:01:01Z',
          'message': {
            'id': 'msg_1',
            'model': 'claude-sonnet-4-5-20250929',
            'usage': {
              'input_tokens': 1000,
              'cache_creation_input_tokens': 2000,
              'cache_read_input_tokens': 5000,
              'output_tokens': 400,
            },
          },
        }),
        // Synthetic -> skipped
        jsonEncode({
          'type': 'assistant',
          'sessionId': 'cc-sess-1',
          'requestId': 'req_syn',
          'timestamp': '2026-12-20T09:02:00Z',
          'message': {
            'id': 'msg_syn',
            'model': '<synthetic>',
            'usage': {'input_tokens': 99999, 'output_tokens': 99999},
          },
        }),
      ];
      File(p.join(projDir, 'cc-sess-1.jsonl')).writeAsStringSync('${lines.join('\n')}\n');

      final db = FlexIndexDb.openInMemory();
      addTearDown(db.close);
      final plugin = ClaudeCodePlugin(
        projectRoots: [p.join(tmp.path, 'projects')],
        claudeJsonPath: claudeJson.path,
      );
      final engine = FlexEngine(
        indexDb: db,
        plugins: [plugin],
        settings: const FlexSettings(enabledSources: {'claude_code'}),
      );

      final res = await engine.scanAll();
      final v = res.snapshot.viewFor('claude_code');
      expect(v.totals.tokens, 1000 + 2000 + 5000 + 400);
      expect(v.totals.cacheWrite, 2000);
      expect(v.totals.calls, 1);
      expect(v.chats.single.title, 'Refactor Payment Pipeline');
      expect(v.chats.single.agentName, 'sidechain');
      expect(v.tools.single.name, 'Bash');
      expect(res.snapshot.accounts.single.email, 'bob@example.com');
    });
  });

  group('AccountRegistry swap prompts', () {
    test('prompts on new account and re-prompts on swap back when excluded with ask_again', () async {
      final tmp = Directory.systemTemp.createTempSync('flex_acc_test_');
      addTearDown(() => tmp.deleteSync(recursive: true));

      final accFile = File(p.join(tmp.path, 'google_accounts.json'));
      accFile.writeAsStringSync(jsonEncode({'active': 'one@example.com', 'old': []}));

      final db = FlexIndexDb.openInMemory();
      addTearDown(db.close);
      final plugin = AntigravityPlugin(
        appDir: p.join(tmp.path, 'ag'),
        ideDir: p.join(tmp.path, 'ide'),
        accountsFile: accFile.path,
      );
      final engine = FlexEngine(
        indexDb: db,
        plugins: [plugin],
        settings: const FlexSettings(enabledSources: {'antigravity'}),
      );

      // First run: account 1 included with no blocking prompt
      final r1 = await engine.scanAll();
      expect(r1.prompts, isEmpty);
      expect(engine.accounts.listAccounts().single.status, AccountStatus.included);

      // User swaps to account 2 -> emits prompt!
      accFile.writeAsStringSync(jsonEncode({'active': 'two@example.com', 'old': ['one@example.com']}));
      final r2 = await engine.scanAll();
      expect(r2.prompts.length, 1);
      expect(r2.prompts.single.account.accountKey, 'antigravity:two@example.com');

      // User clicks "Not now" -> excluded + askAgain=true
      engine.answerAccountPrompt('antigravity', 'antigravity:two@example.com', include: false);

      // Still on account 2 -> do not nag continuously
      final r3 = await engine.scanAll();
      expect(r3.prompts, isEmpty);

      // Swap back to account 1, then swap to account 2 again -> asks again!
      accFile.writeAsStringSync(jsonEncode({'active': 'one@example.com', 'old': ['two@example.com']}));
      await engine.scanAll();
      accFile.writeAsStringSync(jsonEncode({'active': 'two@example.com', 'old': ['one@example.com']}));
      final r4 = await engine.scanAll();
      expect(r4.prompts.length, 1);
      expect(r4.prompts.single.account.accountKey, 'antigravity:two@example.com');

      // User clicks "Add" -> included permanently
      engine.answerAccountPrompt('antigravity', 'antigravity:two@example.com', include: true);
      final acc2 = engine.accounts
          .listAccounts()
          .firstWhere((a) => a.accountKey == 'antigravity:two@example.com');
      expect(acc2.status, AccountStatus.included);
      expect(acc2.askAgain, isFalse);

      // Rename account label inline
      engine.renameAccount('antigravity', 'antigravity:two@example.com', 'Work Account');
      final renamed = engine.accounts
          .listAccounts()
          .firstWhere((a) => a.accountKey == 'antigravity:two@example.com');
      expect(renamed.label, 'Work Account');
    });
  });

  group('CryptoEnvelope, PairingConfig & Snapshot JSON', () {
    test('round-trips encrypted snapshot, pairing URI, and relay keys', () async {
      final key = CryptoEnvelope.generateKey();
      final deviceId = CryptoEnvelope.generateDeviceId();
      final pairing = PairingConfig(
        deviceId: deviceId,
        key: key,
        lanIps: const ['192.168.1.42', '10.0.0.5'],
        port: 47615,
        relayUrl: 'https://flex-t-relay.example.workers.dev',
        pcName: 'MY-LAPTOP',
      );

      final parsedPairing = PairingConfig.parseUri(pairing.toUriString());
      expect(parsedPairing.deviceId, deviceId);
      expect(parsedPairing.key, key);
      expect(parsedPairing.lanIps, ['192.168.1.42', '10.0.0.5']);
      expect(parsedPairing.port, 47615);
      expect(parsedPairing.relayUrl, 'https://flex-t-relay.example.workers.dev');
      expect(parsedPairing.pcName, 'MY-LAPTOP');

      final channel = await CryptoEnvelope.deriveChannel(key, deviceId);
      final writeTok = await CryptoEnvelope.deriveWriteToken(key);
      expect(channel.length, 32);
      expect(writeTok.length, greaterThanOrEqualTo(32));

      final snap = Snapshot(
        version: 7,
        generatedAt: 1797950000.0,
        pcName: 'STUDIO-PC',
        profile: const ProfileConfig(name: 'Alex Rivera', handle: 'alexcodes'),
        accounts: const [
          AccountInfo(
            source: 'codex',
            accountKey: 'codex:abc',
            label: 'alex@example.com',
            email: 'alex@example.com',
            tokens: 123456,
            chatCount: 4,
          ),
        ],
        views: {'all': StatsView.empty(1797950000.0)},
      );

      final env = await CryptoEnvelope.sealJson(snap.toJson(), key, updatedAtSec: 1797950000);
      expect(env['v'], 1);
      final decrypted = await CryptoEnvelope.openJson(env, key);
      final restored = Snapshot.fromJson(decrypted);
      expect(restored.version, 7);
      expect(restored.profile.name, 'Alex Rivera');
      expect(restored.accounts.single.tokens, 123456);

      // Wrong key must fail authentication
      final wrongKey = CryptoEnvelope.generateKey();
      expect(
        () => CryptoEnvelope.openJson(env, wrongKey),
        throwsA(anything),
      );
    });
  });

  group('WebChatsPlugin (ChatGPT Web, Claude Web, Gemini Web)', () {
    test('indexes web ledgers, media/code generation counts, model names, and account swaps', () async {
      final tmp = Directory.systemTemp.createTempSync('flex_web_plugin_test_');
      addTearDown(() => tmp.deleteSync(recursive: true));

      final gptDir = Directory(p.join(tmp.path, 'chatgpt_web'))..createSync(recursive: true);
      final claudeDir = Directory(p.join(tmp.path, 'claude_web'))..createSync(recursive: true);
      final geminiDir = Directory(p.join(tmp.path, 'gemini_web'))..createSync(recursive: true);

      final accFile = File(p.join(gptDir.path, '_account.json'));
      accFile.writeAsStringSync(
        jsonEncode({
          'account_key': 'chatgpt_web:alex@example.com',
          'label': 'alex@example.com',
          'email': 'alex@example.com',
        }),
      );

      final t0 = DateTime(2026, 12, 20, 11, 0).millisecondsSinceEpoch / 1000.0;
      File(p.join(gptDir.path, 'conv-gpt-1.json')).writeAsStringSync(
        jsonEncode({
          'conv_id': 'conv-gpt-1',
          'title': 'Product launch mockups & code',
          'account_key': 'chatgpt_web:alex@example.com',
          'account_label': 'alex@example.com',
          'account_email': 'alex@example.com',
          'first_ts': t0,
          'last_ts': t0 + 300,
          'turns': [
            {
              'step': 'turn-0',
              'ts': t0,
              'model': 'gpt-4o',
              'input': 300,
              'cache_read': 0,
              'output': 1850,
              'thinking': 0,
            },
            {
              'step': 'turn-1',
              'ts': t0 + 300,
              'model': 'o3-mini-high',
              'input': 200,
              'cache_read': 2150,
              'output': 2400,
              'thinking': 1500,
            },
          ],
          'tool_counts': {
            'Code blocks generated': 3,
            'Images generated': 1,
            'Files generated': 1,
          },
        }),
      );

      File(p.join(geminiDir.path, 'conv-gem-1.json')).writeAsStringSync(
        jsonEncode({
          'conv_id': 'conv-gem-1',
          'title': 'Veo promo clip',
          'first_ts': t0 + 600,
          'last_ts': t0 + 600,
          'turns': [
            {
              'step': 'turn-0',
              'ts': t0 + 600,
              'model': 'gemini-2.5-pro',
              'input': 120,
              'cache_read': 0,
              'output': 2820,
              'thinking': 500,
            },
          ],
          'tool_counts': {
            'Videos generated': 1,
          },
        }),
      );

      final db = FlexIndexDb.openInMemory();
      addTearDown(db.close);
      final engine = FlexEngine(
        indexDb: db,
        plugins: [
          WebChatsPlugin.chatgpt(baseDir: tmp.path),
          WebChatsPlugin.claude(baseDir: tmp.path),
          WebChatsPlugin.gemini(baseDir: tmp.path),
        ],
        settings: const FlexSettings(
          enabledSources: {'chatgpt_web', 'claude_web', 'gemini_web'},
        ),
      );

      expect((await WebChatsPlugin.claude(baseDir: tmp.path).detect()).installed, isFalse);
      expect((await WebChatsPlugin.chatgpt(baseDir: tmp.path).detect()).itemCount, 1);

      final first = await engine.scanAll(now: t0 + 1000);
      expect(first.prompts, isEmpty);

      final vGpt = first.snapshot.viewFor('chatgpt_web');
      expect(vGpt.totals.tokens, 300 + 1850 + 200 + 2150 + 2400);
      expect(vGpt.totals.tokensNoCache, 300 + 1850 + 200 + 2400);
      expect(vGpt.totals.thinking, 1500);
      expect(vGpt.models.map((m) => m.name), containsAll(['GPT-4o', 'OpenAI o3 Mini']));
      expect(
        {for (final t in vGpt.tools) t.name: t.count},
        {
          'Code blocks generated': 3,
          'Images generated': 1,
          'Files generated': 1,
        },
      );

      final vAll = first.snapshot.viewFor('all');
      expect(vAll.totals.tokens, 6900 + 2940);
      expect(vAll.tools.any((t) => t.name == 'Videos generated' && t.count == 1), isTrue);

      // Swap ChatGPT Web account -> prompts automatically
      accFile.writeAsStringSync(
        jsonEncode({
          'account_key': 'chatgpt_web:work@example.com',
          'label': 'work@example.com',
          'email': 'work@example.com',
        }),
      );
      final swapped = await engine.scanAll(now: t0 + 1200);
      expect(swapped.prompts.length, 1);
      expect(swapped.prompts.first.account.accountKey, 'chatgpt_web:work@example.com');
      expect(claudeDir.existsSync(), isTrue);
    });
  });

  group('v0.4.0 Orchestrator segregation & Antigravity per-step account attribution', () {
    test('segregates Orchestrator multi-model turns + subagent transcript.jsonl & rolls up parent cost', () async {
      final tmp = Directory.systemTemp.createTempSync('flex_orch_test_');
      addTearDown(() => tmp.deleteSync(recursive: true));

      final appDir = p.join(tmp.path, 'antigravity');
      final ideDir = p.join(tmp.path, 'antigravity-ide');
      final appRoaming = p.join(tmp.path, 'roaming_app');
      Directory(p.join(appDir, 'conversations')).createSync(recursive: true);
      Directory(p.join(appDir, 'brain', 'parent-orch', '.system_generated', 'logs'))
          .createSync(recursive: true);
      Directory(p.join(appDir, 'brain', 'child-sub', '.system_generated', 'logs'))
          .createSync(recursive: true);
      Directory(appRoaming).createSync(recursive: true);

      File(p.join(appRoaming, 'app_storage.json')).writeAsStringSync(
        jsonEncode({'agy.onboarding.lastLoginUsername': 'orch@example.com'}),
      );

      final t0 = DateTime(2026, 12, 22, 10, 0).millisecondsSinceEpoch ~/ 1000;
      String isoUtc(int s) =>
          DateTime.fromMillisecondsSinceEpoch(s * 1000, isUtc: true).toIso8601String();

      // Parent Orchestrator DB: gen_metadata only says "Orchestrator (Neon)" and placeholder IDs
      createAgConvDb(
        p.join(appDir, 'conversations', 'parent-orch.db'),
        [
          (1, 15, makeStepMeta(t0, inp: 100000, out: 10000, cache: 500000)),
          (2, 15, makeStepMeta(t0 + 60, inp: 200000, out: 20000, cache: 400000)),
        ],
        [
          makeGenMeta(100000, 10000, 500000, modelId: 'MODEL_PLACEHOLDER_M535', displayName: 'Orchestrator (Neon)'),
          makeGenMeta(200000, 20000, 400000, modelId: 'MODEL_PLACEHOLDER_M535', displayName: 'Orchestrator (Neon)'),
        ],
      );

      // Parent transcript_full.jsonl reveals exact underlying planning + execution models
      File(p.join(appDir, 'brain', 'parent-orch', '.system_generated', 'logs', 'transcript_full.jsonl'))
          .writeAsStringSync(
        '${[
          jsonEncode({
            'step_index': 1,
            'type': 'PLANNER_RESPONSE',
            'created_at': isoUtc(t0),
            'model': 'claude-opus-5-5-high',
            'input_tokens': 100000,
            'cache_read_tokens': 500000,
            'output_tokens': 10000,
          }),
          jsonEncode({
            'step_index': 2,
            'type': 'PLANNER_RESPONSE',
            'created_at': isoUtc(t0 + 60),
            'model': 'gemini-4-neon-xhigh',
            'input_tokens': 200000,
            'cache_read_tokens': 400000,
            'output_tokens': 20000,
          }),
        ].join('\n')}\n',
      );

      // Child subagent has ONLY transcript.jsonl (not transcript_full.jsonl) running Gemini Helium
      createAgConvDb(
        p.join(appDir, 'conversations', 'child-sub.db'),
        [(1, 15, makeStepMeta(t0 + 90, inp: 50000, out: 5000, cache: 100000))],
        [makeGenMeta(50000, 5000, 100000, modelId: 'MODEL_PLACEHOLDER_M535', displayName: 'Orchestrator (Neon)')],
      );
      File(p.join(appDir, 'brain', 'child-sub', '.system_generated', 'logs', 'transcript.jsonl'))
          .writeAsStringSync(
        '${jsonEncode({
          'step_index': 1,
          'type': 'PLANNER_RESPONSE',
          'created_at': isoUtc(t0 + 90),
          'model': 'gemini-helium-xhigh',
          'input_tokens': 50000,
          'cache_read_tokens': 100000,
          'output_tokens': 5000,
        })}\n',
      );

      createAgSummariesDb(p.join(appDir, 'conversation_summaries.db'), [
        ['parent-orch', 'Build Orchestrated Feature', '', '', '', '', '2026-12-22', Uint8List(0)],
        ['child-sub', 'Subagent Research', '', '', 'research', 'parent-orch', '2026-12-22', Uint8List(0)],
      ]);

      final db = FlexIndexDb.openInMemory();
      addTearDown(db.close);
      final engine = FlexEngine(
        indexDb: db,
        plugins: [
          AntigravityPlugin(
            appDir: appDir,
            ideDir: ideDir,
            appRoamingDir: appRoaming,
            includeIde: false,
          ),
        ],
        settings: const FlexSettings(enabledSources: {'antigravity'}),
      );

      final res = await engine.scanAll(now: (t0 + 600).toDouble());
      final view = res.snapshot.viewFor('antigravity');

      final modelNames = view.models.map((m) => m.name).toSet();
      expect(modelNames, containsAll(['Claude Opus 5.5', 'Gemini Neon', 'Gemini Helium']));
      expect(modelNames.any((n) => n.toLowerCase().contains('orchestrator')), isFalse);
      expect(modelNames.contains('Other / system'), isFalse);

      // Parent conversation rolls up subagent tokens, cost, and models
      final parentChat = view.chats.firstWhere((c) => c.id == 'parent-orch');
      expect(parentChat.children, ['child-sub']);
      expect(
        parentChat.tokensTotal,
        (100000 + 500000 + 10000) + (200000 + 400000 + 20000) + (50000 + 100000 + 5000),
      );
      expect(parentChat.models, containsAll(['Claude Opus 5.5', 'Gemini Neon', 'Gemini Helium']));
      expect(parentChat.costUsd, closeTo(view.totals.costUsd, 0.01));
    });

    test('attributes new steps in an existing Antigravity chat to the currently active account after swap', () async {
      final tmp = Directory.systemTemp.createTempSync('flex_ag_swap_conv_');
      addTearDown(() => tmp.deleteSync(recursive: true));

      final appDir = p.join(tmp.path, 'antigravity');
      final ideDir = p.join(tmp.path, 'antigravity-ide');
      final appRoaming = p.join(tmp.path, 'roaming_app');
      Directory(p.join(appDir, 'conversations')).createSync(recursive: true);
      Directory(appRoaming).createSync(recursive: true);

      final storageFile = File(p.join(appRoaming, 'app_storage.json'));
      storageFile.writeAsStringSync(
        jsonEncode({'agy.onboarding.lastLoginUsername': 'accountA@example.com'}),
      );

      final t0 = DateTime(2026, 12, 22, 12, 0).millisecondsSinceEpoch ~/ 1000;
      final convDbPath = p.join(appDir, 'conversations', 'long-chat.db');
      createAgConvDb(
        convDbPath,
        [(1, 15, makeStepMeta(t0, inp: 5000, out: 1000, cache: 4000))],
        [makeGenMeta(5000, 1000, 4000, modelId: 'gemini-4-neon-high')],
      );

      final db = FlexIndexDb.openInMemory();
      addTearDown(db.close);
      final engine = FlexEngine(
        indexDb: db,
        plugins: [
          AntigravityPlugin(
            appDir: appDir,
            ideDir: ideDir,
            appRoamingDir: appRoaming,
            includeIde: false,
          ),
        ],
        settings: const FlexSettings(enabledSources: {'antigravity'}),
      );

      // Scan 1 under Account A -> step 1 (10,000 tokens) belongs to Account A
      final r1 = await engine.scanAll(now: (t0 + 60).toDouble());
      expect(
        r1.snapshot.accounts
            .firstWhere((a) => a.accountKey == 'antigravity:accounta@example.com')
            .tokens,
        10000,
      );

      // User swaps Antigravity App to Account B and continues the EXACT SAME conversation!
      storageFile.writeAsStringSync(
        jsonEncode({'agy.onboarding.lastLoginUsername': 'accountB@example.com'}),
      );
      storageFile.setLastModifiedSync(DateTime.now().add(const Duration(seconds: 5)));

      File(convDbPath).deleteSync();
      createAgConvDb(
        convDbPath,
        [
          (1, 15, makeStepMeta(t0, inp: 5000, out: 1000, cache: 4000)),
          (2, 15, makeStepMeta(t0 + 300, inp: 15000, out: 5000, cache: 10000)),
        ],
        [
          makeGenMeta(5000, 1000, 4000, modelId: 'gemini-4-neon-high'),
          makeGenMeta(15000, 5000, 10000, modelId: 'gemini-4-neon-high'),
        ],
      );
      File(convDbPath).setLastModifiedSync(DateTime.now().add(const Duration(seconds: 10)));

      final r2 = await engine.scanAll(now: (t0 + 400).toDouble());
      expect(r2.prompts.length, 1);
      expect(r2.prompts.single.account.accountKey, 'antigravity:accountb@example.com');
      engine.answerAccountPrompt('antigravity', 'antigravity:accountb@example.com', include: true);

      final snap = engine.buildSnapshot(now: (t0 + 410).toDouble());
      final accMap = {for (final a in snap.accounts) a.accountKey: a};
      // Old step 1 stayed on Account A (10k), brand-new step 2 went to Account B (30k)!
      expect(accMap['antigravity:accounta@example.com']?.tokens, 10000);
      expect(accMap['antigravity:accountb@example.com']?.tokens, 30000);

      // Verify one-time migration repairs misattributed post-swap pure-App steps
      // Simulate Account B having an earlier anchor event at t0+200 while step 2 at t0+300 was stuck on Account A
      db.upsertEvent(
        TokenEvent(
          source: 'antigravity',
          accountKey: 'antigravity:accountb@example.com',
          conv: 'fresh-b-chat',
          step: '1',
          ts: (t0 + 200).toDouble(),
          model: 'Gemini Neon',
          input: 1000,
          cacheRead: 0,
          output: 500,
        ),
      );
      db.upsertConv(
        ConvRecord(
          source: 'antigravity',
          conv: 'fresh-b-chat',
          title: 'Fresh B Chat',
          accountKey: 'antigravity:accountb@example.com',
          originMask: 1,
          firstTs: (t0 + 200).toDouble(),
          lastTs: (t0 + 200).toDouble(),
        ),
      );
      db.db.execute(
        "UPDATE events SET account_key = 'antigravity:accounta@example.com' WHERE conv = 'long-chat' AND step = '2'",
      );
      db.setMeta('antigravity_attribution_v4', '0');
      final repaired = db.migrateCanonicalModelsAndAntigravityAccounts(
        activeAppAccountKey: 'antigravity:accountb@example.com',
      );
      expect(repaired, isTrue);
      final snapAfterRepair = engine.buildSnapshot(now: (t0 + 420).toDouble());
      final repairedMap = {for (final a in snapAfterRepair.accounts) a.accountKey: a};
      expect(repairedMap['antigravity:accounta@example.com']?.tokens, 10000);
      expect(repairedMap['antigravity:accountb@example.com']?.tokens, 31500);
    });
  });
}
