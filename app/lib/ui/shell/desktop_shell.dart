import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/app_controller.dart';
import '../../sync/sync_service.dart';
import '../../sync/web_bridge_server.dart';
import '../liquid/liquid.dart';
import '../screens/chats_screen.dart';
import '../screens/dashboard_screen.dart';
import '../screens/onboarding_screen.dart';
import '../screens/phone_screen.dart';
import '../screens/plugins_screen.dart';
import '../screens/settings_screen.dart';
import '../screens/share_modal.dart';
import '../widgets/account_prompt_dialog.dart';
import '../widgets/update_modal.dart';

/// macOS-inspired Windows desktop shell:
/// - Full-height translucent `LiquidSidebar` (236px) with traffic lights & spring pill
/// - Transparent drag-to-move `LiquidToolbar` (56px) with Overview source switcher, Private, Share
/// - Compositor-friendly `LiquidPageSwitcher`
/// - Floating Liquid Glass badge-unlocked toast & account-swap dialog
class DesktopShell extends StatelessWidget {
  const DesktopShell({
    super.key,
    required this.controller,
    this.syncService,
    this.webBridgeServer,
    this.onBeforeUpdateExit,
    this.dashboardScrollController,
    this.referenceToday,
  });

  final AppController controller;
  final SyncService? syncService;
  final WebBridgeServer? webBridgeServer;
  final Future<void> Function()? onBeforeUpdateExit;
  final ScrollController? dashboardScrollController;
  final DateTime? referenceToday;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);

    return ListenableBuilder(
      listenable: Listenable.merge([controller, controller.updateService]),
      builder: (context, _) {
        if (!controller.initialized) {
          return Scaffold(
            backgroundColor: Colors.transparent,
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const FlexBrandMark(size: 56, animate: true, tile: true),
                  const SizedBox(height: 16),
                  CupertinoActivityIndicator(color: palette.secondaryLabel),
                ],
              ),
            ),
          );
        }

        if (controller.showOnboarding) {
          return OnboardingScreen(controller: controller);
        }

        final view = controller.activeView;
        final activePrompt = controller.pendingPrompts.isNotEmpty
            ? controller.pendingPrompts.first
            : null;
        final badgeToast = controller.newlyUnlockedBadge;
        final updater = controller.updateService;
        final availUpdate = updater.availableUpdate;

        void openUpdateModal() {
          showLiquidDialog<void>(
            context: context,
            maxWidth: 460,
            builder: (_) => UpdateModal(
              updater: updater,
              onBeforeExit:
                  onBeforeUpdateExit ?? controller.prepareForUpdateExit,
            ),
          );
        }

        final (title, subtitle) = switch (controller.selectedTab) {
          NavTab.dashboard => ('Overview', null),
          NavTab.chats => (
              'Chats',
              '${view.chats.length} conversations indexed',
            ),
          NavTab.plugins => ('Sources', 'Read-only local log watchers'),
          NavTab.phone => ('Phone', 'Wi-Fi & end-to-end encrypted relay sync'),
          NavTab.settings => ('Settings', null),
        };

        final allSources = {
          for (final st
              in controller.snapshot?.viewFor('all').sources ?? const [])
            st.id: st,
        };
        final orderedSources = [
          'all',
          for (final id in ['antigravity', 'codex', 'claude_code'])
            if (controller.settings.enabledSources.contains(id)) id,
          for (final id in ['chatgpt_web', 'claude_web', 'gemini_web'])
            if (controller.settings.enabledSources.contains(id) &&
                ((allSources[id]?.tokens ?? 0) > 0 ||
                    controller.sourceFilter == id))
              id,
        ];
        final useCompactSourceNames = orderedSources.length > 4;

        return Scaffold(
          backgroundColor: Colors.transparent,
          body: Stack(
            children: [
              Row(
                children: [
                  LiquidSidebar(
                    selected: controller.selectedTab,
                    isLive: view.live.active,
                    profile: controller.settings.profile,
                    onSelect: controller.selectTab,
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        LiquidToolbar(
                          title: title,
                          subtitle: subtitle,
                          trailing: [
                            if (controller.selectedTab == NavTab.dashboard)
                              SizedBox(
                                width: (orderedSources.length *
                                        (useCompactSourceNames ? 96.0 : 104.0))
                                    .clamp(220.0, 580.0),
                                child: LiquidSegmentedControl<String>(
                                  compact: true,
                                  selected: controller.sourceFilter,
                                  onChanged: controller.setSourceFilter,
                                  segments: [
                                    for (final sid in orderedSources)
                                      LiquidSegment(
                                        value: sid,
                                        label: useCompactSourceNames
                                            ? LiquidPalette.shortNameForSource(
                                                sid,
                                              )
                                            : LiquidPalette.nameForSource(sid),
                                        dotColor: sid == 'all'
                                            ? null
                                            : palette.forSource(sid),
                                      ),
                                  ],
                                ),
                              ),
                            if (availUpdate != null)
                              LiquidButton(
                                label: 'Update v${availUpdate.version}',
                                icon: CupertinoIcons.arrow_down_circle_fill,
                                compact: true,
                                variant: LiquidButtonVariant.filled,
                                color: palette.teal,
                                onPressed: openUpdateModal,
                              ),
                            LiquidIconButton(
                              icon: controller.privateMode
                                  ? CupertinoIcons.eye_slash_fill
                                  : CupertinoIcons.eye,
                              tooltip: controller.privateMode
                                  ? 'Private mode ON'
                                  : 'Private mode',
                              active: controller.privateMode,
                              accent: palette.purple,
                              onPressed: controller.togglePrivateMode,
                            ),
                            LiquidButton(
                              label: 'Share',
                              icon: CupertinoIcons.share,
                              compact: true,
                              variant: LiquidButtonVariant.filled,
                              onPressed: () {
                                showLiquidDialog<void>(
                                  context: context,
                                  maxWidth: 880,
                                  builder: (_) => ShareModal(
                                    controller: controller,
                                    referenceToday: referenceToday,
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                        Expanded(
                          child: LiquidPageSwitcher(
                            childKey: ValueKey(controller.selectedTab),
                            child: _buildBody(),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              // Floating Liquid Glass badge-unlocked toast banner
              if (badgeToast != null)
                Positioned(
                  top: 64,
                  right: 24,
                  child: Material(
                    color: Colors.transparent,
                    child: LiquidGlass(
                      radius: 18,
                      tint: palette.elevatedTint,
                      refraction: 0.65,
                      chroma: 0.35,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: ShapeDecoration(
                              color: LiquidMedal.accentFor(
                                badgeToast.id,
                                palette,
                              ),
                              shape: LiquidSpace.squircle(9),
                            ),
                            child: Icon(
                              LiquidMedal.iconFor(badgeToast.id),
                              color: Colors.white,
                              size: 18,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Award Unlocked',
                                style: LiquidType.style(
                                  size: 10.5,
                                  weight: FontWeight.w700,
                                  color: palette.teal,
                                  letterSpacing: 0.5,
                                ),
                              ),
                              Text(
                                badgeToast.title,
                                style: LiquidType.style(
                                  size: 14,
                                  weight: FontWeight.w700,
                                  color: palette.label,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(width: 12),
                          LiquidIconButton(
                            icon: CupertinoIcons.xmark,
                            size: 26,
                            onPressed: controller.dismissBadgeToast,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

              // Floating Liquid Glass update-available toast banner
              if (badgeToast == null && updater.showBanner)
                Positioned(
                  top: 64,
                  right: 24,
                  child: UpdateAvailableBanner(
                    updater: updater,
                    compact: true,
                    onOpenModal: openUpdateModal,
                  ),
                ),

              // Account swap prompt centered Liquid Glass modal scrim
              if (activePrompt != null)
                Positioned.fill(
                  child: ColoredBox(
                    color: const Color(0x66000000),
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: AccountPromptDialog(
                        prompt: activePrompt,
                        privateMode: controller.privateMode,
                        onAdd: () => controller.answerAccountPrompt(
                          activePrompt,
                          include: true,
                        ),
                        onNotNow: () => controller.answerAccountPrompt(
                          activePrompt,
                          include: false,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBody() {
    return switch (controller.selectedTab) {
      NavTab.dashboard => DashboardScreen(
          controller: controller,
          scrollController: dashboardScrollController,
          referenceToday: referenceToday,
        ),
      NavTab.chats => ChatsScreen(controller: controller),
      NavTab.plugins => PluginsScreen(
          controller: controller,
          webBridgeServer: webBridgeServer,
        ),
      NavTab.phone => PhoneScreen(
          controller: controller,
          syncService: syncService,
          referenceNow: referenceToday,
        ),
      NavTab.settings => SettingsScreen(
          controller: controller,
          onBeforeUpdateExit: onBeforeUpdateExit,
        ),
    };
  }
}
