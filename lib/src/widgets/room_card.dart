import 'package:flutter/material.dart';

import '../i18n/app_localization.dart';
import '../models/models.dart';
import '../theme/app_theme.dart';

class RoomCard extends StatefulWidget {
  const RoomCard({
    super.key,
    required this.room,
    required this.typeName,
    required this.areaName,
    required this.selected,
    required this.compact,
    required this.onTap,
    this.serviceCallBadge,
  });

  final Room room;
  final String typeName;
  final String areaName;
  final bool selected;
  final bool compact;
  final VoidCallback onTap;
  final Widget? serviceCallBadge;

  @override
  State<RoomCard> createState() => _RoomCardState();
}

class _RoomCardState extends State<RoomCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  );

  @override
  void initState() {
    super.initState();
    _syncPulse();
  }

  @override
  void didUpdateWidget(RoomCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.serviceCallBadge != null) !=
        (widget.serviceCallBadge != null)) {
      _syncPulse();
    }
  }

  void _syncPulse() {
    if (widget.serviceCallBadge != null) {
      _pulse.repeat(reverse: true);
    } else {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final compact = widget.compact;
    final selected = widget.selected;
    final palette = _palette(room.businessState);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(13),
        child: AnimatedBuilder(
          animation: _pulse,
          builder: (context, child) {
            final calling = widget.serviceCallBadge != null;
            final pulse = Curves.easeInOut.transform(_pulse.value);
            final callBorder = Color.lerp(
              const Color(0xFF10B981),
              const Color(0xFFB9FF55),
              pulse,
            )!;
            return Container(
              key: ValueKey('room-card-decoration-${room.id}'),
              padding: EdgeInsets.fromLTRB(
                compact ? 10 : 12,
                compact ? 9 : 11,
                compact ? 10 : 12,
                compact ? 8 : 10,
              ),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: calling
                      ? [
                          Color.lerp(
                            const Color(0xFF064E3B),
                            const Color(0xFF15803D),
                            pulse,
                          )!,
                          Color.lerp(
                            const Color(0xFF032E24),
                            const Color(0xFF065F46),
                            pulse,
                          )!,
                        ]
                      : palette.colors,
                ),
                borderRadius: BorderRadius.circular(13),
                border: Border.all(
                  color: calling
                      ? callBorder
                      : selected
                      ? const Color(0xFFFFB457)
                      : palette.border,
                  width: calling
                      ? 3
                      : selected
                      ? 2.5
                      : 1.2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: calling
                        ? callBorder.withValues(alpha: 0.25 + pulse * 0.5)
                        : (selected ? const Color(0xFFFF9D32) : palette.shadow)
                              .withValues(alpha: selected ? 0.34 : 0.18),
                    blurRadius: calling
                        ? 12 + pulse * 10
                        : selected
                        ? 12
                        : 7,
                  ),
                ],
              ),
              child: child,
            );
          },
          child: DefaultTextStyle(
            style: TextStyle(
              color: widget.serviceCallBadge != null
                  ? Colors.white
                  : palette.foreground,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Tooltip(
                        message: room.displayName,
                        child: Text(
                          room.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: compact ? 17 : 20,
                            fontWeight: FontWeight.w900,
                            height: 1,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: compact ? 6 : 8,
                        vertical: compact ? 2 : 3,
                      ),
                      decoration: BoxDecoration(
                        color: palette.badge,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        context.tr(room.businessState.label),
                        style: TextStyle(
                          fontSize: compact ? 10 : 11,
                          color: palette.badgeText,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: compact ? 6 : 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.typeName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: compact ? 11 : 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      widget.areaName,
                      style: TextStyle(
                        fontSize: compact ? 10 : 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                if (widget.serviceCallBadge != null)
                  widget.serviceCallBadge!
                else ...[
                  Text(
                    _hint(context, room),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: compact ? 10 : 11,
                      fontWeight: FontWeight.w600,
                      color: palette.foreground.withValues(alpha: 0.8),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Icon(
                        room.terminalOnline
                            ? Icons.wifi_rounded
                            : Icons.wifi_off_rounded,
                        size: compact ? 12 : 14,
                        color: room.terminalOnline
                            ? palette.foreground.withValues(alpha: 0.8)
                            : AppColors.danger,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          context.tr(room.terminalOnline ? '终端在线' : '终端离线'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: compact ? 9 : 10,
                            color: palette.foreground.withValues(alpha: 0.72),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _hint(BuildContext context, Room room) => switch (room.businessState) {
    RoomBusinessState.idle => context.tr('可开房 / 可预订'),
    RoomBusinessState.using => context.tr('房间使用中'),
    RoomBusinessState.reserved => context.tr('预订'),
    RoomBusinessState.maintenance => context.tr('维护中'),
  };
}

class _RoomPalette {
  const _RoomPalette({
    required this.colors,
    required this.foreground,
    required this.border,
    required this.badge,
    required this.badgeText,
    required this.shadow,
  });

  final List<Color> colors;
  final Color foreground;
  final Color border;
  final Color badge;
  final Color badgeText;
  final Color shadow;
}

_RoomPalette _palette(RoomBusinessState state) => switch (state) {
  RoomBusinessState.idle => const _RoomPalette(
    colors: [Color(0xFFD9F0FF), Color(0xFFB9DCFA)],
    foreground: Color(0xFF24354B),
    border: Color(0xFF67BDE7),
    badge: Color(0xFF18A8E0),
    badgeText: Colors.white,
    shadow: Color(0xFF169ACB),
  ),
  RoomBusinessState.using => const _RoomPalette(
    colors: [Color(0xFFE94852), Color(0xFFAC172B)],
    foreground: Colors.white,
    border: Color(0xFFFF8990),
    badge: Color(0x33FFFFFF),
    badgeText: Colors.white,
    shadow: Color(0xFFD62339),
  ),
  RoomBusinessState.reserved => const _RoomPalette(
    colors: [Color(0xFF8B5CF6), Color(0xFF6B21A8)],
    foreground: Colors.white,
    border: Color(0xFFC4B5FD),
    badge: Color(0x33FFFFFF),
    badgeText: Colors.white,
    shadow: Color(0xFF7C3AED),
  ),
  RoomBusinessState.maintenance => const _RoomPalette(
    colors: [Color(0xFFFFDF69), Color(0xFFF2A93C)],
    foreground: Color(0xFF392F1E),
    border: Color(0xFFFFE9A8),
    badge: Color(0xFFC67B0A),
    badgeText: Colors.white,
    shadow: Color(0xFFF0AE35),
  ),
};
