import 'models.dart';

/// Complete serializable snapshot rendered identically on desktop and mobile.
class Snapshot {
  const Snapshot({
    required this.version,
    required this.generatedAt,
    required this.pcName,
    required this.profile,
    required this.accounts,
    required this.views,
  });

  final int version;
  final double generatedAt;
  final String pcName;
  final ProfileConfig profile;
  final List<AccountInfo> accounts;
  final Map<String, StatsView> views; // keys: all, antigravity, codex, claude_code

  StatsView viewFor(String key) =>
      views[key] ?? views['all'] ?? StatsView.empty(generatedAt);

  Map<String, dynamic> toJson() => {
        'version': version,
        'generated_at': generatedAt,
        'pc_name': pcName,
        'profile': profile.toJson(),
        'accounts': accounts.map((a) => a.toJson()).toList(),
        'views': views.map((k, v) => MapEntry(k, v.toJson())),
      };

  factory Snapshot.fromJson(Map<String, dynamic> m) {
    final rawViews = (m['views'] as Map?) ?? const {};
    final views = <String, StatsView>{};
    rawViews.forEach((k, v) {
      if (v is Map<String, dynamic>) {
        views[k.toString()] = StatsView.fromJson(v);
      } else if (v is Map) {
        views[k.toString()] = StatsView.fromJson(Map<String, dynamic>.from(v));
      }
    });
    final rawAcc = (m['accounts'] as List?) ?? const [];
    return Snapshot(
      version: (m['version'] as num?)?.toInt() ?? 0,
      generatedAt: (m['generated_at'] as num?)?.toDouble() ?? 0,
      pcName: (m['pc_name'] ?? '').toString(),
      profile: m['profile'] is Map
          ? ProfileConfig.fromJson(Map<String, dynamic>.from(m['profile'] as Map))
          : const ProfileConfig(name: 'User', handle: 'user'),
      accounts: rawAcc
          .whereType<Map>()
          .map((e) => AccountInfo.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      views: views,
    );
  }
}

class StatsView {
  const StatsView({
    required this.generatedAt,
    required this.tier,
    required this.sources,
    required this.totals,
    required this.headline,
    required this.daily,
    required this.hourMatrix,
    required this.live,
    required this.models,
    required this.efforts,
    required this.projects,
    required this.tools,
    required this.skills,
    required this.chats,
    required this.insights,
    required this.badges,
    this.codexLimits,
  });

  final double generatedAt;
  final String tier;
  final List<SourceStat> sources;
  final TotalsStat totals;
  final HeadlineStat headline;
  final List<DailyPoint> daily;
  final List<List<int>> hourMatrix; // 7x24, row 0 = Monday
  final LiveStat live;
  final List<ModelStat> models;
  final List<EffortStat> efforts;
  final List<ProjectStat> projects;
  final List<NameCount> tools;
  final SkillsStat skills;
  final List<ChatSummary> chats;
  final InsightsStat insights;
  final List<BadgeStat> badges;
  final Map<String, dynamic>? codexLimits;

  factory StatsView.empty(double now) => StatsView(
        generatedAt: now,
        tier: 'Spark',
        sources: const [],
        totals: const TotalsStat(),
        headline: const HeadlineStat(),
        daily: const [],
        hourMatrix: List.generate(7, (_) => List.filled(24, 0)),
        live: LiveStat(minuteBuckets: List.filled(60, 0)),
        models: const [],
        efforts: const [],
        projects: const [],
        tools: const [],
        skills: const SkillsStat(),
        chats: const [],
        insights: const InsightsStat(),
        badges: const [],
      );

  Map<String, dynamic> toJson() => {
        'generated_at': generatedAt,
        'tier': tier,
        'sources': sources.map((e) => e.toJson()).toList(),
        'totals': totals.toJson(),
        'headline': headline.toJson(),
        'daily': daily.map((e) => e.toJson()).toList(),
        'hour_matrix': hourMatrix,
        'live': live.toJson(),
        'models': models.map((e) => e.toJson()).toList(),
        'efforts': efforts.map((e) => e.toJson()).toList(),
        'projects': projects.map((e) => e.toJson()).toList(),
        'tools': tools.map((e) => e.toJson()).toList(),
        'skills': skills.toJson(),
        'chats': chats.map((e) => e.toJson()).toList(),
        'insights': insights.toJson(),
        'badges': badges.map((e) => e.toJson()).toList(),
        if (codexLimits != null) 'codex_limits': codexLimits,
      };

  factory StatsView.fromJson(Map<String, dynamic> m) {
    final hmRaw = (m['hour_matrix'] as List?) ?? const [];
    final hourMatrix = hmRaw.length == 7
        ? hmRaw
            .map(
              (row) => ((row as List?) ?? const [])
                  .map((v) => (v as num?)?.toInt() ?? 0)
                  .toList(),
            )
            .toList()
        : List.generate(7, (_) => List.filled(24, 0));

    return StatsView(
      generatedAt: (m['generated_at'] as num?)?.toDouble() ?? 0,
      tier: (m['tier'] ?? 'Spark').toString(),
      sources: _mapList(m['sources'], SourceStat.fromJson),
      totals: m['totals'] is Map
          ? TotalsStat.fromJson(Map<String, dynamic>.from(m['totals'] as Map))
          : const TotalsStat(),
      headline: m['headline'] is Map
          ? HeadlineStat.fromJson(Map<String, dynamic>.from(m['headline'] as Map))
          : const HeadlineStat(),
      daily: _mapList(m['daily'], DailyPoint.fromJson),
      hourMatrix: hourMatrix,
      live: m['live'] is Map
          ? LiveStat.fromJson(Map<String, dynamic>.from(m['live'] as Map))
          : LiveStat(minuteBuckets: List.filled(60, 0)),
      models: _mapList(m['models'], ModelStat.fromJson),
      efforts: _mapList(m['efforts'], EffortStat.fromJson),
      projects: _mapList(m['projects'], ProjectStat.fromJson),
      tools: _mapList(m['tools'], NameCount.fromJson),
      skills: m['skills'] is Map
          ? SkillsStat.fromJson(Map<String, dynamic>.from(m['skills'] as Map))
          : const SkillsStat(),
      chats: _mapList(m['chats'], ChatSummary.fromJson),
      insights: m['insights'] is Map
          ? InsightsStat.fromJson(Map<String, dynamic>.from(m['insights'] as Map))
          : const InsightsStat(),
      badges: _mapList(m['badges'], BadgeStat.fromJson),
      codexLimits: m['codex_limits'] is Map
          ? Map<String, dynamic>.from(m['codex_limits'] as Map)
          : null,
    );
  }
}

class SourceStat {
  const SourceStat({
    required this.id,
    required this.name,
    required this.color,
    required this.tokens,
    required this.tokensNoCache,
    required this.calls,
    required this.chats,
  });

  final String id;
  final String name;
  final String color;
  final int tokens;
  final int tokensNoCache;
  final int calls;
  final int chats;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'color': color,
        'tokens': tokens,
        'tokens_nocache': tokensNoCache,
        'calls': calls,
        'chats': chats,
      };

  factory SourceStat.fromJson(Map<String, dynamic> m) => SourceStat(
        id: (m['id'] ?? '').toString(),
        name: (m['name'] ?? '').toString(),
        color: (m['color'] ?? '#4F8BFF').toString(),
        tokens: (m['tokens'] as num?)?.toInt() ?? 0,
        tokensNoCache: (m['tokens_nocache'] as num?)?.toInt() ?? 0,
        calls: (m['calls'] as num?)?.toInt() ?? 0,
        chats: (m['chats'] as num?)?.toInt() ?? 0,
      );
}

class TotalsStat {
  const TotalsStat({
    this.tokens = 0,
    this.tokensNoCache = 0,
    this.input = 0,
    this.cacheRead = 0,
    this.cacheWrite = 0,
    this.output = 0,
    this.thinking = 0,
    this.calls = 0,
    this.chats = 0,
    this.subagentChats = 0,
    this.costUsd = 0.0,
  });

  final int tokens;
  final int tokensNoCache;
  final int input;
  final int cacheRead;
  final int cacheWrite;
  final int output;
  final int thinking;
  final int calls;
  final int chats;
  final int subagentChats;
  final double costUsd;

  Map<String, dynamic> toJson() => {
        'tokens': tokens,
        'tokens_nocache': tokensNoCache,
        'input': input,
        'cache_read': cacheRead,
        'cache_write': cacheWrite,
        'output': output,
        'thinking': thinking,
        'calls': calls,
        'chats': chats,
        'subagent_chats': subagentChats,
        'cost_usd': costUsd,
      };

  factory TotalsStat.fromJson(Map<String, dynamic> m) => TotalsStat(
        tokens: (m['tokens'] as num?)?.toInt() ?? 0,
        tokensNoCache: (m['tokens_nocache'] as num?)?.toInt() ?? 0,
        input: (m['input'] as num?)?.toInt() ?? 0,
        cacheRead: (m['cache_read'] as num?)?.toInt() ?? 0,
        cacheWrite: (m['cache_write'] as num?)?.toInt() ?? 0,
        output: (m['output'] as num?)?.toInt() ?? 0,
        thinking: (m['thinking'] as num?)?.toInt() ?? 0,
        calls: (m['calls'] as num?)?.toInt() ?? 0,
        chats: (m['chats'] as num?)?.toInt() ?? 0,
        subagentChats: (m['subagent_chats'] as num?)?.toInt() ?? 0,
        costUsd: (m['cost_usd'] as num?)?.toDouble() ?? 0.0,
      );
}

class PeakDayStat {
  const PeakDayStat({
    this.date,
    this.tokens = 0,
    this.tokensNoCache = 0,
  });

  final String? date;
  final int tokens;
  final int tokensNoCache;

  Map<String, dynamic> toJson() => {
        'date': date,
        'tokens': tokens,
        'tokens_nocache': tokensNoCache,
      };

  factory PeakDayStat.fromJson(Map<String, dynamic> m) => PeakDayStat(
        date: m['date']?.toString(),
        tokens: (m['tokens'] as num?)?.toInt() ?? 0,
        tokensNoCache: (m['tokens_nocache'] as num?)?.toInt() ?? 0,
      );
}

class HeadlineStat {
  const HeadlineStat({
    this.peakDay = const PeakDayStat(),
    this.longestSessionSec = 0,
    this.longestSessionChat = '',
    this.longestStreak = 0,
    this.currentStreak = 0,
    this.firstDay,
    this.activeDays = 0,
  });

  final PeakDayStat peakDay;
  final int longestSessionSec;
  final String longestSessionChat;
  final int longestStreak;
  final int currentStreak;
  final String? firstDay;
  final int activeDays;

  Map<String, dynamic> toJson() => {
        'peak_day': peakDay.toJson(),
        'longest_session_sec': longestSessionSec,
        'longest_session_chat': longestSessionChat,
        'longest_streak': longestStreak,
        'current_streak': currentStreak,
        'first_day': firstDay,
        'active_days': activeDays,
      };

  factory HeadlineStat.fromJson(Map<String, dynamic> m) => HeadlineStat(
        peakDay: m['peak_day'] is Map
            ? PeakDayStat.fromJson(Map<String, dynamic>.from(m['peak_day'] as Map))
            : const PeakDayStat(),
        longestSessionSec: (m['longest_session_sec'] as num?)?.toInt() ?? 0,
        longestSessionChat: (m['longest_session_chat'] ?? '').toString(),
        longestStreak: (m['longest_streak'] as num?)?.toInt() ?? 0,
        currentStreak: (m['current_streak'] as num?)?.toInt() ?? 0,
        firstDay: m['first_day']?.toString(),
        activeDays: (m['active_days'] as num?)?.toInt() ?? 0,
      );
}

class DailyPoint {
  const DailyPoint({
    required this.date,
    required this.tokens,
    required this.tokensNoCache,
    required this.input,
    required this.cacheRead,
    this.cacheWrite = 0,
    required this.output,
    required this.calls,
  });

  final String date;
  final int tokens;
  final int tokensNoCache;
  final int input;
  final int cacheRead;
  final int cacheWrite;
  final int output;
  final int calls;

  Map<String, dynamic> toJson() => {
        'date': date,
        'tokens': tokens,
        'tokens_nocache': tokensNoCache,
        'input': input,
        'cache_read': cacheRead,
        'cache_write': cacheWrite,
        'output': output,
        'calls': calls,
      };

  factory DailyPoint.fromJson(Map<String, dynamic> m) => DailyPoint(
        date: (m['date'] ?? '').toString(),
        tokens: (m['tokens'] as num?)?.toInt() ?? 0,
        tokensNoCache: (m['tokens_nocache'] as num?)?.toInt() ?? 0,
        input: (m['input'] as num?)?.toInt() ?? 0,
        cacheRead: (m['cache_read'] as num?)?.toInt() ?? 0,
        cacheWrite: (m['cache_write'] as num?)?.toInt() ?? 0,
        output: (m['output'] as num?)?.toInt() ?? 0,
        calls: (m['calls'] as num?)?.toInt() ?? 0,
      );
}

class LiveStat {
  const LiveStat({
    this.active = false,
    this.lastEventTs,
    this.activeSource = '',
    this.activeChatId,
    this.activeChatTitle = '',
    this.activeModel = '',
    this.todayTokens = 0,
    this.todayTokensNoCache = 0,
    this.tokensLast60s = 0,
    this.tokensLast5m = 0,
    this.tokensPerMin = 0.0,
    required this.minuteBuckets,
  });

  final bool active;
  final double? lastEventTs;
  final String activeSource;
  final String? activeChatId;
  final String activeChatTitle;
  final String activeModel;
  final int todayTokens;
  final int todayTokensNoCache;
  final int tokensLast60s;
  final int tokensLast5m;
  final double tokensPerMin;
  final List<int> minuteBuckets;

  Map<String, dynamic> toJson() => {
        'active': active,
        'last_event_ts': lastEventTs,
        'active_source': activeSource,
        'active_chat_id': activeChatId,
        'active_chat_title': activeChatTitle,
        'active_model': activeModel,
        'today_tokens': todayTokens,
        'today_tokens_nocache': todayTokensNoCache,
        'tokens_last_60s': tokensLast60s,
        'tokens_last_5m': tokensLast5m,
        'tokens_per_min': tokensPerMin,
        'minute_buckets': minuteBuckets,
      };

  factory LiveStat.fromJson(Map<String, dynamic> m) => LiveStat(
        active: m['active'] == true,
        lastEventTs: (m['last_event_ts'] as num?)?.toDouble(),
        activeSource: (m['active_source'] ?? '').toString(),
        activeChatId: m['active_chat_id']?.toString(),
        activeChatTitle: (m['active_chat_title'] ?? '').toString(),
        activeModel: (m['active_model'] ?? '').toString(),
        todayTokens: (m['today_tokens'] as num?)?.toInt() ?? 0,
        todayTokensNoCache: (m['today_tokens_nocache'] as num?)?.toInt() ?? 0,
        tokensLast60s: (m['tokens_last_60s'] as num?)?.toInt() ?? 0,
        tokensLast5m: (m['tokens_last_5m'] as num?)?.toInt() ?? 0,
        tokensPerMin: (m['tokens_per_min'] as num?)?.toDouble() ?? 0.0,
        minuteBuckets: ((m['minute_buckets'] as List?) ?? const [])
            .map((e) => (e as num?)?.toInt() ?? 0)
            .toList(),
      );
}

class ModelStat {
  const ModelStat({
    required this.name,
    required this.tokens,
    required this.tokensNoCache,
    required this.calls,
    required this.input,
    required this.cacheRead,
    this.cacheWrite = 0,
    required this.output,
    required this.costUsd,
    required this.pct,
  });

  final String name;
  final int tokens;
  final int tokensNoCache;
  final int calls;
  final int input;
  final int cacheRead;
  final int cacheWrite;
  final int output;
  final double costUsd;
  final double pct;

  Map<String, dynamic> toJson() => {
        'name': name,
        'tokens': tokens,
        'tokens_nocache': tokensNoCache,
        'calls': calls,
        'input': input,
        'cache_read': cacheRead,
        'cache_write': cacheWrite,
        'output': output,
        'cost_usd': costUsd,
        'pct': pct,
      };

  factory ModelStat.fromJson(Map<String, dynamic> m) => ModelStat(
        name: (m['name'] ?? '').toString(),
        tokens: (m['tokens'] as num?)?.toInt() ?? 0,
        tokensNoCache: (m['tokens_nocache'] as num?)?.toInt() ?? 0,
        calls: (m['calls'] as num?)?.toInt() ?? 0,
        input: (m['input'] as num?)?.toInt() ?? 0,
        cacheRead: (m['cache_read'] as num?)?.toInt() ?? 0,
        cacheWrite: (m['cache_write'] as num?)?.toInt() ?? 0,
        output: (m['output'] as num?)?.toInt() ?? 0,
        costUsd: (m['cost_usd'] as num?)?.toDouble() ?? 0.0,
        pct: (m['pct'] as num?)?.toDouble() ?? 0.0,
      );
}

class EffortStat {
  const EffortStat({required this.name, required this.calls, required this.pct});

  final String name;
  final int calls;
  final double pct;

  Map<String, dynamic> toJson() => {'name': name, 'calls': calls, 'pct': pct};

  factory EffortStat.fromJson(Map<String, dynamic> m) => EffortStat(
        name: (m['name'] ?? '').toString(),
        calls: (m['calls'] as num?)?.toInt() ?? 0,
        pct: (m['pct'] as num?)?.toDouble() ?? 0.0,
      );
}

class ProjectStat {
  const ProjectStat({
    required this.name,
    required this.tokens,
    required this.chats,
  });

  final String name;
  final int tokens;
  final int chats;

  Map<String, dynamic> toJson() => {
        'name': name,
        'tokens': tokens,
        'chats': chats,
      };

  factory ProjectStat.fromJson(Map<String, dynamic> m) => ProjectStat(
        name: (m['name'] ?? '').toString(),
        tokens: (m['tokens'] as num?)?.toInt() ?? 0,
        chats: (m['chats'] as num?)?.toInt() ?? 0,
      );
}

class NameCount {
  const NameCount({required this.name, required this.count});

  final String name;
  final int count;

  Map<String, dynamic> toJson() => {'name': name, 'count': count};

  factory NameCount.fromJson(Map<String, dynamic> m) => NameCount(
        name: (m['name'] ?? '').toString(),
        count: (m['count'] as num?)?.toInt() ?? 0,
      );
}

class SkillsStat {
  const SkillsStat({
    this.explored = 0,
    this.used = 0,
    this.list = const [],
  });

  final int explored;
  final int used;
  final List<NameCount> list;

  Map<String, dynamic> toJson() => {
        'explored': explored,
        'used': used,
        'list': list.map((e) => e.toJson()).toList(),
      };

  factory SkillsStat.fromJson(Map<String, dynamic> m) => SkillsStat(
        explored: (m['explored'] as num?)?.toInt() ?? 0,
        used: (m['used'] as num?)?.toInt() ?? 0,
        list: _mapList(m['list'], NameCount.fromJson),
      );
}

class ChatSummary {
  const ChatSummary({
    required this.id,
    required this.source,
    required this.title,
    this.workspace = '',
    this.agentName = '',
    this.parentId = '',
    this.isSubagent = false,
    this.originMask = 1,
    this.accountKey = '',
    this.firstTs = 0,
    this.lastTs = 0,
    this.durationSec = 0,
    this.tokens = 0,
    this.tokensNoCache = 0,
    this.tokensTotal = 0,
    this.calls = 0,
    this.models = const [],
    this.costUsd = 0.0,
    this.children = const [],
  });

  final String id;
  final String source;
  final String title;
  final String workspace;
  final String agentName;
  final String parentId;
  final bool isSubagent;
  final int originMask;
  final String accountKey;
  final double firstTs;
  final double lastTs;
  final int durationSec;
  final int tokens;
  final int tokensNoCache;
  final int tokensTotal;
  final int calls;
  final List<String> models;
  final double costUsd;
  final List<String> children;

  bool get isIde => (originMask & 2) != 0;

  Map<String, dynamic> toJson() => {
        'id': id,
        'source': source,
        'title': title,
        'workspace': workspace,
        'agent_name': agentName,
        'parent_id': parentId,
        'is_subagent': isSubagent,
        'origin_mask': originMask,
        'account_key': accountKey,
        'first_ts': firstTs,
        'last_ts': lastTs,
        'duration_sec': durationSec,
        'tokens': tokens,
        'tokens_nocache': tokensNoCache,
        'tokens_total': tokensTotal,
        'calls': calls,
        'models': models,
        'cost_usd': costUsd,
        'children': children,
      };

  factory ChatSummary.fromJson(Map<String, dynamic> m) => ChatSummary(
        id: (m['id'] ?? '').toString(),
        source: (m['source'] ?? 'antigravity').toString(),
        title: (m['title'] ?? '').toString(),
        workspace: (m['workspace'] ?? '').toString(),
        agentName: (m['agent_name'] ?? '').toString(),
        parentId: (m['parent_id'] ?? '').toString(),
        isSubagent: m['is_subagent'] == true,
        originMask: (m['origin_mask'] as num?)?.toInt() ?? 1,
        accountKey: (m['account_key'] ?? '').toString(),
        firstTs: (m['first_ts'] as num?)?.toDouble() ?? 0,
        lastTs: (m['last_ts'] as num?)?.toDouble() ?? 0,
        durationSec: (m['duration_sec'] as num?)?.toInt() ?? 0,
        tokens: (m['tokens'] as num?)?.toInt() ?? 0,
        tokensNoCache: (m['tokens_nocache'] as num?)?.toInt() ?? 0,
        tokensTotal: (m['tokens_total'] as num?)?.toInt() ?? 0,
        calls: (m['calls'] as num?)?.toInt() ?? 0,
        models: ((m['models'] as List?) ?? const []).map((e) => e.toString()).toList(),
        costUsd: (m['cost_usd'] as num?)?.toDouble() ?? 0.0,
        children: ((m['children'] as List?) ?? const []).map((e) => e.toString()).toList(),
      );
}

class InsightsStat {
  const InsightsStat({
    this.mostUsedModelName = 'None',
    this.mostUsedModelPct = 0.0,
    this.mostUsedReasoningName = 'None',
    this.mostUsedReasoningPct = 0.0,
    this.cacheHitRate = 0.0,
    this.avgTokensPerChat = 0,
    this.subagentsSpawned = 0,
    this.busiestHour = 0,
    this.busiestWeekday = 'Monday',
    this.skillsExplored = 0,
    this.totalSkillsUsed = 0,
    this.biggestChatId,
    this.biggestChatSource = '',
    this.biggestChatTitle = '',
    this.biggestChatTokens = 0,
  });

  final String mostUsedModelName;
  final double mostUsedModelPct;
  final String mostUsedReasoningName;
  final double mostUsedReasoningPct;
  final double cacheHitRate;
  final int avgTokensPerChat;
  final int subagentsSpawned;
  final int busiestHour;
  final String busiestWeekday;
  final int skillsExplored;
  final int totalSkillsUsed;
  final String? biggestChatId;
  final String biggestChatSource;
  final String biggestChatTitle;
  final int biggestChatTokens;

  Map<String, dynamic> toJson() => {
        'most_used_model': {'name': mostUsedModelName, 'pct': mostUsedModelPct},
        'most_used_reasoning': {
          'name': mostUsedReasoningName,
          'pct': mostUsedReasoningPct,
        },
        'cache_hit_rate': cacheHitRate,
        'avg_tokens_per_chat': avgTokensPerChat,
        'subagents_spawned': subagentsSpawned,
        'busiest_hour': busiestHour,
        'busiest_weekday': busiestWeekday,
        'skills_explored': skillsExplored,
        'total_skills_used': totalSkillsUsed,
        'biggest_chat': {
          'id': biggestChatId,
          'source': biggestChatSource,
          'title': biggestChatTitle,
          'tokens': biggestChatTokens,
        },
      };

  factory InsightsStat.fromJson(Map<String, dynamic> m) {
    final mm = m['most_used_model'] is Map ? m['most_used_model'] as Map : const {};
    final mr = m['most_used_reasoning'] is Map ? m['most_used_reasoning'] as Map : const {};
    final bc = m['biggest_chat'] is Map ? m['biggest_chat'] as Map : const {};
    return InsightsStat(
      mostUsedModelName: (mm['name'] ?? 'None').toString(),
      mostUsedModelPct: (mm['pct'] as num?)?.toDouble() ?? 0.0,
      mostUsedReasoningName: (mr['name'] ?? 'None').toString(),
      mostUsedReasoningPct: (mr['pct'] as num?)?.toDouble() ?? 0.0,
      cacheHitRate: (m['cache_hit_rate'] as num?)?.toDouble() ?? 0.0,
      avgTokensPerChat: (m['avg_tokens_per_chat'] as num?)?.toInt() ?? 0,
      subagentsSpawned: (m['subagents_spawned'] as num?)?.toInt() ?? 0,
      busiestHour: (m['busiest_hour'] as num?)?.toInt() ?? 0,
      busiestWeekday: (m['busiest_weekday'] ?? 'Monday').toString(),
      skillsExplored: (m['skills_explored'] as num?)?.toInt() ?? 0,
      totalSkillsUsed: (m['total_skills_used'] as num?)?.toInt() ?? 0,
      biggestChatId: bc['id']?.toString(),
      biggestChatSource: (bc['source'] ?? '').toString(),
      biggestChatTitle: (bc['title'] ?? '').toString(),
      biggestChatTokens: (bc['tokens'] as num?)?.toInt() ?? 0,
    );
  }
}

class BadgeStat {
  const BadgeStat({
    required this.id,
    required this.title,
    required this.desc,
    required this.unlocked,
    required this.progress,
    required this.value,
    required this.target,
  });

  final String id;
  final String title;
  final String desc;
  final bool unlocked;
  final double progress;
  final num value;
  final num target;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'desc': desc,
        'unlocked': unlocked,
        'progress': progress,
        'value': value,
        'target': target,
      };

  factory BadgeStat.fromJson(Map<String, dynamic> m) => BadgeStat(
        id: (m['id'] ?? '').toString(),
        title: (m['title'] ?? '').toString(),
        desc: (m['desc'] ?? '').toString(),
        unlocked: m['unlocked'] == true,
        progress: (m['progress'] as num?)?.toDouble() ?? 0.0,
        value: (m['value'] as num?) ?? 0,
        target: (m['target'] as num?) ?? 1,
      );
}

class ChatDetail {
  const ChatDetail({
    required this.chat,
    required this.events,
    required this.models,
  });

  final ChatSummary chat;
  final List<ChatEventPoint> events;
  final List<ModelStat> models;
}

class ChatEventPoint {
  const ChatEventPoint({
    required this.ts,
    required this.tokens,
    required this.tokensNoCache,
    required this.model,
  });

  final double ts;
  final int tokens;
  final int tokensNoCache;
  final String model;
}

List<T> _mapList<T>(dynamic raw, T Function(Map<String, dynamic>) fromJson) {
  if (raw is! List) return const [];
  return raw
      .whereType<Map>()
      .map((e) => fromJson(Map<String, dynamic>.from(e)))
      .toList();
}
