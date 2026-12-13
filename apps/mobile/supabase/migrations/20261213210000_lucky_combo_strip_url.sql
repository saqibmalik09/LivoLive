-- Dashboard-configurable lucky combo strip (PNG / SVGA / WebP) shown in the
-- center of the room. Combo count from taps runs on the strip; +amount appears
-- when the lucky bonus is paid back. Empty value keeps the bundled bar.

INSERT INTO public.system_settings (key, value, description)
VALUES (
  'lucky_combo_strip_url',
  '',
  'Lucky gift combo strip in the live room (PNG/SVGA/WebP/GIF). Combo count and +bonus amount overlay this art. Empty = bundled bonuspatti.webp.'
)
ON CONFLICT (key) DO UPDATE SET
  description = EXCLUDED.description,
  updated_at = timezone('utc'::text, now());

INSERT INTO public.system_settings (key, value, description)
VALUES (
  'lucky_pro_combo_strip_url',
  '',
  'Lucky Pro combo strip. Empty falls back to lucky_combo_strip_url, then the bundled bar.'
)
ON CONFLICT (key) DO UPDATE SET
  description = EXCLUDED.description,
  updated_at = timezone('utc'::text, now());
