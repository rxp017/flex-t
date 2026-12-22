import 'dart:math' as math;

import 'package:flex_core/flex_core.dart';

/// Synthetic, privacy-safe demo snapshot (`Alex Rivera` / `@alexcodes`, `STUDIO-PC`)
/// with 2,486,913,507 total tokens across Antigravity, Codex, and Claude Code.
/// Used for automated tests, golden verification, and demo/screenshot capture mode.
Snapshot buildDemoSnapshot() {
  final refDate = DateTime(2026, 12, 22, 20, 30);
  final nowTs = refDate.millisecondsSinceEpoch / 1000.0;

  const agTotal = 1604382915;
  const cxTotal = 731055240;
  const ccTotal = 151475352;
  const grandTotal = agTotal + cxTotal + ccTotal; // 2,486,913,507

  List<DailyPoint> buildDailySeries({
    required int targetTotal,
    required double noCacheRatio,
    required int peakTokens,
    required int todayTokens,
    required int seedOffset,
  }) {
    final start = DateTime(2026, 7, 6);
    final end = DateTime(2026, 12, 22);
    final rawDates = <String>[];
    final rawWeights = <double>[];

    var cur = start;
    var idx = 0;
    while (!cur.isAfter(end)) {
      final iso =
          '${cur.year}-${cur.month.toString().padLeft(2, '0')}-${cur.day.toString().padLeft(2, '0')}';
      final isRecent = cur.isAfter(DateTime(2026, 12, 13));
      final active = isRecent ||
          iso == '2026-11-12' ||
          ((idx + seedOffset) % 5 != 2);
      if (active) {
        rawDates.add(iso);
        if (iso == '2026-11-12' || iso == '2026-12-22') {
          rawWeights.add(0.0);
        } else {
          final wave = 0.45 + 0.55 * math.sin((idx + seedOffset) * 0.43).abs();
          final jitter = 0.65 + (((idx * 37 + seedOffset * 13) % 100) / 140.0);
          rawWeights.add(wave * jitter);
        }
      }
      cur = cur.add(const Duration(days: 1));
      idx++;
    }

    final remainingTarget = math.max(0, targetTotal - peakTokens - todayTokens);
    final sumW = rawWeights.fold<double>(0.0, (a, b) => a + b);
    final points = <DailyPoint>[];
    var assigned = 0;

    for (var i = 0; i < rawDates.length; i++) {
      final iso = rawDates[i];
      int tok;
      if (iso == '2026-11-12') {
        tok = peakTokens;
      } else if (iso == '2026-12-22') {
        tok = todayTokens;
      } else if (sumW > 0) {
        tok = (remainingTarget * (rawWeights[i] / sumW)).round();
      } else {
        tok = 0;
      }
      assigned += tok;
      final nc = (tok * noCacheRatio).round();
      final inp = (nc * 0.89).round();
      final out = nc - inp;
      final cr = tok - nc;
      points.add(
        DailyPoint(
          date: iso,
          tokens: tok,
          tokensNoCache: nc,
          input: inp,
          cacheRead: cr,
          output: out,
          calls: math.max(12, (tok / 165000).round()),
        ),
      );
    }

    // Absorb rounding remainder into a mid-series active day so sums match exactly
    final drift = targetTotal - assigned;
    if (drift != 0 && points.length > 10) {
      final p = points[10];
      final fixedTok = p.tokens + drift;
      final fixedNc = (fixedTok * noCacheRatio).round();
      final fixedInp = (fixedNc * 0.89).round();
      final fixedOut = fixedNc - fixedInp;
      points[10] = DailyPoint(
        date: p.date,
        tokens: fixedTok,
        tokensNoCache: fixedNc,
        input: fixedInp,
        cacheRead: fixedTok - fixedNc,
        output: fixedOut,
        calls: p.calls,
      );
    }
    return points;
  }

  final dailyAll = buildDailySeries(
    targetTotal: grandTotal,
    noCacheRatio: 0.092,
    peakTokens: 164820400,
    todayTokens: 31480000,
    seedOffset: 1,
  );
  final dailyAg = buildDailySeries(
    targetTotal: agTotal,
    noCacheRatio: 0.095,
    peakTokens: 112400200,
    todayTokens: 20120000,
    seedOffset: 2,
  );
  final dailyCx = buildDailySeries(
    targetTotal: cxTotal,
    noCacheRatio: 0.080,
    peakTokens: 48200100,
    todayTokens: 8640000,
    seedOffset: 3,
  );
  final dailyCc = buildDailySeries(
    targetTotal: ccTotal,
    noCacheRatio: 0.120,
    peakTokens: 14820100,
    todayTokens: 2720000,
    seedOffset: 4,
  );

  // 7x24 hour matrix peaking Wednesday 21:00
  final hourMatrix = List<List<int>>.generate(7, (w) {
    return List<int>.generate(24, (h) {
      if (h >= 3 && h <= 6) return 0;
      final eveningBoost = (h >= 19 && h <= 23) ? 4 : 1;
      final midDayBoost = (h >= 10 && h <= 16) ? 2 : 1;
      final wedBoost = (w == 2 && h == 21) ? 5 : 1;
      return ((w + 2) * (h + 4) * 320000 * eveningBoost * midDayBoost * wedBoost);
    });
  });

  final minuteBuckets = List<int>.generate(60, (i) {
    if (i < 14) return 0;
    if (i > 48) return 440000 + (i - 48) * 165000;
    return (math.sin(i * 0.36).abs() * 720000).round();
  });

  const agModels = [
    ModelStat(
      name: 'Gemini 2.5 Pro',
      tokens: 618420310,
      tokensNoCache: 58400000,
      calls: 3120,
      input: 52900000,
      cacheRead: 560020310,
      output: 5500000,
      costUsd: 283.80,
      pct: 24.9,
    ),
    ModelStat(
      name: 'Gemini 2.5 Flash',
      tokens: 492180405,
      tokensNoCache: 46800000,
      calls: 3460,
      input: 42300000,
      cacheRead: 445380405,
      output: 4500000,
      costUsd: 162.40,
      pct: 19.8,
    ),
    ModelStat(
      name: 'Claude Sonnet 4',
      tokens: 312640200,
      tokensNoCache: 30100000,
      calls: 1510,
      input: 27400000,
      cacheRead: 282540200,
      output: 2700000,
      costUsd: 171.50,
      pct: 12.6,
    ),
    ModelStat(
      name: 'Claude Opus 4',
      tokens: 181142000,
      tokensNoCache: 17116376,
      calls: 850,
      input: 15500000,
      cacheRead: 164025624,
      output: 1616376,
      costUsd: 96.50,
      pct: 7.3,
    ),
  ];

  const cxModels = [
    ModelStat(
      name: 'GPT-5 Codex',
      tokens: 412840120,
      tokensNoCache: 32400000,
      calls: 2540,
      input: 28900000,
      cacheRead: 380440120,
      output: 3500000,
      costUsd: 98.40,
      pct: 16.6,
    ),
    ModelStat(
      name: 'o3-pro',
      tokens: 214915120,
      tokensNoCache: 17884420,
      calls: 1420,
      input: 15800000,
      cacheRead: 197030700,
      output: 2084420,
      costUsd: 53.25,
      pct: 8.6,
    ),
    ModelStat(
      name: 'GPT-4.1 Mini',
      tokens: 103300000,
      tokensNoCache: 8200000,
      calls: 860,
      input: 7200000,
      cacheRead: 95100000,
      output: 1000000,
      costUsd: 21.20,
      pct: 4.2,
    ),
  ];

  const ccModels = [
    ModelStat(
      name: 'Claude Sonnet 4 (CLI)',
      tokens: 98420152,
      tokensNoCache: 11800000,
      calls: 790,
      input: 10000000,
      cacheRead: 81620152,
      cacheWrite: 5000000,
      output: 1800000,
      costUsd: 84.10,
      pct: 4.0,
    ),
    ModelStat(
      name: 'Claude Haiku 4',
      tokens: 53055200,
      tokensNoCache: 6377042,
      calls: 390,
      input: 5400000,
      cacheRead: 44278158,
      cacheWrite: 2400000,
      output: 977042,
      costUsd: 57.35,
      pct: 2.1,
    ),
  ];

  final allModels = <ModelStat>[...agModels, ...cxModels, ...ccModels]
    ..sort((a, b) => b.tokens.compareTo(a.tokens));

  const efforts = [
    EffortStat(name: 'High', calls: 9860, pct: 66.0),
    EffortStat(name: 'XHigh', calls: 2690, pct: 18.0),
    EffortStat(name: 'Medium', calls: 1790, pct: 12.0),
    EffortStat(name: 'Low', calls: 600, pct: 4.0),
  ];

  const projects = [
    ProjectStat(name: 'realtime-voice-agent', tokens: 564200000, chats: 24),
    ProjectStat(name: 'portfolio-redesign', tokens: 438900000, chats: 21),
    ProjectStat(name: 'checkout-flow', tokens: 382400000, chats: 19),
    ProjectStat(name: 'rust-cli-toolkit', tokens: 318600000, chats: 16),
    ProjectStat(name: 'data-pipeline', tokens: 264100000, chats: 15),
    ProjectStat(name: 'api-rate-limiter', tokens: 198500000, chats: 12),
    ProjectStat(name: 'mobile-onboarding', tokens: 174200000, chats: 11),
    ProjectStat(name: 'docs-search', tokens: 146013507, chats: 9),
  ];

  const tools = [
    NameCount(name: 'read_file', count: 2410),
    NameCount(name: 'run_command', count: 1384),
    NameCount(name: 'edit_file', count: 1120),
    NameCount(name: 'write_file', count: 842),
    NameCount(name: 'apply_patch', count: 615),
    NameCount(name: 'search_files', count: 488),
    NameCount(name: 'search_web', count: 214),
    NameCount(name: 'run_tests', count: 168),
  ];

  const skills = SkillsStat(
    explored: 19,
    used: 44,
    list: [
      NameCount(name: 'flutter-performance', count: 9),
      NameCount(name: 'rust-async', count: 7),
      NameCount(name: 'api-design', count: 6),
      NameCount(name: 'mobile-layout', count: 5),
      NameCount(name: 'sql-tuning', count: 4),
      NameCount(name: 'testing-patterns', count: 4),
    ],
  );

  final chats = [
    ChatSummary(
      id: 'demo-chat-01',
      source: 'antigravity',
      title: 'Realtime Voice Agent',
      workspace: 'realtime-voice-agent',
      originMask: 1,
      accountKey: 'antigravity:alex@example.com',
      firstTs: nowTs - 86400 * 2,
      lastTs: nowTs - 900,
      durationSec: 15480,
      tokens: 342180400,
      tokensNoCache: 32400000,
      tokensTotal: 342180400,
      calls: 1084,
      models: const ['Gemini 2.5 Pro', 'Claude Sonnet 4'],
      costUsd: 148.60,
    ),
    ChatSummary(
      id: 'demo-chat-02',
      source: 'codex',
      title: 'Rust CLI Refactor',
      workspace: 'rust-cli-toolkit',
      originMask: 1,
      accountKey: 'codex:demo-personal',
      firstTs: nowTs - 86400 * 3,
      lastTs: nowTs - 4200,
      durationSec: 9120,
      tokens: 218450200,
      tokensNoCache: 17900000,
      tokensTotal: 218450200,
      calls: 640,
      models: const ['GPT-5 Codex', 'o3-pro'],
      costUsd: 54.10,
    ),
    ChatSummary(
      id: 'demo-chat-03',
      source: 'antigravity',
      title: 'Portfolio Redesign',
      workspace: 'portfolio-redesign',
      originMask: 3,
      accountKey: 'antigravity:alex@example.com',
      firstTs: nowTs - 86400 * 6,
      lastTs: nowTs - 10800,
      durationSec: 11240,
      tokens: 186920500,
      tokensNoCache: 18400000,
      tokensTotal: 214920500,
      calls: 590,
      models: const ['Gemini 2.5 Pro', 'Gemini 2.5 Flash'],
      costUsd: 82.30,
      children: const ['demo-sub-01'],
    ),
    ChatSummary(
      id: 'demo-chat-04',
      source: 'claude_code',
      title: 'API Rate Limiter',
      workspace: 'api-rate-limiter',
      originMask: 1,
      accountKey: 'claude_code:alex@example.com',
      firstTs: nowTs - 86400 * 4,
      lastTs: nowTs - 18000,
      durationSec: 5820,
      tokens: 84210352,
      tokensNoCache: 10120000,
      tokensTotal: 84210352,
      calls: 412,
      models: const ['Claude Sonnet 4 (CLI)', 'Claude Haiku 4'],
      costUsd: 78.90,
    ),
    ChatSummary(
      id: 'demo-chat-05',
      source: 'codex',
      title: 'Checkout Flow Revamp',
      workspace: 'checkout-flow',
      originMask: 1,
      accountKey: 'codex:demo-work',
      firstTs: nowTs - 86400 * 8,
      lastTs: nowTs - 43200,
      durationSec: 7440,
      tokens: 148620400,
      tokensNoCache: 11800000,
      tokensTotal: 148620400,
      calls: 518,
      models: const ['GPT-5 Codex'],
      costUsd: 38.40,
    ),
    ChatSummary(
      id: 'demo-chat-06',
      source: 'antigravity',
      title: 'Data Pipeline Tests',
      workspace: 'data-pipeline',
      originMask: 1,
      accountKey: 'antigravity:alex@example.com',
      firstTs: nowTs - 86400 * 11,
      lastTs: nowTs - 92000,
      durationSec: 6360,
      tokens: 114320000,
      tokensNoCache: 10900000,
      tokensTotal: 114320000,
      calls: 376,
      models: const ['Gemini 2.5 Flash', 'Claude Opus 4'],
      costUsd: 49.20,
    ),
    ChatSummary(
      id: 'demo-chat-07',
      source: 'claude_code',
      title: 'Docs Search',
      workspace: 'docs-search',
      originMask: 1,
      accountKey: 'claude_code:alex@example.com',
      firstTs: nowTs - 86400 * 14,
      lastTs: nowTs - 140000,
      durationSec: 4200,
      tokens: 67265000,
      tokensNoCache: 8057042,
      tokensTotal: 67265000,
      calls: 320,
      models: const ['Claude Sonnet 4 (CLI)'],
      costUsd: 62.55,
    ),
    ChatSummary(
      id: 'demo-chat-08',
      source: 'codex',
      title: 'Mobile Onboarding',
      workspace: 'mobile-onboarding',
      originMask: 1,
      accountKey: 'codex:demo-personal',
      firstTs: nowTs - 86400 * 18,
      lastTs: nowTs - 260000,
      durationSec: 5100,
      tokens: 96410200,
      tokensNoCache: 7600000,
      tokensTotal: 96410200,
      calls: 298,
      models: const ['o3-pro', 'GPT-4.1 Mini'],
      costUsd: 24.75,
    ),
    ChatSummary(
      id: 'demo-chat-09',
      source: 'antigravity',
      title: 'Marketing Site Polish',
      workspace: 'portfolio-redesign',
      originMask: 1,
      accountKey: 'antigravity:alex@example.com',
      firstTs: nowTs - 86400 * 21,
      lastTs: nowTs - 380000,
      durationSec: 3960,
      tokens: 72140000,
      tokensNoCache: 6900000,
      tokensTotal: 72140000,
      calls: 242,
      models: const ['Gemini 2.5 Flash'],
      costUsd: 26.80,
    ),
    ChatSummary(
      id: 'demo-chat-10',
      source: 'codex',
      title: 'Game Jam Prototype',
      workspace: 'rust-cli-toolkit',
      originMask: 1,
      accountKey: 'codex:demo-legacy',
      firstTs: nowTs - 86400 * 28,
      lastTs: nowTs - 540000,
      durationSec: 8400,
      tokens: 68200040,
      tokensNoCache: 5400000,
      tokensTotal: 68200040,
      calls: 265,
      models: const ['GPT-5 Codex'],
      costUsd: 18.20,
    ),
    ChatSummary(
      id: 'demo-sub-01',
      source: 'antigravity',
      title: 'research subagent',
      workspace: 'portfolio-redesign',
      agentName: 'research',
      parentId: 'demo-chat-03',
      isSubagent: true,
      originMask: 1,
      accountKey: 'antigravity:alex@example.com',
      firstTs: nowTs - 86400 * 6,
      lastTs: nowTs - 11000,
      durationSec: 1620,
      tokens: 28000000,
      tokensNoCache: 2900000,
      tokensTotal: 28000000,
      calls: 112,
      models: const ['Gemini 2.5 Flash'],
      costUsd: 10.40,
    ),
  ];

  const badges = [
    BadgeStat(id: 'm1', title: '1M Starter', desc: 'Reach 1M lifetime tokens', unlocked: true, progress: 1, value: grandTotal, target: 1000000),
    BadgeStat(id: 'm10', title: '10M Builder', desc: 'Reach 10M lifetime tokens', unlocked: true, progress: 1, value: grandTotal, target: 10000000),
    BadgeStat(id: 'm100', title: '100M Club', desc: 'Reach 100M lifetime tokens', unlocked: true, progress: 1, value: grandTotal, target: 100000000),
    BadgeStat(id: 'b1', title: '1B Club', desc: 'Cross 1 billion lifetime tokens', unlocked: true, progress: 1, value: grandTotal, target: 1000000000),
    BadgeStat(id: 'streak3', title: '3-Day Streak', desc: 'Active 3 consecutive days', unlocked: true, progress: 1, value: 14, target: 3),
    BadgeStat(id: 'streak7', title: 'Week Warrior', desc: 'Active 7 consecutive days', unlocked: true, progress: 1, value: 14, target: 7),
    BadgeStat(id: 'streak30', title: 'Unstoppable', desc: 'Active 30 consecutive days', unlocked: false, progress: 0.47, value: 14, target: 30),
    BadgeStat(id: 'marathon', title: 'Marathon Session', desc: 'Single task lasting 2+ hours', unlocked: true, progress: 1, value: 15480, target: 7200),
    BadgeStat(id: 'ultra', title: 'Ultra Marathon', desc: 'Single task lasting 5+ hours', unlocked: false, progress: 0.86, value: 15480, target: 18000),
    BadgeStat(id: 'nightowl', title: 'Night Owl', desc: '1M+ tokens between 00:00 and 04:59', unlocked: true, progress: 1, value: 112000000, target: 1000000),
    BadgeStat(id: 'earlybird', title: 'Early Bird', desc: '1M+ tokens between 05:00 and 07:59', unlocked: true, progress: 1, value: 58000000, target: 1000000),
    BadgeStat(id: 'commander', title: 'Agent Commander', desc: 'Run 10+ subagent sessions', unlocked: true, progress: 1, value: 18, target: 10),
    BadgeStat(id: 'polyglot', title: 'Model Polyglot', desc: 'Use 3+ distinct AI models', unlocked: true, progress: 1, value: 9, target: 3),
    BadgeStat(id: 'multitool', title: 'Multi-Tool Builder', desc: 'Track tokens across 2+ AI tools', unlocked: true, progress: 1, value: 3, target: 2),
    BadgeStat(id: 'bigday', title: '50M Day', desc: 'Burn 50M+ tokens in a single day', unlocked: true, progress: 1, value: 164820400, target: 50000000),
    BadgeStat(id: 'cachemaster', title: 'Cache Master', desc: 'Reach 80%+ cache hit rate', unlocked: true, progress: 1, value: 0.914, target: 0.8),
  ];

  final codexLimitsMap = <String, dynamic>{
    'ts': nowTs - 180,
    'limits': {
      'plan_type': 'plus',
      'primary': {
        'used_percent': 42.0,
        'window_minutes': 300,
        'resets_at': (nowTs + 8040).round(), // 2h 14m from refDate
      },
      'secondary': {
        'used_percent': 68.0,
        'window_minutes': 10080,
        'resets_at': (nowTs + 241200).round(), // 2d 19h
      },
    },
  };

  final allView = StatsView(
    generatedAt: nowTs,
    tier: 'Supernova',
    sources: const [
      SourceStat(
        id: 'antigravity',
        name: 'Antigravity',
        color: '#0A84FF',
        tokens: agTotal,
        tokensNoCache: 152416376,
        calls: 8940,
        chats: 64,
      ),
      SourceStat(
        id: 'codex',
        name: 'Codex',
        color: '#30D158',
        tokens: cxTotal,
        tokensNoCache: 58484420,
        calls: 4820,
        chats: 78,
      ),
      SourceStat(
        id: 'claude_code',
        name: 'Claude Code',
        color: '#FF9F0A',
        tokens: ccTotal,
        tokensNoCache: 18177042,
        calls: 1180,
        chats: 24,
      ),
    ],
    totals: const TotalsStat(
      tokens: grandTotal,
      tokensNoCache: 229077838,
      input: 205400000,
      cacheRead: 2250435669,
      cacheWrite: 7400000,
      output: 23677838,
      thinking: 12410000,
      calls: 14940,
      chats: 166,
      subagentChats: 18,
      costUsd: 1028.50,
    ),
    headline: const HeadlineStat(
      peakDay: PeakDayStat(
        date: '2026-11-12',
        tokens: 164820400,
        tokensNoCache: 15840000,
      ),
      longestSessionSec: 15480,
      longestSessionChat: 'Realtime Voice Agent',
      longestStreak: 14,
      currentStreak: 9,
      firstDay: '2026-07-06',
      activeDays: 138,
    ),
    daily: dailyAll,
    hourMatrix: hourMatrix,
    live: LiveStat(
      active: true,
      lastEventTs: nowTs - 8,
      activeSource: 'antigravity',
      activeChatId: 'demo-chat-01',
      activeChatTitle: 'Realtime Voice Agent',
      activeModel: 'Gemini 2.5 Pro',
      todayTokens: 31480000,
      todayTokensNoCache: 2940000,
      tokensLast60s: 618000,
      tokensLast5m: 3290000,
      tokensPerMin: 658000,
      minuteBuckets: minuteBuckets,
    ),
    models: allModels,
    efforts: efforts,
    projects: projects,
    tools: tools,
    skills: skills,
    chats: chats,
    insights: const InsightsStat(
      mostUsedModelName: 'Gemini 2.5 Pro',
      mostUsedModelPct: 24.9,
      mostUsedReasoningName: 'High',
      mostUsedReasoningPct: 66.0,
      cacheHitRate: 0.914,
      avgTokensPerChat: 14981406,
      subagentsSpawned: 18,
      busiestHour: 21,
      busiestWeekday: 'Wednesday',
      skillsExplored: 19,
      totalSkillsUsed: 44,
      biggestChatId: 'demo-chat-01',
      biggestChatSource: 'antigravity',
      biggestChatTitle: 'Realtime Voice Agent',
      biggestChatTokens: 342180400,
    ),
    badges: badges,
    codexLimits: codexLimitsMap,
  );

  final agView = StatsView(
    generatedAt: nowTs,
    tier: 'Supernova',
    sources: const [
      SourceStat(
        id: 'antigravity',
        name: 'Antigravity',
        color: '#0A84FF',
        tokens: agTotal,
        tokensNoCache: 152416376,
        calls: 8940,
        chats: 64,
      ),
    ],
    totals: const TotalsStat(
      tokens: agTotal,
      tokensNoCache: 152416376,
      input: 138100000,
      cacheRead: 1451966539,
      cacheWrite: 0,
      output: 14316376,
      thinking: 7850000,
      calls: 8940,
      chats: 64,
      subagentChats: 18,
      costUsd: 714.20,
    ),
    headline: const HeadlineStat(
      peakDay: PeakDayStat(
        date: '2026-11-12',
        tokens: 112400200,
        tokensNoCache: 10680000,
      ),
      longestSessionSec: 15480,
      longestSessionChat: 'Realtime Voice Agent',
      longestStreak: 14,
      currentStreak: 9,
      firstDay: '2026-07-06',
      activeDays: 120,
    ),
    daily: dailyAg,
    hourMatrix: hourMatrix,
    live: allView.live,
    models: agModels,
    efforts: efforts,
    projects: projects.take(5).toList(),
    tools: tools,
    skills: skills,
    chats: chats.where((c) => c.source == 'antigravity').toList(),
    insights: allView.insights,
    badges: badges,
  );

  final cxView = StatsView(
    generatedAt: nowTs,
    tier: 'Nova',
    sources: const [
      SourceStat(
        id: 'codex',
        name: 'Codex',
        color: '#30D158',
        tokens: cxTotal,
        tokensNoCache: 58484420,
        calls: 4820,
        chats: 78,
      ),
    ],
    totals: const TotalsStat(
      tokens: cxTotal,
      tokensNoCache: 58484420,
      input: 51900000,
      cacheRead: 672570820,
      cacheWrite: 0,
      output: 6584420,
      thinking: 2940000,
      calls: 4820,
      chats: 78,
      subagentChats: 0,
      costUsd: 172.85,
    ),
    headline: const HeadlineStat(
      peakDay: PeakDayStat(
        date: '2026-11-12',
        tokens: 48200100,
        tokensNoCache: 3856000,
      ),
      longestSessionSec: 9120,
      longestSessionChat: 'Rust CLI Refactor',
      longestStreak: 11,
      currentStreak: 6,
      firstDay: '2026-07-12',
      activeDays: 104,
    ),
    daily: dailyCx,
    hourMatrix: hourMatrix,
    live: LiveStat(
      active: false,
      lastEventTs: nowTs - 4200,
      activeSource: 'codex',
      activeChatId: 'demo-chat-02',
      activeChatTitle: 'Rust CLI Refactor',
      activeModel: 'GPT-5 Codex',
      todayTokens: 8640000,
      todayTokensNoCache: 691200,
      tokensLast60s: 0,
      tokensLast5m: 0,
      tokensPerMin: 0,
      minuteBuckets: List<int>.filled(60, 0),
    ),
    models: cxModels,
    efforts: efforts,
    projects: projects.skip(2).take(4).toList(),
    tools: tools.take(5).toList(),
    skills: skills,
    chats: chats.where((c) => c.source == 'codex').toList(),
    insights: const InsightsStat(
      mostUsedModelName: 'GPT-5 Codex',
      mostUsedModelPct: 56.5,
      mostUsedReasoningName: 'High',
      mostUsedReasoningPct: 70.0,
      cacheHitRate: 0.928,
      avgTokensPerChat: 9372503,
      subagentsSpawned: 0,
      busiestHour: 21,
      busiestWeekday: 'Wednesday',
      skillsExplored: 10,
      totalSkillsUsed: 18,
      biggestChatId: 'demo-chat-02',
      biggestChatSource: 'codex',
      biggestChatTitle: 'Rust CLI Refactor',
      biggestChatTokens: 218450200,
    ),
    badges: badges,
    codexLimits: codexLimitsMap,
  );

  final ccView = StatsView(
    generatedAt: nowTs,
    tier: 'Star',
    sources: const [
      SourceStat(
        id: 'claude_code',
        name: 'Claude Code',
        color: '#FF9F0A',
        tokens: ccTotal,
        tokensNoCache: 18177042,
        calls: 1180,
        chats: 24,
      ),
    ],
    totals: const TotalsStat(
      tokens: ccTotal,
      tokensNoCache: 18177042,
      input: 15400000,
      cacheRead: 125898310,
      cacheWrite: 7400000,
      output: 2777042,
      thinking: 1620000,
      calls: 1180,
      chats: 24,
      subagentChats: 0,
      costUsd: 141.45,
    ),
    headline: const HeadlineStat(
      peakDay: PeakDayStat(
        date: '2026-11-12',
        tokens: 14820100,
        tokensNoCache: 1778400,
      ),
      longestSessionSec: 5820,
      longestSessionChat: 'API Rate Limiter',
      longestStreak: 7,
      currentStreak: 4,
      firstDay: '2026-08-03',
      activeDays: 68,
    ),
    daily: dailyCc,
    hourMatrix: hourMatrix,
    live: LiveStat(
      active: false,
      lastEventTs: nowTs - 18000,
      activeSource: 'claude_code',
      activeChatId: 'demo-chat-04',
      activeChatTitle: 'API Rate Limiter',
      activeModel: 'Claude Sonnet 4 (CLI)',
      todayTokens: 2720000,
      todayTokensNoCache: 326400,
      tokensLast60s: 0,
      tokensLast5m: 0,
      tokensPerMin: 0,
      minuteBuckets: List<int>.filled(60, 0),
    ),
    models: ccModels,
    efforts: efforts,
    projects: projects.skip(4).toList(),
    tools: tools.take(4).toList(),
    skills: skills,
    chats: chats.where((c) => c.source == 'claude_code').toList(),
    insights: const InsightsStat(
      mostUsedModelName: 'Claude Sonnet 4 (CLI)',
      mostUsedModelPct: 65.0,
      mostUsedReasoningName: 'High',
      mostUsedReasoningPct: 62.0,
      cacheHitRate: 0.847,
      avgTokensPerChat: 6311473,
      subagentsSpawned: 0,
      busiestHour: 20,
      busiestWeekday: 'Thursday',
      skillsExplored: 8,
      totalSkillsUsed: 14,
      biggestChatId: 'demo-chat-04',
      biggestChatSource: 'claude_code',
      biggestChatTitle: 'API Rate Limiter',
      biggestChatTokens: 84210352,
    ),
    badges: badges,
  );

  return Snapshot(
    version: 42,
    generatedAt: nowTs,
    pcName: 'STUDIO-PC',
    profile: const ProfileConfig(
      name: 'Alex Rivera',
      handle: 'alexcodes',
      avatarColor: '#0A84FF',
    ),
    accounts: const [
      AccountInfo(
        source: 'antigravity',
        accountKey: 'antigravity:alex@example.com',
        label: 'alex@example.com',
        email: 'alex@example.com',
        status: AccountStatus.included,
        chatCount: 64,
        tokens: agTotal,
      ),
      AccountInfo(
        source: 'codex',
        accountKey: 'codex:demo-personal',
        label: 'Personal',
        email: 'alex@example.com',
        status: AccountStatus.included,
        chatCount: 36,
        tokens: 384210120,
      ),
      AccountInfo(
        source: 'codex',
        accountKey: 'codex:demo-work',
        label: 'Work',
        email: 'alex@studio.example',
        status: AccountStatus.included,
        chatCount: 24,
        tokens: 218645080,
      ),
      AccountInfo(
        source: 'codex',
        accountKey: 'codex:demo-legacy',
        label: 'Older sessions',
        status: AccountStatus.included,
        chatCount: 18,
        tokens: 128200040,
      ),
      AccountInfo(
        source: 'claude_code',
        accountKey: 'claude_code:alex@example.com',
        label: 'alex@example.com',
        email: 'alex@example.com',
        status: AccountStatus.included,
        chatCount: 24,
        tokens: ccTotal,
      ),
    ],
    views: {
      'all': allView,
      'antigravity': agView,
      'codex': cxView,
      'claude_code': ccView,
    },
  );
}
