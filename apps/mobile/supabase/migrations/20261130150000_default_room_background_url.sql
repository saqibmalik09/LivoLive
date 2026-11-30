-- Dashboard-configurable default live-room background.
-- Used only when a room has no host-set background_url (display-time fallback).
INSERT INTO public.system_settings (key, value, description)
VALUES (
  'default_room_background_url',
  '',
  'Default live-room background (PNG/SVG/WebP/JPG/SVGA). Applied when the host has not set a custom background_url. Editable in Admin → Room Decorations.'
)
ON CONFLICT (key) DO UPDATE SET
  description = EXCLUDED.description,
  updated_at = timezone('utc'::text, now());
