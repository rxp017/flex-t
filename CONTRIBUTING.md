# Contributing to Flex T.

Thank you for helping make **Flex T.** better! The easiest and highest-impact way to contribute is adding a new `SourcePlugin` so more AI coding tools can be tracked in one dashboard.

---

## How to add a new `SourcePlugin`

All token parsing lives in the pure-Dart `packages/flex_core` package, completely decoupled from Flutter UI.

### 1. Implement `SourcePlugin`

Create a new file at `packages/flex_core/lib/src/plugins/<tool>_plugin.dart` implementing `SourcePlugin` from `packages/flex_core/lib/src/plugins/source_plugin.dart`:

```dart
abstract class SourcePlugin {
  String get id;           // e.g. 'cursor' (lowercase snake_case)
  String get displayName;  // e.g. 'Cursor'
  String get colorHex;     // e.g. '#38BDF8'

  /// Directories on disk to watch for live updates.
  List<String> watchPaths();

  /// Fast probe checking whether this tool has data on the machine.
  Future<Detection> detect();

  /// Incrementally index new/changed data into [writer].
  /// Return `true` if any events, conversations, or metadata changed.
  Future<bool> scan(
    IndexWriter writer, {
    ScanProgressCallback? onProgress,
    double sessionGapSec = 900.0,
  });

  /// Return the currently signed-in account for this tool, if detectable.
  Future<AccountInfo?> currentAccount();
}
```

### 2. Follow Flex T. indexing & safety rules

- **Incremental offsets via the `files` table:** Store `(path, source, mtime, size, wal_mtime, wal_size, offset, state_json)` using `writer.getFile(path)` and `writer.upsertFile(FileRecord(...))`. Skip files whose `mtime` and `size` have not changed, and seek to `offset` when tailing append-only `.jsonl` logs so warm rescans finish in milliseconds.
- **Strict read-only access:** Never write, delete, or lock files inside an AI tool's directory. When reading an external SQLite database, always use `withReadOnlySqlite(dbPath, (db) { ... })` from `index_db.dart` (which opens with `OpenMode.readOnly` and safely handles busy WAL files).
- **Zero credentials stored:** Never read, log, persist, or emit API keys, session cookies, refresh tokens, or OAuth access tokens. If you detect accounts, only extract non-secret identifiers (such as an opaque account ID or display email).
- **Accurate token accounting:** Remember `TokenEvent.total = input + cacheRead + cacheWrite + output`. `thinking` tokens are informational and should already be included inside `output` (do not double-count them).
- **Compute sessions:** Group conversation event timestamps into work sessions with `computeSessions(timestamps, gapSec: sessionGapSec)` and save them via `writer.replaceSessions(source, conv, sessions)`.

### 3. Register the plugin

1. Export the new plugin in `packages/flex_core/lib/flex_core.dart`.
2. Add it to the default list in `FlexEngine.defaultDesktop()` and the source views loop in `FlexEngine.buildSnapshot()` inside `packages/flex_core/lib/src/engine.dart`.
3. Add a source metadata entry in `_sourceMeta` inside `packages/flex_core/lib/src/stats_builder.dart`.
4. Add a brand color and display name in `LiquidPalette.forSource()` and `LiquidPalette.nameForSource()` in `app/lib/ui/liquid/liquid_tokens.dart`, and include the ID in `SourceBar` (`app/lib/ui/widgets/source_bar.dart`) and default `enabledSources` in `app/lib/state/settings_store.dart`.

### 4. Add unit tests

Add deterministic synthetic fixture tests in `packages/flex_core/test/flex_core_test.dart` covering:
- `detect()` when the directory is missing vs populated;
- first full `scan()` token counts and conversation metadata;
- incremental second `scan()` after appending new log lines (no duplicate events).

### 5. Verify before opening a PR

Run all checks cleanly from the repository root:

```bash
cd packages/flex_core
dart analyze
dart test

cd ../../app
flutter analyze
flutter test
```

> Note: Golden screenshot tests are tagged `golden` (configured in `app/dart_test.yaml`). In CI on different font renderers you can run the non-golden suite with `flutter test --exclude-tags golden`.
