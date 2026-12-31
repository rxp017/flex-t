import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flex_core/flex_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/app_controller.dart';
import '../../sync/web_bridge_server.dart';
import '../../sync/web_export_importer.dart';
import '../liquid/liquid.dart';

/// Sources management screen:
/// - Local AI coding plugins (Antigravity + IDE toggle, Codex, Claude Code)
/// - Browser Extension Bridge card (1-click extract & Chrome/Edge setup for ChatGPT, Claude & Gemini Web)
class PluginsScreen extends StatefulWidget {
  const PluginsScreen({
    super.key,
    required this.controller,
    this.webBridgeServer,
  });

  final AppController controller;
  final WebBridgeServer? webBridgeServer;

  @override
  State<PluginsScreen> createState() => _PluginsScreenState();
}

class _PluginsScreenState extends State<PluginsScreen> {
  bool _extractingExt = false;
  String? _extractedPath;
  String? _extractError;
  bool _importingExport = false;
  String? _importSummary;
  String? _importError;

  Future<void> _installExtension() async {
    setState(() {
      _extractingExt = true;
      _extractError = null;
    });
    try {
      final path = await WebBridgeServer.extractBundledExtension();
      await Clipboard.setData(const ClipboardData(text: 'chrome://extensions'));
      if (!kIsWeb && Platform.isWindows) {
        try {
          await Process.start('explorer.exe', [path]);
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _extractedPath = path;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _extractError = 'Could not extract extension folder: $e';
      });
    } finally {
      if (mounted) setState(() => _extractingExt = false);
    }
  }

  Future<void> _importDataExport() async {
    setState(() {
      _importingExport = true;
      _importError = null;
      _importSummary = null;
    });
    try {
      final picked = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'ChatGPT / Claude Data Export',
            extensions: ['zip', 'json'],
          ),
        ],
      );
      if (picked == null) return;
      final res = await WebExportImporter.importFile(picked.path);
      await widget.controller.rescanNow();
      if (!mounted) return;
      setState(() {
        _importSummary =
            'Imported ${res.importedChats} ${res.displayName} chats · ${LiquidFormat.tokens(res.totalTokens)} tokens';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _importError = 'Export import failed: $e';
      });
    } finally {
      if (mounted) setState(() => _importingExport = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final ctrl = widget.controller;
    final s = ctrl.settings;
    final snap = ctrl.snapshot;
    final allSources = {
      for (final st in snap?.viewFor('all').sources ?? const <SourceStat>[])
        st.id: st,
    };

    const webIds = {'chatgpt_web', 'claude_web', 'gemini_web'};
    final localDetections =
        ctrl.detections.where((d) => !webIds.contains(d.sourceId)).toList();
    final webDetections =
        ctrl.detections.where((d) => webIds.contains(d.sourceId)).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 48),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1040),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Every plugin reads local logs strictly read-only and deduplicates conversations automatically.',
                      style: LiquidType.style(
                        size: 13,
                        color: palette.secondaryLabel,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  LiquidButton(
                    label: ctrl.isIndexing ? 'Scanning...' : 'Rescan all',
                    icon: CupertinoIcons.arrow_2_circlepath,
                    variant: LiquidButtonVariant.filled,
                    busy: ctrl.isIndexing,
                    onPressed: ctrl.isIndexing ? null : ctrl.rescanNow,
                  ),
                ],
              ),
              const SizedBox(height: 20),

              for (var i = 0; i < localDetections.length; i++) ...[
                LiquidEntrance(
                  index: i,
                  child: _SourceGlassCard(
                    detection: localDetections[i],
                    stat: allSources[localDetections[i].sourceId],
                    enabled:
                        s.enabledSources.contains(localDetections[i].sourceId),
                    includeIde: s.includeAntigravityIde,
                    onToggle: (v) => ctrl.toggleSourceEnabled(
                      localDetections[i].sourceId,
                      v,
                    ),
                    onToggleIde: (v) => ctrl.toggleIncludeIde(v),
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // Browser Extension Bridge card (always reachable on desktop Sources)
              const SizedBox(height: 8),
              _WebExtensionBridgeCard(
                bridge: widget.webBridgeServer,
                extracting: _extractingExt,
                extractedPath: _extractedPath,
                extractError: _extractError,
                importing: _importingExport,
                importSummary: _importSummary,
                importError: _importError,
                onInstall: _installExtension,
                onImportExport: _importDataExport,
              ),
              const SizedBox(height: 16),
              for (var i = 0; i < webDetections.length; i++) ...[
                LiquidEntrance(
                  index: localDetections.length + i + 1,
                  child: _SourceGlassCard(
                    detection: webDetections[i],
                    stat: allSources[webDetections[i].sourceId],
                    enabled:
                        s.enabledSources.contains(webDetections[i].sourceId),
                    includeIde: false,
                    onToggle: (v) => ctrl.toggleSourceEnabled(
                      webDetections[i].sourceId,
                      v,
                    ),
                    onToggleIde: (_) {},
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _WebExtensionBridgeCard extends StatelessWidget {
  const _WebExtensionBridgeCard({
    required this.bridge,
    required this.extracting,
    required this.extractedPath,
    required this.extractError,
    required this.importing,
    required this.importSummary,
    required this.importError,
    required this.onInstall,
    required this.onImportExport,
  });

  final WebBridgeServer? bridge;
  final bool extracting;
  final String? extractedPath;
  final String? extractError;
  final bool importing;
  final String? importSummary;
  final String? importError;
  final VoidCallback onInstall;
  final VoidCallback onImportExport;

  @override
  Widget build(BuildContext context) {
    Widget content(WebBridgeServer? b) {
      final palette = LiquidPalette.of(context);
      final seen = b?.extensionSeen ?? false;
      final port = b?.actualPort ?? kWebBridgePort;
      final running = b?.isRunning ?? false;

      return LiquidGlass(
        radius: 22,
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: ShapeDecoration(
                    gradient: LinearGradient(
                      colors: [palette.teal, palette.purple],
                    ),
                    shape: LiquidSpace.squircle(11),
                  ),
                  child: const Icon(
                    CupertinoIcons.globe,
                    color: Colors.white,
                    size: 21,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            'Web Chats Extension (ChatGPT · Claude · Gemini)',
                            style: LiquidType.style(
                              size: 16,
                              weight: FontWeight.w700,
                              color: palette.label,
                            ),
                          ),
                          const SizedBox(width: 9),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(999),
                              color: (seen
                                      ? palette.green
                                      : running
                                          ? palette.blue
                                          : palette.secondaryLabel)
                                  .withValues(alpha: 0.16),
                            ),
                            child: Text(
                              seen
                                  ? 'Connected · ${b!.totalSyncedChats} chats'
                                  : running
                                      ? 'Bridge ready · 127.0.0.1:$port'
                                      : 'Standby',
                              style: LiquidType.style(
                                size: 11,
                                weight: FontWeight.w600,
                                color: seen
                                    ? palette.green
                                    : running
                                        ? palette.blue
                                        : palette.secondaryLabel,
                                numeric: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Counts web text, code, thinking, image, video, and file generations locally in Chrome or Edge at 98–99% BPE accuracy — zero raw chat text ever leaves your browser.',
                        style: LiquidType.style(
                          size: 12.5,
                          color: palette.secondaryLabel,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    LiquidButton(
                      label: importing
                          ? 'Importing...'
                          : 'Import Export (.zip/.json)',
                      icon: CupertinoIcons.doc_on_doc_fill,
                      variant: LiquidButtonVariant.glass,
                      busy: importing,
                      onPressed: importing ? null : onImportExport,
                    ),
                    LiquidButton(
                      label: extracting
                          ? 'Preparing...'
                          : 'Install Browser Extension',
                      icon: CupertinoIcons.arrow_down_doc_fill,
                      variant: LiquidButtonVariant.filled,
                      color: palette.teal,
                      busy: extracting,
                      onPressed: extracting ? null : onInstall,
                    ),
                  ],
                ),
              ],
            ),
            if (importSummary != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: ShapeDecoration(
                  color: palette.green.withValues(alpha: 0.14),
                  shape: LiquidSpace.squircle(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      CupertinoIcons.checkmark_circle_fill,
                      size: 15,
                      color: palette.green,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        importSummary!,
                        style: LiquidType.style(
                          size: 12.5,
                          weight: FontWeight.w600,
                          color: palette.label,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (importError != null) ...[
              const SizedBox(height: 10),
              Text(
                importError!,
                style: LiquidType.style(size: 12, color: palette.red),
              ),
            ],
            if (extractedPath != null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: ShapeDecoration(
                  color: palette.teal.withValues(alpha: 0.12),
                  shape: LiquidSpace.squircle(
                    14,
                    side: BorderSide(
                      color: palette.teal.withValues(alpha: 0.28),
                      width: 0.75,
                    ),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Extension folder opened & "chrome://extensions" copied!',
                      style: LiquidType.style(
                        size: 13,
                        weight: FontWeight.w700,
                        color: palette.label,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '1. Paste chrome://extensions (or edge://extensions) in your browser and switch Developer mode ON (top-right).\n'
                      '2. Click "Load unpacked" and pick: $extractedPath\n'
                      '3. Click "I Agree — Open Sites & Start Counting" in the Flex T. setup tab that opens automatically.',
                      style: LiquidType.style(
                        size: 12,
                        color: palette.secondaryLabel,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (extractError != null) ...[
              const SizedBox(height: 10),
              Text(
                extractError!,
                style: LiquidType.style(size: 12, color: palette.red),
              ),
            ],
          ],
        ),
      );
    }

    if (bridge == null) return content(null);
    return ListenableBuilder(
      listenable: bridge!,
      builder: (context, _) => content(bridge),
    );
  }
}

class _SourceGlassCard extends StatelessWidget {
  const _SourceGlassCard({
    required this.detection,
    required this.stat,
    required this.enabled,
    required this.includeIde,
    required this.onToggle,
    required this.onToggleIde,
  });

  final Detection detection;
  final SourceStat? stat;
  final bool enabled;
  final bool includeIde;
  final ValueChanged<bool> onToggle;
  final ValueChanged<bool> onToggleIde;

  IconData _iconFor(String id) => switch (id) {
        'antigravity' => CupertinoIcons.sparkles,
        'codex' => CupertinoIcons.command,
        'chatgpt_web' => CupertinoIcons.globe,
        'claude_web' => CupertinoIcons.chat_bubble_2_fill,
        'gemini_web' => CupertinoIcons.star_lefthalf_fill,
        _ => CupertinoIcons.chat_bubble_text_fill,
      };

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final color = palette.forSource(detection.sourceId);
    final tokens = stat?.tokens ?? 0;
    final chats = stat?.chats ?? 0;
    final calls = stat?.calls ?? 0;

    return LiquidGlass(
      radius: 22,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: ShapeDecoration(
                  color: color,
                  shape: LiquidSpace.squircle(11),
                ),
                child: Icon(
                  _iconFor(detection.sourceId),
                  color: Colors.white,
                  size: 21,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          detection.displayName,
                          style: LiquidType.style(
                            size: 16.5,
                            weight: FontWeight.w700,
                            color: palette.label,
                          ),
                        ),
                        const SizedBox(width: 9),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(999),
                            color: (detection.installed
                                    ? palette.green
                                    : palette.secondaryLabel)
                                .withValues(alpha: 0.16),
                          ),
                          child: Text(
                            detection.installed ? 'Detected' : 'Not connected',
                            style: LiquidType.style(
                              size: 11,
                              weight: FontWeight.w600,
                              color: detection.installed
                                  ? palette.green
                                  : palette.secondaryLabel,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      detection.summary,
                      style: LiquidType.style(
                        size: 12.5,
                        color: palette.secondaryLabel,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    LiquidFormat.tokens(tokens),
                    style: LiquidType.style(
                      size: 21,
                      weight: FontWeight.w700,
                      color: palette.label,
                      numeric: true,
                    ),
                  ),
                  Text(
                    '$chats chats · ${LiquidFormat.exact(calls)} calls',
                    style: LiquidType.style(
                      size: 11.5,
                      color: palette.secondaryLabel,
                      numeric: true,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 16),
              LiquidSwitch(
                value: enabled,
                onChanged: onToggle,
                activeColor: color,
              ),
            ],
          ),
          if (detection.hasIdeVariant) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: ShapeDecoration(
                color: palette.isDark
                    ? const Color(0x28000000)
                    : const Color(0x0A000000),
                shape: LiquidSpace.squircle(13),
              ),
              child: Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: ShapeDecoration(
                      color: palette.teal,
                      shape: LiquidSpace.squircle(7),
                    ),
                    child: const Icon(
                      CupertinoIcons.chevron_left_slash_chevron_right,
                      size: 14.5,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Include Antigravity IDE',
                          style: LiquidType.style(
                            size: 13,
                            weight: FontWeight.w600,
                            color: palette.label,
                          ),
                        ),
                        Text(
                          'Scans ~/.gemini/antigravity-ide and deduplicates shared conversations automatically.',
                          style: LiquidType.style(
                            size: 11.5,
                            color: palette.secondaryLabel,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  LiquidSwitch(
                    value: includeIde,
                    onChanged: enabled ? onToggleIde : null,
                    activeColor: palette.teal,
                  ),
                ],
              ),
            ),
          ],
          if (detection.paths.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final path in detection.paths)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: ShapeDecoration(
                      color: palette.heatEmpty,
                      shape: LiquidSpace.squircle(8),
                    ),
                    child: Text(
                      path,
                      style: LiquidType.style(
                        size: 11,
                        color: palette.secondaryLabel,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
