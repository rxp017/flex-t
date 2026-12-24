import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// Apple Human Interface Guidelines system color palette (Dark & Light).
class LiquidPalette {
  const LiquidPalette._({
    required this.brightness,
    required this.blue,
    required this.green,
    required this.indigo,
    required this.orange,
    required this.pink,
    required this.purple,
    required this.red,
    required this.teal,
    required this.yellow,
    required this.label,
    required this.secondaryLabel,
    required this.tertiaryLabel,
    required this.separator,
    required this.wallpaperBase,
    required this.cardTint,
    required this.elevatedTint,
    required this.sidebarTint,
    required this.hairline,
    required this.shadowColor,
    required this.heatEmpty,
    required this.heatFuture,
    required this.heatLevels,
  });

  final Brightness brightness;
  final Color blue;
  final Color green;
  final Color indigo;
  final Color orange;
  final Color pink;
  final Color purple;
  final Color red;
  final Color teal;
  final Color yellow;
  final Color label;
  final Color secondaryLabel;
  final Color tertiaryLabel;
  final Color separator;
  final Color wallpaperBase;
  final Color cardTint;
  final Color elevatedTint;
  final Color sidebarTint;
  final Color hairline;
  final Color shadowColor;
  final Color heatEmpty;
  final Color heatFuture;
  final List<Color> heatLevels;

  bool get isDark => brightness == Brightness.dark;

  static const LiquidPalette dark = LiquidPalette._(
    brightness: Brightness.dark,
    blue: Color(0xFF0A84FF),
    green: Color(0xFF30D158),
    indigo: Color(0xFF5E5CE6),
    orange: Color(0xFFFF9F0A),
    pink: Color(0xFFFF375F),
    purple: Color(0xFFBF5AF2),
    red: Color(0xFFFF453A),
    teal: Color(0xFF64D2FF),
    yellow: Color(0xFFFFD60A),
    label: Color(0xFFFFFFFF),
    secondaryLabel: Color(0x99FFFFFF),
    tertiaryLabel: Color(0x4DFFFFFF),
    separator: Color(0x9938383A),
    wallpaperBase: Color(0xFF05050B),
    cardTint: Color(0x661C1C22),
    elevatedTint: Color(0x8824242C),
    sidebarTint: Color(0x7814141C),
    hairline: Color(0x24FFFFFF),
    shadowColor: Color(0x40000000),
    heatEmpty: Color(0x0FFFFFFF),
    heatFuture: Color(0x08FFFFFF),
    heatLevels: [
      Color(0xFF0A2E5C),
      Color(0xFF0A4E9E),
      Color(0xFF0A73DB),
      Color(0xFF0A84FF),
      Color(0xFF64D2FF),
    ],
  );

  static const LiquidPalette light = LiquidPalette._(
    brightness: Brightness.light,
    blue: Color(0xFF007AFF),
    green: Color(0xFF34C759),
    indigo: Color(0xFF5856D6),
    orange: Color(0xFFFF9500),
    pink: Color(0xFFFF2D55),
    purple: Color(0xFFAF52DE),
    red: Color(0xFFFF3B30),
    teal: Color(0xFF32ADE6),
    yellow: Color(0xFFFFCC00),
    label: Color(0xFF000000),
    secondaryLabel: Color(0x99000000),
    tertiaryLabel: Color(0x4D000000),
    separator: Color(0xFFC6C6C8),
    wallpaperBase: Color(0xFFF2F2F7),
    cardTint: Color(0xB8FFFFFF),
    elevatedTint: Color(0xD6FFFFFF),
    sidebarTint: Color(0xA6F6F6FA),
    hairline: Color(0xB3FFFFFF),
    shadowColor: Color(0x14000000),
    heatEmpty: Color(0x12000000),
    heatFuture: Color(0x08000000),
    heatLevels: [
      Color(0xFFC2E0FF),
      Color(0xFF80BEFF),
      Color(0xFF3B9BFF),
      Color(0xFF007AFF),
      Color(0xFF0051B3),
    ],
  );

  static LiquidPalette of(BuildContext context) {
    final b = Theme.of(context).brightness;
    return b == Brightness.dark ? dark : light;
  }

  static LiquidPalette forBrightness(Brightness b) =>
      b == Brightness.dark ? dark : light;

  Color forSource(String sourceId) {
    return switch (sourceId) {
      'antigravity' => blue,
      'codex' => green,
      'claude_code' => orange,
      'chatgpt_web' => const Color(0xFF10A37F),
      'claude_web' => const Color(0xFFFF6B4A),
      'gemini_web' => const Color(0xFF8E75FF),
      _ => indigo,
    };
  }

  static String nameForSource(String sourceId) {
    return switch (sourceId) {
      'antigravity' => 'Antigravity',
      'codex' => 'Codex',
      'claude_code' => 'Claude Code',
      'chatgpt_web' => 'ChatGPT Web',
      'claude_web' => 'Claude Web',
      'gemini_web' => 'Gemini Web',
      'all' => 'All',
      _ => sourceId,
    };
  }

  static String shortNameForSource(String sourceId) {
    return switch (sourceId) {
      'antigravity' => 'Antigravity',
      'codex' => 'Codex',
      'claude_code' => 'Claude CLI',
      'chatgpt_web' => 'ChatGPT',
      'claude_web' => 'Claude Web',
      'gemini_web' => 'Gemini',
      'all' => 'All',
      _ => sourceId,
    };
  }

  List<Color> get chartPalette => [
        blue,
        teal,
        indigo,
        green,
        orange,
        pink,
        purple,
        yellow,
        red,
        const Color(0xFF8E8E93),
      ];

  static const List<String> avatarSwatches = [
    '#0A84FF',
    '#30D158',
    '#5E5CE6',
    '#FF375F',
    '#FF9F0A',
    '#64D2FF',
  ];

  List<Color> tierGradient(String tier) {
    return switch (tier) {
      'Supernova' => [pink, purple, blue],
      'Nova' => [purple, indigo],
      'Star' => [orange, yellow],
      'Flare' => [blue, teal],
      _ => [const Color(0xFF636366), const Color(0xFF8E8E93)],
    };
  }

  static Color parseHex(String hex, {Color fallback = const Color(0xFF0A84FF)}) {
    final clean = hex.trim().replaceFirst('#', '');
    if (clean.length == 6) {
      final v = int.tryParse('FF$clean', radix: 16);
      if (v != null) return Color(v);
    }
    return fallback;
  }
}

/// Spacing & continuous superellipse radii tokens.
abstract final class LiquidSpace {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 24;
  static const double xxl = 32;

  static double cardRadius({required bool mobile}) => mobile ? 26 : 22;
  static double groupRadius({required bool mobile}) => mobile ? 14 : 12;

  static RoundedSuperellipseBorder squircle(
    double radius, {
    BorderSide side = BorderSide.none,
  }) =>
      RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(radius),
        side: side,
      );
}

/// Adaptive Apple typography scale using Inter (<= 20pt) and InterDisplay (> 20pt).
class LiquidType {
  const LiquidType._({required this.mobile, required this.palette});

  final bool mobile;
  final LiquidPalette palette;

  static LiquidType of(BuildContext context, {bool? forceMobile}) {
    final m = forceMobile ?? (MediaQuery.sizeOf(context).width < 600);
    return LiquidType._(mobile: m, palette: LiquidPalette.of(context));
  }

  static TextStyle style({
    required double size,
    FontWeight weight = FontWeight.w400,
    Color? color,
    bool numeric = false,
    double? height,
    double? letterSpacing,
  }) {
    final family = size > 20 ? 'InterDisplay' : 'Inter';
    final tracking = letterSpacing ?? _trackingFor(size);
    return TextStyle(
      fontFamily: family,
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height,
      letterSpacing: tracking,
      fontFeatures: numeric ? const [ui.FontFeature.tabularFigures()] : null,
    );
  }

  static double _trackingFor(double size) {
    if (size >= 34) return -0.8;
    if (size >= 28) return -0.5;
    if (size >= 22) return -0.3;
    if (size >= 17) return -0.2;
    if (size >= 13) return 0.0;
    return 0.1;
  }

  TextStyle get heroNumber => style(
        size: mobile ? 56 : 76,
        weight: FontWeight.w800,
        color: palette.label,
        numeric: true,
        letterSpacing: -2.0,
        height: 1.0,
      );

  TextStyle get largeTitle => style(
        size: mobile ? 34 : 26,
        weight: FontWeight.w700,
        color: palette.label,
      );

  TextStyle get title1 => style(
        size: mobile ? 28 : 22,
        weight: FontWeight.w700,
        color: palette.label,
      );

  TextStyle get title2 => style(
        size: mobile ? 22 : 17,
        weight: FontWeight.w700,
        color: palette.label,
      );

  TextStyle get title3 => style(
        size: mobile ? 20 : 15,
        weight: FontWeight.w600,
        color: palette.label,
      );

  TextStyle get headline => style(
        size: mobile ? 17 : 13,
        weight: FontWeight.w600,
        color: palette.label,
      );

  TextStyle get body => style(
        size: mobile ? 17 : 13,
        weight: FontWeight.w400,
        color: palette.label,
      );

  TextStyle get callout => style(
        size: mobile ? 16 : 12,
        weight: FontWeight.w400,
        color: palette.label,
      );

  TextStyle get subheadline => style(
        size: mobile ? 15 : 11,
        weight: FontWeight.w500,
        color: palette.secondaryLabel,
      );

  TextStyle get footnote => style(
        size: mobile ? 13 : 11,
        weight: FontWeight.w400,
        color: palette.secondaryLabel,
      );

  TextStyle get caption1 => style(
        size: mobile ? 12 : 10,
        weight: FontWeight.w500,
        color: palette.secondaryLabel,
      );

  TextStyle get caption2 => style(
        size: mobile ? 11 : 10,
        weight: FontWeight.w600,
        color: palette.secondaryLabel,
      );
}

/// Shared Apple-style ScrollBehavior (BouncingScrollPhysics + mouse drag on desktop).
class LiquidScrollBehavior extends MaterialScrollBehavior {
  const LiquidScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
      };

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
}

/// Builds dark and light MaterialApp themes configured for Apple look & feel.
abstract final class LiquidTheme {
  static ThemeData build(Brightness brightness) {
    final p = LiquidPalette.forBrightness(brightness);
    final scheme = brightness == Brightness.dark
        ? ColorScheme.dark(
            primary: p.blue,
            secondary: p.indigo,
            surface: const Color(0xFF1C1C1E),
            error: p.red,
          )
        : ColorScheme.light(
            primary: p.blue,
            secondary: p.indigo,
            surface: const Color(0xFFFFFFFF),
            error: p.red,
          );

    return ThemeData(
      brightness: brightness,
      useMaterial3: true,
      fontFamily: 'Inter',
      scaffoldBackgroundColor: p.wallpaperBase,
      colorScheme: scheme,
      splashFactory: NoSplash.splashFactory,
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      hoverColor: Colors.transparent,
      focusColor: p.blue.withValues(alpha: 0.25),
      dividerColor: p.separator,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
          TargetPlatform.linux: CupertinoPageTransitionsBuilder(),
        },
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: WidgetStateProperty.all(5),
        radius: const Radius.circular(999),
        thumbColor: WidgetStateProperty.all(
          brightness == Brightness.dark
              ? const Color(0x38FFFFFF)
              : const Color(0x38000000),
        ),
      ),
      textTheme: TextTheme(
        bodyMedium: TextStyle(fontFamily: 'Inter', color: p.label),
      ),
    );
  }
}

/// Formatting & statistical helpers for Flex T. tokens, dates, durations, and heatmap colors.
abstract final class LiquidFormat {
  static const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  static String tokens(num? n) {
    final v = (n ?? 0).toDouble();
    final abs = v.abs();
    if (abs >= 1e12) return '${(v / 1e12).toStringAsFixed(2)}T';
    if (abs >= 1e9) return '${(v / 1e9).toStringAsFixed(2)}B';
    if (abs >= 1e6) return '${(v / 1e6).toStringAsFixed(1)}M';
    if (abs >= 1e3) return '${(v / 1e3).toStringAsFixed(1)}K';
    return v.round().toString();
  }

  static String exact(num? n) {
    final s = (n ?? 0).round().toString();
    final neg = s.startsWith('-');
    final digits = neg ? s.substring(1) : s;
    final buf = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      final rem = digits.length - i;
      if (i > 0 && rem % 3 == 0) buf.write(',');
      buf.write(digits[i]);
    }
    return neg ? '-${buf.toString()}' : buf.toString();
  }

  static String cost(double? usd) {
    final v = usd ?? 0;
    if (v >= 1000) return '\$${v.toStringAsFixed(0)}';
    if (v >= 10) return '\$${v.toStringAsFixed(2)}';
    if (v >= 1) return '\$${v.toStringAsFixed(2)}';
    return '\$${v.toStringAsFixed(3)}';
  }

  static String duration(int? sec) {
    final s = math.max(0, sec ?? 0);
    if (s < 60) return '${s}s';
    final m = s ~/ 60;
    if (m < 60) return '${m}m';
    final h = m ~/ 60;
    final rm = m % 60;
    if (h >= 48) {
      final d = h ~/ 24;
      final rh = h % 24;
      return '${d}d ${rh}h';
    }
    return rm > 0 ? '${h}h ${rm}m' : '${h}h';
  }

  static String days(int? n) {
    final v = n ?? 0;
    return v == 1 ? '1 day' : '$v days';
  }

  static String relativeSeconds(double? sec) {
    if (sec == null) return '--';
    final s = math.max(0, sec.round());
    if (s < 45) return 'just now';
    if (s < 3600) return '${s ~/ 60}m ago';
    if (s < 86400) return '${s ~/ 3600}h ago';
    return '${s ~/ 86400}d ago';
  }

  static String resetCountdown(int? resetsAtEpochSec, double nowSec) {
    if (resetsAtEpochSec == null || resetsAtEpochSec <= 0) return '';
    final diff = resetsAtEpochSec - nowSec.round();
    if (diff <= 0) return 'resetting soon';
    final mins = diff ~/ 60;
    if (mins < 60) return 'resets in ${mins}m';
    final hours = mins ~/ 60;
    final rm = mins % 60;
    if (hours >= 24) {
      final d = hours ~/ 24;
      final rh = hours % 24;
      return rh > 0 ? 'resets in ${d}d ${rh}h' : 'resets in ${d}d';
    }
    return rm > 0 ? 'resets in ${hours}h ${rm}m' : 'resets in ${hours}h';
  }

  static String dateShort(String? iso, {bool withYear = false}) {
    if (iso == null || iso.length < 10) return '--';
    final parts = iso.split('-');
    if (parts.length < 3) return iso;
    final y = parts[0];
    final m = int.tryParse(parts[1]) ?? 1;
    final d = int.tryParse(parts[2]) ?? 1;
    final mon = months[(m - 1).clamp(0, 11)];
    return withYear ? '$mon $d, $y' : '$mon $d';
  }

  static String dateFromEpoch(double? epochSec, {bool withYear = false}) {
    if (epochSec == null || epochSec <= 0) return '--';
    final dt = DateTime.fromMillisecondsSinceEpoch((epochSec * 1000).round());
    final mon = months[(dt.month - 1).clamp(0, 11)];
    return withYear ? '$mon ${dt.day}, ${dt.year}' : '$mon ${dt.day}';
  }

  static String initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'FT';
    if (parts.length == 1) {
      return parts[0]
          .substring(0, math.min(2, parts[0].length))
          .toUpperCase();
    }
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  static List<double> percentileThresholds(List<int> values) {
    final pos = values.where((v) => v > 0).toList()..sort();
    if (pos.isEmpty) return const [1, 2, 3, 4];
    double pct(double q) => pos[(pos.length - 1) * q ~/ 1].toDouble();
    return [pct(0.25), pct(0.55), pct(0.80), pct(0.95)];
  }

  static Color heatColor(
    int val,
    List<double> thresholds,
    LiquidPalette palette,
  ) {
    if (val <= 0) return palette.heatEmpty;
    if (val <= thresholds[0]) return palette.heatLevels[0];
    if (val <= thresholds[1]) return palette.heatLevels[1];
    if (val <= thresholds[2]) return palette.heatLevels[2];
    if (val <= thresholds[3]) return palette.heatLevels[3];
    return palette.heatLevels[4];
  }
}
