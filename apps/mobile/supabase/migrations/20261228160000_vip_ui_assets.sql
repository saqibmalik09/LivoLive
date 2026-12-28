-- Dashboard art for the VIP center page. Empty URLs keep the bundled
-- listing banners, titles, dividers, and curtain background in the app.

CREATE TABLE IF NOT EXISTS public.vip_ui_assets (
  level integer PRIMARY KEY,
  page_bg_url text NOT NULL DEFAULT '',
  listing_bg_url text NOT NULL DEFAULT '',
  title_url text NOT NULL DEFAULT '',
  divider_url text NOT NULL DEFAULT '',
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT vip_ui_assets_level_range CHECK (level BETWEEN 0 AND 20)
);

INSERT INTO public.vip_ui_assets (level) VALUES
  (0), (1), (2), (3), (4), (5), (6), (7), (8), (9), (10)
ON CONFLICT (level) DO NOTHING;

ALTER TABLE public.vip_ui_assets ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Authenticated read vip ui assets" ON public.vip_ui_assets;
CREATE POLICY "Authenticated read vip ui assets"
  ON public.vip_ui_assets
  FOR SELECT
  TO authenticated
  USING (true);

REVOKE ALL ON TABLE public.vip_ui_assets FROM PUBLIC, anon;
GRANT SELECT ON TABLE public.vip_ui_assets TO authenticated;
GRANT ALL ON TABLE public.vip_ui_assets TO service_role;
