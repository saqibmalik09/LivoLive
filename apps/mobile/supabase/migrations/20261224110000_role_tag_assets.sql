-- Dashboard art for app role tags. Empty URLs keep the existing text pill.
-- A user who holds the role sees the art automatically; no per-user grant.

CREATE TABLE IF NOT EXISTS public.role_tag_assets (
  role_key text PRIMARY KEY,
  title text NOT NULL,
  image_url text NOT NULL DEFAULT '',
  svga_url text NOT NULL DEFAULT '',
  sort_order integer NOT NULL DEFAULT 0,
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT role_tag_assets_key_len CHECK (char_length(role_key) BETWEEN 1 AND 40)
);

INSERT INTO public.role_tag_assets (role_key, title, sort_order) VALUES
  ('super_admin', 'Super Admin', 10),
  ('county_admin', 'County Admin', 20),
  ('bd', 'BD', 30),
  ('assistant', 'Assistant', 40),
  ('customer_service', 'Customer Service', 50),
  ('agency_owner', 'Agency Owner', 60),
  ('agency_admin', 'Agency Admin', 70),
  ('host', 'Host', 80),
  ('merchant', 'Merchant', 90),
  ('coin_seller', 'Coin Seller', 100)
ON CONFLICT (role_key) DO NOTHING;

ALTER TABLE public.role_tag_assets ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Authenticated read role tag assets" ON public.role_tag_assets;
CREATE POLICY "Authenticated read role tag assets"
  ON public.role_tag_assets
  FOR SELECT
  TO authenticated
  USING (true);

REVOKE ALL ON TABLE public.role_tag_assets FROM PUBLIC, anon;
GRANT SELECT ON TABLE public.role_tag_assets TO authenticated;
GRANT ALL ON TABLE public.role_tag_assets TO service_role;
