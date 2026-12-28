-- Per-VIP speaking wave shown behind the default mic waves.
-- Empty keeps the normal seat waves only.

ALTER TABLE public.vip_ui_assets
  ADD COLUMN IF NOT EXISTS mic_wave_url text NOT NULL DEFAULT '';

COMMENT ON COLUMN public.vip_ui_assets.mic_wave_url IS
  'SVGA, SVG, GIF, or image shown behind default speaking waves for an active VIP of this level. Empty keeps the default waves only.';
