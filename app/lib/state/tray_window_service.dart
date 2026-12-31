import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:launch_at_startup/launch_at_startup.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

/// Manages Windows desktop window lifecycle, system tray menu, and startup registration.
class TrayWindowService with WindowListener, TrayListener {
  bool _initialized = false;
  bool _keepInTray = true;
  VoidCallback? _onSyncNow;
  Future<void> Function()? _onBeforeQuit;

  bool get _isDesktopWindows => !kIsWeb && Platform.isWindows;

  Future<void> initWindow() async {
    if (!_isDesktopWindows) return;
    try {
      await windowManager.ensureInitialized();
      const opts = WindowOptions(
        size: Size(1360, 860),
        minimumSize: Size(1040, 680),
        center: true,
        title: 'Flex T.',
        backgroundColor: Color(0xFF000000),
        titleBarStyle: TitleBarStyle.hidden,
        windowButtonVisibility: false,
      );
      await windowManager.waitUntilReadyToShow(opts, () async {
        await windowManager.show();
        await windowManager.focus();
      });
      windowManager.addListener(this);
      await windowManager.setPreventClose(true);
    } catch (_) {}
  }

  Future<void> configure({
    required bool keepInTray,
    required bool launchAtStartup,
    VoidCallback? onSyncNow,
    Future<void> Function()? onBeforeQuit,
  }) async {
    _keepInTray = keepInTray;
    _onSyncNow = onSyncNow;
    if (onBeforeQuit != null) {
      _onBeforeQuit = onBeforeQuit;
    }
    if (!_isDesktopWindows) return;

    await setKeepInTray(keepInTray);
    await setLaunchAtStartup(launchAtStartup);

    if (_initialized) return;
    _initialized = true;

    try {
      trayManager.addListener(this);
      await trayManager.setIcon('assets/tray_icon.ico');
      await trayManager.setToolTip('Flex T. — Live AI Token Dashboard');
      await trayManager.setContextMenu(
        Menu(
          items: [
            MenuItem(key: 'open', label: 'Open Flex T.'),
            MenuItem(key: 'sync', label: 'Sync now'),
            MenuItem.separator(),
            MenuItem(key: 'quit', label: 'Quit'),
          ],
        ),
      );
    } catch (_) {}
  }

  Future<void> setKeepInTray(bool value) async {
    _keepInTray = value;
    if (!_isDesktopWindows) return;
    try {
      await windowManager.setPreventClose(value);
    } catch (_) {}
  }

  Future<void> setLaunchAtStartup(bool enabled) async {
    if (!_isDesktopWindows) return;
    try {
      launchAtStartup.setup(
        appName: 'Flex T.',
        appPath: Platform.resolvedExecutable,
      );
      if (enabled) {
        await launchAtStartup.enable();
      } else {
        await launchAtStartup.disable();
      }
    } catch (_) {}
  }

  @override
  void onWindowClose() async {
    if (!_isDesktopWindows) return;
    if (_keepInTray) {
      await windowManager.hide();
    } else {
      await _quit();
    }
  }

  @override
  void onTrayIconMouseDown() async {
    if (!_isDesktopWindows) return;
    await windowManager.show();
    await windowManager.focus();
  }

  @override
  void onTrayIconRightMouseDown() async {
    if (!_isDesktopWindows) return;
    await trayManager.popUpContextMenu();
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) async {
    switch (menuItem.key) {
      case 'open':
        await windowManager.show();
        await windowManager.focus();
      case 'sync':
        _onSyncNow?.call();
      case 'quit':
        await _quit();
    }
  }

  void setOnBeforeQuit(Future<void> Function()? callback) {
    _onBeforeQuit = callback;
  }

  /// Releases the system tray icon and close prevention right before an in-place update exit.
  Future<void> prepareForExit() async {
    if (!_isDesktopWindows) return;
    try {
      await trayManager.destroy();
    } catch (_) {}
    try {
      await windowManager.setPreventClose(false);
    } catch (_) {}
  }

  Future<void> _quit() async {
    try {
      final hook = _onBeforeQuit;
      if (hook != null) {
        await hook().timeout(
          const Duration(seconds: 4),
          onTimeout: () {},
        );
      }
    } catch (_) {}
    try {
      await trayManager.destroy();
      await windowManager.setPreventClose(false);
      await windowManager.destroy();
    } catch (_) {
      exit(0);
    }
  }

  void dispose() {
    if (!_isDesktopWindows) return;
    try {
      windowManager.removeListener(this);
      trayManager.removeListener(this);
    } catch (_) {}
  }
}
