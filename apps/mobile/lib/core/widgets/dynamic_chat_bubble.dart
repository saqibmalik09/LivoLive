import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:sk_live/core/widgets/app_network_image.dart';
import 'package:sk_live/core/widgets/copy_on_long_press.dart';
import 'package:sk_live/core/widgets/profile_titles_medals_row.dart';
import 'package:sk_live/core/widgets/stretch_chat_bubble.dart';
import 'package:sk_live/core/widgets/vip_colored_name.dart';

class DynamicChatBubble extends ConsumerWidget {
  /// Default room chat bubble fill — SVG stretches behind any message length.
  static const defaultBubbleBgAsset =
      'assets/design/message/chat_bubble_bg.svg';

  final String? userId;
  final String? iconUrl;
  final String username;
  final String content;
  final Color? bgColor;
  final Color? borderColor;
  final Color? nameColor;
  final double iconSize;
  final String? senderAvatar;

  final double maxWidthFactor;

  final String? frameUrl;

  final String? frameSvgaUrl;

  final String? imageUrl;

  final String? localImagePath;
  final bool isUploadingImage;
  final VoidCallback? onImageTap;

  /// Opens that user's room mini profile (avatar / name / bubble tap).
  final VoidCallback? onTap;

  final List<Map<String, dynamic>>? mentions;

  final String? highlightUserId;

  /// When true (default), plain bubbles use [defaultBubbleBgAsset] instead of
  /// a flat [bgColor] fill — VIP / shop frames still win when [frameUrl] is set.
  final bool useDefaultBubbleBg;

  const DynamicChatBubble({
    super.key,
    this.userId,
    this.iconUrl,
    required this.username,
    required this.content,
    this.bgColor,
    this.borderColor,
    this.nameColor,
    this.iconSize = 22,
    this.senderAvatar,
    this.maxWidthFactor = 0.72,
    this.frameUrl,
    this.frameSvgaUrl,
    this.imageUrl,
    this.localImagePath,
    this.isUploadingImage = false,
    this.onImageTap,
    this.onTap,
    this.mentions,
    this.highlightUserId,
    this.useDefaultBubbleBg = true,
  });

  bool get _hasPhoto =>
      (imageUrl?.isNotEmpty ?? false) || (localImagePath?.isNotEmpty ?? false);

  String? get _copyText {
    final parts = <String>[];
    if (content.trim().isNotEmpty) parts.add(content.trim());
    if (imageUrl != null && imageUrl!.trim().isNotEmpty) {
      parts.add(imageUrl!.trim());
    }
    if (parts.isEmpty) return null;
    return parts.join('\n');
  }

  static const _mentionColor = Color(0xFFFFD54F);
  static const _selfMentionColor = Color(0xFFFFAB40);

  Widget _buildContentText() {
    final names = <String>{};
    final selfNames = <String>{};
    for (final m in mentions ?? const []) {
      final name = (m['username'] ?? '').toString().trim();
      if (name.isEmpty) continue;
      names.add(name);
      if (highlightUserId != null &&
          m['user_id']?.toString() == highlightUserId) {
        selfNames.add(name.toLowerCase());
      }
    }

    if (names.isEmpty || !content.contains('@')) {
      return Text(
        content,
        style: const TextStyle(color: Colors.white, fontSize: 11, height: 1.25),
      );
    }

    final pattern = RegExp(
      '@(?:${names.map(RegExp.escape).join('|')})(?![\\w.\\-])',
      caseSensitive: false,
    );
    final spans = <TextSpan>[];
    var start = 0;
    for (final match in pattern.allMatches(content)) {
      if (match.start > start) {
        spans.add(TextSpan(text: content.substring(start, match.start)));
      }
      final token = match.group(0)!;
      final isSelf = selfNames.contains(token.substring(1).toLowerCase());
      spans.add(
        TextSpan(
          text: token,
          style: TextStyle(
            color: isSelf ? _selfMentionColor : _mentionColor,
            fontWeight: FontWeight.w700,
            fontSize: 11,
          ),
        ),
      );
      start = match.end;
    }
    if (start < content.length) {
      spans.add(TextSpan(text: content.substring(start)));
    }

    return Text.rich(
      TextSpan(
        style: const TextStyle(color: Colors.white, fontSize: 11, height: 1.25),
        children: spans,
      ),
    );
  }

  Widget _buildPhoto() {
    const maxWidth = 180.0;
    const maxHeight = 180.0;

    Widget picture;
    if (localImagePath?.isNotEmpty ?? false) {
      picture = Image.file(
        File(localImagePath!),
        fit: BoxFit.cover,
        width: maxWidth,
      );
    } else {
      picture = CachedNetworkImage(
        imageUrl: imageUrl!,
        fit: BoxFit.cover,
        width: maxWidth,
        placeholder: (context, url) =>
            Container(width: maxWidth, height: 120, color: Colors.white10),
        errorWidget: (context, url, error) => Container(
          width: maxWidth,
          height: 120,
          color: Colors.white10,
          alignment: Alignment.center,
          child: const Icon(Icons.broken_image, color: Colors.white38),
        ),
      );
    }

    return GestureDetector(
      onTap: isUploadingImage ? null : onImageTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Stack(
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: maxWidth,
                maxHeight: maxHeight,
              ),
              child: picture,
            ),
            if (isUploadingImage)
              const Positioned.fill(
                child: ColoredBox(
                  color: Colors.black45,
                  child: Center(
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              )
            else if (onImageTap != null)
              Positioned(
                right: 6,
                bottom: 6,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Icon(
                    Icons.download_rounded,
                    size: 14,
                    color: Colors.white,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  static const double _dpSize = 22;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final maxW = MediaQuery.sizeOf(context).width * maxWidthFactor;
    // Avatar column + gap; content column uses the rest.
    final contentMaxW = maxW - _dpSize - 10;

    final hasDp = senderAvatar != null && senderAvatar!.isNotEmpty;

    final dp = hasDp
        ? Container(
            width: _dpSize,
            height: _dpSize,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white10,
            ),
            child: ClipOval(
              child: AppNetworkImage(
                imageUrl: senderAvatar!,
                fit: BoxFit.cover,
                width: _dpSize,
                height: _dpSize,
                transformWidth: 64,
                transformHeight: 64,
                memCacheWidth: 64,
                memCacheHeight: 64,
                fadeInDuration: Duration.zero,
                fadeOutDuration: Duration.zero,
                placeholder: (context, url) => const Icon(
                  Icons.person,
                  size: 14,
                  color: Colors.white24,
                ),
                errorWidget: (context, url, error) => const Icon(
                  Icons.person,
                  size: 14,
                  color: Colors.white24,
                ),
              ),
            ),
          )
        : const SizedBox(width: _dpSize, height: _dpSize);

    final nameText = VipColoredName(
      name: username,
      userId: userId,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: nameColor ?? borderColor ?? Colors.purpleAccent,
        fontSize: 11,
        fontWeight: FontWeight.bold,
      ),
    );

    // Levels and medals under the name. Role titles stay off the comment row.
    final badgesBlock = userId == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 1),
            child: SizedBox(
              width: contentMaxW,
              child: ProfileTitlesMedalsRow(
                userId: userId!,
                compact: true,
                dense: true,
                includeLevelBadges: true,
                includeTitles: false,
                includeMedals: true,
                alignStart: true,
              ),
            ),
          );

    final textOnly = content.isEmpty
        ? null
        : ConstrainedBox(
            constraints: BoxConstraints(maxWidth: contentMaxW),
            child: _buildContentText(),
          );

    Widget messageWithBg(Widget child) {
      if (!useDefaultBubbleBg) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: bgColor ?? const Color(0xFF4A148C).withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: (borderColor ?? Colors.purpleAccent).withValues(
                alpha: 0.3,
              ),
              width: 1,
            ),
          ),
          child: child,
        );
      }
      return IntrinsicWidth(
        child: Stack(
          children: [
            Positioned.fill(
              child: SvgPicture.asset(
                defaultBubbleBgAsset,
                fit: BoxFit.fill,
                excludeFromSemantics: true,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              child: child,
            ),
          ],
        ),
      );
    }

    final netFrame = frameUrl?.trim();
    final useStretch = netFrame != null && netFrame.isNotEmpty;

    // Message bubble only — VIP frame OR default SVG. Never under name/levels.
    Widget? messageBubble;
    if (textOnly != null) {
      messageBubble = useStretch
          ? StretchChatBubble(
              networkUrl: netFrame,
              svgaUrl: frameSvgaUrl,
              maxWidth: contentMaxW,
              child: textOnly,
            )
          : messageWithBg(textOnly);
    }

    final rightSide = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        nameText,
        badgesBlock,
        if (messageBubble != null) ...[
          const SizedBox(height: 4),
          messageBubble,
        ],
        if (_hasPhoto) ...[const SizedBox(height: 6), _buildPhoto()],
      ],
    );

    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxW),
        child: CopyOnLongPress(
          text: _copyText,
          borderRadius: BorderRadius.circular(16),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Padding(
              // DP nudged left; whole message block sits to its right.
              padding: const EdgeInsets.only(top: 6, left: 2, right: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  dp,
                  const SizedBox(width: 8),
                  Flexible(
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        rightSide,
                        if (!useStretch &&
                            iconUrl != null &&
                            iconUrl!.isNotEmpty)
                          Positioned(
                            top: -2,
                            right: -2,
                            child: CachedNetworkImage(
                              imageUrl: Uri.decodeFull(iconUrl!.trim()),
                              height: iconSize,
                              width: iconSize,
                              errorWidget: (_, __, ___) =>
                                  const SizedBox.shrink(),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
