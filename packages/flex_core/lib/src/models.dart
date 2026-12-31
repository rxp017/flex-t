import 'dart:math' as math;

/// Normalized token event emitted by any source plugin.
///
/// Total tokens = [input] + [cacheRead] + [cacheWrite] + [output].
/// [thinking] is informational only and is ALREADY included inside [output].
class TokenEvent {
  const TokenEvent({
    required this.source,
    required this.accountKey,
    required this.conv,
    required this.step,
    required this.ts,
    required this.model,
    this.effort,
    required this.input,
    required this.cacheRead,
    this.cacheWrite = 0,
    required this.output,
    this.thinking = 0,
  });

  final String source;
  final String accountKey;
  final String conv;
  final String step;
  final double ts;
  final String model;
  final String? effort;
  final int input;
  final int cacheRead;
  final int cacheWrite;
  final int output;
  final int thinking;

  int get total => input + cacheRead + cacheWrite + output;
  int get totalNoCache => input + output;
}

class ConvRecord {
  const ConvRecord({
    required this.source,
    required this.conv,
    required this.title,
    this.workspace = '',
    this.parentId = '',
    this.agentName = '',
    required this.accountKey,
    this.originMask = 1,
    this.firstTs = 0,
    this.lastTs = 0,
  });

  final String source;
  final String conv;
  final String title;
  final String workspace;
  final String parentId;
  final String agentName;
  final String accountKey;
  final int originMask; // bit 1 = app, bit 2 = ide
  final double firstTs;
  final double lastTs;
}

class FileRecord {
  const FileRecord({
    required this.path,
    required this.source,
    required this.mtime,
    required this.size,
    this.walMtime = 0,
    this.walSize = 0,
    this.offset = 0,
    this.stateJson = '{}',
  });

  final String path;
  final String source;
  final int mtime;
  final int size;
  final int walMtime;
  final int walSize;
  final int offset;
  final String stateJson;
}

enum AccountStatus {
  included('included'),
  excluded('excluded'),
  pending('pending');

  const AccountStatus(this.value);
  final String value;

  static AccountStatus parse(String? raw) {
    return switch (raw) {
      'excluded' => AccountStatus.excluded,
      'pending' => AccountStatus.pending,
      _ => AccountStatus.included,
    };
  }
}

class AccountInfo {
  const AccountInfo({
    required this.source,
    required this.accountKey,
    required this.label,
    this.email = '',
    this.status = AccountStatus.included,
    this.askAgain = false,
    this.firstSeen = 0,
    this.lastActive = 0,
    this.chatCount = 0,
    this.tokens = 0,
  });

  final String source;
  final String accountKey;
  final String label;
  final String email;
  final AccountStatus status;
  final bool askAgain;
  final double firstSeen;
  final double lastActive;
  final int chatCount;
  final int tokens;

  Map<String, dynamic> toJson() => {
        'source': source,
        'account_key': accountKey,
        'label': label,
        'email': email,
        'status': status.value,
        'ask_again': askAgain,
        'first_seen': firstSeen,
        'last_active': lastActive,
        'chat_count': chatCount,
        'tokens': tokens,
      };

  factory AccountInfo.fromJson(Map<String, dynamic> m) => AccountInfo(
        source: (m['source'] ?? '').toString(),
        accountKey: (m['account_key'] ?? '').toString(),
        label: (m['label'] ?? '').toString(),
        email: (m['email'] ?? '').toString(),
        status: AccountStatus.parse(m['status']?.toString()),
        askAgain: m['ask_again'] == true || m['ask_again'] == 1,
        firstSeen: (m['first_seen'] as num?)?.toDouble() ?? 0,
        lastActive: (m['last_active'] as num?)?.toDouble() ?? 0,
        chatCount: (m['chat_count'] as num?)?.toInt() ?? 0,
        tokens: (m['tokens'] as num?)?.toInt() ?? 0,
      );
}

class AccountPrompt {
  const AccountPrompt({
    required this.source,
    required this.account,
    required this.chats,
    required this.tokens,
  });

  final String source;
  final AccountInfo account;
  final int chats;
  final int tokens;

  Map<String, dynamic> toJson() => {
        'source': source,
        'account': account.toJson(),
        'chats': chats,
        'tokens': tokens,
      };
}

class Detection {
  const Detection({
    required this.sourceId,
    required this.displayName,
    required this.colorHex,
    required this.installed,
    required this.itemCount,
    required this.summary,
    this.paths = const [],
    this.hasIdeVariant = false,
    this.ideDetected = false,
    this.ideItemCount = 0,
  });

  final String sourceId;
  final String displayName;
  final String colorHex;
  final bool installed;
  final int itemCount;
  final String summary;
  final List<String> paths;
  final bool hasIdeVariant;
  final bool ideDetected;
  final int ideItemCount;
}

class ScanProgressEvent {
  const ScanProgressEvent({
    required this.sourceId,
    required this.done,
    required this.total,
    this.detail = '',
  });

  final String sourceId;
  final int done;
  final int total;
  final String detail;

  double get fraction => total > 0 ? (done / total).clamp(0.0, 1.0) : 1.0;
}

typedef ScanProgressCallback = void Function(ScanProgressEvent event);

class PricingRule {
  const PricingRule({
    required this.match,
    required this.input,
    required this.cacheRead,
    this.cacheWrite = 0.0,
    required this.output,
  });

  final String match;
  final double input;
  final double cacheRead;
  final double cacheWrite;
  final double output;

  Map<String, dynamic> toJson() => {
        'match': match,
        'input': input,
        'cache_read': cacheRead,
        'cache_write': cacheWrite,
        'output': output,
      };

  factory PricingRule.fromJson(Map<String, dynamic> m) => PricingRule(
        match: (m['match'] ?? '').toString(),
        input: (m['input'] as num?)?.toDouble() ?? 0.0,
        cacheRead: (m['cache_read'] as num?)?.toDouble() ?? 0.0,
        cacheWrite: (m['cache_write'] as num?)?.toDouble() ?? 0.0,
        output: (m['output'] as num?)?.toDouble() ?? 0.0,
      );

  static const List<PricingRule> defaults = [
    // Google Gemini 4 / Antigravity elemental models
    PricingRule(
      match: 'gemini carbon',
      input: 4.0,
      cacheRead: 0.20,
      output: 20.0,
    ),
    PricingRule(
      match: 'gemini argon',
      input: 4.0,
      cacheRead: 0.20,
      output: 20.0,
    ),
    PricingRule(
      match: 'gemini neon',
      input: 3.0,
      cacheRead: 0.15,
      output: 15.0,
    ),
    PricingRule(
      match: 'gemini helium',
      input: 1.50,
      cacheRead: 0.075,
      output: 7.50,
    ),
    PricingRule(
      match: 'gemini hydrogen',
      input: 1.50,
      cacheRead: 0.075,
      output: 7.50,
    ),

    // Google Gemini 3.x / 2.5 API models
    PricingRule(
      match: 'gemini 3.8 flash',
      input: 0.75,
      cacheRead: 0.075,
      output: 3.75,
    ),
    PricingRule(
      match: 'gemini 3.1 flash',
      input: 0.25,
      cacheRead: 0.025,
      output: 1.50,
    ),
    PricingRule(
      match: 'gemini 2.5 flash-lite',
      input: 0.10,
      cacheRead: 0.01,
      output: 0.40,
    ),
    PricingRule(
      match: 'gemini 2.5 flash lite',
      input: 0.10,
      cacheRead: 0.01,
      output: 0.40,
    ),
    PricingRule(
      match: 'flash-lite',
      input: 0.25,
      cacheRead: 0.025,
      output: 1.50,
    ),
    PricingRule(
      match: 'flash lite',
      input: 0.25,
      cacheRead: 0.025,
      output: 1.50,
    ),
    PricingRule(
      match: 'gemini 2.5 flash',
      input: 0.30,
      cacheRead: 0.03,
      output: 2.50,
    ),
    PricingRule(
      match: 'gemini 3.1 pro',
      input: 2.0,
      cacheRead: 0.20,
      output: 12.0,
    ),
    PricingRule(
      match: 'gemini 2.5 pro',
      input: 1.25,
      cacheRead: 0.125,
      output: 10.0,
    ),
    PricingRule(
      match: 'flash',
      input: 0.75,
      cacheRead: 0.075,
      output: 3.75,
    ),
    PricingRule(
      match: 'gemini',
      input: 2.0,
      cacheRead: 0.20,
      output: 12.0,
    ),

    // Anthropic Claude 5.x & 4.x models
    PricingRule(
      match: 'opus 5',
      input: 4.0,
      cacheRead: 0.20,
      cacheWrite: 5.0,
      output: 20.0,
    ),
    PricingRule(
      match: 'opus',
      input: 5.0,
      cacheRead: 0.50,
      cacheWrite: 6.25,
      output: 25.0,
    ),
    PricingRule(
      match: 'sonnet 5',
      input: 2.0,
      cacheRead: 0.10,
      cacheWrite: 2.50,
      output: 10.0,
    ),
    PricingRule(
      match: 'sonnet',
      input: 3.0,
      cacheRead: 0.30,
      cacheWrite: 3.75,
      output: 15.0,
    ),
    PricingRule(
      match: 'haiku 5',
      input: 0.10,
      cacheRead: 0.01,
      cacheWrite: 0.125,
      output: 0.50,
    ),
    PricingRule(
      match: 'haiku',
      input: 1.0,
      cacheRead: 0.10,
      cacheWrite: 1.25,
      output: 5.0,
    ),

    // OpenAI GPT-6 / GPT-5.6 / GPT-5 / GPT-4.1 / GPT-4o / Codex / o-series
    PricingRule(
      match: 'astra',
      input: 8.0,
      cacheRead: 0.40,
      output: 40.0,
    ),
    PricingRule(
      match: 'cyber',
      input: 12.50,
      cacheRead: 0.625,
      output: 75.0,
    ),
    PricingRule(
      match: 'gpt-5.6 sol',
      input: 4.0,
      cacheRead: 0.40,
      output: 20.0,
    ),
    PricingRule(
      match: 'sol',
      input: 2.0,
      cacheRead: 0.10,
      output: 10.0,
    ),
    PricingRule(
      match: 'gpt-5.6 terra',
      input: 2.0,
      cacheRead: 0.20,
      output: 12.0,
    ),
    PricingRule(
      match: 'terra',
      input: 1.0,
      cacheRead: 0.05,
      output: 5.0,
    ),
    PricingRule(
      match: 'gpt-5.6 luna',
      input: 0.20,
      cacheRead: 0.02,
      output: 1.20,
    ),
    PricingRule(
      match: 'luna',
      input: 0.10,
      cacheRead: 0.01,
      output: 0.50,
    ),
    PricingRule(
      match: 'codex auto review',
      input: 0.25,
      cacheRead: 0.025,
      output: 2.0,
    ),
    PricingRule(
      match: 'gpt-oss',
      input: 0.15,
      cacheRead: 0.075,
      output: 0.60,
    ),
    PricingRule(
      match: 'gpt-4o mini',
      input: 0.15,
      cacheRead: 0.075,
      output: 0.60,
    ),
    PricingRule(
      match: 'gpt-4o',
      input: 2.50,
      cacheRead: 1.25,
      output: 10.0,
    ),
    PricingRule(
      match: 'gpt-4.1 mini',
      input: 0.40,
      cacheRead: 0.10,
      output: 1.60,
    ),
    PricingRule(
      match: 'gpt-4.1 nano',
      input: 0.10,
      cacheRead: 0.025,
      output: 0.40,
    ),
    PricingRule(
      match: 'gpt-4.1',
      input: 2.0,
      cacheRead: 0.50,
      output: 8.0,
    ),
    PricingRule(
      match: 't mini',
      input: 0.25,
      cacheRead: 0.025,
      output: 2.0,
    ),
    PricingRule(
      match: 'voice mini',
      input: 0.60,
      cacheRead: 0.06,
      output: 2.40,
    ),
    PricingRule(
      match: 'nano',
      input: 0.10,
      cacheRead: 0.01,
      output: 0.40,
    ),
    PricingRule(
      match: 'mini',
      input: 0.25,
      cacheRead: 0.025,
      output: 2.0,
    ),
    PricingRule(
      match: 'gpt-5.2',
      input: 1.75,
      cacheRead: 0.175,
      output: 14.0,
    ),
    PricingRule(
      match: 'gpt-5.4',
      input: 2.50,
      cacheRead: 0.25,
      output: 15.0,
    ),
    PricingRule(
      match: 'gpt-5.5',
      input: 2.50,
      cacheRead: 0.25,
      output: 15.0,
    ),
    PricingRule(
      match: 'gpt-5.6',
      input: 2.50,
      cacheRead: 0.25,
      output: 15.0,
    ),
    PricingRule(
      match: 'gpt-6',
      input: 2.50,
      cacheRead: 0.25,
      output: 15.0,
    ),
    PricingRule(
      match: 'gpt-5',
      input: 1.25,
      cacheRead: 0.125,
      output: 10.0,
    ),
    PricingRule(
      match: 'o3',
      input: 2.0,
      cacheRead: 0.50,
      output: 8.0,
    ),
    PricingRule(
      match: 'o4',
      input: 1.10,
      cacheRead: 0.275,
      output: 4.40,
    ),
    PricingRule(
      match: 'o1',
      input: 15.0,
      cacheRead: 7.50,
      output: 60.0,
    ),
    PricingRule(
      match: 'codex',
      input: 1.50,
      cacheRead: 0.15,
      output: 6.0,
    ),
    PricingRule(
      match: 'gpt',
      input: 2.0,
      cacheRead: 0.20,
      output: 10.0,
    ),
  ];

  static const PricingRule fallback = PricingRule(
    match: '',
    input: 2.0,
    cacheRead: 0.2,
    cacheWrite: 0.0,
    output: 12.0,
  );

  static double costUsd({
    required String model,
    required int input,
    required int cacheRead,
    required int cacheWrite,
    required int output,
    List<PricingRule> rules = defaults,
    PricingRule defaultRule = fallback,
  }) {
    final low = model.toLowerCase();
    PricingRule chosen = defaultRule;
    for (final r in rules) {
      if (r.match.isNotEmpty && low.contains(r.match.toLowerCase())) {
        chosen = r;
        break;
      }
    }
    return (input * chosen.input +
            cacheRead * chosen.cacheRead +
            cacheWrite * chosen.cacheWrite +
            output * chosen.output) /
        1000000.0;
  }
}

class ProfileConfig {
  const ProfileConfig({
    required this.name,
    required this.handle,
    this.avatarColor = '#4F7CFF',
  });

  final String name;
  final String handle;
  final String avatarColor;

  Map<String, dynamic> toJson() => {
        'name': name,
        'handle': handle,
        'avatar_color': avatarColor,
      };

  factory ProfileConfig.fromJson(Map<String, dynamic> m) => ProfileConfig(
        name: (m['name'] ?? 'User').toString(),
        handle: (m['handle'] ?? 'user').toString(),
        avatarColor: (m['avatar_color'] ?? '#4F7CFF').toString(),
      );
}

class FlexSettings {
  const FlexSettings({
    this.profile = const ProfileConfig(name: 'User', handle: 'user'),
    this.includeAntigravityIde = true,
    this.enabledSources = const {
      'antigravity',
      'codex',
      'claude_code',
      'chatgpt_web',
      'claude_web',
      'gemini_web',
    },
    this.sessionGapMinutes = 15,
    this.pricingRules = PricingRule.defaults,
    this.defaultPricing = PricingRule.fallback,
    this.pcName = '',
  });

  final ProfileConfig profile;
  final bool includeAntigravityIde;
  final Set<String> enabledSources;
  final int sessionGapMinutes;
  final List<PricingRule> pricingRules;
  final PricingRule defaultPricing;
  final String pcName;

  FlexSettings copyWith({
    ProfileConfig? profile,
    bool? includeAntigravityIde,
    Set<String>? enabledSources,
    int? sessionGapMinutes,
    List<PricingRule>? pricingRules,
    PricingRule? defaultPricing,
    String? pcName,
  }) =>
      FlexSettings(
        profile: profile ?? this.profile,
        includeAntigravityIde:
            includeAntigravityIde ?? this.includeAntigravityIde,
        enabledSources: enabledSources ?? this.enabledSources,
        sessionGapMinutes: sessionGapMinutes ?? this.sessionGapMinutes,
        pricingRules: pricingRules ?? this.pricingRules,
        defaultPricing: defaultPricing ?? this.defaultPricing,
        pcName: pcName ?? this.pcName,
      );
}

class ModelNameParser {
  static const Map<String, String> effortMap = {
    'minimal': 'Minimal',
    'low': 'Low',
    'medium': 'Medium',
    'high': 'High',
    'xhigh': 'XHigh',
    'extra high': 'XHigh',
    'extra-high': 'XHigh',
    'extra_high': 'XHigh',
    'extra': 'XHigh',
    'max': 'Max',
  };

  static final RegExp _parenRe = RegExp(r'^(.*?)\s*\(([^()]+)\)\s*$');
  static final RegExp _digitsRe = RegExp(r'^\d+$');
  static final RegExp _dateSuffixRe = RegExp(r'^20\d{6}$');
  static final RegExp _gluedEffortRe = RegExp(
    r'^(.*[a-z])(Extra\s*High|XHigh|Minimal|Medium|High|Low)$',
  );
  static final RegExp _doubleMiniRe = RegExp(
    r'\bMini\s+Mini\b',
    caseSensitive: false,
  );

  static String? normalizeEffort(String? raw) {
    if (raw == null) return null;
    final clean = raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    return effortMap[clean];
  }

  /// Returns `true` when [raw] is a placeholder, unresolved, or Orchestrator wrapper label.
  static bool isUnresolvedOrOrchestrator(String? raw) {
    if (raw == null) return true;
    final low = raw.trim().toLowerCase();
    if (low.isEmpty) return true;
    if (low == 'other / system' ||
        low == 'inherit' ||
        low == 'auto' ||
        low == 'default' ||
        low == '<synthetic>') {
      return true;
    }
    if (low.startsWith('model_placeholder')) return true;
    if (low.contains('orchestrator')) return true;
    return false;
  }

  static String _canonicalizeFamily(String rawFamily) {
    var f = rawFamily.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (f.isEmpty) return 'Other / system';
    f = f.replaceAll(_doubleMiniRe, 'Mini');

    final low = f.toLowerCase();
    if (low == 'gemini 4 neon' || low == 'gemini neon') return 'Gemini Neon';
    if (low == 'gemini 4 carbon' || low == 'gemini carbon') {
      return 'Gemini Carbon';
    }
    if (low == 'gemini 4 helium' ||
        low == 'gemini helium' ||
        low == 'geminihelium') {
      return 'Gemini Helium';
    }
    if (low == 'gemini 4 hydrogen' ||
        low == 'gemini 4 hydrogen tiered' ||
        low == 'gemini hydrogen' ||
        low == 'gemini hydrogen tiered') {
      return 'Gemini Hydrogen';
    }
    if (low == 'gemini 4 argon' || low == 'gemini argon') return 'Gemini Argon';
    if (low == 'gemini pro default') return 'Gemini 3.1 Pro';
    if (low == 'gemini 3.8 flash n') return 'Gemini 3.8 Flash';
    if (low == 'bidi mini') return 'ChatGPT Voice Mini';
    if (low == 'bidi') return 'ChatGPT Voice';
    if (low == 'other / system' ||
        low == 'inherit' ||
        low == 'auto' ||
        low == 'default' ||
        low == '<synthetic>' ||
        low.startsWith('model_placeholder')) {
      return 'Other / system';
    }
    return f;
  }

  /// Normalize display names or model IDs into (canonicalFamily, effort).
  ///
  /// Examples:
  /// - "Gemini 4 Carbon (High)" -> ("Gemini Carbon", "High")
  /// - "claude-opus-5-5-high" -> ("Claude Opus 5.5", "High")
  /// - "gemini-4-neon-xhigh" -> ("Gemini Neon", "XHigh")
  /// - "Gemini Helium (Extra High)" -> ("Gemini Helium", "XHigh")
  /// - "Gemini NeonHigh" -> ("Gemini Neon", "High")
  /// - "gemini-4-hydrogen-tiered-high" -> ("Gemini Hydrogen", "High")
  /// - "gpt-6.1-sol" -> ("GPT-6.1 Sol", null)
  /// - "claude-sonnet-4-5-20250929" -> ("Claude Sonnet 4.5", null)
  static (String, String?) parse(String? rawInput) {
    if (rawInput == null) return ('Other / system', null);
    var raw = rawInput.trim();
    if (raw.isEmpty) return ('Other / system', null);

    final lowRaw = raw.toLowerCase();
    if (lowRaw == 'inherit' ||
        lowRaw == 'auto' ||
        lowRaw == 'default' ||
        lowRaw == '<synthetic>' ||
        lowRaw.startsWith('model_placeholder')) {
      return ('Other / system', null);
    }

    // Separate glued trailing effort tokens (e.g. "Gemini NeonHigh" -> "Gemini Neon", "High")
    String? gluedEffort;
    final gluedMatch = _gluedEffortRe.firstMatch(raw);
    if (gluedMatch != null) {
      final base = gluedMatch.group(1)!.trim();
      final eff = normalizeEffort(gluedMatch.group(2));
      if (eff != null && base.length >= 4) {
        raw = base;
        gluedEffort = eff;
      }
    }

    final parenMatch = _parenRe.firstMatch(raw);
    if (parenMatch != null) {
      final base = parenMatch.group(1)!.trim();
      final paren = parenMatch.group(2)!.trim();
      final eff = normalizeEffort(paren);
      if (eff != null && base.isNotEmpty) {
        if (!base.contains(' ') && base.contains('-')) {
          final (fam, _) = parse(base);
          return (_canonicalizeFamily(fam), eff);
        }
        return (_canonicalizeFamily(base), eff);
      }
    }

    if (raw.contains(' ')) {
      return (_canonicalizeFamily(raw), gluedEffort);
    }

    final parts = raw.split('-').where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return ('Other / system', null);

    // Strip Claude YYYYMMDD date suffix (e.g. claude-sonnet-4-5-20250929)
    if (parts.length > 2 && _dateSuffixRe.hasMatch(parts.last)) {
      parts.removeLast();
    }

    String? effort = gluedEffort;
    if (parts.length > 1 && effortMap.containsKey(parts.last.toLowerCase())) {
      effort = effortMap[parts.removeLast().toLowerCase()];
    }

    // Special readable formatting for OpenAI o-series reasoning models (o1, o3, o4-mini)
    if (parts.isNotEmpty &&
        RegExp(r'^o\d+$', caseSensitive: false).hasMatch(parts.first)) {
      final base = parts.first.toLowerCase();
      final tail = parts.sublist(1).map(_titleWord).join(' ');
      final family = tail.isEmpty ? 'OpenAI $base' : 'OpenAI $base $tail';
      return (_canonicalizeFamily(family), effort);
    }

    // Special readable formatting for GPT models (gpt-6.1-sol -> GPT-6.1 Sol, gpt-4o -> GPT-4o)
    if (parts.isNotEmpty && parts.first.toLowerCase() == 'gpt') {
      final rest = parts.sublist(1);
      if (rest.isEmpty) return ('GPT', effort);
      var version = rest.first;
      var tailStart = 1;
      if (rest.length >= 2 &&
          _digitsRe.hasMatch(version) &&
          _digitsRe.hasMatch(rest[1])) {
        version = '$version.${rest[1]}';
        tailStart = 2;
      }
      final tail = rest.sublist(tailStart).map(_titleWord).join(' ');
      final family = tail.isEmpty ? 'GPT-$version' : 'GPT-$version $tail';
      return (_canonicalizeFamily(family), effort);
    }

    final tokens = <String>[];
    var prevNumeric = false;
    for (final p in parts) {
      if (_digitsRe.hasMatch(p)) {
        if (prevNumeric && tokens.isNotEmpty) {
          tokens[tokens.length - 1] = '${tokens.last}.$p';
        } else {
          tokens.add(p);
        }
        prevNumeric = true;
      } else {
        tokens.add(_titleWord(p));
        prevNumeric = false;
      }
    }

    final family = tokens.join(' ').trim();
    return (_canonicalizeFamily(family), effort);
  }

  static String _titleWord(String w) {
    if (w.isEmpty) return w;
    final low = w.toLowerCase();
    if (low == 'gpt') return 'GPT';
    if (low == 'oss') return 'OSS';
    if (low == 'ai') return 'AI';
    return w[0].toUpperCase() + w.substring(1).toLowerCase();
  }
}

/// Split sorted epoch-second timestamps into contiguous sessions.
List<(double, double)> computeSessions(List<double> timestamps, double gapSec) {
  final clean = timestamps.where((t) => t > 0).toList()..sort();
  if (clean.isEmpty) return const [];
  final out = <(double, double)>[];
  var start = clean.first;
  var prev = clean.first;
  for (var i = 1; i < clean.length; i++) {
    final ts = clean[i];
    if (ts - prev > gapSec) {
      out.add((start, prev));
      start = ts;
    }
    prev = ts;
  }
  out.add((start, prev));
  return out;
}

String tierForTokens(int tokens) {
  if (tokens >= 10000000000) return 'Singularity';
  if (tokens >= 1000000000) return 'Supernova';
  if (tokens >= 100000000) return 'Inferno';
  if (tokens >= 10000000) return 'Blaze';
  if (tokens >= 1000000) return 'Ember';
  return 'Spark';
}

double roundTo(double val, int places) {
  final mod = math.pow(10, places);
  return (val * mod).round() / mod;
}
