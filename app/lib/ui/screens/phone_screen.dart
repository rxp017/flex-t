import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../state/app_controller.dart';
import '../../sync/sync_config.dart';
import '../../sync/sync_service.dart';
import '../liquid/liquid.dart';

/// Desktop Phone Companion screen in Apple Liquid Glass: screen-safe QR pairing card
/// on the left, inset-grouped Same Wi-Fi, Internet Relay, Quick Setup, Privacy, and Advanced on the right.
class PhoneScreen extends StatefulWidget {
  const PhoneScreen({
    super.key,
    required this.controller,
    this.syncService,
    this.referenceNow,
  });

  final AppController controller;
  final SyncService? syncService;
  final DateTime? referenceNow;

  @override
  State<PhoneScreen> createState() => _PhoneScreenState();
}

class _PhoneScreenState extends State<PhoneScreen> {
  bool _qrRevealed = false;
  bool _advancedOpen = false;
  bool _copiedFeedback = false;
  bool _relaySavedFeedback = false;
  Timer? _autoHideTimer;
  Timer? _feedbackTimer;
  late TextEditingController _relayUrlCtrl;
  String? _lastSyncedUrlText;

  @override
  void initState() {
    super.initState();
    final initialUrl = widget.syncService?.relayUrl ?? kDefaultRelayUrl;
    _lastSyncedUrlText = initialUrl;
    _relayUrlCtrl = TextEditingController(text: initialUrl);
  }

  @override
  void didUpdateWidget(covariant PhoneScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final url = widget.syncService?.relayUrl ?? kDefaultRelayUrl;
    if (url != _lastSyncedUrlText) {
      _lastSyncedUrlText = url;
      _relayUrlCtrl.text = url;
    }
  }

  @override
  void dispose() {
    _autoHideTimer?.cancel();
    _feedbackTimer?.cancel();
    _relayUrlCtrl.dispose();
    super.dispose();
  }

  void _revealQr() {
    _autoHideTimer?.cancel();
    setState(() => _qrRevealed = true);
    _autoHideTimer = Timer(const Duration(seconds: 60), () {
      if (mounted) {
        setState(() => _qrRevealed = false);
      }
    });
  }

  void _hideQr() {
    _autoHideTimer?.cancel();
    setState(() => _qrRevealed = false);
  }

  Future<void> _copyPairingCode(String uri) async {
    if (uri.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: uri));
    if (!mounted) return;
    setState(() => _copiedFeedback = true);
    _feedbackTimer?.cancel();
    _feedbackTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _copiedFeedback = false);
    });
  }

  Future<void> _confirmReset(SyncService sync) async {
    final palette = LiquidPalette.of(context);
    final confirmed = await showLiquidDialog<bool>(
      context: context,
      builder: (ctx) => LiquidGlass(
        radius: 24,
        tint: palette.elevatedTint,
        refraction: 0.7,
        chroma: 0.4,
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: ShapeDecoration(
                    color: palette.red,
                    shape: LiquidSpace.squircle(11),
                  ),
                  child: const Icon(
                    CupertinoIcons.arrow_2_circlepath,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Reset pairing key?',
                    style: LiquidType.style(
                      size: 17,
                      weight: FontWeight.w700,
                      color: palette.label,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              'This generates a brand-new encryption key and clears your old relay channel. Any previously paired phone will need to scan the new QR code.',
              style: LiquidType.style(
                size: 13,
                color: palette.secondaryLabel,
                height: 1.48,
              ),
            ),
            const SizedBox(height: 22),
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
                  label: 'Reset pairing',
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

    if (confirmed == true) {
      _hideQr();
      await sync.resetPairing();
    }
  }

  String _relativeTime(DateTime? dt) {
    if (dt == null) return 'Never';
    final now = widget.referenceNow ?? DateTime.now();
    final secs = now.difference(dt).inSeconds;
    if (secs < 0) return 'just now';
    return LiquidFormat.relativeSeconds(secs.toDouble());
  }

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final sync = widget.syncService;
    if (sync == null) {
      return Center(
        child: Text(
          'Phone sync is initializing...',
          style: LiquidType.style(size: 14, color: palette.secondaryLabel),
        ),
      );
    }

    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        final qrCard = _buildQrCard(sync, palette);
        final rightCol = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildWifiSection(sync, palette),
            const SizedBox(height: 18),
            _buildRelaySection(sync, palette),
            const SizedBox(height: 18),
            _buildHowToSection(palette),
            const SizedBox(height: 18),
            _buildPrivacySection(palette),
            const SizedBox(height: 18),
            _buildAdvancedSection(sync, palette),
          ],
        );

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 48),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  if (constraints.maxWidth >= 860) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 5, child: qrCard),
                        const SizedBox(width: 20),
                        Expanded(flex: 6, child: rightCol),
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      qrCard,
                      const SizedBox(height: 18),
                      rightCol,
                    ],
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildQrCard(SyncService sync, LiquidPalette palette) {
    final uri = sync.pairingUri;

    return LiquidGlass(
      radius: 24,
      refraction: 0.65,
      chroma: 0.35,
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: ShapeDecoration(
                  color: palette.blue,
                  shape: LiquidSpace.squircle(8),
                ),
                child: const Icon(
                  CupertinoIcons.qrcode,
                  color: Colors.white,
                  size: 16,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Pair Your Phone',
                  style: LiquidType.style(
                    size: 16.5,
                    weight: FontWeight.w700,
                    color: palette.label,
                  ),
                ),
              ),
              if (_qrRevealed)
                LiquidButton(
                  label: 'Hide',
                  compact: true,
                  variant: LiquidButtonVariant.plain,
                  color: palette.secondaryLabel,
                  onPressed: _hideQr,
                ),
            ],
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Hidden by default so you can safely screenshot Flex T. Auto-hides 60s after reveal.',
              style: LiquidType.style(
                size: 12.5,
                color: palette.secondaryLabel,
                height: 1.45,
              ),
            ),
          ),
          const SizedBox(height: 22),

          if (_qrRevealed && uri.isNotEmpty)
            ClipRSuperellipse(
              borderRadius: BorderRadius.circular(22),
              child: Container(
                padding: const EdgeInsets.all(14),
                color: Colors.white,
                child: QrImageView(
                  data: uri,
                  version: QrVersions.auto,
                  size: 224,
                  backgroundColor: Colors.white,
                  eyeStyle: const QrEyeStyle(
                    eyeShape: QrEyeShape.square,
                    color: Color(0xFF0A0A12),
                  ),
                  dataModuleStyle: const QrDataModuleStyle(
                    dataModuleShape: QrDataModuleShape.square,
                    color: Color(0xFF0A0A12),
                  ),
                ),
              ),
            )
          else
            Container(
              width: 252,
              height: 252,
              decoration: ShapeDecoration(
                color: palette.isDark
                    ? const Color(0x33000000)
                    : const Color(0x0D000000),
                shape: LiquidSpace.squircle(
                  24,
                  side: BorderSide(color: palette.hairline, width: 1.0),
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const FlexBrandMark(size: 62, animate: true, tile: true),
                  const SizedBox(height: 14),
                  Text(
                    'QR hidden for privacy',
                    style: LiquidType.style(
                      size: 13.5,
                      weight: FontWeight.w600,
                      color: palette.label,
                    ),
                  ),
                  const SizedBox(height: 14),
                  LiquidButton(
                    label: 'Reveal QR',
                    icon: CupertinoIcons.eye_fill,
                    variant: LiquidButtonVariant.filled,
                    onPressed: uri.isEmpty ? null : _revealQr,
                  ),
                ],
              ),
            ),

          const SizedBox(height: 22),
          LiquidButton(
            label: _copiedFeedback ? 'Copied to clipboard' : 'Copy pairing code',
            icon: _copiedFeedback
                ? CupertinoIcons.checkmark_alt
                : CupertinoIcons.doc_on_doc,
            variant: LiquidButtonVariant.glass,
            color: _copiedFeedback ? palette.green : null,
            expand: true,
            onPressed: uri.isEmpty ? null : () => _copyPairingCode(uri),
          ),
          const SizedBox(height: 8),
          LiquidButton(
            label: 'Reset pairing',
            icon: CupertinoIcons.arrow_2_circlepath,
            variant: LiquidButtonVariant.plain,
            color: palette.secondaryLabel,
            expand: true,
            onPressed: () => _confirmReset(sync),
          ),
        ],
      ),
    );
  }

  Widget _buildWifiSection(SyncService sync, LiquidPalette palette) {
    final ips = sync.lanIps;
    final lastSynced = sync.lastPhoneFetchAt != null
        ? 'Phone last synced ${_relativeTime(sync.lastPhoneFetchAt)}'
        : 'Waiting for first Wi-Fi sync';

    return LiquidListSection(
      header: 'Same Wi-Fi',
      footer: lastSynced,
      children: [
        LiquidListRow(
          icon: CupertinoIcons.wifi,
          iconColor: sync.lanRunning ? palette.green : palette.secondaryLabel,
          title: 'Local Sync Server',
          subtitle: ips.isEmpty
              ? 'No local Wi-Fi IPv4 detected · Port ${sync.lanPort}'
              : ips.map((ip) => '$ip:${sync.lanPort}').join('  ·  '),
          trailing: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              color: (sync.lanRunning
                      ? palette.green
                      : palette.secondaryLabel)
                  .withValues(alpha: 0.16),
            ),
            child: Text(
              sync.lanRunning ? 'Ready' : 'Offline',
              style: LiquidType.style(
                size: 11.5,
                weight: FontWeight.w600,
                color:
                    sync.lanRunning ? palette.green : palette.secondaryLabel,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRelaySection(SyncService sync, LiquidPalette palette) {
    final err = sync.lastRelayError;
    final statusText = !sync.relayEnabled
        ? 'Relay disabled — syncs on same Wi-Fi only'
        : err ??
            (sync.lastRelayPushAt != null
                ? 'Last pushed ${_relativeTime(sync.lastRelayPushAt)}'
                : 'Ready to push encrypted snapshot');

    return LiquidListSection(
      header: 'Internet Relay',
      footer:
          'Lets your phone stay up to date anywhere, even away from your home Wi-Fi.',
      children: [
        LiquidListRow(
          icon: CupertinoIcons.cloud_fill,
          iconColor: palette.teal,
          title: 'Encrypted Relay Sync',
          subtitle: statusText,
          trailing: LiquidSwitch(
            value: sync.relayEnabled,
            onChanged: sync.setRelayEnabled,
            activeColor: palette.green,
          ),
        ),
        LiquidListRow(
          icon: CupertinoIcons.arrow_up_arrow_down,
          iconColor: palette.blue,
          title: 'Manual Push',
          subtitle: 'Immediately upload latest encrypted snapshot',
          trailing: LiquidButton(
            label: sync.isPushing ? 'Syncing...' : 'Sync now',
            compact: true,
            busy: sync.isPushing,
            variant: LiquidButtonVariant.filled,
            onPressed:
                (!sync.relayEnabled || sync.isPushing) ? null : sync.syncNow,
          ),
        ),
      ],
    );
  }

  Widget _buildHowToSection(LiquidPalette palette) {
    const steps = [
      ('Install Flex T. on Android', 'Download the APK from GitHub Releases'),
      ('Open & tap Scan QR', 'No login or account setup needed'),
      ('Point at this code', 'Your stats sync over Wi-Fi or encrypted relay'),
    ];
    return LiquidListSection(
      header: 'Quick Setup',
      children: [
        for (var i = 0; i < steps.length; i++)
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
            title: steps[i].$1,
            subtitle: steps[i].$2,
          ),
      ],
    );
  }

  Widget _buildPrivacySection(LiquidPalette palette) {
    return LiquidListSection(
      header: 'Privacy',
      children: [
        LiquidListRow(
          icon: CupertinoIcons.lock_shield_fill,
          iconColor: palette.green,
          title: 'End-to-End Encrypted',
          subtitle:
              'Your laptop is your private database. Snapshots are compressed and AES-256-GCM encrypted with a key that only leaves your PC through your QR code.',
        ),
      ],
    );
  }

  Widget _buildAdvancedSection(SyncService sync, LiquidPalette palette) {
    return LiquidListSection(
      header: 'Advanced',
      children: [
        LiquidListRow(
          icon: CupertinoIcons.slider_horizontal_3,
          iconColor: palette.indigo,
          title: 'Custom Relay URL',
          subtitle: 'For self-hosted Cloudflare Workers',
          trailing: Icon(
            _advancedOpen
                ? CupertinoIcons.chevron_up
                : CupertinoIcons.chevron_down,
            size: 14,
            color: palette.secondaryLabel,
          ),
          onTap: () => setState(() => _advancedOpen = !_advancedOpen),
        ),
        if (_advancedOpen)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            child: Row(
              children: [
                Expanded(
                  child: Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: ShapeDecoration(
                      color: palette.isDark
                          ? const Color(0x33000000)
                          : const Color(0x0D000000),
                      shape: LiquidSpace.squircle(10),
                    ),
                    alignment: Alignment.centerLeft,
                    child: TextField(
                      controller: _relayUrlCtrl,
                      style: LiquidType.style(size: 12.5, color: palette.label),
                      decoration: InputDecoration(
                        hintText: kDefaultRelayUrl,
                        hintStyle: LiquidType.style(
                          size: 12.5,
                          color: palette.tertiaryLabel,
                        ),
                        isDense: true,
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                LiquidButton(
                  label: _relaySavedFeedback ? 'Saved' : 'Save',
                  compact: true,
                  variant: LiquidButtonVariant.filled,
                  color: _relaySavedFeedback ? palette.green : palette.blue,
                  onPressed: () async {
                    await sync.setRelayUrl(_relayUrlCtrl.text);
                    if (!mounted) return;
                    setState(() => _relaySavedFeedback = true);
                    Future<void>.delayed(const Duration(seconds: 2), () {
                      if (mounted) {
                        setState(() => _relaySavedFeedback = false);
                      }
                    });
                  },
                ),
              ],
            ),
          ),
      ],
    );
  }
}
