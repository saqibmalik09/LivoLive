-- Managers can add VIP plans above the original 6.
-- Purchases, admin grants, name color, and page art keep using vip_plans.level.
-- Art rows already allow levels 0..20.

CREATE UNIQUE INDEX IF NOT EXISTS vip_plans_level_uidx
  ON public.vip_plans (level);

INSERT INTO public.vip_ui_assets (level)
SELECT DISTINCT p.level
FROM public.vip_plans p
WHERE p.level BETWEEN 1 AND 20
ON CONFLICT (level) DO NOTHING;
