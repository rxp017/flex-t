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
    PricingRule(
      match: 'opus',
      input: 5.0,
      cacheRead: 0.5,
      cacheWrite: 6.25,
      output: 25.0,
    ),
    PricingRule(
      match: 'sonnet',
      input: 3.0,
      cacheRead: 0.3,
      cacheWrite: 3.75,
      output: 15.0,
    ),
    PricingRule(
      match: 'haiku',
      input: 1.0,
      cacheRead: 0.1,
      cacheWrite: 1.25,
      output: 5.0,
    ),
    PricingRule(
      match: 'gemini',
      input: 2.0,
      cacheRead: 0.2,
      cacheWrite: 0.0,
      output: 12.0,
    ),
    PricingRule(
      match: 'gpt',
      input: 1.25,
      cacheRead: 0.125,
      cacheWrite: 0.0,
      output: 10.0,
    ),
    PricingRule(
      match: 'codex',
      input: 1.25,
      cacheRead: 0.125,
      cacheWrite: 0.0,
      output: 10.0,
    ),
    PricingRule(
      match: 'o3',
      input: 2.0,
      cacheRead: 0.5,
      cacheWrite: 0.0,
      output: 8.0,
    ),
    PricingRule(
      match: 'o4',
      input: 1.1,
      cacheRead: 0.275,
      cacheWrite: 0.0,
      output: 4.4,
    ),
    PricingRule(
      match: 'o1',
      input: 15.0,
      cacheRead: 7.5,
      cacheWrite: 0.0,
      output: 60.0,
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
    'max': 'Max',
  };

  static final RegExp _parenRe = RegExp(r'^(.*?)\s*\(([^()]+)\)\s*$');
  static final RegExp _digitsRe = RegExp(r'^\d+$');
  static final RegExp _dateSuffixRe = RegExp(r'^20\d{6}$');

  static String? normalizeEffort(String? raw) {
    if (raw == null) return null;
    final clean = raw.trim().toLowerCase();
    return effortMap[clean];
  }

  /// Normalize display names or model IDs into (family, effort).
  ///
  /// Examples:
  /// - "Gemini 4 Carbon (High)" -> ("Gemini 4 Carbon", "High")
  /// - "claude-opus-5-5-high" -> ("Claude Opus 5.5", "High")
  /// - "gemini-4-neon-xhigh" -> ("Gemini 4 Neon", "XHigh")
  /// - "gemini-4-hydrogen-tiered-high" -> ("Gemini 4 Hydrogen Tiered", "High")
  /// - "gpt-6.1-sol" -> ("GPT-6.1 Sol", null)
  /// - "claude-sonnet-4-5-20250929" -> ("Claude Sonnet 4.5", null)
  static (String, String?) parse(String? rawInput) {
    if (rawInput == null) return ('Other / system', null);
    final raw = rawInput.trim();
    if (raw.isEmpty) return ('Other / system', null);

    final parenMatch = _parenRe.firstMatch(raw);
    if (parenMatch != null) {
      final base = parenMatch.group(1)!.trim();
      final paren = parenMatch.group(2)!.trim();
      final eff = effortMap[paren.toLowerCase()];
      if (eff != null && base.isNotEmpty) {
        if (!base.contains(' ') && base.contains('-')) {
          final (fam, _) = parse(base);
          return (fam, eff);
        }
        return (base, eff);
      }
    }

    if (raw.contains(' ')) {
      return (raw, null);
    }

    final parts = raw.split('-').where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return ('Other / system', null);

    // Strip Claude YYYYMMDD date suffix (e.g. claude-sonnet-4-5-20250929)
    if (parts.length > 2 && _dateSuffixRe.hasMatch(parts.last)) {
      parts.removeLast();
    }

    String? effort;
    if (parts.length > 1 && effortMap.containsKey(parts.last.toLowerCase())) {
      effort = effortMap[parts.removeLast().toLowerCase()];
    }

    // Special readable formatting for OpenAI o-series reasoning models (o1, o3, o4-mini)
    if (parts.isNotEmpty &&
        RegExp(r'^o\d+$', caseSensitive: false).hasMatch(parts.first)) {
      final base = parts.first.toLowerCase();
      final tail = parts.sublist(1).map(_titleWord).join(' ');
      final family = tail.isEmpty ? 'OpenAI $base' : 'OpenAI $base $tail';
      return (family, effort);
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
      return (family, effort);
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
    return (family.isEmpty ? 'Other / system' : family, effort);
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
