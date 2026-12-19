import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sk_live/core/providers/auth_provider.dart';
import 'package:sk_live/core/widgets/app_network_image.dart';
import 'package:sk_live/features/home/presentation/widgets/room_listing_cover_frame.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Host sheet: browse / buy / equip Cover Frame shop items onto this room.
class RoomCoverFrameSheet extends ConsumerStatefulWidget {
  const RoomCoverFrameSheet({
    super.key,
    required this.roomId,
    this.roomCoverUrl,
    this.onChanged,
  });

  final String roomId;
  final String? roomCoverUrl;
  final VoidCallback? onChanged;

  /// Full next screen from room tools / interactive play.
  static Future<void> show(
    BuildContext context, {
    required String roomId,
    String? roomCoverUrl,
    VoidCallback? onChanged,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RoomCoverFrameSheet(
          roomId: roomId,
          roomCoverUrl: roomCoverUrl,
          onChanged: onChanged,
        ),
      ),
    );
  }

  @override
  ConsumerState<RoomCoverFrameSheet> createState() =>
      _RoomCoverFrameSheetState();
}

class _RoomCoverFrameSheetState extends ConsumerState<RoomCoverFrameSheet> {
  static const _ink = Color(0xFF0F3D38);
  static const _inkMuted = Color(0xFF4A7A72);

  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _activeItemId;
  List<_CoverFrameRow> _rows = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final client = Supabase.instance.client;
      final uid = client.auth.currentUser?.id;
      final catalog = await client
          .from('shop_items')
          .select(
            'id, name, image_url, svga_url, price_coins, duration_days, '
            'badge_tag, display_label, is_for_sale, is_active, '
            'shop_categories!inner(name)',
          )
          .eq('is_active', true)
          .ilike('shop_categories.name', '%cover frame%')
          .order('price_coins', ascending: true);

      final inv = uid == null
          ? <dynamic>[]
          : await client
                .from('user_inventory')
                .select(
                  'id, item_id, expires_at, is_equipped, '
                  'shop_items(id, name, image_url, svga_url, price_coins, '
                  'duration_days, badge_tag, display_label, '
                  'shop_categories(name))',
                )
                .eq('user_id', uid);

      final room = await client
          .from('rooms')
          .select('cover_frame_item_id, cover_frame_url, cover_frame_expires_at')
          .eq('id', widget.roomId)
          .maybeSingle();

      _activeItemId = room?['cover_frame_item_id']?.toString();
      final ownedByItem = <String, Map<String, dynamic>>{};
      for (final raw in inv) {
        final row = Map<String, dynamic>.from(raw as Map);
        final shop = row['shop_items'];
        final cat =
            (shop is Map
                    ? shop['shop_categories']
                    : null)
                is Map
            ? ((shop as Map)['shop_categories'] as Map)['name']
                      ?.toString()
                      .toLowerCase() ??
                  ''
            : '';
        if (!cat.contains('cover frame')) continue;
        final itemId = row['item_id']?.toString() ?? '';
        if (itemId.isEmpty) continue;
        ownedByItem[itemId] = row;
      }

      final rows = <_CoverFrameRow>[];
      for (final raw in catalog as List) {
        final item = Map<String, dynamic>.from(raw as Map);
        final id = item['id']?.toString() ?? '';
        if (id.isEmpty) continue;
        final owned = ownedByItem.remove(id);
        rows.add(
          _CoverFrameRow(
            itemId: id,
            inventoryId: owned?['id']?.toString(),
            name:
                (item['display_label'] ?? item['name'])?.toString() ?? 'Frame',
            imageUrl: item['image_url']?.toString() ?? '',
            svgaUrl: item['svga_url']?.toString() ?? '',
            tag: item['badge_tag']?.toString(),
            priceCoins: (item['price_coins'] as num?)?.toInt() ?? 0,
            durationDays: (item['duration_days'] as num?)?.toInt() ?? 0,
            owned: owned != null,
            equipped: _activeItemId == id,
            expiresAt: owned?['expires_at']?.toString(),
            forSale: item['is_for_sale'] == true,
          ),
        );
      }
      // Owned frames no longer in active catalog still show so host can equip.
      for (final owned in ownedByItem.values) {
        final shop = Map<String, dynamic>.from(
          (owned['shop_items'] as Map?) ?? const {},
        );
        final id = shop['id']?.toString() ?? owned['item_id']?.toString() ?? '';
        if (id.isEmpty) continue;
        rows.add(
          _CoverFrameRow(
            itemId: id,
            inventoryId: owned['id']?.toString(),
            name:
                (shop['display_label'] ?? shop['name'])?.toString() ?? 'Frame',
            imageUrl: shop['image_url']?.toString() ?? '',
            svgaUrl: shop['svga_url']?.toString() ?? '',
            tag: shop['badge_tag']?.toString(),
            priceCoins: (shop['price_coins'] as num?)?.toInt() ?? 0,
            durationDays: (shop['duration_days'] as num?)?.toInt() ?? 0,
            owned: true,
            equipped: _activeItemId == id,
            expiresAt: owned['expires_at']?.toString(),
            forSale: false,
          ),
        );
      }

      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  String _durationLabel(int days) {
    if (days <= 0) return 'Permanent';
    if (days == 1) return '1 day';
    if (days == 7) return '7 days';
    if (days == 30) return '30 days';
    return '$days days';
  }

  Future<void> _purchaseAndEquip(_CoverFrameRow row) async {
    if (_busy) return;
    setState(() => _busy = true);
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      final client = Supabase.instance.client;
      if (!row.owned) {
        final res = await client.rpc(
          'purchase_shop_item',
          params: {'p_item_id': row.itemId},
        );
        if (res is Map && res['success'] != true) {
          throw Exception(res['message'] ?? 'Purchase failed');
        }
        container.invalidate(userProfileProvider);
      }

      final uid = client.auth.currentUser?.id;
      if (uid == null) throw Exception('Not signed in');

      // Resolve inventory id after purchase.
      String? invId = row.inventoryId;
      if (invId == null || invId.isEmpty) {
        final inv = await client
            .from('user_inventory')
            .select('id')
            .eq('user_id', uid)
            .eq('item_id', row.itemId)
            .order('created_at', ascending: false)
            .limit(1)
            .maybeSingle();
        invId = inv?['id']?.toString();
      }
      if (invId == null || invId.isEmpty) {
        throw Exception('Inventory item missing after purchase');
      }

      final apply = await client.rpc(
        'apply_room_cover_frame',
        params: {
          'p_room_id': widget.roomId,
          'p_inventory_id': invId,
        },
      );
      if (apply is Map && apply['success'] != true) {
        throw Exception(apply['message'] ?? 'Equip failed');
      }

      try {
        widget.onChanged?.call();
      } catch (e) {
        debugPrint('[CoverFrame] onChanged failed: $e');
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cover frame applied'),
          backgroundColor: Color(0xFF0F3D38),
        ),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$e'),
          backgroundColor: Colors.redAccent,
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clear() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final res = await Supabase.instance.client.rpc(
        'clear_room_cover_frame',
        params: {'p_room_id': widget.roomId},
      );
      if (res is Map && res['success'] != true) {
        throw Exception(res['message'] ?? 'Clear failed');
      }
      try {
        widget.onChanged?.call();
      } catch (e) {
        debugPrint('[CoverFrame] onChanged failed: $e');
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cover frame removed'),
          backgroundColor: Color(0xFF0F3D38),
        ),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e'), backgroundColor: Colors.redAccent),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      backgroundColor: const Color(0xFFEEF9F5),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xFF0FAE9A),
              Color(0xFF5FCBBA),
              Color(0xFFC9EEE4),
              Color(0xFFEEF9F5),
              Color(0xFFFFFFFF),
            ],
            stops: [0.0, 0.14, 0.34, 0.62, 1.0],
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 12, 0),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.arrow_back_ios_new_rounded),
                      color: Colors.white,
                    ),
                    const Expanded(
                      child: Text(
                        'Cover frame',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (_activeItemId != null)
                      TextButton(
                        onPressed: _busy ? null : _clear,
                        child: const Text(
                          'Remove',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Text(
                  'Pick a frame for your Hot / Room listing. Equipped shows for everyone.',
                  style: TextStyle(
                    color: Color(0xE6FFFFFF),
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    height: 1.25,
                  ),
                ),
              ),
              Expanded(
                child: Container(
                  width: double.infinity,
                  decoration: const BoxDecoration(
                    color: Color(0xFFF7FFFC),
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(22),
                    ),
                  ),
                  padding: EdgeInsets.fromLTRB(14, 14, 14, bottomInset + 12),
                  child: _loading
                      ? const Center(
                          child: CircularProgressIndicator(color: _ink),
                        )
                      : _error != null
                      ? Center(
                          child: Text(
                            _error!,
                            style: const TextStyle(color: Colors.redAccent),
                          ),
                        )
                      : _rows.isEmpty
                      ? const Center(
                          child: Text(
                            'No cover frames yet. Add them in Admin → Cover Frames.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: _inkMuted),
                          ),
                        )
                      : GridView.builder(
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisSpacing: 10,
                            crossAxisSpacing: 10,
                            childAspectRatio: 0.78,
                          ),
                          itemCount: _rows.length,
                          itemBuilder: (context, index) {
                            final row = _rows[index];
                            return _CoverFrameTile(
                              row: row,
                              roomCoverUrl: widget.roomCoverUrl,
                              durationLabel: _durationLabel(row.durationDays),
                              busy: _busy,
                              onTap: () => _purchaseAndEquip(row),
                            );
                          },
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CoverFrameRow {
  const _CoverFrameRow({
    required this.itemId,
    required this.name,
    required this.imageUrl,
    required this.svgaUrl,
    required this.priceCoins,
    required this.durationDays,
    required this.owned,
    required this.equipped,
    required this.forSale,
    this.inventoryId,
    this.tag,
    this.expiresAt,
  });

  final String itemId;
  final String? inventoryId;
  final String name;
  final String imageUrl;
  final String svgaUrl;
  final String? tag;
  final int priceCoins;
  final int durationDays;
  final bool owned;
  final bool equipped;
  final bool forSale;
  final String? expiresAt;
}

class _CoverFrameTile extends StatelessWidget {
  const _CoverFrameTile({
    required this.row,
    required this.durationLabel,
    required this.busy,
    required this.onTap,
    this.roomCoverUrl,
  });

  final _CoverFrameRow row;
  final String durationLabel;
  final bool busy;
  final VoidCallback onTap;
  final String? roomCoverUrl;

  @override
  Widget build(BuildContext context) {
    final priceText = row.owned
        ? (row.equipped ? 'In use' : 'Equip')
        : (row.priceCoins <= 0 ? 'Free · Get' : '${row.priceCoins} · Buy');

    return Material(
      color: Colors.white,
      elevation: row.equipped ? 2 : 0,
      shadowColor: const Color(0x330FAE9A),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: row.equipped
              ? const Color(0xFF0FAE9A)
              : const Color(0x220FAE9A),
          width: row.equipped ? 2 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: busy ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
          child: Column(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: ColoredBox(
                    color: const Color(0xFF1A0A2E),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (roomCoverUrl != null && roomCoverUrl!.isNotEmpty)
                          AppNetworkImage(
                            imageUrl: roomCoverUrl!,
                            fit: BoxFit.cover,
                          ),
                        if (row.imageUrl.isNotEmpty || row.svgaUrl.isNotEmpty)
                          RoomListingCoverFrame(
                            frameUrl: row.imageUrl.isNotEmpty
                                ? row.imageUrl
                                : null,
                            svgaUrl: row.svgaUrl.isNotEmpty
                                ? row.svgaUrl
                                : null,
                            tag: row.tag,
                            scale: 1.08,
                          ),
                        if (row.equipped)
                          Positioned(
                            top: 6,
                            right: 6,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0FAE9A),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Text(
                                'EQUIPPED',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                row.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFF0F3D38),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                durationLabel,
                style: const TextStyle(
                  color: Color(0xFF4A7A72),
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                priceText,
                style: TextStyle(
                  color: row.equipped
                      ? const Color(0xFF0FAE9A)
                      : const Color(0xFF0F3D38),
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
