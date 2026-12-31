import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import 'models.dart';

/// Opens an external AI tool's SQLite database strictly read-only with retries.
T withReadOnlySqlite<T>(String dbPath, T Function(Database db) action) {
  SqliteException? lastErr;
  for (var attempt = 0; attempt < 3; attempt++) {
    Database? db;
    try {
      db = sqlite3.open(dbPath, mode: OpenMode.readOnly);
      db.execute('PRAGMA busy_timeout = 2000');
      return action(db);
    } on SqliteException catch (e) {
      final msg = e.message.toLowerCase();
      if (msg.contains('unable to open') || msg.contains('no such table')) {
        rethrow;
      }
      lastErr = e;
      if (attempt < 2) {
        sleep(const Duration(milliseconds: 200));
      }
    } finally {
      db?.close();
    }
  }
  throw lastErr!;
}

/// Write interface passed to plugins during `scan()`.
abstract class IndexWriter {
  FileRecord? getFile(String filePath);
  void upsertFile(FileRecord rec);
  void deleteFile(String filePath);
  List<FileRecord> listFilesForSource(String source);

  void upsertEvent(TokenEvent event, {bool ignoreIfExists = false});
  void upsertEventsBatch(List<TokenEvent> events, {bool ignoreIfExists = false});
  void upsertEventsBatchPreservingAccount(List<TokenEvent> events);
  void updateEventModelIfUnknown(
    String source,
    String conv,
    String step,
    String model,
    String? effort,
  );
  void deleteEventsForConvByStepPrefix(String source, String conv, String prefix);
  bool hasEventStep(String source, String step);
  Set<String> listConvsWithUnresolvedOrOrchestratorModels(String source);
  bool migrateCanonicalModelsAndAntigravityAccounts({
    String? activeAppAccountKey,
  });

  ConvRecord? getConv(String source, String conv);
  void upsertConv(
    ConvRecord rec, {
    bool mergeOriginMask = true,
    bool updateAccountKey = false,
  });

  void replaceConvSessions(
    String source,
    String conv,
    List<(double, double)> sessions,
  );

  void replaceToolCounts(
    String source,
    String conv,
    Map<String, int> tools,
    Map<String, int> skills,
  );

  void ensureAccount({
    required String source,
    required String accountKey,
    required String label,
    String email = '',
    double? activeTs,
    AccountStatus defaultStatus = AccountStatus.included,
  });

  void reassignConvAccountAndOrigin({
    required String source,
    required String conv,
    required String accountKey,
    required int originMask,
  });

  void pruneEmptyAccounts(
    String source, {
    Set<String> keepAccountKeys = const {},
  });

  void setMeta(String key, String value);
  String? getMeta(String key);

  void runInTransaction(void Function() body);
}

/// Flex T.'s local SQLite index database (`%APPDATA%\Flex T\index.db`).
class FlexIndexDb implements IndexWriter {
  FlexIndexDb._(this.db, this.path);

  final Database db;
  final String path;

  static FlexIndexDb open(String dbPath) {
    final dir = Directory(p.dirname(dbPath));
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    final db = sqlite3.open(dbPath);
    db.execute('PRAGMA journal_mode = WAL');
    db.execute('PRAGMA synchronous = NORMAL');
    db.execute('PRAGMA busy_timeout = 5000');
    db.execute('PRAGMA temp_store = MEMORY');
    final index = FlexIndexDb._(db, dbPath);
    index._initSchema();
    return index;
  }

  static FlexIndexDb openInMemory() {
    final db = sqlite3.openInMemory();
    final index = FlexIndexDb._(db, ':memory:');
    index._initSchema();
    return index;
  }

  static String defaultWindowsDbPath() {
    final appData = Platform.environment['APPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.current.path;
    return p.join(appData, 'Flex T', 'index.db');
  }

  void close() => db.close();

  void _initSchema() {
    db.execute('''
      CREATE TABLE IF NOT EXISTS events (
        source TEXT NOT NULL,
        account_key TEXT NOT NULL,
        conv TEXT NOT NULL,
        step TEXT NOT NULL,
        ts REAL NOT NULL,
        model TEXT NOT NULL,
        effort TEXT,
        input INTEGER NOT NULL,
        cache_read INTEGER NOT NULL,
        cache_write INTEGER NOT NULL,
        output INTEGER NOT NULL,
        thinking INTEGER NOT NULL,
        PRIMARY KEY (source, conv, step)
      );
      CREATE INDEX IF NOT EXISTS idx_events_ts ON events(ts);
      CREATE INDEX IF NOT EXISTS idx_events_source_acc ON events(source, account_key);
      CREATE INDEX IF NOT EXISTS idx_events_source_step ON events(source, step);

      CREATE TABLE IF NOT EXISTS convs (
        source TEXT NOT NULL,
        conv TEXT NOT NULL,
        title TEXT NOT NULL,
        workspace TEXT NOT NULL DEFAULT '',
        parent_id TEXT NOT NULL DEFAULT '',
        agent_name TEXT NOT NULL DEFAULT '',
        account_key TEXT NOT NULL,
        origin_mask INTEGER NOT NULL DEFAULT 1,
        first_ts REAL NOT NULL DEFAULT 0,
        last_ts REAL NOT NULL DEFAULT 0,
        PRIMARY KEY (source, conv)
      );
      CREATE INDEX IF NOT EXISTS idx_convs_source_last ON convs(source, last_ts DESC);

      CREATE TABLE IF NOT EXISTS conv_sessions (
        source TEXT NOT NULL,
        conv TEXT NOT NULL,
        start_ts REAL NOT NULL,
        end_ts REAL NOT NULL
      );
      CREATE INDEX IF NOT EXISTS idx_conv_sessions_sc ON conv_sessions(source, conv);

      CREATE TABLE IF NOT EXISTS files (
        path TEXT PRIMARY KEY,
        source TEXT NOT NULL,
        mtime INTEGER NOT NULL,
        size INTEGER NOT NULL,
        wal_mtime INTEGER NOT NULL DEFAULT 0,
        wal_size INTEGER NOT NULL DEFAULT 0,
        offset INTEGER NOT NULL DEFAULT 0,
        state_json TEXT NOT NULL DEFAULT '{}'
      );
      CREATE INDEX IF NOT EXISTS idx_files_source ON files(source);

      CREATE TABLE IF NOT EXISTS accounts (
        source TEXT NOT NULL,
        account_key TEXT NOT NULL,
        label TEXT NOT NULL,
        email TEXT NOT NULL DEFAULT '',
        status TEXT NOT NULL CHECK(status IN ('included', 'excluded', 'pending')),
        ask_again INTEGER NOT NULL DEFAULT 0,
        first_seen REAL NOT NULL,
        last_active REAL NOT NULL,
        PRIMARY KEY (source, account_key)
      );

      CREATE TABLE IF NOT EXISTS tool_counts (
        source TEXT NOT NULL,
        conv TEXT NOT NULL,
        kind TEXT NOT NULL CHECK(kind IN ('tool', 'skill')),
        name TEXT NOT NULL,
        count INTEGER NOT NULL,
        PRIMARY KEY (source, conv, kind, name)
      );
      CREATE INDEX IF NOT EXISTS idx_tool_counts_kind ON tool_counts(source, kind);

      CREATE TABLE IF NOT EXISTS meta (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      );
    ''');
  }

  @override
  void runInTransaction(void Function() body) {
    db.execute('BEGIN IMMEDIATE');
    try {
      body();
      db.execute('COMMIT');
    } catch (_) {
      try {
        db.execute('ROLLBACK');
      } catch (_) {}
      rethrow;
    }
  }

  @override
  FileRecord? getFile(String filePath) {
    final rows = db.select(
      'SELECT path, source, mtime, size, wal_mtime, wal_size, offset, state_json FROM files WHERE path = ?',
      [filePath],
    );
    if (rows.isEmpty) return null;
    final r = rows.first;
    return FileRecord(
      path: r['path'] as String,
      source: r['source'] as String,
      mtime: (r['mtime'] as num).toInt(),
      size: (r['size'] as num).toInt(),
      walMtime: (r['wal_mtime'] as num).toInt(),
      walSize: (r['wal_size'] as num).toInt(),
      offset: (r['offset'] as num).toInt(),
      stateJson: r['state_json'] as String,
    );
  }

  @override
  void upsertFile(FileRecord rec) {
    db.execute(
      '''
      INSERT INTO files (path, source, mtime, size, wal_mtime, wal_size, offset, state_json)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(path) DO UPDATE SET
        source = excluded.source,
        mtime = excluded.mtime,
        size = excluded.size,
        wal_mtime = excluded.wal_mtime,
        wal_size = excluded.wal_size,
        offset = excluded.offset,
        state_json = excluded.state_json
      ''',
      [
        rec.path,
        rec.source,
        rec.mtime,
        rec.size,
        rec.walMtime,
        rec.walSize,
        rec.offset,
        rec.stateJson,
      ],
    );
  }

  @override
  void deleteFile(String filePath) {
    db.execute('DELETE FROM files WHERE path = ?', [filePath]);
  }

  @override
  List<FileRecord> listFilesForSource(String source) {
    final rows = db.select(
      'SELECT path, source, mtime, size, wal_mtime, wal_size, offset, state_json FROM files WHERE source = ?',
      [source],
    );
    return rows
        .map(
          (r) => FileRecord(
            path: r['path'] as String,
            source: r['source'] as String,
            mtime: (r['mtime'] as num).toInt(),
            size: (r['size'] as num).toInt(),
            walMtime: (r['wal_mtime'] as num).toInt(),
            walSize: (r['wal_size'] as num).toInt(),
            offset: (r['offset'] as num).toInt(),
            stateJson: r['state_json'] as String,
          ),
        )
        .toList();
  }

  @override
  void upsertEvent(TokenEvent e, {bool ignoreIfExists = false}) {
    final verb = ignoreIfExists ? 'INSERT OR IGNORE' : 'INSERT OR REPLACE';
    db.execute(
      '''
      $verb INTO events (
        source, account_key, conv, step, ts, model, effort,
        input, cache_read, cache_write, output, thinking
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ''',
      [
        e.source,
        e.accountKey,
        e.conv,
        e.step,
        e.ts,
        e.model,
        e.effort,
        e.input,
        e.cacheRead,
        e.cacheWrite,
        e.output,
        e.thinking,
      ],
    );
  }

  @override
  void upsertEventsBatch(List<TokenEvent> events, {bool ignoreIfExists = false}) {
    if (events.isEmpty) return;
    final verb = ignoreIfExists ? 'INSERT OR IGNORE' : 'INSERT OR REPLACE';
    final stmt = db.prepare('''
      $verb INTO events (
        source, account_key, conv, step, ts, model, effort,
        input, cache_read, cache_write, output, thinking
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    ''');
    try {
      for (final e in events) {
        stmt.execute([
          e.source,
          e.accountKey,
          e.conv,
          e.step,
          e.ts,
          e.model,
          e.effort,
          e.input,
          e.cacheRead,
          e.cacheWrite,
          e.output,
          e.thinking,
        ]);
      }
    } finally {
      stmt.close();
    }
  }

  @override
  void upsertEventsBatchPreservingAccount(List<TokenEvent> events) {
    if (events.isEmpty) return;
    final stmt = db.prepare('''
      INSERT INTO events (
        source, account_key, conv, step, ts, model, effort,
        input, cache_read, cache_write, output, thinking
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(source, conv, step) DO UPDATE SET
        account_key = CASE
          WHEN events.account_key = '' OR events.account_key LIKE '%:local' OR events.account_key LIKE '%:legacy'
            THEN excluded.account_key
          ELSE events.account_key
        END,
        ts = CASE WHEN excluded.ts > 0 THEN excluded.ts ELSE events.ts END,
        model = CASE
          WHEN excluded.model != 'Other / system' AND LOWER(excluded.model) NOT LIKE '%orchestrator%'
            THEN excluded.model
          ELSE events.model
        END,
        effort = COALESCE(excluded.effort, events.effort),
        input = excluded.input,
        cache_read = excluded.cache_read,
        cache_write = excluded.cache_write,
        output = excluded.output,
        thinking = excluded.thinking
    ''');
    try {
      for (final e in events) {
        stmt.execute([
          e.source,
          e.accountKey,
          e.conv,
          e.step,
          e.ts,
          e.model,
          e.effort,
          e.input,
          e.cacheRead,
          e.cacheWrite,
          e.output,
          e.thinking,
        ]);
      }
    } finally {
      stmt.close();
    }
  }

  @override
  void updateEventModelIfUnknown(
    String source,
    String conv,
    String step,
    String model,
    String? effort,
  ) {
    db.execute(
      '''
      UPDATE events
      SET model = CASE
            WHEN (model = 'Other / system' OR LOWER(model) LIKE '%orchestrator%')
                 AND ? != 'Other / system'
                 AND LOWER(?) NOT LIKE '%orchestrator%'
              THEN ?
            ELSE model
          END,
          effort = COALESCE(effort, ?)
      WHERE source = ? AND conv = ? AND step = ?
      ''',
      [model, model, model, effort, source, conv, step],
    );
  }

  @override
  Set<String> listConvsWithUnresolvedOrOrchestratorModels(String source) {
    final rows = db.select(
      '''
      SELECT DISTINCT conv
      FROM events
      WHERE source = ?
        AND (model = 'Other / system' OR LOWER(model) LIKE '%orchestrator%' OR LOWER(model) LIKE 'model_placeholder%')
      ''',
      [source],
    );
    return rows.map((r) => (r['conv'] as String?) ?? '').where((s) => s.isNotEmpty).toSet();
  }

  @override
  bool migrateCanonicalModelsAndAntigravityAccounts({
    String? activeAppAccountKey,
  }) {
    var changed = false;

    // 1. Canonicalize historical event model names & glued effort strings once
    if (getMeta('model_normalization_v4') != '1') {
      runInTransaction(() {
        final distinctRows = db.select(
          'SELECT DISTINCT model, effort FROM events',
        );
        for (final r in distinctRows) {
          final m = (r['model'] as String?) ?? '';
          final e = r['effort'] as String?;
          if (m.isEmpty || m == 'Other / system') continue;
          final rawCombined = (e != null && e.isNotEmpty) ? '$m ($e)' : m;
          final (canonFam, canonEff) = ModelNameParser.parse(rawCombined);
          final finalEff = canonEff ?? e;
          if (canonFam != m || finalEff != e) {
            if (e == null) {
              db.execute(
                'UPDATE events SET model = ?, effort = ? WHERE model = ? AND effort IS NULL',
                [canonFam, finalEff, m],
              );
            } else {
              db.execute(
                'UPDATE events SET model = ?, effort = ? WHERE model = ? AND effort = ?',
                [canonFam, finalEff, m, e],
              );
            }
            changed = true;
          }
        }
        setMeta('model_normalization_v4', '1');
      });
    }

    // 2. Repair post-swap Antigravity pure-App events stuck on an older account
    if (getMeta('antigravity_attribution_v4') != '1' &&
        activeAppAccountKey != null &&
        activeAppAccountKey.isNotEmpty &&
        !activeAppAccountKey.endsWith(':local')) {
      final minRow = db.select(
        '''
        SELECT MIN(ts) AS min_ts
        FROM events
        WHERE source = 'antigravity' AND account_key = ? AND ts > 0
        ''',
        [activeAppAccountKey],
      );
      final minSwitchTs =
          minRow.isNotEmpty ? (minRow.first['min_ts'] as num?)?.toDouble() : null;

      runInTransaction(() {
        if (minSwitchTs != null && minSwitchTs > 0) {
          db.execute(
            '''
            UPDATE events
            SET account_key = ?
            WHERE source = 'antigravity'
              AND ts >= ?
              AND account_key != ?
              AND conv IN (
                SELECT conv FROM convs WHERE source = 'antigravity' AND origin_mask = 1
              )
            ''',
            [activeAppAccountKey, minSwitchTs, activeAppAccountKey],
          );
          db.execute(
            '''
            UPDATE convs
            SET account_key = COALESCE(
              (SELECT e.account_key FROM events e
               WHERE e.source = 'antigravity' AND e.conv = convs.conv
               ORDER BY e.ts DESC, CAST(e.step AS INTEGER) DESC
               LIMIT 1),
              convs.account_key
            )
            WHERE source = 'antigravity' AND origin_mask = 1
            ''',
          );
          changed = true;
        }
        setMeta('antigravity_attribution_v4', '1');
      });
    }

    return changed;
  }

  @override
  void deleteEventsForConvByStepPrefix(String source, String conv, String prefix) {
    db.execute(
      "DELETE FROM events WHERE source = ? AND conv = ? AND step LIKE ? ESCAPE '\\'",
      [source, conv, '${prefix.replaceAll('\\', '\\\\').replaceAll('%', '\\%').replaceAll('_', '\\_')}%'],
    );
  }

  @override
  bool hasEventStep(String source, String step) {
    final rows = db.select(
      'SELECT 1 FROM events WHERE source = ? AND step = ? LIMIT 1',
      [source, step],
    );
    return rows.isNotEmpty;
  }

  @override
  ConvRecord? getConv(String source, String conv) {
    final rows = db.select(
      '''
      SELECT source, conv, title, workspace, parent_id, agent_name,
             account_key, origin_mask, first_ts, last_ts
      FROM convs WHERE source = ? AND conv = ?
      ''',
      [source, conv],
    );
    if (rows.isEmpty) return null;
    final r = rows.first;
    return ConvRecord(
      source: r['source'] as String,
      conv: r['conv'] as String,
      title: r['title'] as String,
      workspace: r['workspace'] as String,
      parentId: r['parent_id'] as String,
      agentName: r['agent_name'] as String,
      accountKey: r['account_key'] as String,
      originMask: (r['origin_mask'] as num).toInt(),
      firstTs: (r['first_ts'] as num).toDouble(),
      lastTs: (r['last_ts'] as num).toDouble(),
    );
  }

  @override
  void upsertConv(
    ConvRecord rec, {
    bool mergeOriginMask = true,
    bool updateAccountKey = false,
  }) {
    final maskExpr = mergeOriginMask
        ? '(convs.origin_mask | excluded.origin_mask)'
        : 'excluded.origin_mask';
    final accExpr = updateAccountKey
        ? "CASE WHEN excluded.account_key != '' THEN excluded.account_key ELSE convs.account_key END"
        : "CASE WHEN convs.account_key = '' OR convs.account_key LIKE '%:legacy' OR convs.account_key LIKE '%:local' THEN excluded.account_key ELSE convs.account_key END";
    db.execute(
      '''
      INSERT INTO convs (
        source, conv, title, workspace, parent_id, agent_name,
        account_key, origin_mask, first_ts, last_ts
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(source, conv) DO UPDATE SET
        title = CASE WHEN excluded.title != '' THEN excluded.title ELSE convs.title END,
        workspace = CASE WHEN excluded.workspace != '' THEN excluded.workspace ELSE convs.workspace END,
        parent_id = CASE WHEN excluded.parent_id != '' THEN excluded.parent_id ELSE convs.parent_id END,
        agent_name = CASE WHEN excluded.agent_name != '' THEN excluded.agent_name ELSE convs.agent_name END,
        account_key = $accExpr,
        origin_mask = $maskExpr,
        first_ts = CASE
          WHEN convs.first_ts <= 0 THEN excluded.first_ts
          WHEN excluded.first_ts <= 0 THEN convs.first_ts
          ELSE MIN(convs.first_ts, excluded.first_ts)
        END,
        last_ts = MAX(convs.last_ts, excluded.last_ts)
      ''',
      [
        rec.source,
        rec.conv,
        rec.title,
        rec.workspace,
        rec.parentId,
        rec.agentName,
        rec.accountKey,
        rec.originMask,
        rec.firstTs,
        rec.lastTs,
      ],
    );
  }

  @override
  void replaceConvSessions(
    String source,
    String conv,
    List<(double, double)> sessions,
  ) {
    db.execute(
      'DELETE FROM conv_sessions WHERE source = ? AND conv = ?',
      [source, conv],
    );
    if (sessions.isEmpty) return;
    final stmt = db.prepare(
      'INSERT INTO conv_sessions (source, conv, start_ts, end_ts) VALUES (?, ?, ?, ?)',
    );
    try {
      for (final (s, e) in sessions) {
        stmt.execute([source, conv, s, e]);
      }
    } finally {
      stmt.close();
    }
  }

  @override
  void replaceToolCounts(
    String source,
    String conv,
    Map<String, int> tools,
    Map<String, int> skills,
  ) {
    db.execute(
      'DELETE FROM tool_counts WHERE source = ? AND conv = ?',
      [source, conv],
    );
    if (tools.isEmpty && skills.isEmpty) return;
    final stmt = db.prepare(
      'INSERT OR REPLACE INTO tool_counts (source, conv, kind, name, count) VALUES (?, ?, ?, ?, ?)',
    );
    try {
      for (final entry in tools.entries) {
        if (entry.value > 0) {
          stmt.execute([source, conv, 'tool', entry.key, entry.value]);
        }
      }
      for (final entry in skills.entries) {
        if (entry.value > 0) {
          stmt.execute([source, conv, 'skill', entry.key, entry.value]);
        }
      }
    } finally {
      stmt.close();
    }
  }

  @override
  void ensureAccount({
    required String source,
    required String accountKey,
    required String label,
    String email = '',
    double? activeTs,
    AccountStatus defaultStatus = AccountStatus.included,
  }) {
    final now = activeTs ?? (DateTime.now().millisecondsSinceEpoch / 1000.0);
    db.execute(
      '''
      INSERT INTO accounts (source, account_key, label, email, status, ask_again, first_seen, last_active)
      VALUES (?, ?, ?, ?, ?, 0, ?, ?)
      ON CONFLICT(source, account_key) DO UPDATE SET
        label = CASE WHEN excluded.label != '' AND accounts.label = accounts.account_key THEN excluded.label
                     WHEN excluded.email != '' AND accounts.email = '' THEN excluded.label
                     ELSE accounts.label END,
        email = CASE WHEN excluded.email != '' THEN excluded.email ELSE accounts.email END,
        last_active = MAX(accounts.last_active, excluded.last_active)
      ''',
      [source, accountKey, label, email, defaultStatus.value, now, now],
    );
  }

  @override
  void setMeta(String key, String value) {
    db.execute(
      'INSERT INTO meta (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value',
      [key, value],
    );
  }

  @override
  void reassignConvAccountAndOrigin({
    required String source,
    required String conv,
    required String accountKey,
    required int originMask,
  }) {
    db.execute(
      'UPDATE convs SET account_key = ?, origin_mask = ? WHERE source = ? AND conv = ?',
      [accountKey, originMask, source, conv],
    );
    db.execute(
      'UPDATE events SET account_key = ? WHERE source = ? AND conv = ?',
      [accountKey, source, conv],
    );
  }

  @override
  void pruneEmptyAccounts(
    String source, {
    Set<String> keepAccountKeys = const {},
  }) {
    final rows = db.select(
      'SELECT account_key FROM accounts WHERE source = ?',
      [source],
    );
    for (final r in rows) {
      final ak = r['account_key'] as String;
      if (keepAccountKeys.contains(ak)) continue;
      final hasEvents = db.select(
        'SELECT 1 FROM events WHERE source = ? AND account_key = ? LIMIT 1',
        [source, ak],
      );
      if (hasEvents.isEmpty) {
        db.execute(
          'DELETE FROM accounts WHERE source = ? AND account_key = ?',
          [source, ak],
        );
      }
    }
  }

  @override
  String? getMeta(String key) {
    final rows = db.select('SELECT value FROM meta WHERE key = ?', [key]);
    if (rows.isEmpty) return null;
    return rows.first['value'] as String;
  }

  void setAccountStatus(
    String source,
    String accountKey,
    AccountStatus status, {
    bool askAgain = false,
  }) {
    db.execute(
      'UPDATE accounts SET status = ?, ask_again = ? WHERE source = ? AND account_key = ?',
      [status.value, askAgain ? 1 : 0, source, accountKey],
    );
  }

  void renameAccount(String source, String accountKey, String label) {
    final clean = label.trim();
    if (clean.isEmpty) return;
    db.execute(
      'UPDATE accounts SET label = ? WHERE source = ? AND account_key = ?',
      [clean, source, accountKey],
    );
  }

  List<AccountInfo> listAccounts({String? source}) {
    final where = source != null ? 'WHERE a.source = ?' : '';
    final params = source != null ? [source] : const <Object>[];
    final rows = db.select(
      '''
      SELECT a.source, a.account_key, a.label, a.email, a.status, a.ask_again,
             a.first_seen, a.last_active,
             COALESCE(e.tokens, 0) AS tokens,
             COALESCE(e.chats, 0) AS chats
      FROM accounts a
      LEFT JOIN (
        SELECT source, account_key,
               SUM(input + cache_read + cache_write + output) AS tokens,
               COUNT(DISTINCT conv) AS chats
        FROM events
        GROUP BY source, account_key
      ) e ON e.source = a.source AND e.account_key = a.account_key
      $where
      ORDER BY a.source ASC, tokens DESC, a.first_seen ASC
      ''',
      params,
    );
    return rows
        .map(
          (r) => AccountInfo(
            source: r['source'] as String,
            accountKey: r['account_key'] as String,
            label: r['label'] as String,
            email: r['email'] as String,
            status: AccountStatus.parse(r['status'] as String),
            askAgain: (r['ask_again'] as num).toInt() != 0,
            firstSeen: (r['first_seen'] as num).toDouble(),
            lastActive: (r['last_active'] as num).toDouble(),
            chatCount: (r['chats'] as num).toInt(),
            tokens: (r['tokens'] as num).toInt(),
          ),
        )
        .toList();
  }
}
