import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app_version.dart';

/// Metadata describing an available GitHub Release for Flex T.
class ReleaseUpdateInfo {
  const ReleaseUpdateInfo({
    required this.version,
    required this.tagName,
    required this.title,
    required this.notes,
    required this.releasePageUrl,
    required this.windowsZipUrl,
    required this.windowsSetupUrl,
    required this.androidApkUrl,
    this.windowsZipSize = 0,
    this.windowsSetupSize = 0,
    this.androidApkSize = 0,
  });

  final String version;
  final String tagName;
  final String title;
  final String notes;
  final String releasePageUrl;
  final String windowsZipUrl;
  final String windowsSetupUrl;
  final String androidApkUrl;
  final int windowsZipSize;
  final int windowsSetupSize;
  final int androidApkSize;
}

/// Cross-platform GitHub Releases update checker & one-click installer for
/// Windows (both Portable ZIP and Inno Setup) and Android APK.
class UpdateService extends ChangeNotifier {
  UpdateService({
    this.currentVersion = kFlexTVersion,
    this.owner = kFlexTRepoOwner,
    this.repo = kFlexTRepoName,
    this.apiBaseUrl = 'https://api.github.com',
    this.webBaseUrl = 'https://github.com',
    ReleaseUpdateInfo? initialAvailableUpdate,
  }) : _availableUpdate = initialAvailableUpdate;

  static const MethodChannel _androidChannel =
      MethodChannel('dev.flext.flex_t/updater');

  final String currentVersion;
  final String owner;
  final String repo;
  final String apiBaseUrl;
  final String webBaseUrl;

  ReleaseUpdateInfo? _availableUpdate;
  bool _isChecking = false;
  bool _isDownloading = false;
  double _downloadProgress = 0.0;
  int _downloadedBytes = 0;
  int _totalBytes = 0;
  String? _statusMessage;
  String? _errorMessage;
  String? _dismissedBannerVersion;
  DateTime? _lastCheckedAt;
  Timer? _initialTimer;
  Timer? _periodicTimer;
  bool _disposed = false;

  ReleaseUpdateInfo? get availableUpdate => _availableUpdate;
  bool get isChecking => _isChecking;
  bool get isDownloading => _isDownloading;
  double get downloadProgress => _downloadProgress;
  int get downloadedBytes => _downloadedBytes;
  int get totalBytes => _totalBytes;
  String? get statusMessage => _statusMessage;
  String? get errorMessage => _errorMessage;
  DateTime? get lastCheckedAt => _lastCheckedAt;

  bool get showBanner =>
      _availableUpdate != null &&
      _availableUpdate!.version != _dismissedBannerVersion;

  /// Normalizes a release tag/version like `v0.4.0+4` into `[0, 4, 0]`.
  static List<int> parseSemver(String raw) {
    var clean = raw.trim();
    if (clean.startsWith('v') || clean.startsWith('V')) {
      clean = clean.substring(1);
    }
    final plusIdx = clean.indexOf('+');
    if (plusIdx != -1) clean = clean.substring(0, plusIdx);
    final dashIdx = clean.indexOf('-');
    if (dashIdx != -1) clean = clean.substring(0, dashIdx);
    final parts = clean.split('.');
    return List<int>.generate(
      3,
      (i) => i < parts.length ? (int.tryParse(parts[i].trim()) ?? 0) : 0,
    );
  }

  /// Strips leading `v`/`V` and build metadata for display (`v0.4.0` -> `0.4.0`).
  static String normalizeVersion(String raw) {
    var clean = raw.trim();
    if (clean.startsWith('v') || clean.startsWith('V')) {
      clean = clean.substring(1);
    }
    final plusIdx = clean.indexOf('+');
    if (plusIdx != -1) clean = clean.substring(0, plusIdx);
    return clean;
  }

  /// Returns `true` strictly when [latest] is newer than [current].
  static bool isNewerVersion(String latest, String current) {
    final l = parseSemver(latest);
    final c = parseSemver(current);
    for (var i = 0; i < 3; i++) {
      if (l[i] != c[i]) return l[i] > c[i];
    }
    return false;
  }

  /// Starts background update checks (3s after launch, then every 4 hours)
  /// and cleans up any leftover Android APK from a completed upgrade.
  void startAutoCheck() {
    if (_disposed) return;
    if (!kIsWeb && Platform.isAndroid) {
      unawaited(_cleanupStaleAndroidApks());
    }
    _initialTimer?.cancel();
    _periodicTimer?.cancel();
    _initialTimer = Timer(const Duration(seconds: 3), () {
      unawaited(checkForUpdates());
    });
    _periodicTimer = Timer.periodic(
      const Duration(hours: 4),
      (_) => unawaited(checkForUpdates()),
    );
  }

  Future<void> _cleanupStaleAndroidApks() async {
    try {
      final support = await getApplicationSupportDirectory();
      final f1 = File(p.join(support.path, 'updates', 'FlexT-android.apk'));
      if (f1.existsSync()) await f1.delete();
    } catch (_) {}
    try {
      final tmp = await getTemporaryDirectory();
      final f2 = File(p.join(tmp.path, 'updates', 'FlexT-android.apk'));
      if (f2.existsSync()) await f2.delete();
    } catch (_) {}
  }

  /// Re-checks on app resume if the last check was over 30 minutes ago.
  void onAppResumed() {
    if (_disposed || _isChecking || _isDownloading) return;
    final last = _lastCheckedAt;
    if (last == null ||
        DateTime.now().difference(last) > const Duration(minutes: 30)) {
      unawaited(checkForUpdates());
    }
  }

  void dismissBanner() {
    if (_availableUpdate == null) return;
    _dismissedBannerVersion = _availableUpdate!.version;
    _notify();
  }

  void clearError() {
    _errorMessage = null;
    _notify();
  }

  /// Checks GitHub Releases via API first, falling back to `releases/latest`
  /// HTTP redirect parsing (which has zero unauthenticated API rate limit).
  Future<ReleaseUpdateInfo?> checkForUpdates({bool manual = false}) async {
    if (_disposed || _isChecking) return _availableUpdate;
    _isChecking = true;
    _errorMessage = null;
    if (manual) _statusMessage = 'Checking for updates...';
    _notify();

    try {
      ReleaseUpdateInfo? info = await _fetchFromGitHubApi();
      info ??= await _fetchFromRedirectFallback();

      _lastCheckedAt = DateTime.now();

      if (info == null) {
        if (manual) {
          _statusMessage = null;
          _errorMessage =
              'Could not reach GitHub Releases. Check your internet connection and try again.';
        }
        return _availableUpdate;
      }

      if (isNewerVersion(info.version, currentVersion)) {
        _availableUpdate = info;
        _statusMessage = 'Update v${info.version} is available.';
      } else {
        _availableUpdate = null;
        if (manual) {
          _statusMessage = 'Flex T. v$currentVersion is up to date.';
        }
      }
      return _availableUpdate;
    } catch (_) {
      if (manual) {
        _statusMessage = null;
        _errorMessage = 'Could not check for updates right now.';
      }
      return _availableUpdate;
    } finally {
      _isChecking = false;
      _notify();
    }
  }

  Future<ReleaseUpdateInfo?> _fetchFromGitHubApi() async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 6);
    try {
      final base = _trimTrailingSlash(apiBaseUrl);
      final uri = Uri.parse('$base/repos/$owner/$repo/releases/latest');
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 6));
      req.headers.set('User-Agent', 'FlexT/$currentVersion');
      req.headers.set('Accept', 'application/vnd.github+json');
      final resp = await req.close().timeout(const Duration(seconds: 6));
      final bytes = await resp
          .fold<List<int>>(<int>[], (acc, chunk) => acc..addAll(chunk))
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode != HttpStatus.ok) {
        return null;
      }
      final raw = jsonDecode(utf8.decode(bytes, allowMalformed: true));
      if (raw is! Map) return null;
      final tag = (raw['tag_name'] ?? '').toString().trim();
      if (tag.isEmpty) return null;

      final ver = normalizeVersion(tag);
      final title = (raw['name'] ?? 'Flex T. $tag').toString().trim();
      final notes = (raw['body'] ?? '').toString().trim();
      final web = _trimTrailingSlash(webBaseUrl);
      final htmlUrl =
          (raw['html_url'] ?? '$web/$owner/$repo/releases/tag/$tag')
              .toString()
              .trim();

      var zipUrl =
          '$web/$owner/$repo/releases/download/$tag/FlexT-windows-x64.zip';
      var setupUrl =
          '$web/$owner/$repo/releases/download/$tag/FlexT-Setup-x64.exe';
      var apkUrl =
          '$web/$owner/$repo/releases/download/$tag/FlexT-android.apk';
      var zipSize = 0;
      var setupSize = 0;
      var apkSize = 0;

      final assets = raw['assets'];
      if (assets is List) {
        for (final item in assets.whereType<Map>()) {
          final name = (item['name'] ?? '').toString();
          final dl = (item['browser_download_url'] ?? '').toString().trim();
          final sz = (item['size'] as num?)?.toInt() ?? 0;
          if (dl.isEmpty) continue;
          if (name == 'FlexT-windows-x64.zip') {
            zipUrl = dl;
            zipSize = sz;
          } else if (name == 'FlexT-Setup-x64.exe') {
            setupUrl = dl;
            setupSize = sz;
          } else if (name == 'FlexT-android.apk') {
            apkUrl = dl;
            apkSize = sz;
          }
        }
      }

      return ReleaseUpdateInfo(
        version: ver,
        tagName: tag,
        title: title.isNotEmpty ? title : 'Flex T. $tag',
        notes: notes,
        releasePageUrl: htmlUrl,
        windowsZipUrl: zipUrl,
        windowsSetupUrl: setupUrl,
        androidApkUrl: apkUrl,
        windowsZipSize: zipSize,
        windowsSetupSize: setupSize,
        androidApkSize: apkSize,
      );
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<ReleaseUpdateInfo?> _fetchFromRedirectFallback() async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 6);
    try {
      final web = _trimTrailingSlash(webBaseUrl);
      final uri = Uri.parse('$web/$owner/$repo/releases/latest');
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 6));
      req.followRedirects = false;
      req.headers.set('User-Agent', 'FlexT/$currentVersion');
      final resp = await req.close().timeout(const Duration(seconds: 6));
      await resp.drain<void>();
      if (resp.statusCode != HttpStatus.movedPermanently &&
          resp.statusCode != HttpStatus.found &&
          resp.statusCode != HttpStatus.seeOther &&
          resp.statusCode != HttpStatus.temporaryRedirect &&
          resp.statusCode != 308) {
        return null;
      }
      final loc = resp.headers.value(HttpHeaders.locationHeader) ?? '';
      final match = RegExp(r'/releases/tag/([^/?#]+)').firstMatch(loc);
      if (match == null) return null;
      final tag = Uri.decodeComponent(match.group(1)!).trim();
      if (tag.isEmpty) return null;
      final ver = normalizeVersion(tag);
      return ReleaseUpdateInfo(
        version: ver,
        tagName: tag,
        title: 'Flex T. $tag',
        notes: 'A new release of Flex T. ($tag) is ready to install.',
        releasePageUrl: '$web/$owner/$repo/releases/tag/$tag',
        windowsZipUrl:
            '$web/$owner/$repo/releases/download/$tag/FlexT-windows-x64.zip',
        windowsSetupUrl:
            '$web/$owner/$repo/releases/download/$tag/FlexT-Setup-x64.exe',
        androidApkUrl:
            '$web/$owner/$repo/releases/download/$tag/FlexT-android.apk',
      );
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Opens the GitHub Release page in the system browser.
  Future<void> openReleasePage() async {
    final url = _availableUpdate?.releasePageUrl ?? '$kFlexTRepoUrl/releases';
    try {
      if (Platform.isWindows) {
        await Process.start('cmd', ['/c', 'start', '', url]);
      } else if (Platform.isAndroid) {
        await _androidChannel.invokeMethod<void>('openUrl', {'url': url});
      }
    } catch (_) {}
  }

  /// Downloads the platform release artifact with live progress and launches
  /// the native update/restart sequence.
  Future<bool> downloadAndInstall({
    Future<void> Function()? onBeforeExit,
  }) async {
    final info = _availableUpdate;
    if (_disposed || info == null || _isDownloading) return false;

    _isDownloading = true;
    _downloadProgress = 0.0;
    _downloadedBytes = 0;
    _totalBytes = 0;
    _errorMessage = null;
    _statusMessage = 'Preparing download...';
    _notify();

    try {
      if (Platform.isWindows) {
        return await _installOnWindows(info, onBeforeExit: onBeforeExit);
      }
      if (Platform.isAndroid) {
        return await _installOnAndroid(info);
      }
      await openReleasePage();
      return true;
    } catch (e) {
      _errorMessage = 'Update failed: $e';
      _statusMessage = null;
      return false;
    } finally {
      _isDownloading = false;
      _notify();
    }
  }

  /// Generates a resilient Windows `.cmd` helper for portable ZIP updates:
  /// - Polls until [appPid] exits (force-terminating after ~8s so no DLL stays locked)
  /// - Replaces all files & nested subdirectories cleanly via built-in `robocopy.exe`
  /// - Falls back to UAC-elevated `robocopy` if the app sits in a protected folder
  /// - Relaunches [targetExe] cleanly (skipped when `FLEXT_SKIP_RELAUNCH=1` in tests)
  static String buildWindowsPortableUpdateCmd({
    required int appPid,
    required String sourceDir,
    required String appDir,
    required String targetExe,
    required String stageDir,
    String? logFile,
  }) {
    final log = logFile ?? p.join(Directory.systemTemp.path, 'flext_update.log');
    return '''@echo off
setlocal enableextensions
set "APP_PID=$appPid"
set "SOURCE_DIR=${_cmdSafe(sourceDir)}"
set "APP_DIR=${_cmdSafe(appDir)}"
set "TARGET_EXE=${_cmdSafe(targetExe)}"
set "STAGE_DIR=${_cmdSafe(stageDir)}"
set "LOG_FILE=${_cmdSafe(log)}"

echo [%DATE% %TIME%] Flex T. portable update starting > "%LOG_FILE%"

set /a WAIT_LOOPS=0
:wait_loop
tasklist /FI "PID eq %APP_PID%" 2>nul | find /I "%APP_PID%" >nul
if errorlevel 1 goto copy_files
set /a WAIT_LOOPS+=1
if %WAIT_LOOPS% GEQ 16 (
  echo Force closing lingering PID %APP_PID% >> "%LOG_FILE%"
  taskkill /F /PID %APP_PID% >> "%LOG_FILE%" 2>&1
  ping 127.0.0.1 -n 2 >nul
  goto copy_files
)
ping 127.0.0.1 -n 2 >nul
goto wait_loop

:copy_files
robocopy "%SOURCE_DIR%" "%APP_DIR%" /E /IS /IT /R:20 /W:1 /NP /NFL /NDL >> "%LOG_FILE%" 2>&1
set "RC=%ERRORLEVEL%"
echo Robocopy exit code: %RC% >> "%LOG_FILE%"
if %RC% GEQ 8 (
  echo Retrying robocopy with elevation... >> "%LOG_FILE%"
  powershell.exe -NoProfile -NonInteractive -Command "Start-Process -FilePath 'robocopy.exe' -ArgumentList '\\"%SOURCE_DIR%\\"','\\"%APP_DIR%\\"','/E','/IS','/IT','/R:10','/W:1' -Verb RunAs -Wait" >> "%LOG_FILE%" 2>&1
)

if "%FLEXT_SKIP_RELAUNCH%"=="1" goto cleanup
if exist "%TARGET_EXE%" (
  echo Relaunching "%TARGET_EXE%" >> "%LOG_FILE%"
  start "" /D "%APP_DIR%" "%TARGET_EXE%"
)

:cleanup
ping 127.0.0.1 -n 2 >nul
rmdir /S /Q "%STAGE_DIR%" >nul 2>&1
exit /b 0
''';
  }

  /// Generates a resilient Windows `.cmd` helper for Inno Setup installations:
  /// runs [setupExe] directly via `CreateProcess` (never PowerShell `Start-Process`
  /// `ShellExecuteExW`) with `/VERYSILENT` and automatic `/SILENT` fallback.
  static String buildWindowsInstallerUpdateCmd({
    required int appPid,
    required String setupExe,
    required String appDir,
    required String targetExe,
    required String stageDir,
    String? logFile,
  }) {
    final log = logFile ?? p.join(Directory.systemTemp.path, 'flext_update.log');
    return '''@echo off
setlocal enableextensions
set "APP_PID=$appPid"
set "SETUP_EXE=${_cmdSafe(setupExe)}"
set "APP_DIR=${_cmdSafe(appDir)}"
set "TARGET_EXE=${_cmdSafe(targetExe)}"
set "STAGE_DIR=${_cmdSafe(stageDir)}"
set "LOG_FILE=${_cmdSafe(log)}"

echo [%DATE% %TIME%] Flex T. installer update starting > "%LOG_FILE%"

set /a WAIT_LOOPS=0
:wait_loop
tasklist /FI "PID eq %APP_PID%" 2>nul | find /I "%APP_PID%" >nul
if errorlevel 1 goto run_setup
set /a WAIT_LOOPS+=1
if %WAIT_LOOPS% GEQ 16 (
  taskkill /F /PID %APP_PID% >> "%LOG_FILE%" 2>&1
  ping 127.0.0.1 -n 2 >nul
  goto run_setup
)
ping 127.0.0.1 -n 2 >nul
goto wait_loop

:run_setup
"%SETUP_EXE%" /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /CLOSEAPPLICATIONS /FORCECLOSEAPPLICATIONS /DIR="%APP_DIR%" >> "%LOG_FILE%" 2>&1
if errorlevel 1 (
  echo Retrying installer in silent mode... >> "%LOG_FILE%"
  "%SETUP_EXE%" /SILENT /NORESTART /CLOSEAPPLICATIONS /FORCECLOSEAPPLICATIONS /DIR="%APP_DIR%" >> "%LOG_FILE%" 2>&1
)

if "%FLEXT_SKIP_RELAUNCH%"=="1" goto cleanup
if exist "%TARGET_EXE%" (
  echo Relaunching "%TARGET_EXE%" >> "%LOG_FILE%"
  start "" /D "%APP_DIR%" "%TARGET_EXE%"
)

:cleanup
ping 127.0.0.1 -n 2 >nul
rmdir /S /Q "%STAGE_DIR%" >nul 2>&1
exit /b 0
''';
  }

  /// Extracts a ZIP archive in a background isolate with path-traversal protection.
  static Future<void> extractZipSafe(String zipPath, String destDir) {
    return Isolate.run(() {
      final bytes = File(zipPath).readAsBytesSync();
      final archive = ZipDecoder().decodeBytes(bytes);
      final canonicalDest = p.canonicalize(destDir);
      Directory(canonicalDest).createSync(recursive: true);

      for (final file in archive) {
        final outPath = p.canonicalize(p.join(canonicalDest, file.name));
        if (!p.isWithin(canonicalDest, outPath) && outPath != canonicalDest) {
          continue;
        }
        if (file.isFile) {
          final outFile = File(outPath);
          outFile.parent.createSync(recursive: true);
          outFile.writeAsBytesSync(file.content as List<int>, flush: true);
        } else {
          Directory(outPath).createSync(recursive: true);
        }
      }
    });
  }

  Future<bool> _installOnWindows(
    ReleaseUpdateInfo info, {
    Future<void> Function()? onBeforeExit,
  }) async {
    final exePath = Platform.resolvedExecutable;
    final appDir = p.dirname(exePath);
    final isInstaller = File(p.join(appDir, 'unins000.exe')).existsSync();

    final stageDir = Directory(
      p.join(Directory.systemTemp.path, 'flext_update_${info.version}'),
    );
    if (stageDir.existsSync()) {
      try {
        stageDir.deleteSync(recursive: true);
      } catch (_) {}
    }
    stageDir.createSync(recursive: true);

    late final File scriptFile;

    if (isInstaller) {
      final setupFile = File(p.join(stageDir.path, 'FlexT-Setup-x64.exe'));
      _statusMessage = 'Downloading Flex T. v${info.version} installer...';
      _notify();
      await _downloadFile(
        Uri.parse(info.windowsSetupUrl),
        setupFile,
        expectedBytes: info.windowsSetupSize,
      );
      _validateDownloadedBinary(
        setupFile,
        expectedBytes: info.windowsSetupSize,
        magic: const [0x4D, 0x5A], // MZ
      );

      _statusMessage = 'Applying update and restarting...';
      _notify();
      scriptFile = File(p.join(stageDir.path, 'apply_installer.cmd'));
      scriptFile.writeAsStringSync(
        buildWindowsInstallerUpdateCmd(
          appPid: pid,
          setupExe: setupFile.path,
          appDir: appDir,
          targetExe: exePath,
          stageDir: stageDir.path,
        ),
      );
    } else {
      final zipFile = File(p.join(stageDir.path, 'FlexT-windows-x64.zip'));
      _statusMessage = 'Downloading Flex T. v${info.version}...';
      _notify();
      await _downloadFile(
        Uri.parse(info.windowsZipUrl),
        zipFile,
        expectedBytes: info.windowsZipSize,
      );
      _validateDownloadedBinary(
        zipFile,
        expectedBytes: info.windowsZipSize,
        magic: const [0x50, 0x4B, 0x03, 0x04], // PK\x03\x04
      );

      _statusMessage = 'Extracting update...';
      _notify();
      final extractDir = Directory(p.join(stageDir.path, 'extracted'));
      await extractZipSafe(zipFile.path, extractDir.path);

      var sourceFolder = p.join(extractDir.path, 'FlexT');
      if (!File(p.join(sourceFolder, 'FlexT.exe')).existsSync()) {
        if (File(p.join(extractDir.path, 'FlexT.exe')).existsSync()) {
          sourceFolder = extractDir.path;
        } else {
          throw StateError('Downloaded archive does not contain FlexT.exe.');
        }
      }

      _statusMessage = 'Applying update and restarting...';
      _notify();
      scriptFile = File(p.join(stageDir.path, 'apply_portable.cmd'));
      scriptFile.writeAsStringSync(
        buildWindowsPortableUpdateCmd(
          appPid: pid,
          sourceDir: sourceFolder,
          appDir: appDir,
          targetExe: exePath,
          stageDir: stageDir.path,
        ),
      );
    }

    // Release SQLite/sockets/tray cleanly with a hard 2s timeout BEFORE launching helper & exiting
    try {
      await onBeforeExit
          ?.call()
          .timeout(const Duration(seconds: 2), onTimeout: () {});
    } catch (_) {}

    await Process.start(
      'cmd.exe',
      ['/d', '/c', scriptFile.path],
      mode: ProcessStartMode.detached,
      workingDirectory: stageDir.path,
    );
    exit(0);
  }

  Future<bool> _installOnAndroid(ReleaseUpdateInfo info) async {
    // Store in persistent application support filesDir (NOT cacheDir) so Android
    // never evicts a 70+ MB APK mid-download or while granting unknown-apps permission.
    final supportDir = await getApplicationSupportDirectory();
    final updatesDir = Directory(p.join(supportDir.path, 'updates'));
    if (!updatesDir.existsSync()) {
      updatesDir.createSync(recursive: true);
    }
    final apkFile = File(p.join(updatesDir.path, 'FlexT-android.apk'));
    if (apkFile.existsSync()) {
      try {
        apkFile.deleteSync();
      } catch (_) {}
    }

    _statusMessage = 'Downloading Flex T. v${info.version} APK...';
    _notify();
    await _downloadFile(
      Uri.parse(info.androidApkUrl),
      apkFile,
      expectedBytes: info.androidApkSize,
    );
    _validateDownloadedBinary(
      apkFile,
      expectedBytes: info.androidApkSize,
      magic: const [0x50, 0x4B, 0x03, 0x04], // APK is a ZIP archive
    );

    _statusMessage = 'Opening Android installer...';
    _notify();
    final launched = await _androidChannel.invokeMethod<bool>(
      'installApk',
      {'path': apkFile.path},
    );
    if (launched == false) {
      _statusMessage =
          'Allow "Install unknown apps" for Flex T., then press Back to finish installing.';
    } else {
      _statusMessage = 'Android installer opened.';
    }
    _notify();
    return true;
  }

  Future<void> _downloadFile(
    Uri uri,
    File target, {
    int expectedBytes = 0,
  }) async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 25);
    IOSink? sink;
    try {
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 25));
      req.followRedirects = true;
      req.maxRedirects = 8;
      req.headers.set('User-Agent', 'FlexT/$currentVersion');
      req.headers.set('Accept', 'application/octet-stream');
      final resp = await req.close().timeout(const Duration(seconds: 25));
      if (resp.statusCode != HttpStatus.ok) {
        throw HttpException('Download returned HTTP ${resp.statusCode}');
      }

      final contentLen = resp.contentLength > 0
          ? resp.contentLength
          : expectedBytes;
      _totalBytes = contentLen;
      _downloadedBytes = 0;
      _downloadProgress = 0.0;
      _notify();

      sink = target.openWrite();
      var received = 0;
      var lastNotifyMs = 0;

      // Per-chunk inactivity timeout (45s between chunks) supports slow mobile links
      final guarded = resp.timeout(
        const Duration(seconds: 45),
        onTimeout: (eventSink) =>
            eventSink.addError(TimeoutException('Download stalled')),
      );

      await for (final chunk in guarded) {
        sink.add(chunk);
        received += chunk.length;
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        if (nowMs - lastNotifyMs >= 33) {
          lastNotifyMs = nowMs;
          _downloadedBytes = received;
          if (contentLen > 0) {
            _downloadProgress = (received / contentLen).clamp(0.0, 1.0);
          }
          _notify();
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;

      _downloadedBytes = received;
      if (contentLen > 0) _downloadProgress = 1.0;
      _notify();
    } catch (_) {
      try {
        await sink?.close();
      } catch (_) {}
      try {
        if (target.existsSync()) target.deleteSync();
      } catch (_) {}
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  static void _validateDownloadedBinary(
    File file, {
    required int expectedBytes,
    required List<int> magic,
  }) {
    if (!file.existsSync()) {
      throw StateError('Downloaded file is missing.');
    }
    final len = file.lengthSync();
    if (len < 1024 * 1024) {
      throw StateError('Downloaded file appears incomplete ($len bytes).');
    }
    if (expectedBytes > 0 && len < expectedBytes) {
      throw StateError(
        'Downloaded file truncated ($len of $expectedBytes bytes).',
      );
    }
    final raf = file.openSync(mode: FileMode.read);
    try {
      final head = raf.readSync(magic.length);
      if (head.length < magic.length) {
        throw StateError('Downloaded file header is invalid.');
      }
      for (var i = 0; i < magic.length; i++) {
        if (head[i] != magic[i]) {
          throw StateError('Downloaded file format check failed.');
        }
      }
    } finally {
      raf.closeSync();
    }
  }

  static String _cmdSafe(String value) => value.replaceAll('%', '%%');

  static String _trimTrailingSlash(String s) {
    var out = s.trim();
    while (out.endsWith('/')) {
      out = out.substring(0, out.length - 1);
    }
    return out;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _initialTimer?.cancel();
    _periodicTimer?.cancel();
    super.dispose();
  }
}
