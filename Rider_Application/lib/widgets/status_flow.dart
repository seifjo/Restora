import 'package:flutter/material.dart';
import 'package:restora_rider/order_stage.dart';

/// Horizontal mini progress (cards) or vertical timeline (detail).
class StatusFlow extends StatelessWidget {
  const StatusFlow({
    super.key,
    required this.current,
    this.compact = false,
    this.vertical = false,
    this.timestamps = const {},
  });

  final String current;
  final bool compact;
  final bool vertical;

  /// Optional ISO timestamps keyed by status (assigned_at, picked_up_at, …).
  final Map<String, String?> timestamps;

  @override
  Widget build(BuildContext context) {
    if (vertical) return _VerticalTimeline(current: current, timestamps: timestamps);
    return _HorizontalTrack(current: current, compact: compact);
  }
}

class _HorizontalTrack extends StatelessWidget {
  const _HorizontalTrack({required this.current, required this.compact});
  final String current;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final idx = stageIndex(current);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!compact)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                Icon(stageFor(current).icon,
                    size: 18, color: stageFor(current).color),
                const SizedBox(width: 8),
                Text(
                  stageFor(current).title,
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 15),
                ),
              ],
            ),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < orderStages.length; i++) ...[
              if (i > 0)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(top: compact ? 11 : 14),
                    child: Container(
                      height: 3,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(2),
                        gradient: i <= idx
                            ? LinearGradient(
                                colors: [
                                  orderStages[i - 1].color,
                                  orderStages[i].color,
                                ],
                              )
                            : null,
                        color: i <= idx ? null : Colors.white12,
                      ),
                    ),
                  ),
                ),
              _StepNode(
                stage: orderStages[i],
                done: i < idx,
                current: i == idx,
                upcoming: i > idx,
                compact: compact,
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _StepNode extends StatelessWidget {
  const _StepNode({
    required this.stage,
    required this.done,
    required this.current,
    required this.upcoming,
    required this.compact,
  });

  final OrderStage stage;
  final bool done;
  final bool current;
  final bool upcoming;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final size = compact ? 22.0 : 28.0;
    final bg = upcoming
        ? Colors.white10
        : stage.color.withValues(alpha: current ? 1 : 0.85);
    final fg = upcoming ? Colors.white38 : const Color(0xFF0F1419);

    return SizedBox(
      width: compact ? 40 : 52,
      child: Column(
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: bg,
              boxShadow: current
                  ? [
                      BoxShadow(
                        color: stage.color.withValues(alpha: 0.45),
                        blurRadius: 10,
                        spreadRadius: 1,
                      ),
                    ]
                  : null,
              border: current
                  ? Border.all(color: Colors.white, width: 2)
                  : null,
            ),
            child: Icon(
              done ? Icons.check_rounded : stage.icon,
              size: compact ? 12 : 14,
              color: fg,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            stage.shortLabel,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: compact ? 9 : 10,
              fontWeight: current ? FontWeight.w800 : FontWeight.w600,
              color: upcoming
                  ? Colors.white38
                  : (current ? stage.color : Colors.white70),
            ),
          ),
        ],
      ),
    );
  }
}

class _VerticalTimeline extends StatelessWidget {
  const _VerticalTimeline({
    required this.current,
    required this.timestamps,
  });

  final String current;
  final Map<String, String?> timestamps;

  @override
  Widget build(BuildContext context) {
    final idx = stageIndex(current);
    return Column(
      children: [
        for (var i = 0; i < orderStages.length; i++)
          _TimelineRow(
            stage: orderStages[i],
            done: i < idx,
            current: i == idx,
            upcoming: i > idx,
            isLast: i == orderStages.length - 1,
            stamp: timestamps[orderStages[i].key],
          ),
      ],
    );
  }
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({
    required this.stage,
    required this.done,
    required this.current,
    required this.upcoming,
    required this.isLast,
    this.stamp,
  });

  final OrderStage stage;
  final bool done;
  final bool current;
  final bool upcoming;
  final bool isLast;
  final String? stamp;

  @override
  Widget build(BuildContext context) {
    final accent = upcoming ? Colors.white24 : stage.color;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 36,
            child: Column(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: upcoming
                        ? Colors.white10
                        : stage.color.withValues(alpha: current ? 1 : 0.9),
                    boxShadow: current
                        ? [
                            BoxShadow(
                              color: stage.color.withValues(alpha: 0.4),
                              blurRadius: 12,
                            ),
                          ]
                        : null,
                    border: current
                        ? Border.all(color: Colors.white, width: 2)
                        : null,
                  ),
                  child: Icon(
                    done || current ? stage.icon : stage.icon,
                    size: 16,
                    color: upcoming ? Colors.white38 : const Color(0xFF0F1419),
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 3,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(2),
                        color: done || current ? accent : Colors.white12,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          stage.title,
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                            color: upcoming ? Colors.white38 : Colors.white,
                          ),
                        ),
                      ),
                      if (current)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: stage.color.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            'NOW',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                              color: stage.color,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    stage.subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: upcoming ? Colors.white24 : Colors.white54,
                    ),
                  ),
                  if (stamp != null && stamp!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      stamp!,
                      style: TextStyle(
                        fontSize: 11,
                        color: stage.color.withValues(alpha: 0.9),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Colored status pill used on cards / headers.
class StatusBadge extends StatelessWidget {
  const StatusBadge({super.key, required this.status});
  final String status;

  @override
  Widget build(BuildContext context) {
    final stage = stageFor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: stage.color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: stage.color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(stage.icon, size: 13, color: stage.color),
          const SizedBox(width: 5),
          Text(
            stage.shortLabel.toUpperCase(),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: stage.color,
            ),
          ),
        ],
      ),
    );
  }
}
