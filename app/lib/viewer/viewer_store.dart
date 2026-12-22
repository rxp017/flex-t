import 'dart:convert';
import 'dart:io';

import 'package:flex_core/flex_core.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

const String kViewerDirOverride = String.fromEnvironment('FLEXT_VIEWER_DIR');

/// Persisted viewer pairing + last decrypted snapshot cache stored in `viewer.json`.
class ViewerData {
  const ViewerData({
    this.pairing,
    this.cachedPayload,
    this.fetchedAt,
    this.via = '',
  });

  final PairingConfig? pairing;
  final Map<String, dynamic>? cachedPayload;
  final DateTime? fetchedAt;
  final String via; // 'wifi' | 'internet' | ''

  Map<String, dynamic> toJson() => {
        'pairing': pairing?.toJson(),
        'cached_payload': cachedPayload,
        'fetched_at': fetchedAt?.millisecondsSinceEpoch,
        'via': via,
      };

  factory ViewerData.fromJson(Map<String, dynamic> m) {
    PairingConfig? pairing;
    if (m['pairing'] is Map) {
      try {
        pairing = PairingConfig.fromJson(
          Map<String, dynamic>.from(m['pairing'] as Map),
        );
      } catch (_) {}
    }
    Map<String, dynamic>? cached;
    if (m['cached_payload'] is Map) {
      cached = Map<String, dynamic>.from(m['cached_payload'] as Map);
    }
    DateTime? fetchedAt;
    final rawTs = m['fetched_at'];
    if (rawTs is num && rawTs > 0) {
      fetchedAt = DateTime.fromMillisecondsSinceEpoch(rawTs.toInt());
    }
    return ViewerData(
      pairing: pairing,
      cachedPayload: cached,
      fetchedAt: fetchedAt,
      via: (m['via'] ?? '').toString(),
    );
  }
}

/// Manages `<viewerDir>/viewer.json` and `<viewerDir>/viewer_settings.json`.
class ViewerStore {
  ViewerStore({Directory? directoryOverride})
      : _directoryOverride = directoryOverride;

  final Directory? _directoryOverride;

  Future<Directory> resolveDir() async {
    if (_directoryOverride != null) {
      if (!_directoryOverride.existsSync()) {
        _directoryOverride.createSync(recursive: true);
      }
      return _directoryOverride;
    }
    if (kViewerDirOverride.isNotEmpty) {
      final dir = Directory(kViewerDirOverride);
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      return dir;
    }
    final dir = await getApplicationSupportDirectory();
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  Future<String> settingsFilePath() async {
    final dir = await resolveDir();
    return p.join(dir.path, 'viewer_settings.json');
  }

  Future<File> _viewerFile() async {
    final dir = await resolveDir();
    return File(p.join(dir.path, 'viewer.json'));
  }

  Future<ViewerData> load() async {
    final file = await _viewerFile();
    if (!file.existsSync()) return const ViewerData();
    try {
      final raw = jsonDecode(await file.readAsString());
      if (raw is Map<String, dynamic>) {
        return ViewerData.fromJson(raw);
      }
    } catch (_) {}
    return const ViewerData();
  }

  Future<void> save(ViewerData data) async {
    final file = await _viewerFile();
    final dir = file.parent;
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(data.toJson()));
    if (file.existsSync()) {
      try {
        await file.delete();
      } catch (_) {}
    }
    await tmp.rename(file.path);
  }

  Future<void> clear() async {
    final file = await _viewerFile();
    if (file.existsSync()) {
      try {
        await file.delete();
      } catch (_) {}
    }
  }
}
