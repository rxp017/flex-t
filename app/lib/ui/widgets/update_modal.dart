import 'dart:async';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../update/update_service.dart';
import '../liquid/liquid.dart';

/// Compact Apple Liquid Glass update notification banner/toast used in both
/// DesktopShell (floating top-right notification) and ViewerShell (top banner).
class UpdateAvailableBanner extends StatelessWidget {
  const UpdateAvailableBanner({
    super.key,
    required this.updater,
    required this.onOpenModal,
    this.compact = false,
  });

  final UpdateService updater;
  final VoidCallback onOpenModal;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final info = updater.availableUpdate;
    if (info == null) return const SizedBox.shrink();
    final palette = LiquidPalette.of(context);

    return Material(
      color: Colors.transparent,
      child: LiquidGlass(
        radius: 18,
        tint: palette.elevatedTint,
        refraction: 0.55,
        chroma: 0.3,
        shadow: compact,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: ShapeDecoration(
                color: palette.teal,
                shape: LiquidSpace.squircle(9),
              ),
              child: const Icon(
                CupertinoIcons.arrow_down_circle_fill,
                color: Colors.white,
                size: 18,
              ),
            ),
            const SizedBox(width: 11),
            if (compact)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 210),
                child: _buildText(palette, info),
              )
            else
              Expanded(child: _buildText(palette, info)),
            const SizedBox(width: 10),
            LiquidButton(
              label: 'Update',
              compact: true,
              variant: LiquidButtonVariant.filled,
              color: palette.teal,
              onPressed: onOpenModal,
            ),
            const SizedBox(width: 6),
            LiquidIconButton(
              icon: CupertinoIcons.xmark,
              size: 26,
              tooltip: 'Dismiss',
              onPressed: updater.dismissBanner,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildText(LiquidPalette palette, ReleaseUpdateInfo info) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Update v${info.version} Available',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: LiquidType.style(
            size: 13,
            weight: FontWeight.w700,
            color: palette.label,
          ),
        ),
        Text(
          'Tap to download and install',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: LiquidType.style(
            size: 11.5,
            color: palette.secondaryLabel,
          ),
        ),
      ],
    );
  }
}

/// Shared Apple Liquid Glass Update Dialog for both Windows Desktop and Android Mobile.
class UpdateModal extends StatelessWidget {
  const UpdateModal({
    super.key,
    required this.updater,
    this.onBeforeExit,
  });

  final UpdateService updater;
  final Future<void> Function()? onBeforeExit;

  static String _formatMb(int bytes) =>
      '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final isAndroid = !kIsWeb && Platform.isAndroid;

    return ListenableBuilder(
      listenable: updater,
      builder: (context, _) {
        final info = updater.availableUpdate;
        if (info == null) {
          return LiquidGlass(
            radius: 26,
            tint: palette.elevatedTint,
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'You\'re up to date',
                  style: LiquidType.style(
                    size: 18,
                    weight: FontWeight.w700,
                    color: palette.label,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Flex T. v${updater.currentVersion} is the latest release.',
                  style: LiquidType.style(
                    size: 13.5,
                    color: palette.secondaryLabel,
                  ),
                ),
                const SizedBox(height: 18),
                Align(
                  alignment: Alignment.centerRight,
                  child: LiquidButton(
                    label: 'Done',
                    variant: LiquidButtonVariant.filled,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
              ],
            ),
          );
        }

        final pct = (updater.downloadProgress * 100).round();
        final sizeText = updater.totalBytes > 0
            ? '${_formatMb(updater.downloadedBytes)} / ${_formatMb(updater.totalBytes)}'
            : updater.downloadedBytes > 0
                ? _formatMb(updater.downloadedBytes)
                : '';

        return LiquidGlass(
          radius: 26,
          tint: palette.elevatedTint,
          refraction: 0.72,
          chroma: 0.42,
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const FlexBrandMark(size: 46, tile: true),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Flex T. v${info.version} is Ready',
                          style: LiquidType.style(
                            size: 19,
                            weight: FontWeight.w700,
                            color: palette.label,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Installed: v${updater.currentVersion} · Latest: ${info.tagName}',
                          style: LiquidType.style(
                            size: 12.5,
                            color: palette.secondaryLabel,
                            numeric: true,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!updater.isDownloading)
                    LiquidIconButton(
                      icon: CupertinoIcons.xmark,
                      size: 32,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                ],
              ),
              const SizedBox(height: 16),

              // Release notes box
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 180),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: ShapeDecoration(
                    color: palette.isDark
                        ? const Color(0x36000000)
                        : const Color(0x0D000000),
                    shape: LiquidSpace.squircle(14),
                  ),
                  child: SingleChildScrollView(
                    child: Text(
                      info.notes.isNotEmpty
                          ? info.notes
                          : 'Includes improvements, bug fixes, and performance optimizations.',
                      style: LiquidType.style(
                        size: 12.5,
                        color: palette.secondaryLabel,
                        height: 1.5,
                      ),
                    ),
                  ),
                ),
              ),

              if (updater.isDownloading || updater.statusMessage != null) ...[
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        updater.statusMessage ?? 'Downloading...',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: LiquidType.style(
                          size: 12.5,
                          weight: FontWeight.w600,
                          color: palette.label,
                        ),
                      ),
                    ),
                    if (updater.isDownloading) ...[
                      const SizedBox(width: 8),
                      Text(
                        sizeText.isNotEmpty ? '$pct% · $sizeText' : '$pct%',
                        style: LiquidType.style(
                          size: 12,
                          weight: FontWeight.w600,
                          color: palette.teal,
                          numeric: true,
                        ),
                      ),
                    ],
                  ],
                ),
                if (updater.isDownloading) ...[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: SizedBox(
                      height: 7,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: ColoredBox(color: palette.heatEmpty),
                          ),
                          FractionallySizedBox(
                            widthFactor:
                                updater.downloadProgress.clamp(0.04, 1.0),
                            heightFactor: 1.0,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [palette.blue, palette.teal],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],

              if (updater.errorMessage != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: ShapeDecoration(
                    color: palette.red.withValues(alpha: 0.16),
                    shape: LiquidSpace.squircle(12),
                  ),
                  child: Text(
                    updater.errorMessage!,
                    style: LiquidType.style(
                      size: 12,
                      color: palette.red,
                      height: 1.4,
                    ),
                  ),
                ),
              ],

              if (isAndroid) ...[
                const SizedBox(height: 12),
                Text(
                  'Android opens the system installer automatically once downloaded. All releases from v0.4.0+ share a permanent signing key for seamless 1-tap upgrades.',
                  style: LiquidType.style(
                    size: 11.5,
                    color: palette.tertiaryLabel,
                    height: 1.4,
                  ),
                ),
              ],

              const SizedBox(height: 20),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 10,
                runSpacing: 8,
                children: [
                  LiquidButton(
                    label: 'Release Notes',
                    variant: LiquidButtonVariant.plain,
                    onPressed: updater.openReleasePage,
                  ),
                  if (!updater.isDownloading)
                    LiquidButton(
                      label: 'Later',
                      variant: LiquidButtonVariant.glass,
                      onPressed: () {
                        updater.dismissBanner();
                        Navigator.of(context).pop();
                      },
                    ),
                  LiquidButton(
                    label: updater.isDownloading
                        ? 'Updating...'
                        : isAndroid
                            ? 'Download & Install'
                            : 'Update & Restart',
                    icon: CupertinoIcons.arrow_down_circle_fill,
                    variant: LiquidButtonVariant.filled,
                    color: palette.teal,
                    busy: updater.isDownloading,
                    onPressed: updater.isDownloading
                        ? null
                        : () => unawaited(
                              updater.downloadAndInstall(
                                onBeforeExit: onBeforeExit,
                              ),
                            ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
