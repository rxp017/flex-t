import 'dart:async';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/liquid/liquid.dart';
import '../ui/screens/share_modal.dart';
import '../ui/widgets/activity_heatmap.dart';
import '../ui/widgets/codex_limits_card.dart';
import '../ui/widgets/hour_matrix_card.dart';
import '../ui/widgets/insights_badges.dart';
import '../ui/widgets/lifetime_hero.dart';
import '../ui/widgets/live_panel.dart';
import '../ui/widgets/models_card.dart';
import '../ui/widgets/projects_tools_row.dart';
import '../ui/widgets/source_bar.dart';
import '../ui/widgets/token_mix_card.dart';
import '../ui/widgets/update_modal.dart';
import '../update/app_version.dart';
import 'qr_scan_page.dart';
import 'viewer_controller.dart';

/// Root MaterialApp for Flex T. iOS-inspired Mobile Companion Viewer.
class ViewerApp extends StatelessWidget {
  const ViewerApp({
    super.key,
    required this.controller,
    this.dashboardScrollController,
    this.referenceToday,
    this.showQrScanButton,
    this.initialTab = 0,
  });

  final ViewerController controller;
  final ScrollController? dashboardScrollController;
  final DateTime? referenceToday;
  final bool? showQrScanButton;
  final int initialTab;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller.dashboardController,
      builder: (context, _) {
        return MaterialApp(
          title: 'Flex T.',
          debugShowCheckedModeBanner: false,
          theme: LiquidTheme.build(Brightness.light),
          darkTheme: LiquidTheme.build(Brightness.dark),
          themeMode: controller.dashboardController.themeMode,
          scrollBehavior: const LiquidScrollBehavior(),
          builder: (context, child) => LiquidBackdrop(
            child: child ?? const SizedBox.shrink(),
          ),
          home: ViewerShell(
            controller: controller,
            dashboardScrollController: dashboardScrollController,
            referenceToday: referenceToday,
            showQrScanButton: showQrScanButton,
            initialTab: initialTab,
          ),
        );
      },
    );
  }
}

/// 4-Tab iOS Liquid Glass Companion Shell (Summary, Activity, Models, Awards)
/// plus iOS Unpaired, Loading, and Error states.
class ViewerShell extends StatefulWidget {
  const ViewerShell({
    super.key,
    required this.controller,
    this.dashboardScrollController,
    this.referenceToday,
    this.showQrScanButton,
    this.initialTab = 0,
  });

  final ViewerController controller;
  final ScrollController? dashboardScrollController;
  final DateTime? referenceToday;
  final bool? showQrScanButton;
  final int initialTab;

  @override
  State<ViewerShell> createState() => _ViewerShellState();
}

class _ViewerShellState extends State<ViewerShell> with WidgetsBindingObserver {
  static const List<LiquidTabItem> _tabs = [
    LiquidTabItem(
      label: 'Summary',
      icon: CupertinoIcons.square_grid_2x2,
      activeIcon: CupertinoIcons.square_grid_2x2_fill,
    ),
    LiquidTabItem(
      label: 'Activity',
      icon: CupertinoIcons.flame,
      activeIcon: CupertinoIcons.flame_fill,
    ),
    LiquidTabItem(
      label: 'Models',
      icon: CupertinoIcons.chart_pie,
      activeIcon: CupertinoIcons.chart_pie_fill,
    ),
    LiquidTabItem(
      label: 'Awards',
      icon: CupertinoIcons.rosette,
      activeIcon: CupertinoIcons.rosette,
    ),
  ];

  final TextEditingController _codeCtrl = TextEditingController();
  String? _inputError;
  bool _pairingBusy = false;
  late int _currentTab;

  bool get _canScanQr =>
      widget.showQrScanButton ??
      (!kIsWeb && (Platform.isAndroid || Platform.isIOS));

  @override
  void initState() {
    super.initState();
    _currentTab = widget.initialTab.clamp(0, _tabs.length - 1);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didUpdateWidget(covariant ViewerShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTab != widget.initialTab) {
      _currentTab = widget.initialTab.clamp(0, _tabs.length - 1);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _codeCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.controller.startForegroundPolling();
      widget.controller.dashboardController.updateService.onAppResumed();
      if (widget.controller.pairing != null) {
        unawaited(widget.controller.refresh());
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      widget.controller.stopForegroundPolling();
    }
  }

  void _openUpdateModal() {
    showLiquidDialog<void>(
      context: context,
      maxWidth: 440,
      builder: (_) => UpdateModal(
        updater: widget.controller.dashboardController.updateService,
      ),
    );
  }

  Future<void> _submitPairingCode(String raw) async {
    setState(() {
      _inputError = null;
      _pairingBusy = true;
    });
    final err = await widget.controller.pair(raw);
    if (!mounted) return;
    setState(() {
      _pairingBusy = false;
      _inputError = err;
    });
  }

  Future<void> _pasteFromClipboard() async {
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    final text = (clip?.text ?? '').trim();
    if (!mounted) return;
    if (text.isEmpty) {
      setState(() => _inputError = 'Clipboard is empty.');
      return;
    }
    _codeCtrl.text = text;
    setState(() => _inputError = null);
    if (text.startsWith('flext://pair')) {
      await _submitPairingCode(text);
    }
  }

  Future<void> _openQrScanner() async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return;
    final scanned = await Navigator.of(context).push<String>(
      CupertinoPageRoute(builder: (_) => const QrScanPage()),
    );
    if (!mounted || scanned == null || scanned.isEmpty) return;
    _codeCtrl.text = scanned;
    await _submitPairingCode(scanned);
  }

  Future<void> _openOptionsSheet() async {
    final ctrl = widget.controller;
    final dash = ctrl.dashboardController;

    await showLiquidSheet<void>(
      context: context,
      builder: (ctx) => ListenableBuilder(
        listenable: Listenable.merge([ctrl, dash, dash.updateService]),
        builder: (ctx, _) {
          final palette = LiquidPalette.of(ctx);
          final updater = dash.updateService;
          final avail = updater.availableUpdate;
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 26),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 4, 6, 14),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Options',
                        style: LiquidType.style(
                          size: 20,
                          weight: FontWeight.w700,
                          color: palette.label,
                        ),
                      ),
                      LiquidIconButton(
                        icon: CupertinoIcons.xmark,
                        size: 34,
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                ),
                LiquidListSection(
                  header: 'Display',
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Theme',
                            style: LiquidType.style(
                              size: 14,
                              weight: FontWeight.w500,
                              color: palette.label,
                            ),
                          ),
                          const SizedBox(height: 10),
                          LiquidSegmentedControl<ThemeMode>(
                            selected: dash.themeMode,
                            onChanged: dash.setThemeMode,
                            segments: const [
                              LiquidSegment(
                                value: ThemeMode.system,
                                label: 'System',
                              ),
                              LiquidSegment(
                                value: ThemeMode.light,
                                label: 'Light',
                              ),
                              LiquidSegment(
                                value: ThemeMode.dark,
                                label: 'Dark',
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    LiquidListRow(
                      icon: CupertinoIcons.bolt_fill,
                      iconColor: palette.teal,
                      title: 'Include cached tokens',
                      trailing: LiquidSwitch(
                        value: dash.includeCache,
                        onChanged: dash.toggleIncludeCache,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                LiquidListSection(
                  header: 'Connection · ${ctrl.pcName}',
                  children: [
                    LiquidListRow(
                      icon: CupertinoIcons.arrow_2_circlepath,
                      iconColor: palette.blue,
                      title: 'Sync now',
                      subtitle: _syncSubtitle(ctrl),
                      onTap: () {
                        Navigator.of(ctx).pop();
                        unawaited(ctrl.refresh());
                      },
                    ),
                    LiquidListRow(
                      icon: CupertinoIcons.link,
                      iconColor: palette.red,
                      title: 'Unpair from PC',
                      destructive: true,
                      onTap: () {
                        Navigator.of(ctx).pop();
                        unawaited(_confirmUnpair());
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                LiquidListSection(
                  header: 'About & Updates',
                  children: [
                    const LiquidListRow(
                      leading: FlexBrandMark(size: 26, tile: true),
                      title: 'Flex T.',
                      valueText: 'v$kFlexTVersion',
                    ),
                    LiquidListRow(
                      icon: CupertinoIcons.arrow_down_circle_fill,
                      iconColor: avail != null ? palette.teal : palette.blue,
                      title: avail != null
                          ? 'Update to v${avail.version}'
                          : 'Check for updates',
                      subtitle: updater.isChecking
                          ? 'Checking GitHub Releases...'
                          : avail != null
                              ? 'New version ready to install'
                              : updater.errorMessage ??
                                  updater.statusMessage ??
                                  'Checks GitHub Releases automatically',
                      showChevron: true,
                      onTap: updater.isChecking
                          ? null
                          : () {
                              if (avail != null) {
                                Navigator.of(ctx).pop();
                                _openUpdateModal();
                              } else {
                                unawaited(updater.checkForUpdates(manual: true));
                              }
                            },
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _confirmUnpair() async {
    final palette = LiquidPalette.of(context);
    final ok = await showLiquidDialog<bool>(
      context: context,
      maxWidth: 380,
      builder: (ctx) => LiquidGlass(
        radius: 24,
        tint: palette.elevatedTint,
        refraction: 0.7,
        chroma: 0.4,
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Unpair from PC?',
              style: LiquidType.style(
                size: 18,
                weight: FontWeight.w700,
                color: palette.label,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'This clears the cached stats and pairing key from this device. Your PC data stays untouched.',
              style: LiquidType.style(
                size: 13.5,
                color: palette.secondaryLabel,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                LiquidButton(
                  label: 'Cancel',
                  variant: LiquidButtonVariant.glass,
                  onPressed: () => Navigator.of(ctx).pop(false),
                ),
                const SizedBox(width: 10),
                LiquidButton(
                  label: 'Unpair',
                  variant: LiquidButtonVariant.filled,
                  color: palette.red,
                  onPressed: () => Navigator.of(ctx).pop(true),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      _codeCtrl.clear();
      await widget.controller.unpair();
    }
  }

  String _syncSubtitle(ViewerController ctrl) {
    final now = widget.referenceToday ?? DateTime.now();
    final fetched = ctrl.fetchedAt;
    final age = fetched != null
        ? LiquidFormat.relativeSeconds(
            now.difference(fetched).inSeconds.clamp(0, 1 << 30).toDouble(),
          )
        : 'just now';
    final viaLabel = ctrl.via == 'wifi'
        ? 'Wi-Fi'
        : ctrl.via == 'internet'
            ? 'Internet'
            : 'Sync';
    return 'Updated $age · via $viaLabel from ${ctrl.pcName}';
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    return ListenableBuilder(
      listenable: Listenable.merge([
        ctrl,
        ctrl.dashboardController,
        ctrl.dashboardController.updateService,
      ]),
      builder: (context, _) {
        return Scaffold(
          backgroundColor: Colors.transparent,
          body: switch (ctrl.state) {
            ViewerState.unpaired => SafeArea(child: _buildUnpaired(ctrl)),
            ViewerState.loading => SafeArea(child: _buildLoading(ctrl)),
            ViewerState.error => SafeArea(child: _buildError(ctrl)),
            ViewerState.ready => _buildReady(ctrl),
          },
        );
      },
    );
  }

  Widget _buildUnpaired(ViewerController ctrl) {
    final palette = LiquidPalette.of(context);
    const helpSteps = [
      ('Open Flex T. on Windows', 'Go to the Phone tab in the sidebar'),
      ('Tap Reveal QR', 'Or tap Copy pairing code to paste here'),
      ('Scan & stay live', 'End-to-end encrypted sync over Wi-Fi or relay'),
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 26, 20, 36),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (ctrl.dashboardController.updateService.showBanner) ...[
                UpdateAvailableBanner(
                  updater: ctrl.dashboardController.updateService,
                  onOpenModal: _openUpdateModal,
                ),
                const SizedBox(height: 18),
              ],
              const Center(
                child: FlexBrandMark(size: 72, animate: true, tile: true),
              ),
              const SizedBox(height: 18),
              Text(
                'Pair with your PC',
                textAlign: TextAlign.center,
                style: LiquidType.style(
                  size: 30,
                  weight: FontWeight.w700,
                  color: palette.label,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Carry your live Flex T. token counter anywhere — end-to-end encrypted straight from your laptop.',
                textAlign: TextAlign.center,
                style: LiquidType.style(
                  size: 14,
                  color: palette.secondaryLabel,
                  height: 1.48,
                ),
              ),
              const SizedBox(height: 26),

              if (_canScanQr) ...[
                LiquidButton(
                  label: 'Scan QR code',
                  icon: CupertinoIcons.qrcode_viewfinder,
                  variant: LiquidButtonVariant.filled,
                  expand: true,
                  onPressed: _pairingBusy ? null : _openQrScanner,
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: Divider(
                        height: 0.5,
                        thickness: 0.5,
                        color: palette.separator,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text(
                        'OR PASTE CODE',
                        style: LiquidType.style(
                          size: 10.5,
                          weight: FontWeight.w600,
                          color: palette.secondaryLabel,
                          letterSpacing: 1.0,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Divider(
                        height: 0.5,
                        thickness: 0.5,
                        color: palette.separator,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
              ],

              // Paste pairing code Liquid Glass card
              LiquidGlass(
                radius: 22,
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Paste pairing code',
                      style: LiquidType.style(
                        size: 15,
                        weight: FontWeight.w600,
                        color: palette.label,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: ShapeDecoration(
                        color: palette.isDark
                            ? const Color(0x36000000)
                            : const Color(0x0D000000),
                        shape: LiquidSpace.squircle(12),
                      ),
                      child: TextField(
                        controller: _codeCtrl,
                        minLines: 2,
                        maxLines: 3,
                        style: LiquidType.style(
                          size: 13.5,
                          color: palette.label,
                        ),
                        decoration: InputDecoration(
                          hintText: 'flext://pair?v=1&id=...&k=...',
                          hintStyle: LiquidType.style(
                            size: 13,
                            color: palette.tertiaryLabel,
                          ),
                          isDense: true,
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                    if (_inputError != null && _inputError!.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        _inputError!,
                        style: LiquidType.style(
                          size: 12.5,
                          color: palette.red,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        LiquidButton(
                          label: 'Paste',
                          icon: CupertinoIcons.doc_on_clipboard,
                          variant: LiquidButtonVariant.glass,
                          onPressed: _pairingBusy ? null : _pasteFromClipboard,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: LiquidButton(
                            label: _pairingBusy ? 'Connecting...' : 'Connect',
                            variant: LiquidButtonVariant.filled,
                            color: palette.teal,
                            busy: _pairingBusy,
                            expand: true,
                            onPressed: _pairingBusy
                                ? null
                                : () => _submitPairingCode(_codeCtrl.text),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              LiquidListSection(
                header: 'How to Pair',
                children: [
                  for (var i = 0; i < helpSteps.length; i++)
                    LiquidListRow(
                      leading: Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: palette.blue.withValues(alpha: 0.18),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '${i + 1}',
                          style: LiquidType.style(
                            size: 12,
                            weight: FontWeight.w700,
                            color: palette.blue,
                            numeric: true,
                          ),
                        ),
                      ),
                      title: helpSteps[i].$1,
                      subtitle: helpSteps[i].$2,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLoading(ViewerController ctrl) {
    final palette = LiquidPalette.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: LiquidGlass(
            radius: 26,
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CupertinoActivityIndicator(
                  radius: 16,
                  color: palette.blue,
                ),
                const SizedBox(height: 18),
                Text(
                  'Syncing with ${ctrl.pcName}...',
                  textAlign: TextAlign.center,
                  style: LiquidType.style(
                    size: 17,
                    weight: FontWeight.w700,
                    color: palette.label,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Checking local Wi-Fi first, then encrypted relay.',
                  textAlign: TextAlign.center,
                  style: LiquidType.style(
                    size: 13,
                    color: palette.secondaryLabel,
                  ),
                ),
                const SizedBox(height: 20),
                LiquidButton(
                  label: 'Cancel & unpair',
                  variant: LiquidButtonVariant.plain,
                  color: palette.secondaryLabel,
                  onPressed: ctrl.unpair,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildError(ViewerController ctrl) {
    final palette = LiquidPalette.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: LiquidGlass(
            radius: 26,
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 54,
                    height: 54,
                    decoration: ShapeDecoration(
                      color: palette.orange.withValues(alpha: 0.18),
                      shape: LiquidSpace.squircle(16),
                    ),
                    child: Icon(
                      CupertinoIcons.wifi_slash,
                      color: palette.orange,
                      size: 28,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Could not sync yet',
                  textAlign: TextAlign.center,
                  style: LiquidType.style(
                    size: 19,
                    weight: FontWeight.w700,
                    color: palette.label,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  ctrl.errorMessage ??
                      'Make sure Flex T. is running on your PC, then retry.',
                  textAlign: TextAlign.center,
                  style: LiquidType.style(
                    size: 13.5,
                    color: palette.secondaryLabel,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 22),
                LiquidButton(
                  label: 'Retry',
                  icon: CupertinoIcons.arrow_2_circlepath,
                  variant: LiquidButtonVariant.filled,
                  busy: ctrl.isRefreshing,
                  expand: true,
                  onPressed: ctrl.isRefreshing ? null : ctrl.refresh,
                ),
                const SizedBox(height: 10),
                LiquidButton(
                  label: 'Unpair & scan again',
                  variant: LiquidButtonVariant.glass,
                  expand: true,
                  onPressed: ctrl.unpair,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildReady(ViewerController ctrl) {
    final palette = LiquidPalette.of(context);
    final dash = ctrl.dashboardController;
    final snap = dash.snapshot;
    final view = dash.activeView;
    final allView = snap?.viewFor('all') ?? view;
    final refNowSec =
        (widget.referenceToday ?? DateTime.now()).millisecondsSinceEpoch /
            1000.0;
    final hasCodexLimits =
        view.codexLimits != null && view.codexLimits!['limits'] is Map;
    final unlocked = view.badges.where((b) => b.unlocked).length;

    final trailingActions = <Widget>[
      LiquidIconButton(
        icon: dash.privateMode
            ? CupertinoIcons.eye_slash_fill
            : CupertinoIcons.eye,
        tooltip: dash.privateMode ? 'Private mode ON' : 'Private mode',
        active: dash.privateMode,
        accent: palette.purple,
        size: 38,
        onPressed: dash.togglePrivateMode,
      ),
      LiquidIconButton(
        icon: CupertinoIcons.share,
        tooltip: 'Share flex card',
        size: 38,
        onPressed: () {
          showLiquidDialog<void>(
            context: context,
            maxWidth: 880,
            builder: (_) => ShareModal(
              controller: dash,
              referenceToday: widget.referenceToday,
            ),
          );
        },
      ),
      LiquidIconButton(
        icon: CupertinoIcons.ellipsis_circle,
        tooltip: 'More options',
        size: 38,
        onPressed: _openOptionsSheet,
      ),
    ];

    final offlineBanner = ctrl.isOffline
        ? Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: LiquidGlass(
              radius: 16,
              tint: palette.orange.withValues(alpha: 0.22),
              refraction: 0.4,
              chroma: 0.2,
              shadow: false,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  Icon(
                    CupertinoIcons.wifi_slash,
                    size: 16,
                    color: palette.orange,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      'Offline — showing last sync',
                      style: LiquidType.style(
                        size: 12.5,
                        weight: FontWeight.w600,
                        color: palette.label,
                      ),
                    ),
                  ),
                  LiquidButton(
                    label: 'Retry',
                    compact: true,
                    variant: LiquidButtonVariant.glass,
                    onPressed: ctrl.isRefreshing ? null : ctrl.refresh,
                  ),
                ],
              ),
            ),
          )
        : null;

    final updateBanner = dash.updateService.showBanner
        ? Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: UpdateAvailableBanner(
              updater: dash.updateService,
              onOpenModal: _openUpdateModal,
            ),
          )
        : null;

    final Widget? topBanner;
    if (updateBanner != null && offlineBanner != null) {
      topBanner = Column(
        mainAxisSize: MainAxisSize.min,
        children: [updateBanner, offlineBanner],
      );
    } else {
      topBanner = updateBanner ?? offlineBanner;
    }

    Widget padded(Widget child, {double bottom = 16}) => SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, bottom),
            child: child,
          ),
        );

    final activePage = switch (_currentTab) {
      0 => LiquidLargeTitleScaffold(
          storageKey: const PageStorageKey<String>('mobile_summary'),
          scrollController: widget.dashboardScrollController,
          title: 'Summary',
          subtitle: _syncSubtitle(ctrl),
          trailing: trailingActions,
          banner: topBanner,
          onRefresh: ctrl.refresh,
          slivers: [
            padded(
              SourceBar(
                allSources: allView.sources,
                enabledSourceIds: dash.settings.enabledSources,
                selectedFilter: dash.sourceFilter,
                includeCache: dash.includeCache,
                onSelect: dash.setSourceFilter,
                showSegments: true,
              ),
            ),
            padded(
              LifetimeHero(
                profile: dash.settings.profile,
                view: view,
                includeCache: dash.includeCache,
                onToggleCache: dash.toggleIncludeCache,
                sourceLabel: LiquidPalette.nameForSource(dash.sourceFilter),
              ),
            ),
            padded(
              LivePanel(
                view: view,
                includeCache: dash.includeCache,
                privateMode: dash.privateMode,
                lastDelta: dash.lastTodayDelta,
                deltaSeq: dash.deltaSeq,
              ),
            ),
            if (hasCodexLimits)
              padded(
                CodexLimitsCard(
                  codexLimits: view.codexLimits!,
                  referenceNowSec: refNowSec,
                ),
              ),
            padded(
              Text(
                'Synced from ${ctrl.pcName} · End-to-end encrypted · Pull down to refresh',
                textAlign: TextAlign.center,
                style: LiquidType.style(
                  size: 11.5,
                  color: palette.secondaryLabel,
                ),
              ),
              bottom: 8,
            ),
          ],
        ),
      1 => LiquidLargeTitleScaffold(
          storageKey: const PageStorageKey<String>('mobile_activity'),
          title: 'Activity',
          subtitle:
              '${view.headline.activeDays} active days · ${view.headline.currentStreak}d current streak',
          trailing: trailingActions,
          banner: offlineBanner,
          onRefresh: ctrl.refresh,
          slivers: [
            padded(
              ActivityHeatmap(
                daily: view.daily,
                includeCache: dash.includeCache,
                referenceToday: widget.referenceToday,
              ),
            ),
            padded(HourMatrixCard(view: view)),
            padded(
              ProjectsAndToolsSection(
                view: view,
                privateMode: dash.privateMode,
              ),
            ),
          ],
        ),
      2 => LiquidLargeTitleScaffold(
          storageKey: const PageStorageKey<String>('mobile_models'),
          title: 'Models',
          subtitle:
              '${view.models.length} models · ${(view.insights.cacheHitRate * 100).toStringAsFixed(1)}% cache hit',
          trailing: trailingActions,
          banner: offlineBanner,
          onRefresh: ctrl.refresh,
          slivers: [
            padded(ModelsCard(view: view, includeCache: dash.includeCache)),
            padded(TokenMixCard(view: view)),
          ],
        ),
      _ => LiquidLargeTitleScaffold(
          storageKey: const PageStorageKey<String>('mobile_awards'),
          title: 'Awards',
          subtitle:
              '$unlocked of ${view.badges.length} unlocked · ${view.tier} tier',
          trailing: trailingActions,
          banner: offlineBanner,
          onRefresh: ctrl.refresh,
          slivers: [
            padded(
              InsightsAndBadgesSection(
                view: view,
                privateMode: dash.privateMode,
                showInsights: false,
                showAwards: true,
                showAwardsHeader: false,
              ),
            ),
            padded(
              InsightsAndBadgesSection(
                view: view,
                privateMode: dash.privateMode,
                showInsights: true,
                showAwards: false,
              ),
            ),
          ],
        ),
    };

    return Stack(
      children: [
        Positioned.fill(
          child: LiquidPageSwitcher(
            childKey: ValueKey(_currentTab),
            child: activePage,
          ),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: LiquidTabBar(
            items: _tabs,
            currentIndex: _currentTab,
            onTap: (idx) {
              if (_currentTab != idx) {
                if (!kIsWeb && Platform.isAndroid) {
                  HapticFeedback.selectionClick();
                }
                setState(() => _currentTab = idx);
              }
            },
          ),
        ),
      ],
    );
  }
}
