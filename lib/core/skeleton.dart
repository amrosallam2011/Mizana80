import 'package:flutter/material.dart';

import 'strings.dart';

/// A pulsing placeholder block. Holds still when the device asks to reduce motion.
class Skeleton extends StatefulWidget {
  const Skeleton({super.key, this.width, this.height = 16, this.radius = 8});
  final double? width;
  final double height, radius;
  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.of(context).disableAnimations;
    final color = Theme.of(context).colorScheme.onSurface;
    Widget block(double opacity) => Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: color.withValues(alpha: opacity),
            borderRadius: BorderRadius.circular(widget.radius),
          ),
        );
    if (still) return block(0.10);
    return AnimatedBuilder(
      animation: _pulse,
      builder: (_, __) => block(0.06 + 0.08 * _pulse.value),
    );
  }
}

/// Shape of the dashboard while its data loads.
class DashboardSkeleton extends StatelessWidget {
  const DashboardSkeleton({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
        label: context.tr('loading'),
        liveRegion: true,
        child: ExcludeSemantics(
          child: ListView(
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.all(12),
            children: [
              const Skeleton(height: 96, radius: 16),
              const SizedBox(height: 12),
              const Row(spacing: 12, children: [
                Expanded(child: Skeleton(height: 64)),
                Expanded(child: Skeleton(height: 64)),
              ]),
              const SizedBox(height: 12),
              const Row(spacing: 12, children: [
                Expanded(child: Skeleton(height: 64)),
                Expanded(child: Skeleton(height: 64)),
              ]),
              const SizedBox(height: 24),
              for (var i = 0; i < 4; i++) ...const [
                Skeleton(height: 14, width: 180),
                SizedBox(height: 8),
                Skeleton(height: 8),
                SizedBox(height: 20),
              ],
            ],
          ),
        ),
      );
}
