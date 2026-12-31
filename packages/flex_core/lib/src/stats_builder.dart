import 'dart:convert';
import 'dart:math' as math;

import 'index_db.dart';
import 'models.dart';
import 'snapshot.dart';

const _sourceMeta = <String, (String, String)>{
  'antigravity': ('Antigravity', '#4F8BFF'),
  'codex': ('Codex', '#10B981'),
  'claude_code': ('Claude Code', '#F97316'),
  'chatgpt_web': ('ChatGPT Web', '#10A37F'),
  'claude_web': ('Claude Web', '#FF6B4A'),
  'gemini_web': ('Gemini Web', '#8E75FF'),
};

const _weekdayNames = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

/// Aggregates Flex T. statistics purely via SQL queries (never loads all events into memory).
class StatsBuilder {
  StatsBuilder(this.indexDb);

  final FlexIndexDb indexDb;

  StatsView buildView({
    required FlexSettings settings,
    String? sourceFilter,
    double? now,
  }) {
    final nowTs = now ?? (DateTime.now().millisecondsSinceEpoch / 1000.0);
    final nowDt = DateTime.fromMillisecondsSinceEpoch((nowTs * 1000).round());
    final todayDate = DateTime(nowDt.year, nowDt.month, nowDt.day);
    final todayStr = _isoDate(todayDate);
    final curMin = nowTs ~/ 60;

    final allowedSources = sourceFilter != null
        ? [sourceFilter]
        : settings.enabledSources.toList()..sort();
    if (allowedSources.isEmpty) {
      return StatsView.empty(nowTs);
    }

    final filter = _SqlFilter.build(
      sources: allowedSources,
      includeIde: settings.includeAntigravityIde,
    );

    final db = indexDb.db;

    // 1. Model aggregates (also yields totals + exact API pricing cost)
    final modelRows = db.select(
      '''
      SELECT e.model,
             SUM(e.input) AS inp,
             SUM(e.cache_read) AS cr,
             SUM(e.cache_write) AS cw,
             SUM(e.output) AS outp,
             SUM(e.thinking) AS thk,
             COUNT(*) AS calls
      FROM events e
      ${filter.joins}
      WHERE ${filter.where}
      GROUP BY e.model
      ORDER BY (SUM(e.input) + SUM(e.cache_read) + SUM(e.cache_write) + SUM(e.output)) DESC
      ''',
      filter.params,
    );

    var totIn = 0;
    var totCr = 0;
    var totCw = 0;
    var totOut = 0;
    var totThk = 0;
    var totCalls = 0;
    var totCost = 0.0;

    final rawModels = <({
      String name,
      int inp,
      int cr,
      int cw,
      int out,
      int calls,
      int tok,
      int tokNc,
      double cost,
    })>[];

    for (final r in modelRows) {
      final name = (r['model'] as String?) ?? 'Other / system';
      final inp = (r['inp'] as num?)?.toInt() ?? 0;
      final cr = (r['cr'] as num?)?.toInt() ?? 0;
      final cw = (r['cw'] as num?)?.toInt() ?? 0;
      final out = (r['outp'] as num?)?.toInt() ?? 0;
      final thk = (r['thk'] as num?)?.toInt() ?? 0;
      final calls = (r['calls'] as num?)?.toInt() ?? 0;
      final tok = inp + cr + cw + out;
      final tokNc = inp + out;
      final cost = PricingRule.costUsd(
        model: name,
        input: inp,
        cacheRead: cr,
        cacheWrite: cw,
        output: out,
        rules: settings.pricingRules,
        defaultRule: settings.defaultPricing,
      );

      totIn += inp;
      totCr += cr;
      totCw += cw;
      totOut += out;
      totThk += thk;
      totCalls += calls;
      totCost += cost;

      rawModels.add((
        name: name,
        inp: inp,
        cr: cr,
        cw: cw,
        out: out,
        calls: calls,
        tok: tok,
        tokNc: tokNc,
        cost: cost,
      ));
    }

    final totTokens = totIn + totCr + totCw + totOut;
    final totNoCache = totIn + totOut;

    final modelsList = rawModels
        .map(
          (m) => ModelStat(
            name: m.name,
            tokens: m.tok,
            tokensNoCache: m.tokNc,
            calls: m.calls,
            input: m.inp,
            cacheRead: m.cr,
            cacheWrite: m.cw,
            output: m.out,
            costUsd: roundTo(m.cost, 4),
            pct: totTokens > 0 ? roundTo(100.0 * m.tok / totTokens, 1) : 0.0,
          ),
        )
        .toList();

    // 2. Per-source breakdown
    final srcRows = db.select(
      '''
      SELECT e.source,
             SUM(e.input + e.cache_read + e.cache_write + e.output) AS tok,
             SUM(e.input + e.output) AS tok_nc,
             COUNT(*) AS calls,
             COUNT(DISTINCT e.conv) AS chats
      FROM events e
      ${filter.joins}
      WHERE ${filter.where}
      GROUP BY e.source
      ORDER BY tok DESC
      ''',
      filter.params,
    );

    final sourcesList = <SourceStat>[];
    for (final r in srcRows) {
      final sid = r['source'] as String;
      final meta = _sourceMeta[sid] ?? (sid, '#4F8BFF');
      sourcesList.add(
        SourceStat(
          id: sid,
          name: meta.$1,
          color: meta.$2,
          tokens: (r['tok'] as num?)?.toInt() ?? 0,
          tokensNoCache: (r['tok_nc'] as num?)?.toInt() ?? 0,
          calls: (r['calls'] as num?)?.toInt() ?? 0,
          chats: (r['chats'] as num?)?.toInt() ?? 0,
        ),
      );
    }

    // 3. Daily breakdown in local time
    final dailyRows = db.select(
      '''
      SELECT date(e.ts, 'unixepoch', 'localtime') AS d,
             SUM(e.input) AS inp,
             SUM(e.cache_read) AS cr,
             SUM(e.cache_write) AS cw,
             SUM(e.output) AS outp,
             COUNT(*) AS calls
      FROM events e
      ${filter.joins}
      WHERE ${filter.where} AND e.ts > 0
      GROUP BY d
      HAVING (SUM(e.input) + SUM(e.cache_read) + SUM(e.cache_write) + SUM(e.output)) > 0
      ORDER BY d ASC
      ''',
      filter.params,
    );

    final dailyList = <DailyPoint>[];
    var todayTokens = 0;
    var todayTokensNc = 0;
    for (final r in dailyRows) {
      final dStr = r['d'] as String?;
      if (dStr == null || dStr.isEmpty) continue;
      final inp = (r['inp'] as num?)?.toInt() ?? 0;
      final cr = (r['cr'] as num?)?.toInt() ?? 0;
      final cw = (r['cw'] as num?)?.toInt() ?? 0;
      final out = (r['outp'] as num?)?.toInt() ?? 0;
      final calls = (r['calls'] as num?)?.toInt() ?? 0;
      final tok = inp + cr + cw + out;
      final tokNc = inp + out;
      if (dStr == todayStr) {
        todayTokens = tok;
        todayTokensNc = tokNc;
      }
      dailyList.add(
        DailyPoint(
          date: dStr,
          tokens: tok,
          tokensNoCache: tokNc,
          input: inp,
          cacheRead: cr,
          cacheWrite: cw,
          output: out,
          calls: calls,
        ),
      );
    }

    PeakDayStat peakDay = const PeakDayStat();
    String? firstDay;
    if (dailyList.isNotEmpty) {
      firstDay = dailyList.first.date;
      var best = dailyList.first;
      for (final d in dailyList) {
        if (d.tokens > best.tokens) best = d;
      }
      peakDay = PeakDayStat(
        date: best.date,
        tokens: best.tokens,
        tokensNoCache: best.tokensNoCache,
      );
    }

    // Streaks
    final activeDateSet = <DateTime>{};
    final activeDates = <DateTime>[];
    for (final d in dailyList) {
      final parsed = _parseIsoDate(d.date);
      if (parsed != null) {
        activeDateSet.add(parsed);
        activeDates.add(parsed);
      }
    }
    var longestStreak = 0;
    var run = 0;
    DateTime? prevD;
    for (final d in activeDates) {
      if (prevD != null && d.difference(prevD).inDays == 1) {
        run++;
      } else {
        run = 1;
      }
      if (run > longestStreak) longestStreak = run;
      prevD = d;
    }

    var currentStreak = 0;
    var checkD = activeDateSet.contains(todayDate)
        ? todayDate
        : todayDate.subtract(const Duration(days: 1));
    while (activeDateSet.contains(checkD)) {
      currentStreak++;
      checkD = checkD.subtract(const Duration(days: 1));
    }

    // 4. Hour x Weekday matrix (7x24, row 0 = Monday)
    final hourMatrix = List.generate(7, (_) => List.filled(24, 0));
    final hmRows = db.select(
      '''
      SELECT CAST(strftime('%w', e.ts, 'unixepoch', 'localtime') AS INTEGER) AS wd,
             CAST(strftime('%H', e.ts, 'unixepoch', 'localtime') AS INTEGER) AS hr,
             SUM(e.input + e.cache_read + e.cache_write + e.output) AS tok
      FROM events e
      ${filter.joins}
      WHERE ${filter.where} AND e.ts > 0
      GROUP BY wd, hr
      ''',
      filter.params,
    );
    var nightOwlTokens = 0;
    var earlyBirdTokens = 0;
    for (final r in hmRows) {
      final sqlWd = (r['wd'] as num?)?.toInt() ?? 0; // 0=Sun..6=Sat
      final wd = (sqlWd + 6) % 7; // 0=Mon..6=Sun
      final hr = ((r['hr'] as num?)?.toInt() ?? 0).clamp(0, 23);
      final tok = (r['tok'] as num?)?.toInt() ?? 0;
      hourMatrix[wd][hr] += tok;
      if (hr >= 0 && hr <= 4) nightOwlTokens += tok;
      if (hr >= 5 && hr <= 7) earlyBirdTokens += tok;
    }

    final hourTotals = List<int>.generate(
      24,
      (h) => List<int>.generate(7, (w) => hourMatrix[w][h]).fold(0, (a, b) => a + b),
    );
    final weekdayTotals =
        List<int>.generate(7, (w) => hourMatrix[w].fold(0, (a, b) => a + b));
    var busiestHour = 0;
    var bestHrVal = 0;
    for (var h = 0; h < 24; h++) {
      if (hourTotals[h] > bestHrVal) {
        bestHrVal = hourTotals[h];
        busiestHour = h;
      }
    }
    var busiestWd = 0;
    var bestWdVal = 0;
    for (var w = 0; w < 7; w++) {
      if (weekdayTotals[w] > bestWdVal) {
        bestWdVal = weekdayTotals[w];
        busiestWd = w;
      }
    }

    // 5. Reasoning effort distribution
    final effRows = db.select(
      '''
      SELECT e.effort, COUNT(*) AS calls
      FROM events e
      ${filter.joins}
      WHERE ${filter.where} AND e.effort IS NOT NULL AND e.effort != ''
      GROUP BY e.effort
      ORDER BY calls DESC
      ''',
      filter.params,
    );
    final totEffCalls = effRows.fold<int>(
      0,
      (acc, r) => acc + ((r['calls'] as num?)?.toInt() ?? 0),
    );
    final effortsList = effRows.map((r) {
      final cnt = (r['calls'] as num?)?.toInt() ?? 0;
      return EffortStat(
        name: r['effort'] as String,
        calls: cnt,
        pct: totEffCalls > 0 ? roundTo(100.0 * cnt / totEffCalls, 1) : 0.0,
      );
    }).toList();

    // 6. Sessions ("Longest task") & per-conv active durations via conv_sessions
    final sessFilter = _ConvFilter.build(
      sources: allowedSources,
      includeIde: settings.includeAntigravityIde,
    );
    final sessRows = db.select(
      '''
      SELECT cs.source, cs.conv, COALESCE(c.title, cs.conv) AS title,
             SUM(MAX(0, cs.end_ts - cs.start_ts)) AS total_dur,
             MAX(MAX(0, cs.end_ts - cs.start_ts)) AS max_dur
      FROM conv_sessions cs
      LEFT JOIN convs c ON c.source = cs.source AND c.conv = cs.conv
      LEFT JOIN accounts a ON a.source = c.source AND a.account_key = c.account_key
      WHERE ${sessFilter.where.replaceAll('c.', 'c.').replaceAll('e.source', 'cs.source')}
      GROUP BY cs.source, cs.conv
      ''',
      sessFilter.params,
    );

    final convDurMap = <(String, String), int>{};
    var longestSessionSec = 0;
    var longestSessionChat = '';
    for (final r in sessRows) {
      final src = r['source'] as String;
      final cid = r['conv'] as String;
      final totalDur = ((r['total_dur'] as num?)?.toDouble() ?? 0.0).round();
      final maxDur = ((r['max_dur'] as num?)?.toDouble() ?? 0.0).round();
      convDurMap[(src, cid)] = totalDur;
      if (maxDur > longestSessionSec) {
        longestSessionSec = maxDur;
        longestSessionChat = (r['title'] as String?) ?? cid;
      }
    }

    // 7. Live stats (latest event, last 60s, last 5m, 60-minute buckets)
    final latestRows = db.select(
      '''
      SELECT e.source, e.conv, e.ts, e.model, COALESCE(c.title, e.conv) AS title
      FROM events e
      ${filter.joins}
      WHERE ${filter.where} AND e.ts > 0
      ORDER BY e.ts DESC
      LIMIT 1
      ''',
      filter.params,
    );
    double? lastEvTs;
    var activeSource = '';
    String? activeChatId;
    var activeChatTitle = '';
    var activeModel = '';
    if (latestRows.isNotEmpty) {
      final lr = latestRows.first;
      lastEvTs = (lr['ts'] as num?)?.toDouble();
      activeSource = (lr['source'] as String?) ?? '';
      activeChatId = lr['conv'] as String?;
      activeChatTitle = (lr['title'] as String?) ?? '';
      activeModel = (lr['model'] as String?) ?? '';
    }
    final isActive = lastEvTs != null && (nowTs - lastEvTs) < 180.0;

    final windowRows = db.select(
      '''
      SELECT
        COALESCE(SUM(CASE WHEN e.ts >= ? THEN e.input + e.cache_read + e.cache_write + e.output ELSE 0 END), 0) AS last60,
        COALESCE(SUM(e.input + e.cache_read + e.cache_write + e.output), 0) AS last5m
      FROM events e
      ${filter.joins}
      WHERE ${filter.where} AND e.ts >= ? AND e.ts <= ?
      ''',
      [nowTs - 60.0, ...filter.params, nowTs - 300.0, nowTs + 5.0],
    );
    final tokensLast60s =
        windowRows.isNotEmpty ? ((windowRows.first['last60'] as num?)?.toInt() ?? 0) : 0;
    final tokensLast5m =
        windowRows.isNotEmpty ? ((windowRows.first['last5m'] as num?)?.toInt() ?? 0) : 0;

    final minuteBuckets = List<int>.filled(60, 0);
    final minStartSec = (curMin - 59) * 60.0;
    final bucketRows = db.select(
      '''
      SELECT CAST(e.ts / 60 AS INTEGER) AS m,
             SUM(e.input + e.cache_read + e.cache_write + e.output) AS tok
      FROM events e
      ${filter.joins}
      WHERE ${filter.where} AND e.ts >= ? AND e.ts <= ?
      GROUP BY m
      ''',
      [...filter.params, minStartSec, nowTs + 60.0],
    );
    for (final r in bucketRows) {
      final m = (r['m'] as num?)?.toInt() ?? 0;
      final idx = m - (curMin - 59);
      if (idx >= 0 && idx < 60) {
        minuteBuckets[idx] += (r['tok'] as num?)?.toInt() ?? 0;
      }
    }

    final liveStat = LiveStat(
      active: isActive,
      lastEventTs: lastEvTs,
      activeSource: activeSource,
      activeChatId: activeChatId,
      activeChatTitle: activeChatTitle,
      activeModel: activeModel,
      todayTokens: todayTokens,
      todayTokensNoCache: todayTokensNc,
      tokensLast60s: tokensLast60s,
      tokensLast5m: tokensLast5m,
      tokensPerMin: roundTo(tokensLast5m / 5.0, 1),
      minuteBuckets: minuteBuckets,
    );

    // 8. Conversation aggregates (all convs with events, then roll up children & cap snapshot list to 200 recent + top 50 by tokens)
    final convAggRows = db.select(
      '''
      SELECT e.source, e.conv,
             SUM(e.input + e.cache_read + e.cache_write + e.output) AS tok,
             SUM(e.input + e.output) AS tok_nc,
             COUNT(*) AS calls,
             MIN(e.ts) AS first_ts,
             MAX(e.ts) AS last_ts,
             COALESCE(c.title, e.conv) AS title,
             COALESCE(c.workspace, '') AS workspace,
             COALESCE(c.parent_id, '') AS parent_id,
             COALESCE(c.agent_name, '') AS agent_name,
             COALESCE(c.origin_mask, 1) AS origin_mask,
             COALESCE(c.account_key, e.account_key) AS account_key
      FROM events e
      ${filter.joins}
      WHERE ${filter.where}
      GROUP BY e.source, e.conv
      ''',
      filter.params,
    );

    // Per-conv model cost & top models (compact GROUP BY source, conv, model)
    final convModelRows = db.select(
      '''
      SELECT e.source, e.conv, e.model,
             SUM(e.input) AS inp, SUM(e.cache_read) AS cr,
             SUM(e.cache_write) AS cw, SUM(e.output) AS outp
      FROM events e
      ${filter.joins}
      WHERE ${filter.where}
      GROUP BY e.source, e.conv, e.model
      ORDER BY (SUM(e.input) + SUM(e.cache_read) + SUM(e.cache_write) + SUM(e.output)) DESC
      ''',
      filter.params,
    );

    final convModels = <(String, String), List<String>>{};
    final convCosts = <(String, String), double>{};
    for (final r in convModelRows) {
      final key = (r['source'] as String, r['conv'] as String);
      final model = r['model'] as String;
      (convModels[key] ??= []).add(model);
      final cost = PricingRule.costUsd(
        model: model,
        input: (r['inp'] as num?)?.toInt() ?? 0,
        cacheRead: (r['cr'] as num?)?.toInt() ?? 0,
        cacheWrite: (r['cw'] as num?)?.toInt() ?? 0,
        output: (r['outp'] as num?)?.toInt() ?? 0,
        rules: settings.pricingRules,
        defaultRule: settings.defaultPricing,
      );
      convCosts[key] = (convCosts[key] ?? 0.0) + cost;
    }

    final rawChats = <(String, String), _MutableChat>{};
    for (final r in convAggRows) {
      final src = r['source'] as String;
      final cid = r['conv'] as String;
      final key = (src, cid);
      rawChats[key] = _MutableChat(
        id: cid,
        source: src,
        title: (r['title'] as String?) ?? cid,
        workspace: (r['workspace'] as String?) ?? '',
        agentName: (r['agent_name'] as String?) ?? '',
        rawParentId: (r['parent_id'] as String?) ?? '',
        originMask: (r['origin_mask'] as num?)?.toInt() ?? 1,
        accountKey: (r['account_key'] as String?) ?? '',
        firstTs: (r['first_ts'] as num?)?.toDouble() ?? 0.0,
        lastTs: (r['last_ts'] as num?)?.toDouble() ?? 0.0,
        durationSec: convDurMap[key] ?? 0,
        tokens: (r['tok'] as num?)?.toInt() ?? 0,
        tokensNoCache: (r['tok_nc'] as num?)?.toInt() ?? 0,
        calls: (r['calls'] as num?)?.toInt() ?? 0,
        models: convModels[key] ?? const [],
        costUsd: roundTo(convCosts[key] ?? 0.0, 4),
      );
    }

    // Link children to parents (if parent exists in same source)
    for (final mc in rawChats.values) {
      final pid = mc.rawParentId;
      if (pid.isNotEmpty && pid != mc.id && rawChats.containsKey((mc.source, pid))) {
        mc.parentId = pid;
        rawChats[(mc.source, pid)]!.children.add(mc.id);
      }
      mc.isSubagent = mc.parentId.isNotEmpty || mc.agentName.isNotEmpty;
    }

    for (final mc in rawChats.values) {
      if (mc.children.isNotEmpty) {
        mc.children.sort((a, b) {
          final ca = rawChats[(mc.source, a)]!;
          final cb = rawChats[(mc.source, b)]!;
          return cb.lastTs.compareTo(ca.lastTs);
        });
        var sum = mc.tokens;
        var costSum = mc.costUsd;
        final mergedModels = <String>[...mc.models];
        for (final chId in mc.children) {
          final ch = rawChats[(mc.source, chId)]!;
          sum += ch.tokens;
          costSum += ch.costUsd;
          for (final m in ch.models) {
            if (!mergedModels.contains(m)) {
              mergedModels.add(m);
            }
          }
        }
        mc.tokensTotal = sum;
        mc.costUsdTotal = roundTo(costSum, 4);
        mc.modelsTotal = mergedModels;
      } else {
        mc.tokensTotal = mc.tokens;
        mc.costUsdTotal = mc.costUsd;
        mc.modelsTotal = mc.models;
      }
    }

    final topLevelChats = rawChats.values.where((c) => c.parentId.isEmpty).toList();
    final topLevelCount = topLevelChats.length;
    final subagentCount = rawChats.values.where((c) => c.isSubagent).length;

    // Projects (from ALL top-level chats, not just capped subset)
    final projMap = <String, ({int tokens, int chats})>{};
    for (final c in topLevelChats) {
      if (c.workspace.isEmpty) continue;
      final prev = projMap[c.workspace];
      projMap[c.workspace] = (
        tokens: (prev?.tokens ?? 0) + c.tokensTotal,
        chats: (prev?.chats ?? 0) + 1,
      );
    }
    final projectsList = projMap.entries
        .map((e) => ProjectStat(name: e.key, tokens: e.value.tokens, chats: e.value.chats))
        .toList()
      ..sort((a, b) => b.tokens.compareTo(a.tokens));

    // Biggest top-level chat
    _MutableChat? biggestChat;
    for (final c in topLevelChats) {
      if (biggestChat == null || c.tokensTotal > biggestChat.tokensTotal) {
        biggestChat = c;
      }
    }

    // Cap snapshot chats to 200 most recent + top 50 by tokens (plus their children)
    final byRecent = List<_MutableChat>.from(topLevelChats)
      ..sort((a, b) => b.lastTs.compareTo(a.lastTs));
    final byTokens = List<_MutableChat>.from(topLevelChats)
      ..sort((a, b) => b.tokensTotal.compareTo(a.tokensTotal));

    final keepKeys = <(String, String)>{};
    for (final c in byRecent.take(200)) {
      keepKeys.add((c.source, c.id));
    }
    for (final c in byTokens.take(50)) {
      keepKeys.add((c.source, c.id));
    }
    // Include children of kept parents so expandable rows work cleanly
    for (final k in keepKeys.toList()) {
      final parent = rawChats[k];
      if (parent != null) {
        for (final chId in parent.children) {
          keepKeys.add((parent.source, chId));
        }
      }
    }

    final cappedChats = keepKeys
        .map((k) => rawChats[k]!.toSummary())
        .toList()
      ..sort((a, b) {
        final cmp = b.lastTs.compareTo(a.lastTs);
        return cmp != 0 ? cmp : b.tokensTotal.compareTo(a.tokensTotal);
      });

    // 9. Tools & Skills from tool_counts
    final tcFilter = _ConvFilter.build(
      sources: allowedSources,
      includeIde: settings.includeAntigravityIde,
    );
    final toolRows = db.select(
      '''
      SELECT tc.name, SUM(tc.count) AS cnt
      FROM tool_counts tc
      LEFT JOIN convs c ON c.source = tc.source AND c.conv = tc.conv
      LEFT JOIN accounts a ON a.source = c.source AND a.account_key = c.account_key
      WHERE tc.kind = 'tool' AND ${tcFilter.where.replaceAll('e.source', 'tc.source')}
      GROUP BY tc.name
      ORDER BY cnt DESC
      LIMIT 15
      ''',
      tcFilter.params,
    );
    final toolsList = toolRows
        .map(
          (r) => NameCount(
            name: r['name'] as String,
            count: (r['cnt'] as num?)?.toInt() ?? 0,
          ),
        )
        .toList();

    final skillRows = db.select(
      '''
      SELECT tc.name, SUM(tc.count) AS cnt
      FROM tool_counts tc
      LEFT JOIN convs c ON c.source = tc.source AND c.conv = tc.conv
      LEFT JOIN accounts a ON a.source = c.source AND a.account_key = c.account_key
      WHERE tc.kind = 'skill' AND ${tcFilter.where.replaceAll('e.source', 'tc.source')}
      GROUP BY tc.name
      ORDER BY cnt DESC
      ''',
      tcFilter.params,
    );
    final skillsList = skillRows
        .map(
          (r) => NameCount(
            name: r['name'] as String,
            count: (r['cnt'] as num?)?.toInt() ?? 0,
          ),
        )
        .toList();
    final skillsStat = SkillsStat(
      explored: skillsList.length,
      used: skillsList.fold(0, (a, b) => a + b.count),
      list: skillsList,
    );

    // 10. Insights & Badges
    final cacheDenom = totIn + totCr + totCw;
    final cacheHitRate = cacheDenom > 0 ? totCr / cacheDenom : 0.0;
    final avgPerChat = topLevelCount > 0 ? (totTokens / topLevelCount).round() : 0;

    final insights = InsightsStat(
      mostUsedModelName: modelsList.isNotEmpty ? modelsList.first.name : 'None',
      mostUsedModelPct: modelsList.isNotEmpty ? modelsList.first.pct : 0.0,
      mostUsedReasoningName:
          effortsList.isNotEmpty ? effortsList.first.name : 'None',
      mostUsedReasoningPct:
          effortsList.isNotEmpty ? effortsList.first.pct : 0.0,
      cacheHitRate: roundTo(cacheHitRate, 4),
      avgTokensPerChat: avgPerChat,
      subagentsSpawned: subagentCount,
      busiestHour: busiestHour,
      busiestWeekday: _weekdayNames[busiestWd],
      skillsExplored: skillsStat.explored,
      totalSkillsUsed: skillsStat.used,
      biggestChatId: biggestChat?.id,
      biggestChatSource: biggestChat?.source ?? '',
      biggestChatTitle: biggestChat?.title ?? '',
      biggestChatTokens: biggestChat?.tokensTotal ?? 0,
    );

    final distinctModels =
        modelsList.where((m) => m.name != 'Other / system').length;
    final activeSourcesCount = sourcesList.where((s) => s.tokens > 0).length;

    final badgeDefs = <(String, String, String, num, num)>[
      ('m1', '1M Starter', 'Reach 1M lifetime tokens', totTokens, 1000000),
      ('m10', '10M Builder', 'Reach 10M lifetime tokens', totTokens, 10000000),
      ('m100', '100M Club', 'Reach 100M lifetime tokens', totTokens, 100000000),
      ('b1', '1B Club', 'Cross 1 billion lifetime tokens', totTokens, 1000000000),
      ('streak3', '3-Day Streak', 'Active 3 consecutive days', longestStreak, 3),
      ('streak7', 'Week Warrior', 'Active 7 consecutive days', longestStreak, 7),
      ('streak30', 'Unstoppable', 'Active 30 consecutive days', longestStreak, 30),
      ('marathon', 'Marathon Session', 'Single task lasting 2+ hours', longestSessionSec, 7200),
      ('ultra', 'Ultra Marathon', 'Single task lasting 5+ hours', longestSessionSec, 18000),
      ('nightowl', 'Night Owl', '1M+ tokens between 00:00 and 04:59', nightOwlTokens, 1000000),
      ('earlybird', 'Early Bird', '1M+ tokens between 05:00 and 07:59', earlyBirdTokens, 1000000),
      ('commander', 'Agent Commander', 'Run 10+ subagent sessions', subagentCount, 10),
      ('polyglot', 'Model Polyglot', 'Use 3+ distinct AI models', distinctModels, 3),
      ('multitool', 'Multi-Tool Builder', 'Track tokens across 2+ AI tools', activeSourcesCount, 2),
      ('bigday', '50M Day', 'Burn 50M+ tokens in a single day', peakDay.tokens, 50000000),
      ('cachemaster', 'Cache Master', 'Reach 80%+ cache hit rate', roundTo(cacheHitRate, 4), 0.8),
    ];

    final badgesList = badgeDefs.map((b) {
      final prog = b.$5 > 0 ? math.min(1.0, b.$4.toDouble() / b.$5.toDouble()) : 0.0;
      return BadgeStat(
        id: b.$1,
        title: b.$2,
        desc: b.$3,
        unlocked: b.$4 >= b.$5,
        progress: roundTo(prog, 4),
        value: b.$4,
        target: b.$5,
      );
    }).toList();

    // Codex live limits (if codex is included in this view)
    Map<String, dynamic>? codexLimits;
    if (allowedSources.contains('codex')) {
      final rawLimits = indexDb.getMeta('codex_limits');
      if (rawLimits != null && rawLimits.isNotEmpty) {
        try {
          final parsed = jsonDecode(rawLimits);
          if (parsed is Map<String, dynamic>) {
            codexLimits = parsed;
          }
        } catch (_) {}
      }
    }

    return StatsView(
      generatedAt: nowTs,
      tier: tierForTokens(totTokens),
      sources: sourcesList,
      totals: TotalsStat(
        tokens: totTokens,
        tokensNoCache: totNoCache,
        input: totIn,
        cacheRead: totCr,
        cacheWrite: totCw,
        output: totOut,
        thinking: totThk,
        calls: totCalls,
        chats: topLevelCount,
        subagentChats: subagentCount,
        costUsd: roundTo(totCost, 2),
      ),
      headline: HeadlineStat(
        peakDay: peakDay,
        longestSessionSec: longestSessionSec,
        longestSessionChat: longestSessionChat,
        longestStreak: longestStreak,
        currentStreak: currentStreak,
        firstDay: firstDay,
        activeDays: dailyList.length,
      ),
      daily: dailyList,
      hourMatrix: hourMatrix,
      live: liveStat,
      models: modelsList,
      efforts: effortsList,
      projects: projectsList,
      tools: toolsList,
      skills: skillsStat,
      chats: cappedChats,
      insights: insights,
      badges: badgesList,
      codexLimits: codexLimits,
    );
  }

  ChatDetail? buildChatDetail({
    required String source,
    required String convId,
    required FlexSettings settings,
  }) {
    final db = indexDb.db;
    final conv = indexDb.getConv(source, convId);
    if (conv == null) return null;

    // Find children in same source
    final childRows = db.select(
      'SELECT conv FROM convs WHERE source = ? AND parent_id = ? ORDER BY last_ts DESC',
      [source, convId],
    );
    final childIds = childRows.map((r) => r['conv'] as String).toList();
    final targetConvs = [convId, ...childIds];
    final placeholders = List.filled(targetConvs.length, '?').join(', ');

    final evRows = db.select(
      '''
      SELECT ts, model, input, cache_read, cache_write, output
      FROM events
      WHERE source = ? AND conv IN ($placeholders)
      ORDER BY ts ASC
      ''',
      [source, ...targetConvs],
    );

    final events = <ChatEventPoint>[];
    final mAgg = <String, ({int inp, int cr, int cw, int out, int calls, double cost})>{};
    var ownTok = 0;
    var ownNc = 0;
    var totTok = 0;
    var totCalls = 0;
    var totCost = 0.0;

    for (final r in evRows) {
      final ts = (r['ts'] as num?)?.toDouble() ?? 0.0;
      final model = (r['model'] as String?) ?? 'Other / system';
      final inp = (r['input'] as num?)?.toInt() ?? 0;
      final cr = (r['cache_read'] as num?)?.toInt() ?? 0;
      final cw = (r['cache_write'] as num?)?.toInt() ?? 0;
      final out = (r['output'] as num?)?.toInt() ?? 0;
      final tok = inp + cr + cw + out;
      final nc = inp + out;
      final cost = PricingRule.costUsd(
        model: model,
        input: inp,
        cacheRead: cr,
        cacheWrite: cw,
        output: out,
        rules: settings.pricingRules,
        defaultRule: settings.defaultPricing,
      );
      totTok += tok;
      totCalls++;
      totCost += cost;
      events.add(ChatEventPoint(ts: ts, tokens: tok, tokensNoCache: nc, model: model));
      final prev = mAgg[model];
      mAgg[model] = (
        inp: (prev?.inp ?? 0) + inp,
        cr: (prev?.cr ?? 0) + cr,
        cw: (prev?.cw ?? 0) + cw,
        out: (prev?.out ?? 0) + out,
        calls: (prev?.calls ?? 0) + 1,
        cost: (prev?.cost ?? 0.0) + cost,
      );
    }

    // Own tokens
    final ownRow = db.select(
      '''
      SELECT COALESCE(SUM(input + cache_read + cache_write + output), 0) AS t,
             COALESCE(SUM(input + output), 0) AS nc
      FROM events WHERE source = ? AND conv = ?
      ''',
      [source, convId],
    );
    if (ownRow.isNotEmpty) {
      ownTok = (ownRow.first['t'] as num?)?.toInt() ?? 0;
      ownNc = (ownRow.first['nc'] as num?)?.toInt() ?? 0;
    }

    final durRow = db.select(
      'SELECT COALESCE(SUM(MAX(0, end_ts - start_ts)), 0) AS d FROM conv_sessions WHERE source = ? AND conv = ?',
      [source, convId],
    );
    final durationSec = durRow.isNotEmpty
        ? ((durRow.first['d'] as num?)?.toDouble() ?? 0.0).round()
        : 0;

    final modelsOut = mAgg.entries.map((e) {
      final tok = e.value.inp + e.value.cr + e.value.cw + e.value.out;
      return ModelStat(
        name: e.key,
        tokens: tok,
        tokensNoCache: e.value.inp + e.value.out,
        calls: e.value.calls,
        input: e.value.inp,
        cacheRead: e.value.cr,
        cacheWrite: e.value.cw,
        output: e.value.out,
        costUsd: roundTo(e.value.cost, 4),
        pct: totTok > 0 ? roundTo(100.0 * tok / totTok, 1) : 0.0,
      );
    }).toList()
      ..sort((a, b) => b.tokens.compareTo(a.tokens));

    return ChatDetail(
      chat: ChatSummary(
        id: conv.conv,
        source: conv.source,
        title: conv.title,
        workspace: conv.workspace,
        agentName: conv.agentName,
        parentId: conv.parentId,
        isSubagent: conv.parentId.isNotEmpty || conv.agentName.isNotEmpty,
        originMask: conv.originMask,
        accountKey: conv.accountKey,
        firstTs: conv.firstTs,
        lastTs: conv.lastTs,
        durationSec: durationSec,
        tokens: ownTok,
        tokensNoCache: ownNc,
        tokensTotal: totTok,
        calls: totCalls,
        models: modelsOut.map((m) => m.name).toList(),
        costUsd: roundTo(totCost, 4),
        children: childIds,
      ),
      events: events,
      models: modelsOut,
    );
  }

  static String _isoDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static DateTime? _parseIsoDate(String s) {
    final parts = s.split('-');
    if (parts.length != 3) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    return DateTime(y, m, d);
  }
}

class _SqlFilter {
  const _SqlFilter(this.joins, this.where, this.params);
  final String joins;
  final String where;
  final List<Object> params;

  static _SqlFilter build({
    required List<String> sources,
    required bool includeIde,
  }) {
    final placeholders = List.filled(sources.length, '?').join(', ');
    final joins = '''
      LEFT JOIN convs c ON c.source = e.source AND c.conv = e.conv
      LEFT JOIN accounts a ON a.source = e.source AND a.account_key = e.account_key
    ''';
    final clauses = <String>[
      'e.source IN ($placeholders)',
      "COALESCE(a.status, 'included') = 'included'",
    ];
    if (!includeIde) {
      clauses.add("NOT (e.source = 'antigravity' AND COALESCE(c.origin_mask, 1) = 2)");
    }
    return _SqlFilter(joins, clauses.join(' AND '), List<Object>.from(sources));
  }
}

class _ConvFilter {
  const _ConvFilter(this.where, this.params);
  final String where;
  final List<Object> params;

  static _ConvFilter build({
    required List<String> sources,
    required bool includeIde,
  }) {
    final placeholders = List.filled(sources.length, '?').join(', ');
    final clauses = <String>[
      'e.source IN ($placeholders)',
      "COALESCE(a.status, 'included') = 'included'",
    ];
    if (!includeIde) {
      clauses.add("NOT (e.source = 'antigravity' AND COALESCE(c.origin_mask, 1) = 2)");
    }
    return _ConvFilter(clauses.join(' AND '), List<Object>.from(sources));
  }
}

class _MutableChat {
  _MutableChat({
    required this.id,
    required this.source,
    required this.title,
    required this.workspace,
    required this.agentName,
    required this.rawParentId,
    required this.originMask,
    required this.accountKey,
    required this.firstTs,
    required this.lastTs,
    required this.durationSec,
    required this.tokens,
    required this.tokensNoCache,
    required this.calls,
    required this.models,
    required this.costUsd,
  });

  final String id;
  final String source;
  final String title;
  final String workspace;
  final String agentName;
  final String rawParentId;
  final int originMask;
  final String accountKey;
  final double firstTs;
  final double lastTs;
  final int durationSec;
  final int tokens;
  final int tokensNoCache;
  final int calls;
  final List<String> models;
  final double costUsd;

  String parentId = '';
  bool isSubagent = false;
  int tokensTotal = 0;
  double costUsdTotal = 0.0;
  List<String> modelsTotal = const [];
  final List<String> children = [];

  ChatSummary toSummary() => ChatSummary(
        id: id,
        source: source,
        title: title,
        workspace: workspace,
        agentName: agentName,
        parentId: parentId,
        isSubagent: isSubagent,
        originMask: originMask,
        accountKey: accountKey,
        firstTs: firstTs,
        lastTs: lastTs,
        durationSec: durationSec,
        tokens: tokens,
        tokensNoCache: tokensNoCache,
        tokensTotal: tokensTotal,
        calls: calls,
        models: modelsTotal.isNotEmpty ? modelsTotal : models,
        costUsd: costUsdTotal > 0 ? costUsdTotal : costUsd,
        children: List<String>.from(children),
      );
}
