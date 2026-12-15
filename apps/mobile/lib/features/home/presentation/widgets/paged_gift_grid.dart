import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:sk_live/core/providers/party_events_provider.dart';
import 'package:sk_live/core/providers/shop_provider.dart';
import 'package:sk_live/core/util/number_formatter.dart';
import 'package:sk_live/core/widgets/app_network_image.dart';

/// Gift grid for room / chat sheets.
///
/// One vertical [GridView] for the active category (TikTok / Xani style) —
/// no left/right pages or page dots.
class PagedGiftGrid extends StatefulWidget {
  final List<String> categoryIds;
  final Map<String, List<ShopItem>> giftsByCategory;
  final String? selectedCategoryId;
  final ValueChanged<String> onCategoryChanged;
  final String? selectedGiftId;
  final ValueChanged<ShopItem> onGiftSelected;
  final Map<String, Set<EventGiftMarkerKind>> eventMarkers;

  /// When set, the selected cell shows an inline Send button (room gift sheet).
  final ValueChanged<ShopItem>? onSendGift;
  final bool isSending;
  final String sendLabel;

  const PagedGiftGrid({
    super.key,
    required this.categoryIds,
    required this.giftsByCategory,
    required this.selectedCategoryId,
    required this.onCategoryChanged,
    required this.selectedGiftId,
    required this.onGiftSelected,
    this.eventMarkers = const {},
    this.onSendGift,
    this.isSending = false,
    this.sendLabel = 'Send',
  });

  static const int crossAxisCount = 4;
  static const int visibleRows = 2;
  static const double gridSpacing = 12.0;
  static const double hPad = 16.0;
  static const double cellAspectRatio = 0.82;

  static double gridHeightForWidth(double width) {
    final gridWidth = width - hPad * 2;
    final cellWidth =
        (gridWidth - gridSpacing * (crossAxisCount - 1)) / crossAxisCount;
    final cellHeight = cellWidth / cellAspectRatio;
    return cellHeight * visibleRows + gridSpacing * (visibleRows - 1);
  }

  /// Fixed viewport height for the sheet gift area (scrolls vertically inside).
  static double sheetGiftAreaHeight(double width) {
    return gridHeightForWidth(width);
  }

  @override
  State<PagedGiftGrid> createState() => _PagedGiftGridState();
}

class _PagedGiftGridState extends State<PagedGiftGrid> {
  late final ScrollController _scrollController;

  List<ShopItem> get _activeGifts {
    final catId = widget.selectedCategoryId;
    if (catId == null || catId.isEmpty) {
      if (widget.categoryIds.isEmpty) return const [];
      return widget.giftsByCategory[widget.categoryIds.first] ?? const [];
    }
    return widget.giftsByCategory[catId] ?? const [];
  }

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
  }

  @override
  void didUpdateWidget(PagedGiftGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedCategoryId != oldWidget.selectedCategoryId) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gifts = _activeGifts;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final gridHeight = PagedGiftGrid.gridHeightForWidth(screenWidth);

    if (gifts.isEmpty) {
      return SizedBox(
        height: gridHeight,
        child: const Center(
          child: Text(
            'No gifts available',
            style: TextStyle(color: Colors.white38),
          ),
        ),
      );
    }

    return SizedBox(
      height: gridHeight,
      width: double.infinity,
      child: GridView.builder(
        controller: _scrollController,
        padding: const EdgeInsets.symmetric(
          horizontal: PagedGiftGrid.hPad,
          vertical: 2,
        ),
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: PagedGiftGrid.crossAxisCount,
          childAspectRatio: PagedGiftGrid.cellAspectRatio,
          crossAxisSpacing: PagedGiftGrid.gridSpacing,
          mainAxisSpacing: PagedGiftGrid.gridSpacing,
        ),
        itemCount: gifts.length,
        itemBuilder: (context, index) => _buildGiftTile(gifts[index]),
      ),
    );
  }

  Widget _buildGiftTile(ShopItem gift) {
    final isSelected = widget.selectedGiftId == gift.id;
    final markers =
        widget.eventMarkers[gift.id] ?? const <EventGiftMarkerKind>{};
    final showInlineSend = isSelected && widget.onSendGift != null;

    return GestureDetector(
      onTap: () => widget.onGiftSelected(gift),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        margin: const EdgeInsets.all(1),
        // Transparent cells — gift art already has its own alpha; no box fill/border.
        decoration: BoxDecoration(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: isSelected
              ? Border.all(color: const Color(0xFFFFD54F), width: 1.5)
              : null,
        ),
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(1, 2, 1, 0),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    gift.imageUrl != null
                        ? AppNetworkImage(
                            imageUrl: gift.imageUrl!,
                            fit: BoxFit.contain,
                            alignment: Alignment.center,
                            width: double.infinity,
                            height: double.infinity,
                            transformWidth: 128,
                            transformHeight: 128,
                            transformResize: 'contain',
                            transformQuality: 75,
                            memCacheWidth: 160,
                            memCacheHeight: 160,
                            fadeInDuration: Duration.zero,
                            fadeOutDuration: Duration.zero,
                            gaplessPlayback: true,
                            placeholder: (_, __) => const SizedBox.shrink(),
                          )
                        : const Icon(
                            Icons.card_giftcard,
                            color: Colors.amber,
                            size: 52,
                          ),
                    if (showInlineSend)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 2,
                            vertical: 2,
                          ),
                          color: Colors.black.withValues(alpha: 0.55),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Image.asset(
                                'assets/wallet/gift_sheet_coin.webp',
                                width: 9,
                                height: 9,
                                filterQuality: FilterQuality.high,
                                gaplessPlayback: true,
                                errorBuilder: (_, __, ___) => const Icon(
                                  Iconsax.coin,
                                  color: Colors.amber,
                                  size: 9,
                                ),
                              ),
                              const SizedBox(width: 2),
                              Flexible(
                                child: Text(
                                  NumberFormatter.format(gift.priceCoins),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 9,
                                    fontWeight: FontWeight.bold,
                                    height: 1.0,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (markers.isNotEmpty)
                      Positioned(
                        top: 0,
                        right: 0,
                        child: _EventGiftMarkerBadges(markers: markers),
                      ),
                  ],
                ),
              ),
            ),
            if (showInlineSend)
              Padding(
                padding: const EdgeInsets.fromLTRB(3, 2, 3, 3),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.isSending
                      ? null
                      : () => widget.onSendGift!(gift),
                  child: Container(
                    width: double.infinity,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(4),
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0xFFFFF59D),
                          Color(0xFFFFD54F),
                          Color(0xFFFFC107),
                        ],
                      ),
                    ),
                    child: widget.isSending
                        ? const SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.5,
                              color: Colors.black,
                            ),
                          )
                        : Text(
                            widget.sendLabel,
                            style: const TextStyle(
                              color: Colors.black,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              height: 1.0,
                            ),
                          ),
                  ),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(1, 0, 1, 2),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      gift.name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 7.5,
                        fontWeight: FontWeight.bold,
                        height: 1.0,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Image.asset(
                          'assets/wallet/gift_sheet_coin.webp',
                          width: 9,
                          height: 9,
                          filterQuality: FilterQuality.high,
                          gaplessPlayback: true,
                          errorBuilder: (_, __, ___) => const Icon(
                            Iconsax.coin,
                            color: Colors.amber,
                            size: 7,
                          ),
                        ),
                        const SizedBox(width: 1),
                        Text(
                          NumberFormatter.format(gift.priceCoins),
                          style: const TextStyle(
                            color: Colors.amber,
                            fontSize: 7.5,
                            fontWeight: FontWeight.bold,
                            height: 1.0,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _EventGiftMarkerBadges extends StatelessWidget {
  const _EventGiftMarkerBadges({required this.markers});

  final Set<EventGiftMarkerKind> markers;

  @override
  Widget build(BuildContext context) {
    final ordered = <EventGiftMarkerKind>[
      if (markers.contains(EventGiftMarkerKind.cp)) EventGiftMarkerKind.cp,
      if (markers.contains(EventGiftMarkerKind.weeklyStar))
        EventGiftMarkerKind.weeklyStar,
      if (markers.contains(EventGiftMarkerKind.webview))
        EventGiftMarkerKind.webview,
    ];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final kind in ordered)
          Padding(
            padding: const EdgeInsets.only(left: 1),
            child: eventGiftMarkerBadge(kind),
          ),
      ],
    );
  }
}

({IconData icon, Color color, String label}) eventGiftMarkerStyle(
  EventGiftMarkerKind kind,
) {
  return switch (kind) {
    EventGiftMarkerKind.cp => (
      icon: Icons.favorite,
      color: const Color(0xFFFF69B4),
      label: 'CP',
    ),
    EventGiftMarkerKind.weeklyStar => (
      icon: Icons.star,
      color: const Color(0xFFFFD54F),
      label: 'Weekly Star',
    ),
    EventGiftMarkerKind.webview => (
      icon: Icons.flag,
      color: const Color(0xFF43A047),
      label: 'Event',
    ),
  };
}

Widget eventGiftMarkerBadge(EventGiftMarkerKind kind) {
  final style = eventGiftMarkerStyle(kind);
  return Container(
    width: 14,
    height: 14,
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.55),
      shape: BoxShape.circle,
      border: Border.all(color: style.color, width: 0.8),
    ),
    child: Icon(style.icon, size: 9, color: style.color),
  );
}

class EventGiftMarkerLegend extends StatelessWidget {
  const EventGiftMarkerLegend({super.key, required this.kinds});

  final Set<EventGiftMarkerKind> kinds;

  @override
  Widget build(BuildContext context) {
    final ordered = <EventGiftMarkerKind>[
      if (kinds.contains(EventGiftMarkerKind.cp)) EventGiftMarkerKind.cp,
      if (kinds.contains(EventGiftMarkerKind.weeklyStar))
        EventGiftMarkerKind.weeklyStar,
      if (kinds.contains(EventGiftMarkerKind.webview))
        EventGiftMarkerKind.webview,
    ];
    if (ordered.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: Row(
        children: [
          for (var i = 0; i < ordered.length; i++) ...[
            if (i > 0) const SizedBox(width: 12),
            Icon(
              eventGiftMarkerStyle(ordered[i]).icon,
              size: 11,
              color: eventGiftMarkerStyle(ordered[i]).color,
            ),
            const SizedBox(width: 3),
            Text(
              eventGiftMarkerStyle(ordered[i]).label,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.55),
                fontSize: 10,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
