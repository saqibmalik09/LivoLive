-- Host library read: one bounded catalog. Expand only.
-- Falls back is unnecessary for the app: it can still select the table.

CREATE OR REPLACE FUNCTION public.live_music_catalog()
RETURNS TABLE (
  id uuid,
  title text,
  file_url text,
  duration_ms int,
  mime text
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = public
AS $$
  SELECT t.id, t.title, t.file_url, t.duration_ms, t.mime
  FROM public.live_music_tracks t
  WHERE t.status = 1
    AND t.file_url LIKE 'http%'
    AND char_length(trim(t.title)) BETWEEN 1 AND 120
  ORDER BY t.sort_order, t.id
  LIMIT 200;
$$;

REVOKE ALL ON FUNCTION public.live_music_catalog() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.live_music_catalog() TO authenticated, anon;

CREATE OR REPLACE FUNCTION public.touch_live_music_tracks_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS live_music_tracks_touch ON public.live_music_tracks;
CREATE TRIGGER live_music_tracks_touch
  BEFORE UPDATE ON public.live_music_tracks
  FOR EACH ROW
  EXECUTE FUNCTION public.touch_live_music_tracks_updated_at();
