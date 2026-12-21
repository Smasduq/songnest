import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/songnest_theme.dart';
import '../shared/widgets/glass_container.dart';
import 'toast_controller.dart';

/// Floating glass pill toast with optional Undo button mirroring `App.tsx`.
class ToastHost extends ConsumerWidget {
  const ToastHost({super.key, this.bottomOffset = 136});

  final double bottomOffset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final toast = ref.watch(toastProvider);
    final c = context.colors;

    return Positioned(
      left: 16,
      right: 16,
      bottom: bottomOffset + MediaQuery.paddingOf(context).bottom,
      child: IgnorePointer(
        ignoring: toast == null,
        child: Center(
          child: AnimatedSwitcher(
            duration: context.reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 220),
            transitionBuilder: (child, anim) {
              return FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.25),
                    end: Offset.zero,
                  ).animate(CurvedAnimation(
                    parent: anim,
                    curve: Curves.easeOutCubic,
                  )),
                  child: child,
                ),
              );
            },
            child: toast == null
                ? const SizedBox.shrink()
                : GlassContainer(
                    key: ValueKey(toast.id),
                    borderRadius: BorderRadius.circular(999),
                    opacity: 0.94,
                    sigma: 24,
                    border: Border.all(
                      color: c.border.withValues(alpha: 0.5),
                    ),
                    padding: EdgeInsets.only(
                      left: 18,
                      right: toast.onUndo != null ? 8 : 18,
                      top: 8,
                      bottom: 8,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            toast.message,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              color: c.foreground,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        if (toast.onUndo != null) ...[
                          const SizedBox(width: 12),
                          TextButton(
                            onPressed: () {
                              final undo = toast.onUndo;
                              ref.read(toastProvider.notifier).dismiss();
                              undo?.call();
                            },
                            style: TextButton.styleFrom(
                              backgroundColor: c.foreground,
                              foregroundColor: c.background,
                              shape: const StadiumBorder(),
                              minimumSize: const Size(0, 30),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 4,
                              ),
                            ),
                            child: const Text(
                              'Undo',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
