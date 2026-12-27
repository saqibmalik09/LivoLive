import 'package:flutter/foundation.dart';

/// Chat / float taps ask the room overlay to open one bag preview.
class LuckyBagPreviewBus {
  LuckyBagPreviewBus._();

  static final ValueNotifier<String?> bagId = ValueNotifier<String?>(null);
  static final ValueNotifier<String?> sendBannerBagId =
      ValueNotifier<String?>(null);
  static String? _joinBagId;

  static void open(String id) {
    if (id.isEmpty) return;
    bagId.value = id;
  }

  static void clear() {
    bagId.value = null;
  }

  static void showSendBanner(String id) {
    if (id.isEmpty) return;
    sendBannerBagId.value = id;
  }

  static void clearSendBanner() {
    sendBannerBagId.value = null;
  }

  /// World-banner join: play the entrance SVGA, then the packet preview.
  static void markJoinFromBanner(String id) {
    if (id.isEmpty) return;
    _joinBagId = id;
  }

  static String? takeJoinFromBanner() {
    final id = _joinBagId;
    _joinBagId = null;
    return id;
  }
}
