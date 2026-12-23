import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sk_live/core/providers/profile_provider.dart';

/// Role titles this person holds in the app: Super Admin, BD, Host, and so on.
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
    final titles = ref.watch(userAppRoleTitlesProvider(userId)).valueOrNull;
    if (titles == null || titles.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: EdgeInsets.only(top: compact ? 6 : 8),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        alignment: alignStart ? WrapAlignment.start : WrapAlignment.center,
        children: [
          for (final title in titles)
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 8 : 10,
                vertical: compact ? 3 : 4,
              ),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF7C3AED), Color(0xFFC026D3)],
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: compact ? 10 : 11,
                  fontWeight: FontWeight.w700,
                  height: 1.1,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
