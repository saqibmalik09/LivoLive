class LuckyBagAssets {
  LuckyBagAssets._();

  static const card = 'assets/rewards/lucky-bag/icon_redpacket_card.png';
  static const received = 'assets/rewards/lucky-bag/icon_redpacket_received.png';
  static const receiveBg =
      'assets/rewards/lucky-bag/icon_redpacket_receive_background.png';
  static const floatIcon = 'assets/rewards/lucky-bag/icon_lucky_bag.png';
  static const button = 'assets/rewards/lucky-bag/icon_redpacket_button.png';
  static const settingsBg = 'assets/rewards/lucky-bag/red_pag_settings_bg.webp';
  static const worldBannerSvga =
      'assets/rewards/lucky-bag/red_envelope_global_banner.svga';
  static const entranceSvga =
      'assets/rewards/lucky-bag/pass_task_entrance_red_bg.svga';
  static const catchSvga =
      'assets/rewards/lucky-bag/room_red_packet_catch.svga';

  static String clock(Duration left) {
    final total = left.inSeconds.clamp(0, 99 * 60);
    final m = (total ~/ 60).toString().padLeft(2, '0');
    final s = (total % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}
