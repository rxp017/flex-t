import 'dart:async';
import 'dart:convert';
import 'dart:io';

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

  /// Normalizes a release tag/version like `v0.2.1+3` into `[0, 2, 1]`.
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

  /// Strips leading `v`/`V` and build metadata for display (`v0.2.1` -> `0.2.1`).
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

  /// Starts background update checks (3s after launch, then every 4 hours).
  void startAutoCheck() {
    if (_disposed) return;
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
      final scriptFile = File(p.join(stageDir.path, 'apply_installer.ps1'));
      scriptFile.writeAsStringSync('''
\$ErrorActionPreference = 'SilentlyContinue'
\$AppPid = $pid
\$SetupExe = ${_psQuote(setupFile.path)}
\$TargetExe = ${_psQuote(exePath)}
\$StageDir = ${_psQuote(stageDir.path)}
Wait-Process -Id \$AppPid -Timeout 15 -ErrorAction SilentlyContinue
Start-Sleep -Milliseconds 400
Start-Process -FilePath \$SetupExe -ArgumentList '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/CLOSEAPPLICATIONS' -Wait
if (Test-Path -LiteralPath \$TargetExe) {
  Start-Process -FilePath \$TargetExe
}
Remove-Item -LiteralPath \$StageDir -Recurse -Force -ErrorAction SilentlyContinue
''');

      await Process.start(
        'powershell.exe',
        [
          '-NoProfile',
          '-NonInteractive',
          '-WindowStyle',
          'Hidden',
          '-ExecutionPolicy',
          'Bypass',
          '-File',
          scriptFile.path,
        ],
        mode: ProcessStartMode.detached,
      );
      await onBeforeExit?.call();
      exit(0);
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
      extractDir.createSync(recursive: true);
      final res = await Process.run(
        'powershell.exe',
        [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          'Expand-Archive -LiteralPath ${_psQuote(zipFile.path)} -DestinationPath ${_psQuote(extractDir.path)} -Force',
        ],
      );
      if (res.exitCode != 0) {
        throw StateError('Failed to extract update archive.');
      }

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
      final scriptFile = File(p.join(stageDir.path, 'apply_portable.ps1'));
      scriptFile.writeAsStringSync('''
\$ErrorActionPreference = 'SilentlyContinue'
\$AppPid = $pid
\$SourceDir = ${_psQuote(sourceFolder)}
\$AppDir = ${_psQuote(appDir)}
\$TargetExe = ${_psQuote(exePath)}
\$StageDir = ${_psQuote(stageDir.path)}
Wait-Process -Id \$AppPid -Timeout 15 -ErrorAction SilentlyContinue
Start-Sleep -Milliseconds 400
for (\$i = 0; \$i -lt 6; \$i++) {
  try {
    Copy-Item -Path (Join-Path \$SourceDir '*') -Destination \$AppDir -Recurse -Force -ErrorAction Stop
    break
  } catch {
    Start-Sleep -Milliseconds 500
  }
}
if (Test-Path -LiteralPath \$TargetExe) {
  Start-Process -FilePath \$TargetExe
}
Remove-Item -LiteralPath \$StageDir -Recurse -Force -ErrorAction SilentlyContinue
''');

      await Process.start(
        'powershell.exe',
        [
          '-NoProfile',
          '-NonInteractive',
          '-WindowStyle',
          'Hidden',
          '-ExecutionPolicy',
          'Bypass',
          '-File',
          scriptFile.path,
        ],
        mode: ProcessStartMode.detached,
      );
      await onBeforeExit?.call();
      exit(0);
    }
  }

  Future<bool> _installOnAndroid(ReleaseUpdateInfo info) async {
    final tmpDir = await getTemporaryDirectory();
    final updatesDir = Directory(p.join(tmpDir.path, 'updates'));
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
    client.connectionTimeout = const Duration(seconds: 15);
    IOSink? sink;
    try {
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 20));
      req.headers.set('User-Agent', 'FlexT/$currentVersion');
      final resp = await req.close().timeout(const Duration(seconds: 20));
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

      await for (final chunk in resp) {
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

  static String _psQuote(String value) => "'${value.replaceAll("'", "''")}'";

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
