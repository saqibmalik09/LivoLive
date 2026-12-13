-- Center media (SVGA / SVG / image) when a sender's lucky / lucky-pro
-- combo count hits a dashboard-configured number (1, 4, 5, 10, 20, 50, 100…).
-- Independent of bonus-multiplier SVGAs (win xN) and of the running combo counter.

CREATE TABLE IF NOT EXISTS public.lucky_gift_count_svgas (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  gift_count integer NOT NULL CHECK (gift_count >= 1),
  label text NOT NULL DEFAULT '',
  media_url text NOT NULL DEFAULT '',
  is_enabled boolean NOT NULL DEFAULT true,
  applies_to text NOT NULL DEFAULT 'both'
    CHECK (applies_to IN ('lucky', 'lucky_pro', 'both')),
  sort_order integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT lucky_gift_count_svgas_count_applies_unique
    UNIQUE (gift_count, applies_to)
);

CREATE INDEX IF NOT EXISTS idx_lucky_gift_count_svgas_enabled
  ON public.lucky_gift_count_svgas (is_enabled, gift_count);

ALTER TABLE public.lucky_gift_count_svgas ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Public read enabled lucky gift count svgas"
  ON public.lucky_gift_count_svgas;
CREATE POLICY "Public read enabled lucky gift count svgas"
  ON public.lucky_gift_count_svgas
  FOR SELECT
  TO anon, authenticated
  USING (is_enabled = true);

GRANT SELECT ON public.lucky_gift_count_svgas TO anon, authenticated;
GRANT ALL ON public.lucky_gift_count_svgas TO service_role;
