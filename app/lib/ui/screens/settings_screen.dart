import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flex_core/flex_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/app_controller.dart';
import '../../update/app_version.dart';
import '../liquid/liquid.dart';
import '../widgets/update_modal.dart';

const String _kRepoUrl = kFlexTRepoUrl;

/// Apple System Settings-inspired Settings screen with inset-grouped Liquid Glass sections:
/// Profile, Appearance (Theme & Visual Effects), General, Accounts, Pricing Estimates, and About.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.controller,
    this.onBeforeUpdateExit,
  });

  final AppController controller;
  final Future<void> Function()? onBeforeUpdateExit;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late TextEditingController _nameCtrl;
  late TextEditingController _handleCtrl;
  late String _selectedColor;
  String? _editingAccountKey;
  final TextEditingController _renameCtrl = TextEditingController();
  bool _savedProfileBanner = false;
  bool _copiedRepoUrl = false;

  @override
  void initState() {
    super.initState();
    final p = widget.controller.settings.profile;
    _nameCtrl = TextEditingController(text: p.name);
    _handleCtrl = TextEditingController(text: p.handle);
    _selectedColor = p.avatarColor;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _handleCtrl.dispose();
    _renameCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveProfile() async {
    final name = _nameCtrl.text.trim();
    final handle =
        _handleCtrl.text.trim().replaceFirst('@', '').replaceAll(' ', '');
    if (name.isEmpty || handle.isEmpty) return;
    await widget.controller.updateProfile(
      ProfileConfig(
        name: name.length > 40 ? name.substring(0, 40) : name,
        handle: handle.length > 40 ? handle.substring(0, 40) : handle,
        avatarColor: _selectedColor,
      ),
    );
    if (!mounted) return;
    setState(() => _savedProfileBanner = true);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _savedProfileBanner = false);
    });
  }

  Future<void> _commitRename(AccountInfo acc) async {
    final next = _renameCtrl.text.trim();
    setState(() => _editingAccountKey = null);
    if (next.isNotEmpty && next != acc.label) {
      await widget.controller.renameAccount(acc.source, acc.accountKey, next);
    }
  }

  Future<void> _openRepo() async {
    await Clipboard.setData(const ClipboardData(text: _kRepoUrl));
    if (Platform.isWindows) {
      try {
        await Process.start('cmd', ['/c', 'start', '', _kRepoUrl]);
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() => _copiedRepoUrl = true);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copiedRepoUrl = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final ctrl = widget.controller;
    final s = ctrl.settings;
    final accounts = ctrl.snapshot?.accounts ?? const <AccountInfo>[];
    final priv = ctrl.privateMode;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 48),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Profile Editor
              LiquidGlass(
                radius: 22,
                padding: const EdgeInsets.all(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Profile',
                          style: LiquidType.style(
                            size: 16,
                            weight: FontWeight.w700,
                            color: palette.label,
                          ),
                        ),
                        if (_savedProfileBanner)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                CupertinoIcons.checkmark_circle_fill,
                                size: 15,
                                color: palette.green,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                'Saved',
                                style: LiquidType.style(
                                  size: 12,
                                  weight: FontWeight.w600,
                                  color: palette.green,
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Container(
                          width: 58,
                          height: 58,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: LiquidPalette.parseHex(_selectedColor),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.35),
                              width: 1.5,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            LiquidFormat.initials(_nameCtrl.text),
                            style: LiquidType.style(
                              size: 20,
                              weight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(width: 18),
                        Expanded(
                          child: Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            children: [
                              _GlassTextField(
                                width: 240,
                                label: 'Display name',
                                controller: _nameCtrl,
                                onChanged: (_) => setState(() {}),
                              ),
                              _GlassTextField(
                                width: 200,
                                label: 'Handle',
                                prefix: '@',
                                controller: _handleCtrl,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Wrap(
                          spacing: 10,
                          children: [
                            for (final hex in LiquidPalette.avatarSwatches)
                              MouseRegion(
                                cursor: SystemMouseCursors.click,
                                child: GestureDetector(
                                  onTap: () =>
                                      setState(() => _selectedColor = hex),
                                  child: Container(
                                    width: 28,
                                    height: 28,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: LiquidPalette.parseHex(hex),
                                      border: Border.all(
                                        color: _selectedColor.toLowerCase() ==
                                                hex.toLowerCase()
                                            ? palette.label
                                            : Colors.transparent,
                                        width: 2.5,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        LiquidButton(
                          label: 'Save profile',
                          variant: LiquidButtonVariant.filled,
                          onPressed: _saveProfile,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),

              // 2. Appearance (Theme & Visual Effects)
              LiquidListSection(
                header: 'Appearance',
                footer:
                    'Auto effects automatically switch to lightweight glass on low-end GPUs to keep 120 FPS.',
                children: [
                  LiquidListRow(
                    icon: CupertinoIcons.circle_lefthalf_fill,
                    iconColor: palette.indigo,
                    title: 'Theme',
                    subtitle: 'Choose dark, light, or match your system',
                    trailing: SizedBox(
                      width: 240,
                      child: LiquidSegmentedControl<ThemeMode>(
                        compact: true,
                        selected: s.themeMode,
                        onChanged: ctrl.setThemeMode,
                        segments: const [
                          LiquidSegment(
                            value: ThemeMode.system,
                            label: 'System',
                          ),
                          LiquidSegment(
                            value: ThemeMode.light,
                            label: 'Light',
                          ),
                          LiquidSegment(
                            value: ThemeMode.dark,
                            label: 'Dark',
                          ),
                        ],
                      ),
                    ),
                  ),
                  LiquidListRow(
                    icon: CupertinoIcons.sparkles,
                    iconColor: palette.purple,
                    title: 'Visual effects',
                    subtitle: 'Refractive Liquid Glass shader quality',
                    trailing: SizedBox(
                      width: 240,
                      child: LiquidSegmentedControl<LiquidEffectsMode>(
                        compact: true,
                        selected: s.effects,
                        onChanged: ctrl.setEffectsMode,
                        segments: const [
                          LiquidSegment(
                            value: LiquidEffectsMode.auto,
                            label: 'Auto',
                          ),
                          LiquidSegment(
                            value: LiquidEffectsMode.full,
                            label: 'Full',
                          ),
                          LiquidSegment(
                            value: LiquidEffectsMode.reduced,
                            label: 'Reduced',
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),

              // 3. General
              LiquidListSection(
                header: 'General',
                children: [
                  LiquidListRow(
                    icon: CupertinoIcons.tray_fill,
                    iconColor: palette.blue,
                    title: 'Keep running in tray',
                    subtitle:
                        'Closing the window hides Flex T. to the tray to keep your phone synced',
                    trailing: LiquidSwitch(
                      value: s.keepInTray,
                      onChanged: ctrl.setKeepInTray,
                    ),
                  ),
                  LiquidListRow(
                    icon: CupertinoIcons.power,
                    iconColor: palette.green,
                    title: 'Launch at startup',
                    subtitle:
                        'Start Flex T. automatically when you sign in to Windows',
                    trailing: LiquidSwitch(
                      value: s.launchAtStartup,
                      onChanged: ctrl.setLaunchAtStartup,
                    ),
                  ),
                  LiquidListRow(
                    icon: CupertinoIcons.bolt_fill,
                    iconColor: palette.teal,
                    title: 'Include cached tokens',
                    subtitle:
                        'Count prompt-cache reads in lifetime and daily totals',
                    trailing: LiquidSwitch(
                      value: s.includeCache,
                      onChanged: ctrl.toggleIncludeCache,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),

              // 4. Accounts
              LiquidListSection(
                header: 'Accounts',
                trailingHeader: Text(
                  '${accounts.length} detected',
                  style: LiquidType.style(
                    size: 11.5,
                    color: palette.secondaryLabel,
                    numeric: true,
                  ),
                ),
                footer:
                    'Click the pencil next to any account to rename it. Antigravity App and Antigravity IDE accounts are detected separately and overlapping chats are counted once.',
                children: accounts.isEmpty
                    ? [
                        const LiquidListRow(
                          title: 'No accounts indexed yet',
                          subtitle:
                              'Local accounts will appear here after your first scan.',
                        ),
                      ]
                    : [
                        for (final acc in accounts)
                          _AccountSettingRow(
                            account: acc,
                            privateMode: priv,
                            isEditing: _editingAccountKey ==
                                '${acc.source}:${acc.accountKey}',
                            renameController: _renameCtrl,
                            onStartRename: () {
                              setState(() {
                                _editingAccountKey =
                                    '${acc.source}:${acc.accountKey}';
                                _renameCtrl.text = acc.label;
                              });
                            },
                            onCommitRename: () => _commitRename(acc),
                            onCancelRename: () =>
                                setState(() => _editingAccountKey = null),
                            onToggleInclude: (v) => ctrl.setAccountIncluded(
                              acc.source,
                              acc.accountKey,
                              included: v,
                            ),
                          ),
                      ],
              ),
              const SizedBox(height: 22),

              // 5. API Pricing Estimates
              LiquidListSection(
                header: 'API Pricing Estimates (USD / 1M tokens)',
                trailingHeader: LiquidButton(
                  label: 'Reset defaults',
                  compact: true,
                  variant: LiquidButtonVariant.plain,
                  onPressed: () => ctrl.updatePricing(
                    PricingRule.defaults,
                    PricingRule.fallback,
                  ),
                ),
                footer:
                    'Used strictly to compute estimated API dollar equivalents locally.',
                children: [
                  for (final rule in s.pricingRules)
                    LiquidListRow(
                      title: rule.match.toUpperCase(),
                      valueText:
                          'In \$${rule.input} · Cache \$${rule.cacheRead}${rule.cacheWrite > 0 ? ' / \$${rule.cacheWrite}' : ''} · Out \$${rule.output}',
                    ),
                ],
              ),
              const SizedBox(height: 22),

              // 6. About & Software Updates
              ListenableBuilder(
                listenable: ctrl.updateService,
                builder: (context, _) {
                  final updater = ctrl.updateService;
                  final avail = updater.availableUpdate;
                  final updateSubtitle = avail != null
                      ? 'Version ${avail.version} is ready to install'
                      : updater.errorMessage ??
                          updater.statusMessage ??
                          'Checks GitHub Releases automatically';
                  return LiquidListSection(
                    header: 'About',
                    children: [
                      const LiquidListRow(
                        leading: FlexBrandMark(size: 28, tile: true),
                        title: 'Flex T.',
                        subtitle: '100% local AI token analytics',
                        valueText: 'v$kFlexTVersion',
                      ),
                      LiquidListRow(
                        icon: CupertinoIcons.arrow_down_circle_fill,
                        iconColor: avail != null ? palette.teal : palette.blue,
                        title: 'Software Update',
                        subtitle: updateSubtitle,
                        trailing: LiquidButton(
                          label: updater.isChecking
                              ? 'Checking...'
                              : avail != null
                                  ? 'Update v${avail.version}'
                                  : 'Check now',
                          compact: true,
                          busy: updater.isChecking,
                          variant: avail != null
                              ? LiquidButtonVariant.filled
                              : LiquidButtonVariant.glass,
                          color: avail != null ? palette.teal : null,
                          onPressed: updater.isChecking
                              ? null
                              : avail != null
                                  ? () {
                                      showLiquidDialog<void>(
                                        context: context,
                                        maxWidth: 460,
                                        builder: (_) => UpdateModal(
                                          updater: updater,
                                          onBeforeExit:
                                              widget.onBeforeUpdateExit ??
                                                  ctrl.prepareForUpdateExit,
                                        ),
                                      );
                                    }
                                  : () => updater.checkForUpdates(manual: true),
                        ),
                      ),
                      LiquidListRow(
                        icon: CupertinoIcons.link,
                        iconColor: palette.blue,
                        title: 'GitHub Repository',
                        subtitle:
                            _copiedRepoUrl ? 'Link copied & opened' : _kRepoUrl,
                        showChevron: true,
                        onTap: _openRepo,
                      ),
                      const LiquidListRow(
                        icon: CupertinoIcons.doc_text_fill,
                        iconColor: Color(0xFF8E8E93),
                        title: 'License',
                        valueText: 'MIT Open Source',
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GlassTextField extends StatelessWidget {
  const _GlassTextField({
    required this.width,
    required this.label,
    required this.controller,
    this.prefix,
    this.onChanged,
  });

  final double width;
  final String label;
  final TextEditingController controller;
  final String? prefix;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: LiquidType.style(
              size: 11,
              weight: FontWeight.w500,
              color: palette.secondaryLabel,
            ),
          ),
          const SizedBox(height: 5),
          Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: ShapeDecoration(
              color: palette.isDark
                  ? const Color(0x33000000)
                  : const Color(0x0D000000),
              shape: LiquidSpace.squircle(10),
            ),
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                if (prefix != null) ...[
                  Text(
                    prefix!,
                    style: LiquidType.style(
                      size: 13.5,
                      color: palette.secondaryLabel,
                    ),
                  ),
                  const SizedBox(width: 2),
                ],
                Expanded(
                  child: TextField(
                    controller: controller,
                    maxLength: 40,
                    onChanged: onChanged,
                    style: LiquidType.style(
                      size: 13.5,
                      weight: FontWeight.w600,
                      color: palette.label,
                    ),
                    decoration: const InputDecoration(
                      counterText: '',
                      isDense: true,
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AccountSettingRow extends StatelessWidget {
  const _AccountSettingRow({
    required this.account,
    required this.privateMode,
    required this.isEditing,
    required this.renameController,
    required this.onStartRename,
    required this.onCommitRename,
    required this.onCancelRename,
    required this.onToggleInclude,
  });

  final AccountInfo account;
  final bool privateMode;
  final bool isEditing;
  final TextEditingController renameController;
  final VoidCallback onStartRename;
  final VoidCallback onCommitRename;
  final VoidCallback onCancelRename;
  final ValueChanged<bool> onToggleInclude;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final color = palette.forSource(account.source);
    final included = account.status == AccountStatus.included;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              color: color.withValues(alpha: 0.16),
            ),
            child: Text(
              LiquidPalette.nameForSource(account.source),
              style: LiquidType.style(
                size: 11,
                weight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: isEditing
                ? Row(
                    children: [
                      Expanded(
                        child: Container(
                          height: 32,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: ShapeDecoration(
                            color: palette.isDark
                                ? const Color(0x40000000)
                                : const Color(0x12000000),
                            shape: LiquidSpace.squircle(8),
                          ),
                          alignment: Alignment.centerLeft,
                          child: TextField(
                            controller: renameController,
                            autofocus: true,
                            onSubmitted: (_) => onCommitRename(),
                            style: LiquidType.style(
                              size: 13,
                              weight: FontWeight.w600,
                              color: palette.label,
                            ),
                            decoration: const InputDecoration(
                              isDense: true,
                              border: InputBorder.none,
                              contentPadding: EdgeInsets.zero,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      LiquidIconButton(
                        icon: CupertinoIcons.checkmark_alt,
                        size: 28,
                        accent: palette.green,
                        active: true,
                        onPressed: onCommitRename,
                      ),
                      const SizedBox(width: 4),
                      LiquidIconButton(
                        icon: CupertinoIcons.xmark,
                        size: 28,
                        onPressed: onCancelRename,
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: SensitiveBlur(
                              blur: privateMode,
                              child: Text(
                                account.label,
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
                          const SizedBox(width: 6),
                          MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: GestureDetector(
                              onTap: onStartRename,
                              child: Icon(
                                CupertinoIcons.pencil,
                                size: 14,
                                color: palette.secondaryLabel,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (account.email.isNotEmpty &&
                          account.email != account.label)
                        SensitiveBlur(
                          blur: privateMode,
                          child: Text(
                            account.email,
                            style: LiquidType.style(
                              size: 11.5,
                              color: palette.secondaryLabel,
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
          const SizedBox(width: 14),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                LiquidFormat.tokens(account.tokens),
                style: LiquidType.style(
                  size: 14,
                  weight: FontWeight.w700,
                  color: palette.label,
                  numeric: true,
                ),
              ),
              Text(
                '${account.chatCount} ${account.chatCount == 1 ? 'chat' : 'chats'}',
                style: LiquidType.style(
                  size: 11,
                  color: palette.secondaryLabel,
                  numeric: true,
                ),
              ),
            ],
          ),
          const SizedBox(width: 14),
          LiquidSwitch(
            value: included,
            onChanged: onToggleInclude,
            activeColor: color,
          ),
        ],
      ),
    );
  }
}
