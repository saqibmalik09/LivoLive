-- VIP cosmetics follow the membership:
--   first grant / new VIP level  -> items land in the bag and auto-equip
--   renew same level            -> vip_until and item expiry extend; wear choice stays
--   duration ends               -> VIP items unequip and expire with vip_until
-- Gift sends still call provision_user_assets; that path must not revive
-- expired VIP items or force a wear the user already turned off.

CREATE OR REPLACE FUNCTION public.vip_membership_active(
  p_level int,
  p_until timestamptz
)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT COALESCE(p_level, 0) > 0
     AND (p_until IS NULL OR p_until > now());
$$;

CREATE OR REPLACE FUNCTION public.vip_shop_item_level(
  p_required_vip_level int,
  p_name text
)
RETURNS int
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT CASE
    WHEN COALESCE(p_required_vip_level, 0) > 0 THEN p_required_vip_level
    WHEN p_name ~* 'VIP\s*(\d+)' THEN (regexp_match(p_name, 'VIP\s*(\d+)', 'i'))[1]::int
    ELSE 0
  END;
$$;

CREATE OR REPLACE FUNCTION public.vip_category_is_multi(p_category text)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT COALESCE(p_category, '') <> ''
     AND (
       p_category LIKE '%title%'
       OR p_category LIKE '%medal%'
       OR p_category LIKE '%badge%'
       OR p_category LIKE '%nameplate%'
     );
$$;

CREATE OR REPLACE FUNCTION public.provision_user_assets(p_user_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_vip_level int;
  v_vip_until timestamptz;
  v_wealth bigint;
  v_charm bigint;
  v_vip_active boolean;
  r record;
BEGIN
  SELECT vip_level, vip_until, wealth_value, charm_value
    INTO v_vip_level, v_vip_until, v_wealth, v_charm
  FROM public.users
  WHERE id = p_user_id;

  IF NOT FOUND THEN
    RETURN;
  END IF;

  v_vip_active := public.vip_membership_active(v_vip_level, v_vip_until);

  IF v_vip_active THEN
    FOR r IN
      WITH vip_shop_items AS (
        SELECT
          si.id,
          public.vip_shop_item_level(si.required_vip_level, si.name) AS effective_vip_level
        FROM public.shop_items si
        WHERE si.is_active = true
          AND (
            si.source_type = 'vip'
            OR si.name ILIKE 'VIP%'
          )
      )
      SELECT id
      FROM vip_shop_items
      WHERE effective_vip_level > 0
        AND effective_vip_level <= v_vip_level
    LOOP
      INSERT INTO public.user_inventory (user_id, item_id, is_equipped, source, expires_at)
      VALUES (p_user_id, r.id, false, 'vip_reward', COALESCE(v_vip_until, '9999-12-31T00:00:00Z'::timestamptz))
      ON CONFLICT (user_id, item_id) DO UPDATE SET
        source = 'vip_reward',
        expires_at = EXCLUDED.expires_at;
    END LOOP;

    -- Drop VIP rewards this level no longer includes.
    UPDATE public.user_inventory ui
    SET is_equipped = false,
        expires_at = now()
    FROM public.shop_items si
    WHERE ui.user_id = p_user_id
      AND si.id = ui.item_id
      AND ui.source = 'vip_reward'
      AND (ui.expires_at IS NULL OR ui.expires_at > now())
      AND (
        si.source_type = 'vip'
        OR si.name ILIKE 'VIP%'
      )
      AND public.vip_shop_item_level(si.required_vip_level, si.name) > v_vip_level;
  ELSE
    UPDATE public.user_inventory ui
    SET is_equipped = false,
        expires_at = CASE
          WHEN ui.expires_at IS NULL OR ui.expires_at > now() THEN now()
          ELSE ui.expires_at
        END
    WHERE ui.user_id = p_user_id
      AND ui.source = 'vip_reward'
      AND (
        ui.is_equipped = true
        OR ui.expires_at IS NULL
        OR ui.expires_at > now()
      );

    BEGIN
      UPDATE public.rooms
      SET cover_frame_item_id = NULL,
          cover_frame_inventory_id = NULL,
          cover_frame_url = NULL,
          cover_frame_svga_url = NULL,
          cover_frame_tag = NULL,
          cover_frame_label = NULL,
          cover_frame_expires_at = NULL
      WHERE host_id = p_user_id
        AND cover_frame_inventory_id IN (
          SELECT ui.id
          FROM public.user_inventory ui
          WHERE ui.user_id = p_user_id
            AND ui.source = 'vip_reward'
        );
    EXCEPTION
      WHEN undefined_column THEN
        NULL;
    END;
  END IF;

  FOR r IN
    SELECT id FROM public.shop_items
    WHERE source_type = 'medal'
      AND required_wealth_value > 0
      AND required_wealth_value <= v_wealth
  LOOP
    INSERT INTO public.user_inventory (user_id, item_id, source, expires_at)
    VALUES (p_user_id, r.id, 'achievement', '9999-12-31'::timestamptz)
    ON CONFLICT (user_id, item_id) DO NOTHING;
  END LOOP;

  FOR r IN
    SELECT id FROM public.shop_items
    WHERE source_type = 'medal'
      AND required_charm_value > 0
      AND required_charm_value <= v_charm
  LOOP
    INSERT INTO public.user_inventory (user_id, item_id, source, expires_at)
    VALUES (p_user_id, r.id, 'achievement', '9999-12-31'::timestamptz)
    ON CONFLICT (user_id, item_id) DO NOTHING;
  END LOOP;
END;
$function$;

CREATE OR REPLACE FUNCTION public.equip_current_vip_rewards(p_user_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_vip_level int;
  v_vip_until timestamptz;
  r record;
  v_best record;
  v_cat text;
BEGIN
  IF p_user_id IS NULL THEN
    RETURN;
  END IF;

  SELECT vip_level, vip_until
    INTO v_vip_level, v_vip_until
  FROM public.users
  WHERE id = p_user_id;

  IF NOT public.vip_membership_active(v_vip_level, v_vip_until) THEN
    RETURN;
  END IF;

  PERFORM public.provision_user_assets(p_user_id);

  -- Exclusive slots: one equipped item per category. The new VIP set wins.
  FOR r IN
    SELECT DISTINCT lower(COALESCE(sc.name, '')) AS category_name
    FROM public.user_inventory ui
    JOIN public.shop_items si ON si.id = ui.item_id
    LEFT JOIN public.shop_categories sc ON sc.id = si.category_id
    WHERE ui.user_id = p_user_id
      AND ui.source = 'vip_reward'
      AND (ui.expires_at IS NULL OR ui.expires_at > now())
      AND NOT public.vip_category_is_multi(lower(COALESCE(sc.name, '')))
      AND lower(COALESCE(sc.name, '')) NOT LIKE '%cover frame%'
  LOOP
    v_cat := r.category_name;
    IF v_cat = '' THEN
      CONTINUE;
    END IF;

    SELECT ui.id, ui.item_id, si.image_url, si.svga_url, si.badge_tag, si.display_label, si.name, ui.expires_at
      INTO v_best
    FROM public.user_inventory ui
    JOIN public.shop_items si ON si.id = ui.item_id
    LEFT JOIN public.shop_categories sc ON sc.id = si.category_id
    WHERE ui.user_id = p_user_id
      AND ui.source = 'vip_reward'
      AND (ui.expires_at IS NULL OR ui.expires_at > now())
      AND lower(COALESCE(sc.name, '')) = v_cat
    ORDER BY public.vip_shop_item_level(si.required_vip_level, si.name) DESC, ui.created_at DESC
    LIMIT 1;

    IF v_best.id IS NULL THEN
      CONTINUE;
    END IF;

    UPDATE public.user_inventory ui
    SET is_equipped = false
    FROM public.shop_items si
    LEFT JOIN public.shop_categories sc ON sc.id = si.category_id
    WHERE ui.user_id = p_user_id
      AND si.id = ui.item_id
      AND ui.is_equipped = true
      AND lower(COALESCE(sc.name, '')) = v_cat;

    UPDATE public.user_inventory
    SET is_equipped = true
    WHERE id = v_best.id;
  END LOOP;

  -- Titles / medals / badges can stack. Turn the current VIP set on.
  UPDATE public.user_inventory ui
  SET is_equipped = false
  FROM public.shop_items si
  LEFT JOIN public.shop_categories sc ON sc.id = si.category_id
  WHERE ui.user_id = p_user_id
    AND si.id = ui.item_id
    AND ui.source = 'vip_reward'
    AND ui.is_equipped = true
    AND public.vip_category_is_multi(lower(COALESCE(sc.name, '')))
    AND public.vip_shop_item_level(si.required_vip_level, si.name) <> v_vip_level;

  UPDATE public.user_inventory ui
  SET is_equipped = true
  FROM public.shop_items si
  LEFT JOIN public.shop_categories sc ON sc.id = si.category_id
  WHERE ui.user_id = p_user_id
    AND si.id = ui.item_id
    AND ui.source = 'vip_reward'
    AND (ui.expires_at IS NULL OR ui.expires_at > now())
    AND public.vip_category_is_multi(lower(COALESCE(sc.name, '')))
    AND public.vip_shop_item_level(si.required_vip_level, si.name) = v_vip_level;

  -- Cover Frame lives on the host room listing, not is_equipped.
  SELECT ui.id, ui.item_id, si.image_url, si.svga_url, si.badge_tag, si.display_label, si.name, ui.expires_at
    INTO v_best
  FROM public.user_inventory ui
  JOIN public.shop_items si ON si.id = ui.item_id
  LEFT JOIN public.shop_categories sc ON sc.id = si.category_id
  WHERE ui.user_id = p_user_id
    AND ui.source = 'vip_reward'
    AND (ui.expires_at IS NULL OR ui.expires_at > now())
    AND lower(COALESCE(sc.name, '')) LIKE '%cover frame%'
  ORDER BY public.vip_shop_item_level(si.required_vip_level, si.name) DESC, ui.created_at DESC
  LIMIT 1;

  IF v_best.id IS NOT NULL THEN
    BEGIN
      UPDATE public.rooms
      SET cover_frame_item_id = v_best.item_id,
          cover_frame_inventory_id = v_best.id,
          cover_frame_url = COALESCE(NULLIF(trim(COALESCE(v_best.image_url, '')), ''), NULLIF(trim(COALESCE(v_best.svga_url, '')), '')),
          cover_frame_svga_url = NULLIF(trim(COALESCE(v_best.svga_url, '')), ''),
          cover_frame_tag = NULLIF(trim(COALESCE(v_best.badge_tag, '')), ''),
          cover_frame_label = COALESCE(
            NULLIF(trim(COALESCE(v_best.display_label, '')), ''),
            NULLIF(trim(COALESCE(v_best.name, '')), '')
          ),
          cover_frame_expires_at = v_best.expires_at
      WHERE host_id = p_user_id;
    EXCEPTION
      WHEN undefined_column THEN
        NULL;
    END;
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.purchase_vip(
  p_user_id uuid,
  p_plan_id uuid
)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_price bigint;
  v_duration int;
  v_level int;
  v_current_coins bigint;
  v_current_level int;
  v_current_vip_until timestamptz;
  v_new_vip_until timestamptz;
  v_was_active boolean;
BEGIN
  IF auth.role() IS DISTINCT FROM 'service_role'
     AND auth.uid() IS DISTINCT FROM p_user_id THEN
    RETURN json_build_object('success', false, 'message', 'Unauthorized');
  END IF;

  SELECT price_coins, duration_days, level
    INTO v_price, v_duration, v_level
  FROM public.vip_plans
  WHERE id = p_plan_id;

  IF v_price IS NULL OR COALESCE(v_level, 0) <= 0 THEN
    RETURN json_build_object('success', false, 'message', 'Plan not found');
  END IF;

  IF COALESCE(v_duration, 0) < 1 THEN
    v_duration := 30;
  END IF;

  SELECT coins, COALESCE(vip_level, 0), vip_until
    INTO v_current_coins, v_current_level, v_current_vip_until
  FROM public.users
  WHERE id = p_user_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN json_build_object('success', false, 'message', 'User not found');
  END IF;

  IF COALESCE(v_current_coins, 0) < v_price THEN
    RETURN json_build_object('success', false, 'message', 'Insufficient coins');
  END IF;

  v_was_active := public.vip_membership_active(v_current_level, v_current_vip_until);

  IF v_was_active AND v_current_vip_until IS NOT NULL THEN
    v_new_vip_until := v_current_vip_until + make_interval(days => v_duration);
  ELSE
    v_new_vip_until := now() + make_interval(days => v_duration);
  END IF;

  UPDATE public.users
  SET coins = coins - v_price,
      vip_level = v_level,
      vip_until = v_new_vip_until,
      updated_at = now()
  WHERE id = p_user_id;

  INSERT INTO public.transactions (user_id, amount, transaction_type, currency_type, description)
  VALUES (p_user_id, v_price, 'purchase', 'coin', 'Purchase VIP Level ' || v_level);

  PERFORM public.provision_user_assets(p_user_id);

  -- Same-level renew only extends time. A new set, or VIP after expiry, equips.
  IF (NOT v_was_active) OR v_current_level IS DISTINCT FROM v_level THEN
    PERFORM public.equip_current_vip_rewards(p_user_id);
  END IF;

  RETURN json_build_object(
    'success', true,
    'new_vip_level', v_level,
    'new_vip_until', v_new_vip_until
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.trg_users_vip_wear()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_old_active boolean;
  v_new_active boolean;
BEGIN
  IF NEW.vip_level IS NOT DISTINCT FROM OLD.vip_level
     AND NEW.vip_until IS NOT DISTINCT FROM OLD.vip_until THEN
    RETURN NEW;
  END IF;

  v_old_active := public.vip_membership_active(OLD.vip_level, OLD.vip_until);
  v_new_active := public.vip_membership_active(NEW.vip_level, NEW.vip_until);

  PERFORM public.provision_user_assets(NEW.id);

  IF v_new_active AND (
       NOT v_old_active
       OR COALESCE(NEW.vip_level, 0) IS DISTINCT FROM COALESCE(OLD.vip_level, 0)
     ) THEN
    PERFORM public.equip_current_vip_rewards(NEW.id);
  END IF;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS users_vip_wear ON public.users;
CREATE TRIGGER users_vip_wear
  AFTER UPDATE OF vip_level, vip_until ON public.users
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_users_vip_wear();

CREATE OR REPLACE FUNCTION public.expire_due_vip_memberships()
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_users int := 0;
BEGIN
  IF to_regclass('public.role_vip_grants') IS NOT NULL THEN
    UPDATE public.users u
    SET vip_level = 0,
        updated_at = now()
    WHERE COALESCE(u.vip_level, 0) > 0
      AND u.vip_until IS NOT NULL
      AND u.vip_until <= now()
      AND NOT EXISTS (
        SELECT 1
        FROM public.role_vip_grants g
        WHERE g.user_id = u.id
          AND g.granted_until > now()
      );
  ELSE
    UPDATE public.users u
    SET vip_level = 0,
        updated_at = now()
    WHERE COALESCE(u.vip_level, 0) > 0
      AND u.vip_until IS NOT NULL
      AND u.vip_until <= now();
  END IF;
  GET DIAGNOSTICS v_users = ROW_COUNT;

  -- Catch leftover VIP wear if vip_level was already cleared.
  UPDATE public.user_inventory ui
  SET is_equipped = false,
      expires_at = CASE
        WHEN ui.expires_at IS NULL OR ui.expires_at > now() THEN now()
        ELSE ui.expires_at
      END
  FROM public.users u
  WHERE ui.user_id = u.id
    AND ui.source = 'vip_reward'
    AND NOT public.vip_membership_active(u.vip_level, u.vip_until)
    AND (
      ui.is_equipped = true
      OR ui.expires_at IS NULL
      OR ui.expires_at > now()
    );

  RETURN json_build_object('success', true, 'expired_users', v_users);
END;
$function$;

GRANT EXECUTE ON FUNCTION public.vip_membership_active(int, timestamptz) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.vip_shop_item_level(int, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.vip_category_is_multi(text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.provision_user_assets(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.equip_current_vip_rewards(uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.purchase_vip(uuid, uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.expire_due_vip_memberships() TO service_role;

DO $outer$
BEGIN
  PERFORM cron.unschedule(jobid)
  FROM cron.job
  WHERE jobname = 'expire-due-vip-memberships';
EXCEPTION
  WHEN others THEN NULL;
END;
$outer$;

DO $outer$
BEGIN
  PERFORM cron.schedule(
    'expire-due-vip-memberships',
    '* * * * *',
    $cron$SELECT public.expire_due_vip_memberships();$cron$
  );
EXCEPTION
  WHEN others THEN
    RAISE NOTICE 'pg_cron schedule skipped: %', SQLERRM;
END;
$outer$;

-- Existing active VIP members get the current set equipped once.
DO $backfill$
DECLARE
  u record;
BEGIN
  FOR u IN
    SELECT id
    FROM public.users
    WHERE COALESCE(vip_level, 0) > 0
      AND (vip_until IS NULL OR vip_until > now())
  LOOP
    PERFORM public.equip_current_vip_rewards(u.id);
  END LOOP;
END;
$backfill$;
