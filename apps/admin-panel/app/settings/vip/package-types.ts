export type VipPackageAssets = {
  badge_url: string;
  frame_image_url: string;
  frame_svga_url: string;
  bubble_image_url: string;
  bubble_svga_url: string;
  entrance_image_url: string;
  entrance_svga_url: string;
  title_image_url: string;
  card_image_url: string;
  card_svga_url: string;
  medal_image_url: string;
  listing_bg_url: string;
  title_url: string;
  divider_url: string;
  mic_wave_url: string;
};

export type VipPackageUploadKind =
  | "shop"
  | "ui"
  | "mic_wave";

export function emptyVipPackageAssets(): VipPackageAssets {
  return {
    badge_url: "",
    frame_image_url: "",
    frame_svga_url: "",
    bubble_image_url: "",
    bubble_svga_url: "",
    entrance_image_url: "",
    entrance_svga_url: "",
    title_image_url: "",
    card_image_url: "",
    card_svga_url: "",
    medal_image_url: "",
    listing_bg_url: "",
    title_url: "",
    divider_url: "",
    mic_wave_url: "",
  };
}
