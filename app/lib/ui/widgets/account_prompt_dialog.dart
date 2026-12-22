import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flex_core/flex_core.dart';
import 'package:material_ui/material_ui.dart';

import '../liquid/liquid.dart';

/// Apple Liquid Glass dialog shown when a new or previously-skipped account becomes active.
class AccountPromptDialog extends StatelessWidget {
  const AccountPromptDialog({
    super.key,
    required this.prompt,
    required this.privateMode,
    required this.onAdd,
    required this.onNotNow,
  });

  final AccountPrompt prompt;
  final bool privateMode;
  final VoidCallback onAdd;
  final VoidCallback onNotNow;

  @override
  Widget build(BuildContext context) {
    final palette = LiquidPalette.of(context);
    final srcColor = palette.forSource(prompt.source);
    final srcName = LiquidPalette.nameForSource(prompt.source);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Material(
          color: Colors.transparent,
          child: LiquidGlass(
            radius: 24,
            tint: palette.elevatedTint,
            refraction: 0.7,
            chroma: 0.4,
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: ShapeDecoration(
                        color: srcColor,
                        shape: LiquidSpace.squircle(11),
                      ),
                      child: const Icon(
                        CupertinoIcons.person_crop_circle_badge_plus,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'New $srcName account',
                            style: LiquidType.style(
                              size: 17,
                              weight: FontWeight.w700,
                              color: palette.label,
                            ),
                          ),
                          const SizedBox(height: 2),
                          SensitiveBlur(
                            blur: privateMode,
                            child: Text(
                              prompt.account.email.isNotEmpty
                                  ? prompt.account.email
                                  : prompt.account.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: LiquidType.style(
                                size: 12.5,
                                color: palette.secondaryLabel,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: ShapeDecoration(
                    color: palette.isDark
                        ? const Color(0x2E000000)
                        : const Color(0x0A000000),
                    shape: LiquidSpace.squircle(14),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              LiquidFormat.exact(prompt.chats),
                              style: LiquidType.style(
                                size: 22,
                                weight: FontWeight.w700,
                                color: palette.label,
                                numeric: true,
                              ),
                            ),
                            Text(
                              prompt.chats == 1 ? 'chat found' : 'chats found',
                              style: LiquidType.style(
                                size: 12,
                                color: palette.secondaryLabel,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        width: 0.5,
                        height: 34,
                        color: palette.separator,
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              LiquidFormat.tokens(prompt.tokens),
                              style: LiquidType.style(
                                size: 22,
                                weight: FontWeight.w700,
                                color: srcColor,
                                numeric: true,
                              ),
                            ),
                            Text(
                              'tokens consumed',
                              style: LiquidType.style(
                                size: 12,
                                color: palette.secondaryLabel,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Add these consumed tokens to your lifetime total? If you choose Not now, Flex T. will leave them out and ask again next time you swap to this account.',
                  style: LiquidType.style(
                    size: 13,
                    color: palette.secondaryLabel,
                    height: 1.48,
                  ),
                ),
                const SizedBox(height: 22),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    LiquidButton(
                      label: 'Not now',
                      variant: LiquidButtonVariant.glass,
                      onPressed: onNotNow,
                    ),
                    const SizedBox(width: 10),
                    LiquidButton(
                      label: 'Add to my total',
                      variant: LiquidButtonVariant.filled,
                      color: srcColor,
                      onPressed: onAdd,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
