-- Shared live-room music library. Admin uploads songs; hosts play them
-- from the Music sheet Library tab. Expand only.

CREATE TABLE IF NOT EXISTS public.live_music_tracks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  title text NOT NULL,
  file_url text NOT NULL,
  mime text NOT NULL DEFAULT '',
  duration_ms int NOT NULL DEFAULT 0,
  status smallint NOT NULL DEFAULT 1,
  sort_order int NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (status IN (0, 1)),
  CHECK (char_length(trim(title)) > 0),
  CHECK (char_length(trim(file_url)) > 0),
  CHECK (duration_ms >= 0)
);

CREATE INDEX IF NOT EXISTS live_music_tracks_play
  ON public.live_music_tracks (status, sort_order, id);

ALTER TABLE public.live_music_tracks ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Anyone reads active live music" ON public.live_music_tracks;
CREATE POLICY "Anyone reads active live music"
  ON public.live_music_tracks
  FOR SELECT
  TO authenticated, anon
  USING (status = 1);

GRANT SELECT ON public.live_music_tracks TO authenticated, anon;
