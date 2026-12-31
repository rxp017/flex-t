import 'dart:convert';
import 'dart:io';

import 'package:flex_core/flex_core.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:path/path.dart' as p;

import '../ui/liquid/liquid_glass.dart';

class AppSettingsData {
  const AppSettingsData({
    required this.profile,
    this.onboardingDone = false,
    this.enabledSources = const {
      'antigravity',
      'codex',
      'claude_code',
      'chatgpt_web',
      'claude_web',
      'gemini_web',
    },
    this.includeAntigravityIde = true,
    this.includeCache = true,
    this.privateMode = false,
    this.keepInTray = true,
    this.launchAtStartup = true,
    this.sessionGapMinutes = 15,
    this.themeMode = ThemeMode.dark,
    this.effects = LiquidEffectsMode.auto,
    this.pricingRules = PricingRule.defaults,
    this.defaultPricing = PricingRule.fallback,
  });

  final ProfileConfig profile;
  final bool onboardingDone;
  final Set<String> enabledSources;
  final bool includeAntigravityIde;
  final bool includeCache;
  final bool privateMode;
  final bool keepInTray;
  final bool launchAtStartup;
  final int sessionGapMinutes;
  final ThemeMode themeMode;
  final LiquidEffectsMode effects;
  final List<PricingRule> pricingRules;
  final PricingRule defaultPricing;

  static AppSettingsData defaults() {
    final rawUser = (Platform.environment['USERNAME'] ??
            Platform.environment['USER'] ??
            'User')
        .trim();
    final safeUser = rawUser.isEmpty ? 'User' : rawUser;
    final displayName = safeUser[0].toUpperCase() + safeUser.substring(1);
    final handle = safeUser
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9._-]'), '');
    return AppSettingsData(
      profile: ProfileConfig(
        name: displayName.length > 40 ? displayName.substring(0, 40) : displayName,
        handle: handle.isEmpty ? 'user' : handle,
        avatarColor: '#0A84FF',
      ),
    );
  }

  FlexSettings toFlexSettings() => FlexSettings(
        profile: profile,
        includeAntigravityIde: includeAntigravityIde,
        enabledSources: enabledSources,
        sessionGapMinutes: sessionGapMinutes,
        pricingRules: pricingRules,
        defaultPricing: defaultPricing,
        pcName: Platform.localHostname,
      );

  AppSettingsData copyWith({
    ProfileConfig? profile,
    bool? onboardingDone,
    Set<String>? enabledSources,
    bool? includeAntigravityIde,
    bool? includeCache,
    bool? privateMode,
    bool? keepInTray,
    bool? launchAtStartup,
    int? sessionGapMinutes,
    ThemeMode? themeMode,
    LiquidEffectsMode? effects,
    List<PricingRule>? pricingRules,
    PricingRule? defaultPricing,
  }) =>
      AppSettingsData(
        profile: profile ?? this.profile,
        onboardingDone: onboardingDone ?? this.onboardingDone,
        enabledSources: enabledSources ?? this.enabledSources,
        includeAntigravityIde:
            includeAntigravityIde ?? this.includeAntigravityIde,
        includeCache: includeCache ?? this.includeCache,
        privateMode: privateMode ?? this.privateMode,
        keepInTray: keepInTray ?? this.keepInTray,
        launchAtStartup: launchAtStartup ?? this.launchAtStartup,
        sessionGapMinutes: sessionGapMinutes ?? this.sessionGapMinutes,
        themeMode: themeMode ?? this.themeMode,
        effects: effects ?? this.effects,
        pricingRules: pricingRules ?? this.pricingRules,
        defaultPricing: defaultPricing ?? this.defaultPricing,
      );

  static String _themeModeToString(ThemeMode mode) => switch (mode) {
        ThemeMode.system => 'system',
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
      };

  static ThemeMode _themeModeFromString(Object? raw) => switch (raw?.toString()) {
        'system' => ThemeMode.system,
        'light' => ThemeMode.light,
        _ => ThemeMode.dark,
      };

  Map<String, dynamic> toJson() => {
        'profile': profile.toJson(),
        'onboarding_done': onboardingDone,
        'enabled_sources': enabledSources.toList()..sort(),
        'web_sources_migrated_v3': true,
        'pricing_migrated_v4': true,
        'include_antigravity_ide': includeAntigravityIde,
        'include_cache': includeCache,
        'private_mode': privateMode,
        'keep_in_tray': keepInTray,
        'launch_at_startup': launchAtStartup,
        'session_gap_minutes': sessionGapMinutes,
        'theme_mode': _themeModeToString(themeMode),
        'effects': effects.value,
        'pricing_rules': pricingRules.map((e) => e.toJson()).toList(),
        'default_pricing': defaultPricing.toJson(),
      };

  factory AppSettingsData.fromJson(Map<String, dynamic> m) {
    final def = AppSettingsData.defaults();
    final rawSources = m['enabled_sources'];
    final sources = rawSources is List
        ? rawSources.map((e) => e.toString()).toSet()
        : Set<String>.from(def.enabledSources);
    if (m['web_sources_migrated_v3'] != true) {
      sources.addAll(const {'chatgpt_web', 'claude_web', 'gemini_web'});
    }
    final pricingMigrated = m['pricing_migrated_v4'] == true;
    final rawRules = m['pricing_rules'];
    final rules = (pricingMigrated && rawRules is List)
        ? rawRules
            .whereType<Map>()
            .map((e) => PricingRule.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : def.pricingRules;
    final defaultPricing = (pricingMigrated && m['default_pricing'] is Map)
        ? PricingRule.fromJson(
            Map<String, dynamic>.from(m['default_pricing'] as Map),
          )
        : def.defaultPricing;
    return AppSettingsData(
      profile: m['profile'] is Map
          ? ProfileConfig.fromJson(Map<String, dynamic>.from(m['profile'] as Map))
          : def.profile,
      onboardingDone: m['onboarding_done'] == true,
      enabledSources: sources,
      includeAntigravityIde: m['include_antigravity_ide'] != false,
      includeCache: m['include_cache'] != false,
      privateMode: m['private_mode'] == true,
      keepInTray: m['keep_in_tray'] != false,
      launchAtStartup: m['launch_at_startup'] != false,
      sessionGapMinutes: (m['session_gap_minutes'] as num?)?.toInt() ?? 15,
      themeMode: _themeModeFromString(m['theme_mode']),
      effects: LiquidEffectsMode.parse(m['effects']?.toString()),
      pricingRules: rules.isNotEmpty ? rules : def.pricingRules,
      defaultPricing: defaultPricing,
    );
  }
}

class SettingsStore {
  SettingsStore({String? filePath})
      : filePath = filePath ?? defaultSettingsPath();

  final String filePath;

  static String defaultSettingsPath() {
    final appData = Platform.environment['APPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.current.path;
    return p.join(appData, 'Flex T', 'settings.json');
  }

  Future<AppSettingsData> load() async {
    final file = File(filePath);
    if (!file.existsSync()) {
      final def = AppSettingsData.defaults();
      await save(def);
      return def;
    }
    try {
      final raw = jsonDecode(await file.readAsString());
      if (raw is Map<String, dynamic>) {
        return AppSettingsData.fromJson(raw);
      }
    } catch (_) {}
    return AppSettingsData.defaults();
  }

  Future<void> save(AppSettingsData data) async {
    final file = File(filePath);
    final dir = file.parent;
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    final tmp = File('$filePath.tmp');
    await tmp.writeAsString(
      '${const JsonEncoder.withIndent('  ').convert(data.toJson())}\n',
    );
    if (file.existsSync()) {
      try {
        await file.delete();
      } catch (_) {}
    }
    await tmp.rename(filePath);
  }
}
