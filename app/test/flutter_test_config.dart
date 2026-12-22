import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flex_t/ui/liquid/liquid_glass.dart';
import 'package:flex_t/ui/liquid/liquid_motion.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

Future<void> _loadFontFamily(String family, List<String> paths) async {
  final loader = FontLoader(family);
  var added = 0;
  for (final filePath in paths) {
    final file = File(filePath);
    if (file.existsSync()) {
      final bytes = await file.readAsBytes();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
      added++;
    }
  }
  if (added > 0) {
    await loader.load();
  }
}

Future<String?> _findPackageRoot(String packageName) async {
  final cfgFile = File(p.join('.dart_tool', 'package_config.json'));
  if (!cfgFile.existsSync()) return null;
  try {
    final raw = jsonDecode(await cfgFile.readAsString());
    if (raw is Map && raw['packages'] is List) {
      for (final pkg in raw['packages'] as List) {
        if (pkg is Map && pkg['name'] == packageName) {
          final rootUri = (pkg['rootUri'] ?? '').toString();
          if (rootUri.startsWith('file://')) {
            return Uri.parse(rootUri).toFilePath();
          }
          return p.normalize(p.join('.dart_tool', rootUri));
        }
      }
    }
  } catch (_) {}
  return null;
}

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  LiquidMotion.ambientEnabled = false;
  LiquidGlassShader.allowInTests = true;

  await _loadFontFamily('Inter', const [
    'assets/fonts/Inter-Regular.ttf',
    'assets/fonts/Inter-Medium.ttf',
    'assets/fonts/Inter-SemiBold.ttf',
    'assets/fonts/Inter-Bold.ttf',
  ]);
  await _loadFontFamily('InterDisplay', const [
    'assets/fonts/InterDisplay-SemiBold.ttf',
    'assets/fonts/InterDisplay-Bold.ttf',
    'assets/fonts/InterDisplay-ExtraBold.ttf',
  ]);

  // Load CupertinoIcons from the resolved cupertino_icons package
  final cupertinoRoot = await _findPackageRoot('cupertino_icons');
  if (cupertinoRoot != null) {
    final fontPath = p.join(cupertinoRoot, 'assets', 'CupertinoIcons.ttf');
    await _loadFontFamily('CupertinoIcons', [fontPath]);
    await _loadFontFamily('packages/cupertino_icons/CupertinoIcons', [fontPath]);
  }

  // Also load MaterialIcons from the local Flutter SDK
  final candidates = <String>[];
  final envRoot = Platform.environment['FLUTTER_ROOT'];
  if (envRoot != null && envRoot.isNotEmpty) {
    candidates.add(
      p.join(envRoot, 'bin', 'cache', 'artifacts', 'material_fonts', 'MaterialIcons-Regular.otf'),
    );
  }
  var cur = Directory(p.dirname(Platform.resolvedExecutable));
  for (var i = 0; i < 8; i++) {
    candidates.add(
      p.join(cur.path, 'bin', 'cache', 'artifacts', 'material_fonts', 'MaterialIcons-Regular.otf'),
    );
    candidates.add(
      p.join(cur.path, 'artifacts', 'material_fonts', 'MaterialIcons-Regular.otf'),
    );
    final parent = cur.parent;
    if (parent.path == cur.path) break;
    cur = parent;
  }
  final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
  if (home != null && home.isNotEmpty) {
    candidates.add(
      p.join(home, 'flutter', 'bin', 'cache', 'artifacts', 'material_fonts', 'MaterialIcons-Regular.otf'),
    );
  }
  for (final c in candidates) {
    if (File(c).existsSync()) {
      await _loadFontFamily('MaterialIcons', [c]);
      break;
    }
  }

  if (LiquidGlassShader.allowInTests) {
    await LiquidGlassShader.warmUp();
  }

  await testMain();
}
