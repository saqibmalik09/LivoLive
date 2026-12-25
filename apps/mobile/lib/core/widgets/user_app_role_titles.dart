import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:sk_live/core/providers/profile_provider.dart';
import 'package:sk_live/core/providers/role_tag_assets_provider.dart';
import 'package:sk_live/core/util/media_url_util.dart';
import 'package:sk_live/core/widgets/app_network_image.dart';
import 'package:sk_live/core/widgets/svga_player.dart';

/// Role titles this person holds in the app: Super Admin, BD, Host, and so on.
/// Dashboard art replaces the text pill when an image, SVG, or SVGA is set.
class UserAppRoleTitles extends ConsumerWidget {
  const UserAppRoleTitles({
    super.key,
    required this.userId,
    this.compact = false,
    this.alignStart = false,
  });

  final String userId;
  final bool compact;
  final bool alignStart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (userId.isEmpty) return const SizedBox.shrink();
    final roles = ref.watch(userAppRoleTitlesProvider(userId)).valueOrNull;
    if (roles == null || roles.isEmpty) return const SizedBox.shrink();
    final artAsync = ref.watch(roleTagAssetsProvider);
    if (!artAsync.hasValue) return const SizedBox.shrink();
    final art = artAsync.valueOrNull ?? const {};

    final height = compact ? 18.0 : 22.0;
    return Padding(
      padding: EdgeInsets.only(top: compact ? 6 : 8),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        alignment: alignStart ? WrapAlignment.start : WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final role in roles)
            _RoleTagMark(
              title: role.title,
              asset: art[role.key],
              compact: compact,
              height: height,
            ),
        ],
      ),
    );
  }
}

class _RoleTagMark extends StatefulWidget {
  const _RoleTagMark({
    required this.title,
    required this.asset,
    required this.compact,
    required this.height,
  });

  final String title;
  final RoleTagAsset? asset;
  final bool compact;
  final double height;

  @override
  State<_RoleTagMark> createState() => _RoleTagMarkState();
}

class _RoleTagMarkState extends State<_RoleTagMark> {
  bool _svgaReady = false;
  bool _svgaFailed = false;

  @override
  void didUpdateWidget(covariant _RoleTagMark oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset?.svgaUrl != widget.asset?.svgaUrl) {
      _svgaReady = false;
      _svgaFailed = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final svgaUrl = widget.asset?.svgaUrl ?? '';
    if (svgaUrl.isNotEmpty && !_svgaFailed) {
      return SizedBox(
        height: widget.height,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (!_svgaReady) _imageOrPill(),
            _artBox(
              child: RaveSVGAPlayer(
                resUrl: MediaUrlUtil.publicAssetUrl(svgaUrl),
                fit: BoxFit.contain,
                repeat: true,
                onLoaded: () {
                  if (mounted) setState(() => _svgaReady = true);
                },
                onFinished: () {
                  if (mounted && !_svgaReady) {
                    setState(() => _svgaFailed = true);
                  }
                },
              ),
            ),
          ],
        ),
      );
    }
    return _imageOrPill();
  }

  Widget _imageOrPill() {
    final imageUrl = widget.asset?.imageUrl ?? '';
    if (imageUrl.isEmpty) return _pill();
    if (MediaUrlUtil.isSvgUrl(imageUrl)) {
      return _artBox(
        child: SvgPicture.network(
          MediaUrlUtil.publicAssetUrl(imageUrl),
          fit: BoxFit.contain,
          height: widget.height,
          placeholderBuilder: (_) => _pill(),
        ),
      );
    }
    return _artBox(
      child: AppNetworkImage(
        imageUrl: imageUrl,
        fit: BoxFit.contain,
        height: widget.height,
        fadeInDuration: Duration.zero,
        errorWidget: (_, _, _) => _pill(),
      ),
    );
  }

  Widget _artBox({required Widget child}) {
    return Semantics(
      label: widget.title,
      child: SizedBox(
        height: widget.height,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: widget.height * 4.2,
            minWidth: widget.height,
          ),
          child: child,
        ),
      ),
    );
  }

  Widget _pill() {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: widget.compact ? 8 : 10,
        vertical: widget.compact ? 3 : 4,
      ),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF7C3AED), Color(0xFFC026D3)],
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        widget.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: Colors.white,
          fontSize: widget.compact ? 10 : 11,
          fontWeight: FontWeight.w700,
          height: 1.1,
        ),
      ),
    );
  }
}
