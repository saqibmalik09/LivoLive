import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sk_live/core/l10n/l10n_ext.dart';
import 'package:sk_live/core/providers/auth_provider.dart';
import 'package:sk_live/core/providers/lucky_bag_provider.dart';
import 'package:sk_live/core/widgets/svga_player.dart';
import 'package:sk_live/features/home/presentation/widgets/lucky_bag/lucky_bag_assets.dart';
import 'package:sk_live/features/home/presentation/widgets/lucky_bag/lucky_bag_preview_bus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Room lucky-bag surface: right-rail timer, entrance/catch SVGA, GO preview,
/// and the congratulations claim card. Anyone in the broadcast can open.
class LuckyBagRoomOverlay extends ConsumerStatefulWidget {
  const LuckyBagRoomOverlay({super.key, required this.roomId});

  final String roomId;

  @override
  ConsumerState<LuckyBagRoomOverlay> createState() => _LuckyBagRoomOverlayState();
}

class _LuckyBagRoomOverlayState extends ConsumerState<LuckyBagRoomOverlay> {
  Timer? _tick;
  Timer? _entranceFallback;
  final Set<String> _seenBagIds = <String>{};
  bool _primed = false;
  String? _entranceBagId;
  String? _previewAfterEntrance;
  String? _previewBagId;
  String? _bannerBagId;
  Timer? _bannerTimer;
  bool _catchPlaying = false;
  bool _claiming = false;
  int? _wonCoins;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    LuckyBagPreviewBus.bagId.addListener(_onPreviewRequest);
    LuckyBagPreviewBus.sendBannerBagId.addListener(_onSendBanner);
    final joinId = LuckyBagPreviewBus.takeJoinFromBanner();
    if (joinId != null) {
      _entranceBagId = joinId;
      _previewAfterEntrance = joinId;
      _armEntranceFallback();
    }
  }

  @override
  void dispose() {
    LuckyBagPreviewBus.bagId.removeListener(_onPreviewRequest);
    LuckyBagPreviewBus.sendBannerBagId.removeListener(_onSendBanner);
    _tick?.cancel();
    _entranceFallback?.cancel();
    _bannerTimer?.cancel();
    super.dispose();
  }

  void _armEntranceFallback() {
    _entranceFallback?.cancel();
    _entranceFallback = Timer(const Duration(seconds: 6), _finishEntrance);
  }

  void _finishEntrance() {
    if (!mounted) return;
    _entranceFallback?.cancel();
    final nextPreview = _previewAfterEntrance;
    setState(() {
      _entranceBagId = null;
      _previewAfterEntrance = null;
      if (nextPreview != null) {
        _previewBagId = nextPreview;
        _wonCoins = null;
      }
    });
  }

  void _onPreviewRequest() {
    final id = LuckyBagPreviewBus.bagId.value;
    if (id == null || id.isEmpty || !mounted) return;
    LuckyBagPreviewBus.clear();
    if (luckyBagClaimedByMeNow(ref, widget.roomId, id)) return;
    setState(() {
      _previewBagId = id;
      _wonCoins = null;
    });
  }

  void _onSendBanner() {
    final id = LuckyBagPreviewBus.sendBannerBagId.value;
    if (id == null || id.isEmpty || !mounted) return;
    _playSendBanner(id);
    LuckyBagPreviewBus.clearSendBanner();
  }

  void _playSendBanner(String bagId) {
    _bannerTimer?.cancel();
    setState(() => _bannerBagId = bagId);
    _bannerTimer = Timer(const Duration(seconds: 8), () {
      if (mounted && _bannerBagId == bagId) {
        setState(() => _bannerBagId = null);
      }
    });
  }

  List<LuckyBagActiveBag> _live(
    List<LuckyBagActiveBag> bags, [
    Set<String> claimedIds = const <String>{},
  ]) {
    final now = DateTime.now().toUtc();
    return bags.where((bag) {
      if (claimedIds.contains(bag.id)) return false;
      if (bag.slotsLeft <= 0) return false;
      final expires = bag.expiresAt;
      if (expires != null && !expires.isAfter(now)) return false;
      return true;
    }).toList();
  }

  Set<String> _claimedIds() {
    return <String>{
      ...?ref.read(myClaimedLuckyBagIdsProvider(widget.roomId)).valueOrNull,
      ...ref.read(locallyClaimedLuckyBagIdsProvider),
    };
  }

  void _noteBags(List<LuckyBagActiveBag> live) {
    if (!_primed) {
      _seenBagIds.addAll(live.map((b) => b.id));
      _primed = true;
      return;
    }
    for (final bag in live) {
      if (_seenBagIds.add(bag.id)) {
        LuckyBagPreviewBus.sendBannerCoins = bag.totalCoins;
        LuckyBagPreviewBus.sendBannerRecipients = bag.recipientCount;
        setState(() {
          _entranceBagId = bag.id;
          _previewAfterEntrance = bag.id;
          _previewBagId = null;
          _wonCoins = null;
        });
        _playSendBanner(bag.id);
        _armEntranceFallback();
        break;
      }
    }
  }

  LuckyBagActiveBag? _bagById(List<LuckyBagActiveBag> live, String? id) {
    if (id == null) return null;
    for (final bag in live) {
      if (bag.id == id) return bag;
    }
    return null;
  }

  Future<void> _claim(LuckyBagActiveBag bag) async {
    if (_claiming) return;
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) return;
    if (!bag.isOpen) return;
    setState(() {
      _claiming = true;
      _catchPlaying = true;
    });
    final result = await LuckyBagService.claimBag(bag.id);
    if (!mounted) return;
    setState(() => _claiming = false);
    if (result['success'] == true) {
      markLuckyBagClaimedByMe(ref, widget.roomId, bag.id);
      ref.invalidate(userProfileProvider);
      setState(() => _wonCoins = (result['coins'] as num?)?.toInt() ?? 0);
    } else {
      final message = result['message']?.toString() ?? 'Claim failed';
      if (message.toLowerCase().contains('already claimed')) {
        markLuckyBagClaimedByMe(ref, widget.roomId, bag.id);
      }
      setState(() => _catchPlaying = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<List<LuckyBagActiveBag>>>(
      roomLuckyBagsProvider(widget.roomId),
      (prev, next) {
        final bags = next.valueOrNull;
        if (bags == null) return;
        _noteBags(_live(bags, _claimedIds()));
      },
    );
    final bagsAsync = ref.watch(roomLuckyBagsProvider(widget.roomId));
    final bags = bagsAsync.valueOrNull ?? const <LuckyBagActiveBag>[];
    final claimedIds = <String>{
      ...?ref.watch(myClaimedLuckyBagIdsProvider(widget.roomId)).valueOrNull,
      ...ref.watch(locallyClaimedLuckyBagIdsProvider),
    };
    final live = _live(bags, claimedIds);
    if (bagsAsync.hasValue && !_primed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _noteBags(live);
      });
    }

    final preview = _bagById(live, _previewBagId);
    final liveBanner = _bagById(live, _bannerBagId);
    final bannerBag = liveBanner ??
        (_bannerBagId == null
            ? null
            : LuckyBagActiveBag(
                id: _bannerBagId!,
                roomId: widget.roomId,
                senderId: '',
                scope: 'room',
                totalCoins: LuckyBagPreviewBus.sendBannerCoins,
                recipientCount: LuckyBagPreviewBus.sendBannerRecipients,
                claimedCount: 0,
                remainingCoins: LuckyBagPreviewBus.sendBannerCoins,
                status: 'active',
              ));
    final now = DateTime.now().toUtc();

    return Stack(
      fit: StackFit.expand,
      children: [
        if (_entranceBagId != null)
          Positioned.fill(
            child: IgnorePointer(
              child: RaveSVGAPlayer(
                resUrl: LuckyBagAssets.entranceSvga,
                fit: BoxFit.cover,
                repeat: false,
                onFinished: _finishEntrance,
              ),
            ),
          ),
        if (bannerBag != null)
          Positioned(
            top: MediaQuery.paddingOf(context).top + 4,
            left: 8,
            right: 8,
            child: _SendBanner(
              bag: bannerBag,
              onTap: () => setState(() {
                _previewBagId = bannerBag.id;
                _wonCoins = null;
              }),
            ),
          ),
        if (preview != null || _wonCoins != null)
          Positioned.fill(
            child: _PreviewLayer(
              bag: preview,
              now: now,
              catchPlaying: _catchPlaying,
              claiming: _claiming,
              wonCoins: _wonCoins,
              onClose: () => setState(() {
                _previewBagId = null;
                _wonCoins = null;
                _catchPlaying = false;
              }),
              onGo: preview == null ? null : () => _claim(preview),
              onCatchDone: () {
                if (mounted) setState(() => _catchPlaying = false);
              },
            ),
          ),
      ],
    );
  }
}

class _SendBanner extends StatelessWidget {
  const _SendBanner({required this.bag, required this.onTap});

  final LuckyBagActiveBag bag;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final coins = bag.totalCoins > 0
        ? bag.totalCoins
        : LuckyBagPreviewBus.sendBannerCoins;
    final count = bag.recipientCount > 0
        ? bag.recipientCount
        : LuckyBagPreviewBus.sendBannerRecipients;
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        height: 92,
        child: Stack(
          alignment: Alignment.center,
          children: [
            const Positioned.fill(
              child: RaveSVGAPlayer(
                resUrl: LuckyBagAssets.worldBannerSvga,
                fit: BoxFit.contain,
                repeat: true,
                filterQuality: FilterQuality.medium,
              ),
            ),
            if (coins > 0 || count > 0)
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.only(left: 92, right: 78),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '$coins',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 20,
                          shadows: [
                            Shadow(color: Colors.black54, blurRadius: 4),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4),
                      Image.asset(
                        'assets/rewards/lucky-bag/coin-1.webp',
                        width: 16,
                        height: 16,
                      ),
                      if (count > 0) ...[
                        const SizedBox(width: 6),
                        Text(
                          '×$count',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 20,
                            shadows: [
                              Shadow(color: Colors.black54, blurRadius: 4),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PreviewLayer extends StatelessWidget {
  const _PreviewLayer({
    required this.bag,
    required this.now,
    required this.catchPlaying,
    required this.claiming,
    required this.wonCoins,
    required this.onClose,
    required this.onGo,
    required this.onCatchDone,
  });

  final LuckyBagActiveBag? bag;
  final DateTime now;
  final bool catchPlaying;
  final bool claiming;
  final int? wonCoins;
  final VoidCallback onClose;
  final VoidCallback? onGo;
  final VoidCallback onCatchDone;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: 0.55),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: onClose,
              behavior: HitTestBehavior.opaque,
            ),
          ),
          if (catchPlaying)
            Positioned.fill(
              child: IgnorePointer(
                child: RaveSVGAPlayer(
                  resUrl: LuckyBagAssets.catchSvga,
                  fit: BoxFit.contain,
                  repeat: false,
                  onFinished: onCatchDone,
                ),
              ),
            ),
          if (wonCoins != null)
            _ResultCard(coins: wonCoins!, onClose: onClose)
          else if (bag != null)
            _PacketPreview(
              bag: bag!,
              now: now,
              claiming: claiming,
              onClose: onClose,
              onGo: onGo,
            ),
        ],
      ),
    );
  }
}

class _PacketPreview extends StatelessWidget {
  const _PacketPreview({
    required this.bag,
    required this.now,
    required this.claiming,
    required this.onClose,
    required this.onGo,
  });

  final LuckyBagActiveBag bag;
  final DateTime now;
  final bool claiming;
  final VoidCallback onClose;
  final VoidCallback? onGo;

  @override
  Widget build(BuildContext context) {
    final open = bag.isOpen;
    final label = open ? 'Go' : LuckyBagAssets.clock(bag.remainingUntilOpen(now));
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: () {},
          child: SizedBox(
            width: 280,
            height: 320,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Image.asset(
                  LuckyBagAssets.card,
                  width: 280,
                  height: 320,
                  fit: BoxFit.contain,
                ),
                Align(
                  alignment: const Alignment(0, 0.08),
                  child: GestureDetector(
                    onTap: open && !claiming ? onGo : null,
                    child: SizedBox(
                      width: 86,
                      height: 86,
                      child: Center(
                        child: claiming
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Text(
                                label,
                                style: TextStyle(
                                  color: const Color(0xFFE24A12),
                                  fontWeight: FontWeight.w900,
                                  fontSize: open ? 28 : 18,
                                ),
                              ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        IconButton(
          onPressed: onClose,
          icon: const Icon(Icons.close, color: Colors.white, size: 28),
        ),
      ],
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.coins, required this.onClose});

  final int coins;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          l10n.room_luckyBagCongrats,
          style: const TextStyle(
            color: Color(0xFFFFE7A3),
            fontSize: 26,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 10),
        GestureDetector(
          onTap: () {},
          child: SizedBox(
            width: 280,
            height: 260,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Image.asset(
                  LuckyBagAssets.receiveBg,
                  width: 280,
                  height: 260,
                  fit: BoxFit.contain,
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      l10n.room_luckyBagYouReceived,
                      style: const TextStyle(
                        color: Color(0xFF8A4B22),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Image.asset(
                          'assets/rewards/lucky-bag/coin-1.webp',
                          width: 28,
                          height: 28,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '$coins',
                          style: const TextStyle(
                            color: Color(0xFFE24A12),
                            fontSize: 42,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    GestureDetector(
                      onTap: onClose,
                      child: Container(
                        width: 160,
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(22),
                          gradient: const LinearGradient(
                            colors: [Color(0xFFFF8A3D), Color(0xFFE23B2F)],
                          ),
                        ),
                        child: Text(
                          l10n.common_ok,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      l10n.room_luckyBagDeposited,
                      style: const TextStyle(
                        color: Color(0xFF8A4B22),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        IconButton(
          onPressed: onClose,
          icon: const Icon(Icons.close, color: Colors.white),
        ),
      ],
    );
  }
}
