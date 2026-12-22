import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flex_core/flex_core.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../state/app_controller.dart';
import '../liquid/liquid.dart';

enum ShareTemplate { glass, story }

/// Apple Liquid Glass share modal rendering privacy-safe PNG cards via RepaintBoundary:
/// - `Glass` (1200x675 landscape)
/// - `Story` (1080x1920 vertical)
/// Never renders any chat titles, workspace names, or account emails.
class ShareModal extends StatefulWidget {
  const ShareModal({
    super.key,
    required this.controller,
    this.referenceToday,
  });

  final AppController controller;
  final DateTime? referenceToday;

  @override
  State<ShareModal> createState() => _ShareModalState();
}

class _ShareModalState extends State<ShareModal> {
  final GlobalKey _cardKey = GlobalKey();
  ShareTemplate _template = ShareTemplate.glass;
  String _status = '';
  bool _statusErr = false;
  bool _busy = false;

  Future<Uint8List?> _capturePng() async {
    final boundary =
        _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    final image = await boundary.toImage(pixelRatio: 2.0);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    return byteData?.buffer.asUint8List();
  }

  Future<void> _savePng() async {
    setState(() {
      _busy = true;
      _status = '';
      _statusErr = false;
    });
    try {
      final bytes = await _capturePng();
      if (bytes == null) throw StateError('Unable to capture card');
      final now = DateTime.now();
      final dateStr =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final suffix = _template == ShareTemplate.glass ? 'glass' : 'story';
      final loc = await getSaveLocation(
        suggestedName: 'flex-t-$suffix-$dateStr.png',
        acceptedTypeGroups: const [
          XTypeGroup(label: 'PNG Image', extensions: ['png']),
        ],
      );
      if (loc != null) {
        await File(loc.path).writeAsBytes(bytes);
        setState(() => _status = 'Saved to ${loc.path}');
      }
    } catch (e) {
      setState(() {
        _status = 'Save failed: $e';
        _statusErr = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool get _isMobilePlatform => Platform.isAndroid || Platform.isIOS;

  Future<void> _shareMobilePng() async {
    setState(() {
      _busy = true;
      _status = '';
      _statusErr = false;
    });
    try {
      final bytes = await _capturePng();
      if (bytes == null) throw StateError('Unable to capture card');
      final now = DateTime.now();
      final dateStr =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final suffix = _template == ShareTemplate.glass ? 'glass' : 'story';
      final tmpDir = await getTemporaryDirectory();
      final file = File(p.join(tmpDir.path, 'flex-t-$suffix-$dateStr.png'));
      await file.writeAsBytes(bytes, flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          text: 'My Flex T. AI token stats',
        ),
      );
      if (mounted) setState(() => _status = 'Ready to share!');
    } catch (e) {
      if (mounted) {
        setState(() {
          _status = 'Share failed: $e';
          _statusErr = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copyPng() async {
    setState(() {
      _busy = true;
      _status = '';
      _statusErr = false;
    });
    try {
      final bytes = await _capturePng();
      if (bytes == null) throw StateError('Unable to capture card');
      await Pasteboard.writeImage(bytes);
      setState(() => _status = 'Copied crisp PNG to clipboard');
    } catch (e) {
      setState(() {
        _status = 'Copy failed ($e) — use Save PNG instead.';
        _statusErr = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final ctrl = widget.controller;
    final view = ctrl.activeView;
    final profile = ctrl.settings.profile;
    final inc = ctrl.includeCache;

    final cardWidget = _template == ShareTemplate.glass
        ? GlassShareCard(
            profile: profile,
            view: view,
            includeCache: inc,
            referenceToday: widget.referenceToday,
          )
        : StoryShareCard(
            profile: profile,
            view: view,
            includeCache: inc,
            referenceToday: widget.referenceToday,
          );

    final narrow = MediaQuery.sizeOf(context).width < 560;

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 880, maxHeight: 740),
      child: LiquidGlass(
        radius: 26,
        tint: palette.elevatedTint,
        refraction: 0.65,
        chroma: 0.35,
        padding: EdgeInsets.all(narrow ? 16 : 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Share Flex Card',
                        style: LiquidType.style(
                          size: 19,
                          weight: FontWeight.w700,
                          color: palette.label,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Chat titles, workspaces, and emails are never printed on exported cards.',
                        style: LiquidType.style(
                          size: 12,
                          color: palette.secondaryLabel,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                LiquidIconButton(
                  icon: CupertinoIcons.xmark,
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: 340,
              child: LiquidSegmentedControl<ShareTemplate>(
                selected: _template,
                onChanged: (v) => setState(() => _template = v),
                segments: const [
                  LiquidSegment(
                    value: ShareTemplate.glass,
                    label: 'Glass · 1200×675',
                  ),
                  LiquidSegment(
                    value: ShareTemplate.story,
                    label: 'Story · 1080×1920',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: ShapeDecoration(
                  color: Colors.black.withValues(alpha: 0.35),
                  shape: LiquidSpace.squircle(
                    18,
                    side: BorderSide(color: palette.separator, width: 0.5),
                  ),
                ),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.contain,
                    child: RepaintBoundary(
                      key: _cardKey,
                      child: cardWidget,
                    ),
                  ),
                ),
              ),
            ),
            if (_status.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                _status,
                textAlign: TextAlign.right,
                style: LiquidType.style(
                  size: 12,
                  weight: FontWeight.w500,
                  color: _statusErr ? palette.red : palette.green,
                ),
              ),
            ],
            const SizedBox(height: 16),
            if (_isMobilePlatform)
              LiquidButton(
                label: _busy ? 'Preparing PNG...' : 'Share Flex Card',
                icon: CupertinoIcons.share,
                variant: LiquidButtonVariant.filled,
                busy: _busy,
                expand: true,
                onPressed: _busy ? null : _shareMobilePng,
              )
            else
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 10,
                runSpacing: 8,
                children: [
                  LiquidButton(
                    label: 'Copy image',
                    icon: CupertinoIcons.doc_on_doc,
                    variant: LiquidButtonVariant.glass,
                    onPressed: _busy ? null : _copyPng,
                  ),
                  LiquidButton(
                    label: 'Save PNG',
                    icon: CupertinoIcons.arrow_down_to_line,
                    variant: LiquidButtonVariant.filled,
                    busy: _busy,
                    onPressed: _busy ? null : _savePng,
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Landscape 1200x675 "Glass" Liquid Glass share card (zero chat titles/workspaces/emails).
class GlassShareCard extends StatelessWidget {
  const GlassShareCard({
    super.key,
    required this.profile,
    required this.view,
    this.includeCache = true,
    this.referenceToday,
  });

  final ProfileConfig profile;
  final StatsView view;
  final bool includeCache;
  final DateTime? referenceToday;

  @override
  Widget build(BuildContext context) {
    const p = LiquidPalette.dark;
    final lifetime =
        includeCache ? view.totals.tokens : view.totals.tokensNoCache;
    final peakVal = includeCache
        ? view.headline.peakDay.tokens
        : view.headline.peakDay.tokensNoCache;
    final avatarColor = LiquidPalette.parseHex(profile.avatarColor);
    final tierGrad = p.tierGradient(view.tier);
    final unlocked = view.badges.where((b) => b.unlocked).length;
    final topModel = view.models.isNotEmpty ? view.models.first : null;
    final cacheHit = view.insights.cacheHitRate.clamp(0.0, 1.0);

    final recent30 = view.daily.length > 30
        ? view.daily.sublist(view.daily.length - 30)
        : view.daily;
    final avg30 = recent30.isEmpty
        ? 1.0
        : recent30.fold<double>(
              0.0,
              (acc, d) => acc + (includeCache ? d.tokens : d.tokensNoCache),
            ) /
            recent30.length;
    final todayVal =
        includeCache ? view.live.todayTokens : view.live.todayTokensNoCache;
    final dailyRatio = avg30 > 0 ? (todayVal / avg30).clamp(0.0, 2.0) : 0.0;
    final streakRatio = view.headline.longestStreak > 0
        ? (view.headline.currentStreak / view.headline.longestStreak)
            .clamp(0.0, 1.0)
        : 0.0;

    return Theme(
      data: LiquidTheme.build(Brightness.dark),
      child: LiquidBackdrop(
        brightness: Brightness.dark,
        fixedSize: const Size(1200, 675),
        child: Padding(
          padding: const EdgeInsets.all(26),
          child: LiquidGlass(
            radius: 32,
            refraction: 0.65,
            chroma: 0.4,
            padding: const EdgeInsets.fromLTRB(44, 36, 44, 30),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top row: profile + tier + source capsules
                Row(
                  children: [
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            avatarColor,
                            Color.lerp(avatarColor, p.indigo, 0.35)!,
                          ],
                        ),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.35),
                          width: 2,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        LiquidFormat.initials(profile.name),
                        style: LiquidType.style(
                          size: 23,
                          weight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 18),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                profile.name,
                                style: LiquidType.style(
                                  size: 28,
                                  weight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 13,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(999),
                                  gradient: LinearGradient(colors: tierGrad),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      CupertinoIcons.sparkles,
                                      size: 13,
                                      color: Colors.white,
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      view.tier.toUpperCase(),
                                      style: LiquidType.style(
                                        size: 11.5,
                                        weight: FontWeight.w700,
                                        color: Colors.white,
                                        letterSpacing: 1.0,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '@${profile.handle}${view.headline.firstDay != null ? '  ·  since ${LiquidFormat.dateShort(view.headline.firstDay, withYear: true)}' : ''}',
                            style: LiquidType.style(
                              size: 15,
                              color: p.secondaryLabel,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final src in view.sources)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(999),
                              color: p.forSource(src.id).withValues(alpha: 0.18),
                              border: Border.all(
                                color: p
                                    .forSource(src.id)
                                    .withValues(alpha: 0.45),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: p.forSource(src.id),
                                  ),
                                ),
                                const SizedBox(width: 7),
                                Text(
                                  '${src.name} ${LiquidFormat.tokens(includeCache ? src.tokens : src.tokensNoCache)}',
                                  style: LiquidType.style(
                                    size: 12.5,
                                    weight: FontWeight.w600,
                                    color: Colors.white,
                                    numeric: true,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 22),

                // Hero number + 3-ring Activity Cluster + 4 headline stats
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'LIFETIME TOKENS',
                          style: LiquidType.style(
                            size: 12,
                            weight: FontWeight.w600,
                            color: p.secondaryLabel,
                            letterSpacing: 1.0,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          LiquidFormat.tokens(lifetime),
                          style: LiquidType.style(
                            size: 74,
                            weight: FontWeight.w800,
                            color: Colors.white,
                            numeric: true,
                            letterSpacing: -2.2,
                            height: 1.0,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${LiquidFormat.exact(lifetime)} exact',
                          style: LiquidType.style(
                            size: 14,
                            color: p.secondaryLabel,
                            numeric: true,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 34),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 16,
                        ),
                        decoration: ShapeDecoration(
                          color: const Color(0x38000000),
                          shape: LiquidSpace.squircle(
                            18,
                            side: const BorderSide(
                              color: Color(0x1FFFFFFF),
                              width: 0.75,
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            _GlassCardStat(
                              'Peak day',
                              LiquidFormat.tokens(peakVal),
                              p.blue,
                            ),
                            _GlassCardStat(
                              'Longest task',
                              LiquidFormat.duration(
                                view.headline.longestSessionSec,
                              ),
                              p.purple,
                            ),
                            _GlassCardStat(
                              'Best streak',
                              LiquidFormat.days(view.headline.longestStreak),
                              p.teal,
                            ),
                            _GlassCardStat(
                              'Current',
                              LiquidFormat.days(view.headline.currentStreak),
                              p.green,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 24),
                    LiquidActivityCluster(
                      dailyRatio: dailyRatio,
                      streakRatio: streakRatio,
                      cacheHitRate: cacheHit,
                      size: 126,
                      showLegend: false,
                    ),
                  ],
                ),
                const SizedBox(height: 22),

                // 26-week Mini Heatmap
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(22, 16, 22, 14),
                    decoration: ShapeDecoration(
                      color: const Color(0x30000000),
                      shape: LiquidSpace.squircle(
                        20,
                        side: const BorderSide(
                          color: Color(0x1CFFFFFF),
                          width: 0.75,
                        ),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Token activity · last 26 weeks',
                              style: LiquidType.style(
                                size: 14,
                                weight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                            Row(
                              children: [
                                Text(
                                  'Less',
                                  style: LiquidType.style(
                                    size: 11.5,
                                    color: p.secondaryLabel,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                for (final c in [p.heatEmpty, ...p.heatLevels])
                                  Container(
                                    width: 11,
                                    height: 11,
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: c,
                                      borderRadius: BorderRadius.circular(3.5),
                                    ),
                                  ),
                                const SizedBox(width: 6),
                                Text(
                                  'More',
                                  style: LiquidType.style(
                                    size: 11.5,
                                    color: p.secondaryLabel,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Expanded(
                          child: CustomPaint(
                            size: Size.infinite,
                            painter: _MiniHeatmapPainter(
                              daily: view.daily,
                              includeCache: includeCache,
                              weeks: 26,
                              palette: p,
                              referenceToday: referenceToday,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),

                // Footer metadata + Liquid T brand mark
                Row(
                  children: [
                    _CardMetaCol(
                      'TOP MODEL',
                      topModel != null
                          ? '${topModel.name} (${topModel.pct.toStringAsFixed(1)}%)'
                          : '--',
                    ),
                    const SizedBox(width: 44),
                    _CardMetaCol(
                      'AWARDS',
                      '$unlocked / ${view.badges.length} unlocked',
                    ),
                    const SizedBox(width: 44),
                    _CardMetaCol(
                      'CACHE HIT',
                      '${(cacheHit * 100).round()}%',
                      accent: p.teal,
                    ),
                    const Spacer(),
                    const FlexBrandMark(size: 38, tile: true),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Flex T.',
                          style: LiquidType.style(
                            size: 19,
                            weight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          'Open-source local token tracker',
                          style: LiquidType.style(
                            size: 12,
                            color: p.secondaryLabel,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Vertical 1080x1920 "Story" Liquid Glass share card (zero chat titles/workspaces/emails).
class StoryShareCard extends StatelessWidget {
  const StoryShareCard({
    super.key,
    required this.profile,
    required this.view,
    this.includeCache = true,
    this.referenceToday,
  });

  final ProfileConfig profile;
  final StatsView view;
  final bool includeCache;
  final DateTime? referenceToday;

  @override
  Widget build(BuildContext context) {
    const p = LiquidPalette.dark;
    final lifetime =
        includeCache ? view.totals.tokens : view.totals.tokensNoCache;
    final peakVal = includeCache
        ? view.headline.peakDay.tokens
        : view.headline.peakDay.tokensNoCache;
    final avatarColor = LiquidPalette.parseHex(profile.avatarColor);
    final tierGrad = p.tierGradient(view.tier);
    final unlocked = view.badges.where((b) => b.unlocked).length;
    final topModel = view.models.isNotEmpty ? view.models.first : null;
    final cacheHit = view.insights.cacheHitRate.clamp(0.0, 1.0);

    final recent30 = view.daily.length > 30
        ? view.daily.sublist(view.daily.length - 30)
        : view.daily;
    final avg30 = recent30.isEmpty
        ? 1.0
        : recent30.fold<double>(
              0.0,
              (acc, d) => acc + (includeCache ? d.tokens : d.tokensNoCache),
            ) /
            recent30.length;
    final todayVal =
        includeCache ? view.live.todayTokens : view.live.todayTokensNoCache;
    final dailyRatio = avg30 > 0 ? (todayVal / avg30).clamp(0.0, 2.0) : 0.0;
    final streakRatio = view.headline.longestStreak > 0
        ? (view.headline.currentStreak / view.headline.longestStreak)
            .clamp(0.0, 1.0)
        : 0.0;

    return Theme(
      data: LiquidTheme.build(Brightness.dark),
      child: LiquidBackdrop(
        brightness: Brightness.dark,
        fixedSize: const Size(1080, 1920),
        child: Padding(
          padding: const EdgeInsets.all(42),
          child: LiquidGlass(
            radius: 48,
            refraction: 0.65,
            chroma: 0.4,
            padding: const EdgeInsets.fromLTRB(56, 66, 56, 56),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const FlexBrandMark(size: 46, tile: true),
                    const SizedBox(width: 14),
                    Text(
                      'Flex T.',
                      style: LiquidType.style(
                        size: 30,
                        weight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 44),
                Container(
                  width: 124,
                  height: 124,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        avatarColor,
                        Color.lerp(avatarColor, p.indigo, 0.35)!,
                      ],
                    ),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.35),
                      width: 3,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    LiquidFormat.initials(profile.name),
                    style: LiquidType.style(
                      size: 46,
                      weight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                Text(
                  profile.name,
                  textAlign: TextAlign.center,
                  style: LiquidType.style(
                    size: 42,
                    weight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '@${profile.handle}',
                  style: LiquidType.style(size: 22, color: p.secondaryLabel),
                ),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    gradient: LinearGradient(colors: tierGrad),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        CupertinoIcons.sparkles,
                        size: 18,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${view.tier.toUpperCase()} TIER',
                        style: LiquidType.style(
                          size: 17,
                          weight: FontWeight.w700,
                          color: Colors.white,
                          letterSpacing: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 46),

                // Giant lifetime number
                Text(
                  'LIFETIME AI TOKENS',
                  style: LiquidType.style(
                    size: 17,
                    weight: FontWeight.w600,
                    color: p.secondaryLabel,
                    letterSpacing: 2.0,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  LiquidFormat.tokens(lifetime),
                  style: LiquidType.style(
                    size: 124,
                    weight: FontWeight.w800,
                    color: Colors.white,
                    numeric: true,
                    letterSpacing: -3.5,
                    height: 1.0,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${LiquidFormat.exact(lifetime)} exact',
                  style: LiquidType.style(
                    size: 22,
                    color: p.secondaryLabel,
                    numeric: true,
                  ),
                ),
                const SizedBox(height: 38),

                // 3-Ring Activity Cluster with scaled Story legend
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    LiquidActivityCluster(
                      dailyRatio: dailyRatio,
                      streakRatio: streakRatio,
                      cacheHitRate: cacheHit,
                      size: 196,
                      showLegend: false,
                    ),
                    const SizedBox(width: 34),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _StoryRingLegend(
                          color: p.pink,
                          label: 'Daily Goal',
                          value: '${LiquidFormat.tokens(todayVal)} today',
                        ),
                        const SizedBox(height: 16),
                        _StoryRingLegend(
                          color: p.green,
                          label: 'Streak',
                          value:
                              '${view.headline.currentStreak} / ${math.max(1, view.headline.longestStreak)}d',
                        ),
                        const SizedBox(height: 16),
                        _StoryRingLegend(
                          color: p.teal,
                          label: 'Cache Hit',
                          value: '${(cacheHit * 100).round()}%',
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 40),

                // 2x2 Stat Grid
                Row(
                  children: [
                    Expanded(
                      child: _StoryStatBox(
                        'PEAK DAY',
                        LiquidFormat.tokens(peakVal),
                        p.blue,
                      ),
                    ),
                    const SizedBox(width: 18),
                    Expanded(
                      child: _StoryStatBox(
                        'LONGEST TASK',
                        LiquidFormat.duration(view.headline.longestSessionSec),
                        p.purple,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: _StoryStatBox(
                        'BEST STREAK',
                        LiquidFormat.days(view.headline.longestStreak),
                        p.teal,
                      ),
                    ),
                    const SizedBox(width: 18),
                    Expanded(
                      child: _StoryStatBox(
                        'AWARDS',
                        '$unlocked / ${view.badges.length}',
                        p.green,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 28),

                // Mini heatmap (sized to fill Story width cleanly)
                Container(
                  height: 310,
                  padding: const EdgeInsets.all(26),
                  decoration: ShapeDecoration(
                    color: const Color(0x30000000),
                    shape: LiquidSpace.squircle(24),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Activity · last 18 weeks',
                        style: LiquidType.style(
                          size: 19,
                          weight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Expanded(
                        child: CustomPaint(
                          size: Size.infinite,
                          painter: _MiniHeatmapPainter(
                            daily: view.daily,
                            includeCache: includeCache,
                            weeks: 18,
                            palette: p,
                            referenceToday: referenceToday,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                Text(
                  topModel != null
                      ? 'Top model: ${topModel.name} (${topModel.pct.toStringAsFixed(1)}%) · ${(cacheHit * 100).round()}% cache hit'
                      : 'Open-source local token tracker',
                  textAlign: TextAlign.center,
                  style: LiquidType.style(
                    size: 18,
                    color: p.secondaryLabel,
                    numeric: true,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassCardStat extends StatelessWidget {
  const _GlassCardStat(this.label, this.value, this.accent);
  final String label;
  final String value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: LiquidType.style(
              size: 24,
              weight: FontWeight.w700,
              color: Colors.white,
              numeric: true,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(shape: BoxShape.circle, color: accent),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: LiquidType.style(
                  size: 12,
                  color: LiquidPalette.dark.secondaryLabel,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StoryRingLegend extends StatelessWidget {
  const _StoryRingLegend({
    required this.color,
    required this.label,
    required this.value,
  });

  final Color color;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(shape: BoxShape.circle, color: color),
            ),
            const SizedBox(width: 9),
            Text(
              label,
              style: LiquidType.style(
                size: 17,
                weight: FontWeight.w500,
                color: LiquidPalette.dark.secondaryLabel,
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Padding(
          padding: const EdgeInsets.only(left: 19),
          child: Text(
            value,
            style: LiquidType.style(
              size: 24,
              weight: FontWeight.w700,
              color: Colors.white,
              numeric: true,
            ),
          ),
        ),
      ],
    );
  }
}

class _StoryStatBox extends StatelessWidget {
  const _StoryStatBox(this.label, this.value, this.accent);
  final String label;
  final String value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 22),
      decoration: ShapeDecoration(
        color: const Color(0x34000000),
        shape: LiquidSpace.squircle(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(shape: BoxShape.circle, color: accent),
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: LiquidType.style(
                  size: 14,
                  weight: FontWeight.w700,
                  color: LiquidPalette.dark.secondaryLabel,
                  letterSpacing: 1.0,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: LiquidType.style(
              size: 36,
              weight: FontWeight.w700,
              color: Colors.white,
              numeric: true,
            ),
          ),
        ],
      ),
    );
  }
}

class _CardMetaCol extends StatelessWidget {
  const _CardMetaCol(this.label, this.value, {this.accent});
  final String label;
  final String value;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: LiquidType.style(
            size: 11,
            weight: FontWeight.w700,
            color: LiquidPalette.dark.secondaryLabel,
            letterSpacing: 1.1,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          style: LiquidType.style(
            size: 15.5,
            weight: FontWeight.w700,
            color: accent ?? Colors.white,
            numeric: true,
          ),
        ),
      ],
    );
  }
}

class _MiniHeatmapPainter extends CustomPainter {
  const _MiniHeatmapPainter({
    required this.daily,
    required this.includeCache,
    required this.weeks,
    required this.palette,
    this.referenceToday,
  });

  final List<DailyPoint> daily;
  final bool includeCache;
  final int weeks;
  final LiquidPalette palette;
  final DateTime? referenceToday;

  @override
  void paint(Canvas canvas, Size size) {
    final dailyMap = <String, int>{};
    final activeVals = <int>[];
    for (final d in daily) {
      final v = includeCache ? d.tokens : d.tokensNoCache;
      dailyMap[d.date] = v;
      if (v > 0) activeVals.add(v);
    }
    final thresholds = LiquidFormat.percentileThresholds(activeVals);

    final ref = referenceToday ?? DateTime.now();
    final today = DateTime(ref.year, ref.month, ref.day);
    final endOffset = 6 - (today.weekday % 7);
    final endSat = today.add(Duration(days: endOffset));
    final startSun = endSat.subtract(Duration(days: weeks * 7 - 1));

    const gap = 5.0;
    final cellW = (size.width - gap * (weeks - 1)) / weeks;
    final cellH = (size.height - gap * 6) / 7;
    final cell = math.min(cellW, cellH).clamp(4.0, 40.0);
    final totalW = weeks * cell + (weeks - 1) * gap;
    final offsetX = (size.width - totalW) / 2;
    final totalH = 7 * cell + 6 * gap;
    final offsetY = (size.height - totalH) / 2;
    final r = Radius.circular((cell * 0.34).clamp(2.5, 6.0));

    for (var col = 0; col < weeks; col++) {
      for (var row = 0; row < 7; row++) {
        final dt = startSun.add(Duration(days: col * 7 + row));
        final isFuture = dt.isAfter(today);
        final key =
            '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
        final v = isFuture ? 0 : (dailyMap[key] ?? 0);
        final c = isFuture
            ? palette.heatFuture
            : LiquidFormat.heatColor(v, thresholds, palette);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              offsetX + col * (cell + gap),
              offsetY + row * (cell + gap),
              cell,
              cell,
            ),
            r,
          ),
          Paint()..color = c,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MiniHeatmapPainter old) =>
      old.daily != daily ||
      old.includeCache != includeCache ||
      old.weeks != weeks;
}
