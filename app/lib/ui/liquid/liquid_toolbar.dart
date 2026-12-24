import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import 'liquid_tokens.dart';
import 'liquid_window_controls.dart';

/// Transparent 56px desktop top toolbar with drag-to-move, double-click maximize
/// on the title region, interactive trailing controls, and Windows 11 caption buttons
/// pinned flush to the top-right corner.
class LiquidToolbar extends StatelessWidget {
  const LiquidToolbar({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing = const [],
    this.showWindowControls = true,
  });

  final String title;
  final String? subtitle;
  final List<Widget> trailing;
  final bool showWindowControls;

  Future<void> _toggleMaximize() async {
    if (kIsWeb || !Platform.isWindows) return;
    try {
      if (await windowManager.isMaximized()) {
        await windowManager.unmaximize();
      } else {
        await windowManager.maximize();
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final type = LiquidType.of(context, forceMobile: false);

    return Container(
      height: 56,
      padding: EdgeInsets.only(left: 24, right: showWindowControls ? 0 : 24),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onDoubleTap: _toggleMaximize,
              child: DragToMoveArea(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.title1,
                      ),
                      if (subtitle != null && subtitle!.isNotEmpty)
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type.footnote,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (trailing.isNotEmpty) ...[
            const SizedBox(width: 14),
            Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < trailing.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    trailing[i],
                  ],
                ],
              ),
            ),
          ],
          if (showWindowControls) ...[
            const SizedBox(width: 12),
            const Align(
              alignment: Alignment.topRight,
              child: LiquidWindowControls(),
            ),
          ],
        ],
      ),
    );
  }
}
