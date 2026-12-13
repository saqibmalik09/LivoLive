-- Separate center strip for lucky tapping with no win (x1/x2, no +amount).
-- Empty = tap strip hidden; combo stays on the send button.

INSERT INTO public.system_settings (key, value, description)
VALUES (
  'lucky_combo_tap_strip_url',
  '',
  'Lucky tap combo strip (no win). Center bar with x1/x2 while tapping. Empty = hidden.'
)
ON CONFLICT (key) DO UPDATE SET
  description = EXCLUDED.description,
  updated_at = timezone('utc'::text, now());

INSERT INTO public.system_settings (key, value, description)
VALUES (
  'lucky_pro_combo_tap_strip_url',
  '',
  'Lucky Pro tap combo strip (no win). Empty falls back to lucky_combo_tap_strip_url.'
)
ON CONFLICT (key) DO UPDATE SET
  description = EXCLUDED.description,
  updated_at = timezone('utc'::text, now());
