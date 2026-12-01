import 'package:flutter/material.dart';
import 'package:sk_live/core/l10n/l10n_ext.dart';

class RoomChatTabs extends StatelessWidget {
  const RoomChatTabs({
    super.key,
    required this.activeTab,
    required this.onTabSelected,
    this.axis = Axis.horizontal,
  });

  /// One of `all`, `chat`, `gift`.
  final String activeTab;
  final ValueChanged<String> onTabSelected;

  /// Horizontal underline chips (legacy) or vertical left-side pills.
  final Axis axis;

  @override
  Widget build(BuildContext context) {
    // Vertical chrome: short fixed labels + rotated text (no mid-word wrap).
    // Ids stay `all` / `chat` / `gift` for existing chat filtering.
    final verticalItems = const <({String id, String title})>[
      (id: 'all', title: 'All'),
      (id: 'chat', title: 'Chat'),
      (id: 'gift', title: 'Rewards'),
    ];

    final horizontalItems = <({String id, String title})>[
      (id: 'all', title: 'All'),
      (id: 'chat', title: context.l10n.room_chat),
      (id: 'gift', title: context.l10n.room_gifts),
    ];

    if (axis == Axis.vertical) {
      return RepaintBoundary(
        child: Padding(
          padding: const EdgeInsets.only(left: 6, top: 4, right: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < verticalItems.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                _RoomChatVerticalPill(
                  title: verticalItems[i].title,
                  isSelected: activeTab == verticalItems[i].id,
                  onTap: () => onTabSelected(verticalItems[i].id),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(
        children: [
          for (var i = 0; i < horizontalItems.length; i++) ...[
            if (i > 0) const SizedBox(width: 16),
            _RoomChatTabItem(
              title: horizontalItems[i].title,
              isSelected: activeTab == horizontalItems[i].id,
              onTap: () => onTabSelected(horizontalItems[i].id),
            ),
          ],
        ],
      ),
    );
  }
}

class _RoomChatVerticalPill extends StatelessWidget {
  const _RoomChatVerticalPill({
    required this.title,
    required this.isSelected,
    required this.onTap,
  });

  final String title;
  final bool isSelected;
  final VoidCallback onTap;

  static const Color _activeFill = Color(0xFF008F91);
  static const Color _inactiveFill = Color(0xFF075B60);
  static const Color _goldEdge = Color(0xFFFFD45A);
  static const Color _label = Color(0xFFFFFFFF);

  // Outer capsule. Gold ring: thin on L/R, thicker on top/bottom.
  // Inner radius = outerR - sideInset so end caps stay true stadiums.
  static const double _outerW = 28;
  static const double _outerH = 72;
  static const double _sideInset = 2.0; // thinner left/right (+ tighter corners)
  static const double _endInset = 5.2; // thicker top/bottom gold
  static const double _outerR = _outerW / 2;
  static const double _innerR = _outerR - _sideInset;

  @override
  Widget build(BuildContext context) {
    final label = RotatedBox(
      quarterTurns: 3,
      child: Text(
        title,
        softWrap: false,
        maxLines: 1,
        overflow: TextOverflow.visible,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: _label,
          fontSize: title.length > 5 ? 11 : 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.5,
          height: 1,
        ),
      ),
    );

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: _outerW,
        height: _outerH,
        child: isSelected
            ? DecoratedBox(
                decoration: BoxDecoration(
                  color: _goldEdge,
                  borderRadius: BorderRadius.circular(_outerR),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x55FFD45A),
                      blurRadius: 6,
                      spreadRadius: 0,
                    ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: _sideInset,
                    vertical: _endInset,
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(_innerR),
                    child: ColoredBox(
                      color: _activeFill,
                      child: Center(child: label),
                    ),
                  ),
                ),
              )
            : DecoratedBox(
                decoration: BoxDecoration(
                  color: _inactiveFill,
                  borderRadius: BorderRadius.circular(_outerR),
                ),
                child: Center(child: label),
              ),
      ),
    );
  }
}

class _RoomChatTabItem extends StatelessWidget {
  const _RoomChatTabItem({
    required this.title,
    required this.isSelected,
    required this.onTap,
  });

  final String title;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            style: TextStyle(
              color: isSelected ? Colors.yellowAccent : Colors.white38,
              fontSize: 14,
              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
            ),
          ),
          if (isSelected)
            Container(
              margin: const EdgeInsets.only(top: 4),
              width: 20,
              height: 2,
              decoration: BoxDecoration(
                color: Colors.yellowAccent,
                borderRadius: BorderRadius.circular(1),
              ),
            ),
        ],
      ),
    );
  }
}
