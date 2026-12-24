import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flex_core/flex_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/app_controller.dart';
import '../liquid/liquid.dart';
import '../widgets/chat_detail_sheet.dart';

enum _ChatSort { recent, tokens, longest }

/// Lazy-scrolling Liquid Glass chat explorer with capsule search, source & sort controls,
/// collapsible subagent rows, and modal Liquid Glass detail sheet.
class ChatsScreen extends StatefulWidget {
  const ChatsScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends State<ChatsScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  final Set<String> _expanded = {};
  _ChatSort _sort = _ChatSort.recent;
  String _sourceTab = 'all';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openChat(ChatSummary chat) async {
    final detail = await widget.controller.loadChatDetail(chat.source, chat.id);
    if (!mounted || detail == null) return;
    await showLiquidSheet<void>(
      context: context,
      desktopMaxWidth: 580,
      desktopMaxHeight: 720,
      builder: (ctx) => ChatDetailSheet(
        detail: detail,
        includeCache: widget.controller.includeCache,
        privateMode: widget.controller.privateMode,
        onClose: () => Navigator.of(ctx).pop(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final ctrl = widget.controller;
    final view = ctrl.snapshot?.viewFor(_sourceTab) ?? ctrl.activeView;
    final inc = ctrl.includeCache;
    final priv = ctrl.privateMode;

    final byKey = <(String, String), ChatSummary>{
      for (final c in view.chats) (c.source, c.id): c,
    };

    int chatTokens(ChatSummary c, bool includeChildren) {
      if (inc) return includeChildren ? c.tokensTotal : c.tokens;
      if (!includeChildren || c.children.isEmpty) return c.tokensNoCache;
      var sum = c.tokensNoCache;
      for (final chId in c.children) {
        final ch = byKey[(c.source, chId)];
        if (ch != null) sum += ch.tokensNoCache;
      }
      return sum;
    }

    final q = _searchCtrl.text.trim().toLowerCase();
    final topLevel = view.chats.where((c) => c.parentId.isEmpty).where((c) {
      if (q.isEmpty) return true;
      if (c.title.toLowerCase().contains(q)) return true;
      if (c.workspace.toLowerCase().contains(q)) return true;
      if (c.models.any((m) => m.toLowerCase().contains(q))) return true;
      return false;
    }).toList();

    topLevel.sort((a, b) {
      return switch (_sort) {
        _ChatSort.recent => b.lastTs.compareTo(a.lastTs),
        _ChatSort.tokens => chatTokens(b, true).compareTo(chatTokens(a, true)),
        _ChatSort.longest => b.durationSec.compareTo(a.durationSec),
      };
    });

    final visibleRows = <({ChatSummary chat, bool isChild})>[];
    for (final parent in topLevel) {
      visibleRows.add((chat: parent, isChild: false));
      final expKey = '${parent.source}:${parent.id}';
      if (parent.children.isNotEmpty && _expanded.contains(expKey)) {
        for (final chId in parent.children) {
          final ch = byKey[(parent.source, chId)];
          if (ch != null) visibleRows.add((chat: ch, isChild: true));
        }
      }
    }

    final allSources = {
      for (final st in ctrl.snapshot?.viewFor('all').sources ?? const [])
        st.id: st,
    };
    final orderedSources = [
      'all',
      for (final id in ['antigravity', 'codex', 'claude_code'])
        if (ctrl.settings.enabledSources.contains(id)) id,
      for (final id in ['chatgpt_web', 'claude_web', 'gemini_web'])
        if (ctrl.settings.enabledSources.contains(id) &&
            ((allSources[id]?.tokens ?? 0) > 0 || _sourceTab == id))
          id,
    ];
    final useShortNames = orderedSources.length > 4;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1180),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Filter & search capsule bar
              LiquidGlass(
                radius: 20,
                padding: const EdgeInsets.all(14),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: (orderedSources.length *
                              (useShortNames ? 98.0 : 116.0))
                          .clamp(240.0, 620.0),
                      child: LiquidSegmentedControl<String>(
                        compact: true,
                        selected: _sourceTab,
                        onChanged: (v) => setState(() => _sourceTab = v),
                        segments: [
                          for (final sid in orderedSources)
                            LiquidSegment(
                              value: sid,
                              label: useShortNames
                                  ? LiquidPalette.shortNameForSource(sid)
                                  : LiquidPalette.nameForSource(sid),
                              dotColor: sid == 'all'
                                  ? null
                                  : palette.forSource(sid),
                            ),
                        ],
                      ),
                    ),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        // Capsule glass search field
                        LiquidGlass(
                          width: 248,
                          height: 34,
                          radius: 999,
                          tint: palette.isDark
                              ? const Color(0x551C1C24)
                              : const Color(0x99E5E5EA),
                          refraction: 0.35,
                          chroma: 0.15,
                          shadow: false,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Row(
                            children: [
                              Icon(
                                CupertinoIcons.search,
                                size: 14.5,
                                color: palette.secondaryLabel,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: _searchCtrl,
                                  onChanged: (_) => setState(() {}),
                                  style: LiquidType.style(
                                    size: 12.5,
                                    color: palette.label,
                                  ),
                                  decoration: InputDecoration(
                                    hintText: 'Search chats or projects...',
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
                              if (_searchCtrl.text.isNotEmpty)
                                GestureDetector(
                                  onTap: () {
                                    _searchCtrl.clear();
                                    setState(() {});
                                  },
                                  child: Icon(
                                    CupertinoIcons.clear_circled_solid,
                                    size: 15,
                                    color: palette.tertiaryLabel,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        SizedBox(
                          width: 246,
                          child: LiquidSegmentedControl<_ChatSort>(
                            compact: true,
                            selected: _sort,
                            onChanged: (v) => setState(() => _sort = v),
                            segments: const [
                              LiquidSegment(
                                value: _ChatSort.recent,
                                label: 'Recent',
                              ),
                              LiquidSegment(
                                value: _ChatSort.tokens,
                                label: 'Tokens',
                              ),
                              LiquidSegment(
                                value: _ChatSort.longest,
                                label: 'Longest',
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Lazy ListView.builder inside a single rounded glass surface
              Expanded(
                child: LiquidGlass(
                  radius: 22,
                  child: ClipRSuperellipse(
                    borderRadius: BorderRadius.circular(22),
                    child: visibleRows.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  CupertinoIcons.bubble_left_bubble_right,
                                  size: 32,
                                  color: palette.tertiaryLabel,
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'No chats match your filter.',
                                  style: LiquidType.style(
                                    size: 13.5,
                                    color: palette.secondaryLabel,
                                  ),
                                ),
                              ],
                            ),
                          )
                        : ListView.builder(
                            itemCount: visibleRows.length,
                            itemBuilder: (context, idx) {
                              final item = visibleRows[idx];
                              final c = item.chat;
                              final hasSubs =
                                  !item.isChild && c.children.isNotEmpty;
                              final expKey = '${c.source}:${c.id}';
                              final isExp = _expanded.contains(expKey);
                              final tok = chatTokens(c, !item.isChild);
                              final srcColor = palette.forSource(c.source);

                              return Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _ChatListTile(
                                    chat: c,
                                    isChild: item.isChild,
                                    hasSubs: hasSubs,
                                    isExpanded: isExp,
                                    tokens: tok,
                                    srcColor: srcColor,
                                    privateMode: priv,
                                    onToggleExpand: () {
                                      setState(() {
                                        if (isExp) {
                                          _expanded.remove(expKey);
                                        } else {
                                          _expanded.add(expKey);
                                        }
                                      });
                                    },
                                    onTap: () => _openChat(c),
                                  ),
                                  if (idx < visibleRows.length - 1)
                                    Padding(
                                      padding: EdgeInsets.only(
                                        left: item.isChild ? 64 : 46,
                                      ),
                                      child: Divider(
                                        height: 0.5,
                                        thickness: 0.5,
                                        color: palette.separator,
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChatListTile extends StatefulWidget {
  const _ChatListTile({
    required this.chat,
    required this.isChild,
    required this.hasSubs,
    required this.isExpanded,
    required this.tokens,
    required this.srcColor,
    required this.privateMode,
    required this.onToggleExpand,
    required this.onTap,
  });

  final ChatSummary chat;
  final bool isChild;
  final bool hasSubs;
  final bool isExpanded;
  final int tokens;
  final Color srcColor;
  final bool privateMode;
  final VoidCallback onToggleExpand;
  final VoidCallback onTap;

  @override
  State<_ChatListTile> createState() => _ChatListTileState();
}

class _ChatListTileState extends State<_ChatListTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final c = widget.chat;
    final bg = _hovered
        ? (palette.isDark ? const Color(0x0EFFFFFF) : const Color(0x09000000))
        : (widget.isChild
            ? (palette.isDark
                ? const Color(0x16000000)
                : const Color(0x06000000))
            : Colors.transparent);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: ColoredBox(
          color: bg,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              widget.isChild ? 46 : 16,
              12,
              18,
              12,
            ),
            child: Row(
              children: [
                if (widget.hasSubs)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onToggleExpand,
                    child: SizedBox(
                      width: 24,
                      height: 24,
                      child: Icon(
                        widget.isExpanded
                            ? CupertinoIcons.chevron_down
                            : CupertinoIcons.chevron_right,
                        size: 13.5,
                        color: palette.secondaryLabel,
                      ),
                    ),
                  )
                else
                  const SizedBox(width: 24),
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(right: 12),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: widget.srcColor,
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: SensitiveBlur(
                              blur: widget.privateMode,
                              child: Text(
                                c.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: LiquidType.style(
                                  size: 13.5,
                                  weight: FontWeight.w600,
                                  color: palette.label,
                                ),
                              ),
                            ),
                          ),
                          if (c.isIde) ...[
                            const SizedBox(width: 7),
                            _TagPill(text: 'IDE', color: palette.teal),
                          ],
                          if (c.agentName.isNotEmpty) ...[
                            const SizedBox(width: 7),
                            _TagPill(text: c.agentName, color: palette.purple),
                          ],
                          if (widget.hasSubs) ...[
                            const SizedBox(width: 7),
                            _TagPill(
                              text: '+${c.children.length} sub',
                              color: palette.secondaryLabel,
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Wrap(
                        spacing: 8,
                        runSpacing: 3,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (c.workspace.isNotEmpty)
                            SensitiveBlur(
                              blur: widget.privateMode,
                              child: Text(
                                c.workspace,
                                style: LiquidType.style(
                                  size: 11.5,
                                  color: palette.secondaryLabel,
                                ),
                              ),
                            ),
                          Text(
                            '${LiquidFormat.dateFromEpoch(c.lastTs)}${c.durationSec >= 60 ? ' · ${LiquidFormat.duration(c.durationSec)}' : ''}',
                            style: LiquidType.style(
                              size: 11.5,
                              color: palette.tertiaryLabel,
                              numeric: true,
                            ),
                          ),
                          for (final m in c.models.take(2))
                            Text(
                              m,
                              style: LiquidType.style(
                                size: 11,
                                weight: FontWeight.w500,
                                color: palette.blue,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      LiquidFormat.tokens(widget.tokens),
                      style: LiquidType.style(
                        size: 14.5,
                        weight: FontWeight.w700,
                        color: palette.label,
                        numeric: true,
                      ),
                    ),
                    Text(
                      '${LiquidFormat.exact(c.calls)} calls',
                      style: LiquidType.style(
                        size: 11.5,
                        color: palette.secondaryLabel,
                        numeric: true,
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 8),
                Icon(
                  CupertinoIcons.chevron_right,
                  size: 13,
                  color: palette.tertiaryLabel,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TagPill extends StatelessWidget {
  const _TagPill({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: color.withValues(alpha: 0.16),
      ),
      child: Text(
        text,
        style: LiquidType.style(
          size: 10.5,
          weight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
