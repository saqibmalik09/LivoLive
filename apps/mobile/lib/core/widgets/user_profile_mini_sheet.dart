import 'dart:async';

import 'package:country_picker/country_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:sk_live/core/providers/profile_provider.dart';
import 'package:sk_live/core/providers/vip_provider.dart';
import 'package:sk_live/core/router/app_router.dart';
import 'package:sk_live/core/theme/app_colors.dart';
import 'package:sk_live/core/util/app_image_cache.dart';
import 'package:sk_live/core/util/display_user_id.dart';
import 'package:sk_live/core/util/media_url_util.dart';
import 'package:sk_live/core/widgets/fast_circle_avatar.dart';
import 'package:sk_live/core/widgets/follow_relationship_button.dart';
import 'package:sk_live/core/widgets/profile_titles_medals_row.dart';
import 'package:sk_live/core/widgets/svga_player.dart';
import 'package:sk_live/core/widgets/user_member_identity.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class UserProfileMiniRoomActions {
  const UserProfileMiniRoomActions({
    this.onMute,
    this.onBanChat,
    this.onStandUp,
    this.onKick,
    this.onSayHi,
    this.onReminder,
    this.onSendGift,
    this.showMute = false,
    this.showBanChat = false,
    this.showStandUp = false,
    this.showKick = false,
    this.forceModRow = false,
  });

  final VoidCallback? onMute;
  final VoidCallback? onBanChat;
  final VoidCallback? onStandUp;
  final VoidCallback? onKick;
  final void Function(String username)? onSayHi;
  final void Function(String username)? onReminder;
  final VoidCallback? onSendGift;

  final bool showMute;
  final bool showBanChat;
  final bool showStandUp;
  final bool showKick;
  final bool forceModRow;

  bool get hasModRow =>
      forceModRow || showMute || showBanChat || showStandUp || showKick;
}

class UserProfileMiniSheet {
  UserProfileMiniSheet._();

  static Future<void> show(
    BuildContext context,
    String userId, {
    VoidCallback? onSendGift,
    VoidCallback? onMention,
    UserProfileMiniRoomActions? roomActions,
  }) {
    if (userId.isEmpty) return Future.value();

    // Warm profile + card media while the sheet animates open (cuts SVGA wait).
    final container = ProviderScope.containerOf(context);
    unawaited(
      container.read(equippedProfileCardMediaProvider(userId).future).then(
        prefetchVipCardMedia,
      ),
    );
    unawaited(
      container.read(publicUserProfileProvider(userId).future).then((user) {
        final level = (user?['vip_level'] as num?)?.toInt() ?? 0;
        if (level <= 0) return;
        unawaited(
          container
              .read(vipCardMediaProvider(level).future)
              .then(prefetchVipCardMedia),
        );
      }),
    );

    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: false,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      isDismissible: true,
      enableDrag: true,
      clipBehavior: Clip.none,
      sheetAnimationStyle: const AnimationStyle(
        duration: Duration(milliseconds: 140),
        reverseDuration: Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeIn,
      ),
      builder: (ctx) {
        final h = MediaQuery.sizeOf(ctx).height;
        final bottomInset = MediaQuery.paddingOf(ctx).bottom;
        return Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: h * 0.88),
            child: Material(
              color: Colors.transparent,
              clipBehavior: Clip.none,
              child: _UserProfileMiniSheetBody(
                userId: userId,
                onSendGift: onSendGift ?? roomActions?.onSendGift,
                onMention: onMention,
                roomActions: roomActions,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _UserProfileMiniSheetBody extends ConsumerStatefulWidget {
  const _UserProfileMiniSheetBody({
    required this.userId,
    this.onSendGift,
    this.onMention,
    this.roomActions,
  });

  final String userId;
  final VoidCallback? onSendGift;
  final VoidCallback? onMention;
  final UserProfileMiniRoomActions? roomActions;

  @override
  ConsumerState<_UserProfileMiniSheetBody> createState() =>
      _UserProfileMiniSheetBodyState();
}

class _UserProfileMiniSheetBodyState
    extends ConsumerState<_UserProfileMiniSheetBody> {
  static const double _avatarRadius = 30;

  @override
  void initState() {
    super.initState();
    // Start card fetch immediately — do not wait for profile paint.
    unawaited(
      ref.read(equippedProfileCardMediaProvider(userId).future).then(
        prefetchVipCardMedia,
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(recordProfileVisit(widget.userId));
    });
  }

  String get userId => widget.userId;

  String _flagEmoji(String? countryCode) {
    if (countryCode == null || countryCode.isEmpty) return '';
    try {
      return Country.parse(countryCode).flagEmoji;
    } catch (_) {
      return '';
    }
  }

  void _openFullProfile(BuildContext context) {
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    router.push(AppRouter.userProfile, extra: userId);
  }

  void _runAfterSheetClose(VoidCallback? action) {
    if (action == null) return;
    Navigator.of(context).pop();
    Future<void>.delayed(const Duration(milliseconds: 120), action);
  }

  @override
  Widget build(BuildContext context) {
    final userAsync = ref.watch(publicUserProfileProvider(userId));

    final earlyCard =
        ref.watch(equippedProfileCardMediaProvider(userId)).valueOrNull;

    return userAsync.when(
      skipLoadingOnReload: true,
      skipLoadingOnRefresh: true,
      loading: () => _OuterCard(
        expectVipCard: earlyCard?.hasAny == true,
        vipCard: earlyCard,
        child: const SizedBox(
          height: 160,
          child: Center(
            child: CircularProgressIndicator(
              color: AppColors.primary,
              strokeWidth: 2.5,
            ),
          ),
        ),
      ),
      data: (user) {
        if (user == null) {
          return _OuterCard(
            child: const Padding(
              padding: EdgeInsets.all(32),
              child: Text(
                'User not found',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ),
          );
        }
        return _buildContent(context, user);
      },
      error: (e, _) => _OuterCard(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            e.toString(),
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.textSecondary),
          ),
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context, Map<String, dynamic> user) {
    final vipLevel = (user['vip_level'] as num?)?.toInt() ?? 0;
    final username = user['username']?.toString() ?? 'User';
    final avatarUrl = user['avatar_url']?.toString();
    final gender = user['gender']?.toString();
    final countryCode = user['country_code']?.toString();
    final flag = _flagEmoji(countryCode);
    final shortId = displayUserId(user);
    final currentUid = Supabase.instance.client.auth.currentUser?.id;
    final isSelf = currentUid != null && currentUid == userId;
    final cpData = user['cp_data'] is Map
        ? Map<String, dynamic>.from(user['cp_data'] as Map)
        : null;
    final family = user['family'] is Map
        ? Map<String, dynamic>.from(user['family'] as Map)
        : null;
    final familyName = family?['name']?.toString().trim() ?? '';

    // Equipped wins; while equipped is still loading, show pack card immediately
    // so the sheet is not blocked on the inventory round-trip.
    final equippedCard = ref.watch(equippedProfileCardMediaProvider(userId));
    final packCard = vipLevel > 0
        ? ref.watch(vipCardMediaProvider(vipLevel))
        : const AsyncValue<VipCardMedia?>.data(null);
    final VipCardMedia? vipCard;
    if (equippedCard.valueOrNull?.hasAny == true) {
      vipCard = equippedCard.valueOrNull;
    } else if (equippedCard.isLoading) {
      vipCard = packCard.valueOrNull;
    } else {
      vipCard = packCard.valueOrNull;
    }
    if (vipCard != null) prefetchVipCardMedia(vipCard);

    final hasVipCard = vipCard?.hasAny == true;
    // VIP users never flash the plain cream card while media catches up.
    final expectVipCard = vipLevel > 0 || hasVipCard;

    return _OuterCard(
      expectVipCard: expectVipCard,
      vipCard: vipCard,
      topTrailing: _HeaderIconButton(
        icon: Icons.more_horiz_rounded,
        color: AppColors.textSecondary,
        onTap: () => _openFullProfile(context),
      ),
      child: Padding(
        // Extra top inset so avatar / name sit inside the VIP frame hole.
        padding: EdgeInsets.fromLTRB(16, expectVipCard ? 36 : 22, 16, 14),
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                onTap: () => _openFullProfile(context),
                child: UserFramedAvatar(
                  userId: userId,
                  avatarUrl: avatarUrl,
                  radius: _avatarRadius,
                  frameScale: 1.55,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (flag.isNotEmpty) ...[
                    Text(flag, style: const TextStyle(fontSize: 14, height: 1)),
                    const SizedBox(width: 5),
                  ],
                  const Text('🌸', style: TextStyle(fontSize: 11, height: 1)),
                  const SizedBox(width: 3),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 200),
                    child: Text(
                      username,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        fontStyle: FontStyle.italic,
                        letterSpacing: 0.15,
                      ),
                    ),
                  ),
                  const SizedBox(width: 3),
                  const Text('🌸', style: TextStyle(fontSize: 11, height: 1)),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (gender != null && gender.isNotEmpty) ...[
                    _GenderMark(gender: gender),
                    const SizedBox(width: 8),
                  ],
                  _IdCopyRow(id: shortId),
                ],
              ),
              const SizedBox(height: 10),
              ProfileTitlesMedalsRow(
                userId: userId,
                compact: true,
                includeLevelBadges: true,
                includeTitles: false,
                includeMedals: false,
                alignStart: true,
              ),
              const SizedBox(height: 12),
              _MiniCpBanner(
                username: username,
                avatarUrl: avatarUrl,
                cpData: cpData,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _MiniStatusTile(
                      label: familyName.isNotEmpty ? familyName : 'No Family',
                      empty: familyName.isEmpty,
                      colors: const [Color(0xFF90CAF9), Color(0xFF1565C0)],
                      backgroundAsset: 'assets/social/family_card_bg.webp',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _MiniStatusTile(
                      label: vipLevel > 0 ? 'VIP $vipLevel' : 'No VIP',
                      empty: vipLevel <= 0,
                      colors: const [Color(0xFFFFE082), Color(0xFFFF8F00)],
                      backgroundAsset: 'assets/social/vip_card_bg.webp',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (!isSelf) _buildActionRows(username),
              if (isSelf)
                _RefActionTile(
                  icon: Iconsax.home,
                  label: 'Home',
                  color: const Color(0xFF64B5F6),
                  onTap: () => _openFullProfile(context),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActionRows(String profileUsername) {
    final actions = widget.roomActions;
    final showMod = actions?.hasModRow == true;
    final name = profileUsername.trim();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showMod) ...[
          Row(
            children: [
              Expanded(
                child: _RefActionTile(
                  icon: Icons.mic_off_rounded,
                  label: 'Mute',
                  color: const Color(0xFFFF5C8A),
                  enabled: actions?.showMute == true && actions?.onMute != null,
                  onTap: () => _runAfterSheetClose(actions?.onMute),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _RefActionTile(
                  icon: Icons.chat_bubble_outline_rounded,
                  label: 'Ban Chat',
                  color: const Color(0xFF81D4FA),
                  enabled:
                      actions?.showBanChat == true &&
                      actions?.onBanChat != null,
                  onTap: () => _runAfterSheetClose(actions?.onBanChat),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _RefActionTile(
                  icon: Icons.event_seat_outlined,
                  label: 'Stand Up',
                  color: const Color(0xFF81D4FA),
                  enabled:
                      actions?.showStandUp == true &&
                      actions?.onStandUp != null,
                  onTap: () => _runAfterSheetClose(actions?.onStandUp),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _RefActionTile(
                  icon: Icons.pan_tool_alt_outlined,
                  label: 'Kick Out',
                  color: const Color(0xFF81D4FA),
                  enabled: actions?.showKick == true && actions?.onKick != null,
                  onTap: () => _runAfterSheetClose(actions?.onKick),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        Row(
          children: [
            Expanded(
              child: _RefActionTile(
                icon: Icons.chat_bubble_rounded,
                label: 'Say hi',
                color: const Color(0xFF66BB6A),
                onTap: name.isEmpty
                    ? null
                    : () => _runAfterSheetClose(() {
                        if (actions?.onSayHi != null) {
                          actions!.onSayHi!(name);
                        } else if (widget.onMention != null) {
                          widget.onMention!();
                        }
                      }),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Center(
                child: FollowRelationshipButton(
                  targetUserId: userId,
                  compact: true,
                  onDarkBackground: false,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: _RefActionTile(
                icon: Icons.alternate_email_rounded,
                label: 'Reminder',
                color: const Color(0xFFFFCA28),
                onTap: name.isEmpty
                    ? null
                    : () => _runAfterSheetClose(() {
                        if (actions?.onReminder != null) {
                          actions!.onReminder!(name);
                        } else if (widget.onMention != null) {
                          widget.onMention!();
                        }
                      }),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: _RefActionTile(
                icon: Icons.card_giftcard_rounded,
                label: 'Send Gift',
                color: const Color(0xFFFFB74D),
                onTap: () => _runAfterSheetClose(
                  widget.onSendGift ?? actions?.onSendGift,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _OuterCard extends StatelessWidget {
  const _OuterCard({
    required this.child,
    this.topTrailing,
    this.vipCard,
    this.expectVipCard = false,
  });

  final Widget child;
  final Widget? topTrailing;
  /// Equipped / VIP pack profile-card — full modal art with content on top.
  final VipCardMedia? vipCard;
  /// True when this user is VIP / has a card — never show the plain cream card.
  final bool expectVipCard;

  static const _radius = BorderRadius.vertical(top: Radius.circular(28));
  /// Room for crown / wings above the card — must stay visible (no top crop).
  static const double _wingOverflow = 96;

  static const _cream = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      Color(0xFFFFE0B2),
      Color(0xFFFFF3E0),
      Color(0xFFFFFFFF),
      Color(0xFFFFFFFF),
    ],
    stops: [0.0, 0.16, 0.34, 1.0],
  );

  /// Warm VIP chrome while art loads — avoid muddy dark that dulls the SVGA.
  static const _vipPending = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      Color(0xFF5C3D1A),
      Color(0xFF4A2F14),
      Color(0xFF3A2410),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final hasVipArt = vipCard?.hasAny == true;
    final useVipChrome = expectVipCard || hasVipArt;

    return Padding(
      // Leave headroom so wing/crown ornaments are not clipped by the sheet.
      padding: EdgeInsets.only(top: useVipChrome ? _wingOverflow : 0),
      child: SizedBox(
        width: double.infinity,
        child: Stack(
          alignment: Alignment.topCenter,
          clipBehavior: Clip.none,
          children: [
            // Plain cream ONLY for non-VIP. VIP waits on dark chrome / art.
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: _radius,
                  gradient: useVipChrome ? _vipPending : _cream,
                ),
              ),
            ),
            // VIP Card art — full sheet size behind profile contents.
            if (hasVipArt)
              Positioned(
                top: -_wingOverflow,
                left: 0,
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  child: _VipCardArtFill(vipCard: vipCard!),
                ),
              ),
            // Profile contents on top of the VIP card.
            ClipRRect(
              borderRadius: _radius,
              child: child,
            ),
            if (topTrailing != null)
              Positioned(
                top: useVipChrome ? 14 : 10,
                right: 12,
                child: topTrailing!,
              ),
          ],
        ),
      ),
    );
  }
}

/// Full-bleed VIP card art. Static image paints first; SVGA mounts after the
/// first frame (and uses [SvgaCache]) so the sheet opens without waiting.
class _VipCardArtFill extends StatefulWidget {
  const _VipCardArtFill({required this.vipCard});

  final VipCardMedia vipCard;

  /// Width already correct — do not touch X.
  static const double _zoomX = 1.20;

  /// Height stretch (width unchanged). +0.05 (~5 points) vs prior 1.15.
  static const double _zoomY = 1.20;

  /// Saturation + brightness lift so gold/SVGA frames do not look washed out.
  static const List<double> _vividColorMatrix = <double>[
    // R
    1.22, -0.06, -0.04, 0, 14,
    // G
    -0.05, 1.18, -0.03, 0, 12,
    // B
    -0.04, -0.05, 1.14, 0, 8,
    // A
    0, 0, 0, 1, 0,
  ];

  @override
  State<_VipCardArtFill> createState() => _VipCardArtFillState();
}

class _VipCardArtFillState extends State<_VipCardArtFill> {
  String get _rawSvga => widget.vipCard.svgaUrl?.trim() ?? '';
  String get _rawImage => widget.vipCard.imageUrl?.trim() ?? '';

  String get _svgaUrl {
    if (_rawSvga.isNotEmpty) return _rawSvga;
    return MediaUrlUtil.isSvgaUrl(_rawImage) ? _rawImage : '';
  }

  String get _imageUrl {
    if (_rawImage.isEmpty || MediaUrlUtil.isSvgaUrl(_rawImage)) return '';
    return _rawImage;
  }

  @override
  void initState() {
    super.initState();
    // Warm cache in parallel — never block mounting the player on load.
    prefetchVipCardMedia(widget.vipCard);
  }

  @override
  void didUpdateWidget(covariant _VipCardArtFill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.vipCard.svgaUrl != widget.vipCard.svgaUrl ||
        oldWidget.vipCard.imageUrl != widget.vipCard.imageUrl) {
      prefetchVipCardMedia(widget.vipCard);
    }
  }

  @override
  Widget build(BuildContext context) {
    final imageUrl = _imageUrl;
    final svgaUrl = _svgaUrl;

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        if (!w.isFinite || !h.isFinite || w <= 0 || h <= 0) {
          return const SizedBox.shrink();
        }
        final canvas = Size(w, h);
        final dpr = MediaQuery.devicePixelRatioOf(context);
        final cacheW = (w * dpr).round().clamp(180, 1200);

        // Clip.none — crown/wings must paint into the wing overflow above.
        return ColorFiltered(
          colorFilter: const ColorFilter.matrix(_VipCardArtFill._vividColorMatrix),
          child: Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.none,
            children: [
              // Static preview while SVGA downloads (not the old cream card).
              if (imageUrl.isNotEmpty)
                Positioned.fill(
                  child: _zoomedFill(
                    child: _staticCardMedia(imageUrl, w, h, cacheW),
                  ),
                ),
              // Always mount when URL exists — gating on cache warm hid SVGA.
              if (svgaUrl.isNotEmpty)
                Positioned.fill(
                  child: _zoomedFill(
                    child: SizedBox(
                      width: w,
                      height: h,
                      child: RaveSVGAPlayer(
                        resUrl: svgaUrl,
                        fit: BoxFit.fill,
                        preferredSize: canvas,
                        repeat: true,
                        filterQuality: FilterQuality.high,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _zoomedFill({required Widget child}) {
    // topCenter: keep crown in the wing overflow; Clip.none lets it show.
    return Transform(
      alignment: Alignment.topCenter,
      transform: Matrix4.diagonal3Values(
        _VipCardArtFill._zoomX,
        _VipCardArtFill._zoomY,
        1,
      ),
      child: child,
    );
  }

  Widget _staticCardMedia(String url, double w, double h, int cacheW) {
    if (MediaUrlUtil.isSvgUrl(url)) {
      return SvgPicture.network(
        url,
        width: w,
        height: h,
        fit: BoxFit.fill,
        placeholderBuilder: (_) => const SizedBox.shrink(),
      );
    }
    return CachedNetworkImage(
      cacheManager: AppImageCache.manager,
      imageUrl: url,
      width: w,
      height: h,
      memCacheWidth: cacheW,
      fit: BoxFit.fill,
      alignment: Alignment.center,
      fadeInDuration: Duration.zero,
      fadeOutDuration: Duration.zero,
      placeholder: (_, _) => const SizedBox.shrink(),
      errorWidget: (_, _, _) => const SizedBox.shrink(),
    );
  }
}

class _HeaderIconButton extends StatelessWidget {
  const _HeaderIconButton({
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.primary.withValues(alpha: 0.08),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(7),
          child: Icon(icon, size: 18, color: color),
        ),
      ),
    );
  }
}

class _GenderMark extends StatelessWidget {
  const _GenderMark({required this.gender});

  final String gender;

  @override
  Widget build(BuildContext context) {
    final isMale = gender.toLowerCase() == 'male';
    final color = isMale ? const Color(0xFF2563EB) : const Color(0xFFEC4899);
    return Container(
      width: 20,
      height: 20,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      alignment: Alignment.center,
      child: Icon(
        isMale ? Icons.male_rounded : Icons.female_rounded,
        size: 14,
        color: Colors.white,
      ),
    );
  }
}

class _IdCopyRow extends StatelessWidget {
  const _IdCopyRow({required this.id});

  final String id;

  static const _orange = Color(0xFFF97316);
  static const _ink = Color(0xFF8D6E3B);

  Future<void> _copy(BuildContext context) async {
    if (id.isEmpty || id == '—') return;
    await Clipboard.setData(ClipboardData(text: id));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('ID copied'),
        duration: Duration(seconds: 1),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => _copy(context),
      behavior: HitTestBehavior.opaque,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: _orange,
              borderRadius: BorderRadius.circular(4),
            ),
            child: const Text(
              'ID',
              style: TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.w800,
                height: 1.1,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            id,
            style: const TextStyle(
              color: _ink,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 4),
          const Icon(Icons.copy_outlined, size: 14, color: _ink),
        ],
      ),
    );
  }
}

class _MiniCpBanner extends StatelessWidget {
  const _MiniCpBanner({
    required this.username,
    required this.avatarUrl,
    required this.cpData,
  });

  final String username;
  final String? avatarUrl;
  final Map<String, dynamic>? cpData;

  @override
  Widget build(BuildContext context) {
    final partner = cpData?['partner'] is Map
        ? Map<String, dynamic>.from(cpData!['partner'] as Map)
        : null;
    final days = (cpData?['days'] as num?)?.toInt() ?? 0;

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: AspectRatio(
        aspectRatio: 984 / 342,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            const Positioned.fill(
              child: Image(
                image: AssetImage('assets/social/cp_card_bg.webp'),
                fit: BoxFit.fill,
              ),
            ),
            Align(
              alignment: Alignment.center,
              child: _CpHeart(days: days),
            ),
            Positioned(
              left: 18,
              right: 18,
              bottom: 12,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  _CpAvatar(name: username, avatarUrl: avatarUrl),
                  const Spacer(),
                  const SizedBox(width: 88),
                  const Spacer(),
                  _CpAvatar(
                    name: partner?['username']?.toString() ?? '',
                    avatarUrl: partner?['avatar_url']?.toString(),
                    empty: partner == null,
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

class _CpHeart extends StatelessWidget {
  const _CpHeart({required this.days});

  final int days;

  static const double _size = 104;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: _size,
      height: _size,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          const Image(
            image: AssetImage('assets/social/cp_heart_badge.webp'),
            width: _size,
            height: _size,
            fit: BoxFit.contain,
          ),
          // Crown/wings sit above the pink heart; keep the count in that disc.
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              '$days\nDay',
              textAlign: TextAlign.center,
              maxLines: 2,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 8,
                fontWeight: FontWeight.w800,
                height: 1.05,
                shadows: [
                  Shadow(color: Color(0x99000000), blurRadius: 4),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CpAvatar extends StatelessWidget {
  const _CpAvatar({
    required this.name,
    this.avatarUrl,
    this.empty = false,
  });

  final String name;
  final String? avatarUrl;
  final bool empty;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (empty || avatarUrl == null || avatarUrl!.isEmpty)
          Image.asset(
            'assets/social/cp_avatar_empty.webp',
            width: 52,
            height: 52,
            fit: BoxFit.contain,
          )
        else
          FastCircleAvatar(
            radius: 26,
            imageUrl: avatarUrl,
            backgroundColor: Colors.white,
          ),
        const SizedBox(height: 4),
        SizedBox(
          width: 72,
          child: Text(
            empty ? '' : name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFFAD1457),
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _MiniStatusTile extends StatelessWidget {
  const _MiniStatusTile({
    required this.label,
    required this.empty,
    required this.colors,
    this.backgroundAsset,
  });

  final String label;
  final bool empty;
  final List<Color> colors;
  final String? backgroundAsset;

  @override
  Widget build(BuildContext context) {
    final hasArt = backgroundAsset != null && backgroundAsset!.isNotEmpty;
    return Container(
      height: 72,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: hasArt ? null : BorderRadius.circular(14),
        image: hasArt
            ? DecorationImage(
                image: AssetImage(backgroundAsset!),
                fit: BoxFit.fill,
              )
            : null,
        gradient: hasArt
            ? null
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  colors.first.withValues(alpha: 0.35),
                  colors.last.withValues(alpha: 0.18),
                  Colors.white,
                ],
              ),
        border: hasArt
            ? null
            : Border.all(color: colors.last.withValues(alpha: 0.45), width: 1.4),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(hasArt ? 14 : 8, hasArt ? 16 : 0, hasArt ? 14 : 8, hasArt ? 10 : 0),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: empty ? colors.last.withValues(alpha: 0.75) : colors.last,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _RefActionTile extends StatelessWidget {
  const _RefActionTile({
    required this.icon,
    required this.label,
    required this.color,
    this.onTap,
    this.enabled = true,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final active = enabled && onTap != null;
    return Opacity(
      opacity: active ? 1 : 0.35,
      child: InkWell(
        onTap: active
            ? () async {
                await HapticFeedback.selectionClick();
                onTap!();
              }
            : null,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
