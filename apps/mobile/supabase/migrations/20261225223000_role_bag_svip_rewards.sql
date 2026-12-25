-- Per-role My Bag frames and SVIP grants.
-- Admin configures rewards per role. Assigning or creating that role grants them.
-- duration_days NULL means lifetime. Expiry is stored on the grant and enforced
-- by user_inventory.expires_at / users.vip_until, plus a cron that unequips
-- expired role items and rolls back expired role SVIP.

CREATE TABLE IF NOT EXISTS public.role_bag_rewards (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  role_key text NOT NULL CHECK (role_key IN (
    'super_admin', 'county_admin', 'bd', 'assistant', 'customer_service',
    'agency_owner', 'agency_admin', 'host', 'merchant', 'coin_seller'
  )),
  kind text NOT NULL CHECK (kind IN ('bag', 'svip')),
  shop_item_id uuid REFERENCES public.shop_items(id) ON DELETE CASCADE,
  svip_level int,
  duration_days int CHECK (duration_days IS NULL OR duration_days > 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT role_bag_rewards_payload CHECK (
    (kind = 'bag' AND shop_item_id IS NOT NULL AND svip_level IS NULL)
    OR (kind = 'svip' AND svip_level IS NOT NULL AND svip_level > 0 AND shop_item_id IS NULL)
  )
);

-- SVIP rows keep shop_item_id NULL. PostgreSQL unique treats those NULLs as distinct,
-- so one SVIP row per role is enforced separately below.
CREATE UNIQUE INDEX IF NOT EXISTS role_bag_rewards_bag_uidx
  ON public.role_bag_rewards (role_key, shop_item_id);

CREATE UNIQUE INDEX IF NOT EXISTS role_bag_rewards_svip_uidx
  ON public.role_bag_rewards (role_key)
  WHERE kind = 'svip';

CREATE INDEX IF NOT EXISTS role_bag_rewards_role_idx
  ON public.role_bag_rewards (role_key);

ALTER TABLE public.role_bag_rewards ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Public read role bag rewards" ON public.role_bag_rewards;
CREATE POLICY "Public read role bag rewards"
  ON public.role_bag_rewards FOR SELECT TO public USING (true);

CREATE TABLE IF NOT EXISTS public.role_vip_grants (
  user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  role_key text NOT NULL,
  vip_level int NOT NULL,
  granted_until timestamptz NOT NULL,
  previous_level int NOT NULL DEFAULT 0,
  previous_until timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, role_key)
);

ALTER TABLE public.role_vip_grants ENABLE ROW LEVEL SECURITY;

-- Keep the existing Assistant / CS frame+tag config as role bag rewards.
INSERT INTO public.role_bag_rewards (role_key, kind, shop_item_id, duration_days)
SELECT c.role, 'bag', c.frame_shop_item_id, c.duration_days
FROM public.staff_role_cosmetics c
WHERE c.frame_shop_item_id IS NOT NULL
ON CONFLICT (role_key, shop_item_id) DO NOTHING;

INSERT INTO public.role_bag_rewards (role_key, kind, shop_item_id, duration_days)
SELECT c.role, 'bag', c.tag_shop_item_id, c.duration_days
FROM public.staff_role_cosmetics c
WHERE c.tag_shop_item_id IS NOT NULL
ON CONFLICT (role_key, shop_item_id) DO NOTHING;

CREATE OR REPLACE FUNCTION public.role_reward_key(p_role text)
RETURNS text
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT CASE lower(trim(COALESCE(p_role, '')))
    WHEN 'super_bd' THEN 'super_admin'
    WHEN 'super_admin' THEN 'super_admin'
    WHEN 'bd_admin' THEN 'county_admin'
    WHEN 'county_admin' THEN 'county_admin'
    WHEN 'bd' THEN 'bd'
    WHEN 'assistant' THEN 'assistant'
    WHEN 'customer_service' THEN 'customer_service'
    WHEN 'agency_owner' THEN 'agency_owner'
    WHEN 'agency_admin' THEN 'agency_admin'
    WHEN 'admin' THEN 'agency_admin'
    WHEN 'host' THEN 'host'
    WHEN 'merchant' THEN 'merchant'
    WHEN 'coin_seller' THEN 'coin_seller'
    WHEN 'reseller' THEN 'coin_seller'
    ELSE NULL
  END;
$$;

CREATE OR REPLACE FUNCTION public.role_reward_until(p_duration_days int)
RETURNS timestamptz
LANGUAGE sql
STABLE
AS $$
  SELECT CASE
    WHEN p_duration_days IS NULL THEN '9999-12-31T00:00:00Z'::timestamptz
    ELSE now() + make_interval(days => p_duration_days)
  END;
$$;

CREATE OR REPLACE FUNCTION public.user_holds_reward_role(p_user_id uuid, p_role_key text)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO public
AS $function$
DECLARE
  v_key text := public.role_reward_key(p_role_key);
BEGIN
  IF p_user_id IS NULL OR v_key IS NULL THEN
    RETURN false;
  END IF;

  IF v_key IN ('super_admin', 'county_admin', 'bd', 'assistant', 'customer_service') THEN
    RETURN EXISTS (
      SELECT 1
      FROM public.business_staff s
      WHERE s.user_id = p_user_id
        AND s.is_active = true
        AND public.role_reward_key(s.role) = v_key
    );
  END IF;

  IF v_key = 'agency_owner' THEN
    RETURN EXISTS (SELECT 1 FROM public.agencies a WHERE a.owner_id = p_user_id);
  END IF;

  IF v_key = 'agency_admin' THEN
    RETURN EXISTS (
      SELECT 1 FROM public.agency_members m
      WHERE m.user_id = p_user_id AND m.role = 'admin'
    );
  END IF;

  IF v_key = 'host' THEN
    RETURN EXISTS (
      SELECT 1 FROM public.agency_members m
      WHERE m.user_id = p_user_id AND COALESCE(m.role, 'host') = 'host'
    );
  END IF;

  IF v_key = 'merchant' THEN
    RETURN EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = p_user_id AND COALESCE(u.is_merchant, false) = true
    );
  END IF;

  IF v_key = 'coin_seller' THEN
    RETURN EXISTS (
      SELECT 1 FROM public.users u
      WHERE u.id = p_user_id AND COALESCE(u.is_reseller, false) = true
    );
  END IF;

  RETURN false;
END;
$function$;

CREATE OR REPLACE FUNCTION public.grant_role_bag_item(
  p_user_id uuid,
  p_item_id uuid,
  p_until timestamptz
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $function$
DECLARE
  v_source text;
  v_expires timestamptz;
BEGIN
  IF p_user_id IS NULL OR p_item_id IS NULL THEN
    RETURN;
  END IF;

  SELECT source, expires_at
    INTO v_source, v_expires
  FROM public.user_inventory
  WHERE user_id = p_user_id AND item_id = p_item_id;

  -- A still-valid purchase or manual admin grant stays untouched.
  IF v_source IS NOT NULL
     AND v_source IS DISTINCT FROM 'role_reward'
     AND (v_expires IS NULL OR v_expires > now()) THEN
    RETURN;
  END IF;

  INSERT INTO public.user_inventory (user_id, item_id, is_equipped, source, expires_at)
  VALUES (p_user_id, p_item_id, false, 'role_reward', p_until)
  ON CONFLICT (user_id, item_id) DO UPDATE
    SET source = 'role_reward',
        expires_at = CASE
          WHEN public.user_inventory.expires_at IS NULL
            OR public.user_inventory.expires_at < now()
            OR public.user_inventory.source = 'role_reward'
          THEN EXCLUDED.expires_at
          ELSE GREATEST(public.user_inventory.expires_at, EXCLUDED.expires_at)
        END,
        is_equipped = CASE
          WHEN public.user_inventory.expires_at IS NULL
            OR public.user_inventory.expires_at < now()
          THEN false
          ELSE public.user_inventory.is_equipped
        END;
END;
$function$;

CREATE OR REPLACE FUNCTION public.apply_role_svip_grant(
  p_user_id uuid,
  p_role_key text,
  p_level int,
  p_until timestamptz
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $function$
DECLARE
  v_level int;
  v_until timestamptz;
  v_active boolean;
BEGIN
  SELECT COALESCE(vip_level, 0), vip_until
    INTO v_level, v_until
  FROM public.users
  WHERE id = p_user_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN;
  END IF;

  v_active := v_until IS NOT NULL AND v_until > now() AND v_level > 0;

  INSERT INTO public.role_vip_grants (
    user_id, role_key, vip_level, granted_until, previous_level, previous_until
  )
  VALUES (
    p_user_id,
    p_role_key,
    p_level,
    p_until,
    CASE WHEN v_active THEN v_level ELSE 0 END,
    CASE WHEN v_active THEN v_until ELSE NULL END
  )
  ON CONFLICT (user_id, role_key) DO UPDATE
    SET vip_level = EXCLUDED.vip_level,
        granted_until = EXCLUDED.granted_until;

  -- Never downgrade a higher SVIP the user already holds.
  IF v_active AND v_level > p_level THEN
    RETURN;
  END IF;

  UPDATE public.users
  SET vip_level = GREATEST(CASE WHEN v_active THEN v_level ELSE 0 END, p_level),
      vip_until = CASE
        WHEN v_active AND v_until > p_until THEN v_until
        ELSE p_until
      END,
      updated_at = now()
  WHERE id = p_user_id;

  PERFORM public.provision_user_assets(p_user_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.rollback_role_svip(p_user_id uuid, p_role_key text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $function$
DECLARE
  v_grant public.role_vip_grants%ROWTYPE;
  v_level int;
  v_until timestamptz;
  v_other public.role_vip_grants%ROWTYPE;
BEGIN
  SELECT * INTO v_grant
  FROM public.role_vip_grants
  WHERE user_id = p_user_id AND role_key = p_role_key;

  IF v_grant.user_id IS NULL THEN
    RETURN;
  END IF;

  DELETE FROM public.role_vip_grants
  WHERE user_id = p_user_id AND role_key = p_role_key;

  SELECT COALESCE(vip_level, 0), vip_until
    INTO v_level, v_until
  FROM public.users
  WHERE id = p_user_id
  FOR UPDATE;

  -- A later purchase or admin VIP extension stays.
  IF v_until IS NOT NULL AND v_until > v_grant.granted_until + interval '2 seconds' THEN
    RETURN;
  END IF;
  IF v_level > v_grant.vip_level THEN
    RETURN;
  END IF;

  SELECT * INTO v_other
  FROM public.role_vip_grants
  WHERE user_id = p_user_id
    AND granted_until > now()
  ORDER BY vip_level DESC, granted_until DESC
  LIMIT 1;

  IF v_other.user_id IS NOT NULL THEN
    UPDATE public.users
    SET vip_level = v_other.vip_level,
        vip_until = v_other.granted_until,
        updated_at = now()
    WHERE id = p_user_id;
    PERFORM public.provision_user_assets(p_user_id);
    RETURN;
  END IF;

  IF v_grant.previous_until IS NOT NULL AND v_grant.previous_until > now() AND v_grant.previous_level > 0 THEN
    UPDATE public.users
    SET vip_level = v_grant.previous_level,
        vip_until = v_grant.previous_until,
        updated_at = now()
    WHERE id = p_user_id;
    PERFORM public.provision_user_assets(p_user_id);
    RETURN;
  END IF;

  UPDATE public.users
  SET vip_level = 0,
      vip_until = now(),
      updated_at = now()
  WHERE id = p_user_id;

  UPDATE public.user_inventory
  SET is_equipped = false,
      expires_at = now()
  WHERE user_id = p_user_id
    AND source = 'vip_reward'
    AND (expires_at IS NULL OR expires_at > now());
END;
$function$;

CREATE OR REPLACE FUNCTION public.grant_role_bag_rewards(p_user_id uuid, p_role text)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $function$
DECLARE
  v_key text := public.role_reward_key(p_role);
  r record;
  v_granted int := 0;
BEGIN
  IF p_user_id IS NULL OR v_key IS NULL THEN
    RETURN json_build_object('success', false, 'message', 'Invalid role');
  END IF;

  FOR r IN
    SELECT kind, shop_item_id, svip_level, duration_days
    FROM public.role_bag_rewards
    WHERE role_key = v_key
  LOOP
    IF r.kind = 'bag' THEN
      PERFORM public.grant_role_bag_item(
        p_user_id,
        r.shop_item_id,
        public.role_reward_until(r.duration_days)
      );
      v_granted := v_granted + 1;
    ELSIF r.kind = 'svip' THEN
      PERFORM public.apply_role_svip_grant(
        p_user_id,
        v_key,
        r.svip_level,
        public.role_reward_until(r.duration_days)
      );
      v_granted := v_granted + 1;
    END IF;
  END LOOP;

  RETURN json_build_object('success', true, 'role', v_key, 'granted', v_granted);
END;
$function$;

CREATE OR REPLACE FUNCTION public.revoke_role_bag_rewards(p_user_id uuid, p_role text)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $function$
DECLARE
  v_key text := public.role_reward_key(p_role);
  v_item uuid;
BEGIN
  IF p_user_id IS NULL OR v_key IS NULL THEN
    RETURN json_build_object('success', false, 'message', 'Invalid role');
  END IF;

  IF public.user_holds_reward_role(p_user_id, v_key) THEN
    RETURN json_build_object('success', true, 'skipped', true);
  END IF;

  FOR v_item IN
    SELECT shop_item_id
    FROM public.role_bag_rewards
    WHERE role_key = v_key AND kind = 'bag' AND shop_item_id IS NOT NULL
  LOOP
    -- Keep the item when another role the user still holds also grants it.
    IF EXISTS (
      SELECT 1
      FROM public.role_bag_rewards other
      WHERE other.kind = 'bag'
        AND other.shop_item_id = v_item
        AND other.role_key <> v_key
        AND public.user_holds_reward_role(p_user_id, other.role_key)
    ) THEN
      CONTINUE;
    END IF;

    UPDATE public.user_inventory
    SET is_equipped = false,
        expires_at = now()
    WHERE user_id = p_user_id
      AND item_id = v_item
      AND source = 'role_reward'
      AND (expires_at IS NULL OR expires_at > now());
  END LOOP;

  PERFORM public.rollback_role_svip(p_user_id, v_key);

  RETURN json_build_object('success', true, 'role', v_key);
END;
$function$;

CREATE OR REPLACE FUNCTION public.safe_grant_role_bag_rewards(p_user_id uuid, p_role text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $function$
BEGIN
  PERFORM public.grant_role_bag_rewards(p_user_id, p_role);
EXCEPTION
  WHEN others THEN
    RAISE WARNING 'role bag grant failed for % / %: %', p_user_id, p_role, SQLERRM;
END;
$function$;

CREATE OR REPLACE FUNCTION public.safe_revoke_role_bag_rewards(p_user_id uuid, p_role text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $function$
BEGIN
  PERFORM public.revoke_role_bag_rewards(p_user_id, p_role);
EXCEPTION
  WHEN others THEN
    RAISE WARNING 'role bag revoke failed for % / %: %', p_user_id, p_role, SQLERRM;
END;
$function$;

CREATE OR REPLACE FUNCTION public.backfill_role_bag_rewards(p_role text DEFAULT NULL)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $function$
DECLARE
  v_key text := public.role_reward_key(p_role);
  r record;
  v_users int := 0;
BEGIN
  FOR r IN
    SELECT DISTINCT s.user_id, public.role_reward_key(s.role) AS role_key
    FROM public.business_staff s
    WHERE s.is_active = true
      AND (v_key IS NULL OR public.role_reward_key(s.role) = v_key)
  LOOP
    PERFORM public.grant_role_bag_rewards(r.user_id, r.role_key);
    v_users := v_users + 1;
  END LOOP;

  IF v_key IS NULL OR v_key = 'agency_owner' THEN
    FOR r IN SELECT DISTINCT owner_id AS user_id FROM public.agencies WHERE owner_id IS NOT NULL
    LOOP
      PERFORM public.grant_role_bag_rewards(r.user_id, 'agency_owner');
      v_users := v_users + 1;
    END LOOP;
  END IF;

  IF v_key IS NULL OR v_key = 'agency_admin' THEN
    FOR r IN SELECT DISTINCT user_id FROM public.agency_members WHERE role = 'admin'
    LOOP
      PERFORM public.grant_role_bag_rewards(r.user_id, 'agency_admin');
      v_users := v_users + 1;
    END LOOP;
  END IF;

  IF v_key IS NULL OR v_key = 'host' THEN
    FOR r IN
      SELECT DISTINCT user_id
      FROM public.agency_members
      WHERE COALESCE(role, 'host') = 'host'
    LOOP
      PERFORM public.grant_role_bag_rewards(r.user_id, 'host');
      v_users := v_users + 1;
    END LOOP;
  END IF;

  IF v_key IS NULL OR v_key = 'merchant' THEN
    FOR r IN SELECT id AS user_id FROM public.users WHERE COALESCE(is_merchant, false) = true
    LOOP
      PERFORM public.grant_role_bag_rewards(r.user_id, 'merchant');
      v_users := v_users + 1;
    END LOOP;
  END IF;

  IF v_key IS NULL OR v_key = 'coin_seller' THEN
    FOR r IN SELECT id AS user_id FROM public.users WHERE COALESCE(is_reseller, false) = true
    LOOP
      PERFORM public.grant_role_bag_rewards(r.user_id, 'coin_seller');
      v_users := v_users + 1;
    END LOOP;
  END IF;

  RETURN json_build_object('success', true, 'users', v_users, 'role', v_key);
END;
$function$;

CREATE OR REPLACE FUNCTION public.expire_due_role_bag_rewards()
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $function$
DECLARE
  r record;
  v_items int := 0;
  v_vip int := 0;
BEGIN
  UPDATE public.user_inventory
  SET is_equipped = false
  WHERE source = 'role_reward'
    AND is_equipped = true
    AND expires_at IS NOT NULL
    AND expires_at <= now();
  GET DIAGNOSTICS v_items = ROW_COUNT;

  FOR r IN
    SELECT user_id, role_key
    FROM public.role_vip_grants
    WHERE granted_until <= now()
  LOOP
    PERFORM public.rollback_role_svip(r.user_id, r.role_key);
    v_vip := v_vip + 1;
  END LOOP;

  RETURN json_build_object('success', true, 'unequipped', v_items, 'svip_expired', v_vip);
END;
$function$;

-- Existing Assistant / CS grant now also applies the per-role catalog, and
-- refreshes an expired cosmetic instead of skipping it forever.
CREATE OR REPLACE FUNCTION public.grant_staff_role_cosmetics(
  p_user_id uuid,
  p_role text
)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $function$
DECLARE
  v_role text := public.normalize_staff_role(p_role);
  v_cfg public.staff_role_cosmetics%ROWTYPE;
  v_item uuid;
  v_expires timestamptz;
BEGIN
  IF v_role IN ('assistant', 'customer_service') THEN
    SELECT * INTO v_cfg FROM public.staff_role_cosmetics WHERE role = v_role;
    IF v_cfg.role IS NOT NULL THEN
      v_expires := public.role_reward_until(v_cfg.duration_days);
      FOREACH v_item IN ARRAY ARRAY[v_cfg.frame_shop_item_id, v_cfg.tag_shop_item_id]
      LOOP
        IF v_item IS NULL THEN CONTINUE; END IF;
        PERFORM public.grant_role_bag_item(p_user_id, v_item, v_expires);
      END LOOP;
    END IF;
  END IF;

  RETURN public.grant_role_bag_rewards(p_user_id, v_role);
END;
$function$;

CREATE OR REPLACE FUNCTION public.backfill_staff_role_cosmetics(p_role text DEFAULT NULL)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $function$
BEGIN
  RETURN public.backfill_role_bag_rewards(p_role);
END;
$function$;

CREATE OR REPLACE FUNCTION public.create_business_staff(
  p_target_user_id uuid,
  p_role text,
  p_parent_staff_id uuid DEFAULT NULL,
  p_created_by_user_id uuid DEFAULT NULL
)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $function$
DECLARE
  v_parent public.business_staff%ROWTYPE;
  v_role text := public.normalize_staff_role(p_role);
  v_parent_role text;
  v_new_id uuid;
  v_code text;
  v_count int;
BEGIN
  IF v_role NOT IN ('super_bd', 'county_admin', 'bd', 'assistant', 'customer_service') THEN
    RETURN json_build_object('success', false, 'message', 'Invalid role');
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.business_staff
    WHERE user_id = p_target_user_id AND is_active = true
  ) THEN
    RETURN json_build_object('success', false, 'message', 'User already has an active staff role');
  END IF;

  IF v_role = 'super_bd' THEN
    IF p_parent_staff_id IS NOT NULL THEN
      RETURN json_build_object('success', false, 'message', 'Super Admin cannot have a parent staff');
    END IF;
  ELSE
    IF p_parent_staff_id IS NULL THEN
      RETURN json_build_object('success', false, 'message', 'Parent staff is required');
    END IF;

    SELECT * INTO v_parent
    FROM public.business_staff
    WHERE id = p_parent_staff_id AND is_active = true;

    IF v_parent.id IS NULL THEN
      RETURN json_build_object('success', false, 'message', 'Parent staff not found');
    END IF;

    v_parent_role := public.normalize_staff_role(v_parent.role);

    IF v_parent_role = 'super_bd' THEN
      IF v_role NOT IN ('county_admin', 'bd', 'assistant', 'customer_service') THEN
        RETURN json_build_object(
          'success', false,
          'message', 'Super Admin can only create County Admin, BD, Assistant, or Customer Service'
        );
      END IF;
      SELECT COUNT(*) INTO v_count FROM public.business_staff
      WHERE parent_staff_id = v_parent.id
        AND is_active = true
        AND public.normalize_staff_role(role) = v_role;
      IF v_role = 'assistant' AND v_count >= 2 THEN
        RETURN json_build_object('success', false, 'message', 'Max 2 Assistants per Super Admin');
      END IF;
      IF v_role = 'customer_service' AND v_count >= 4 THEN
        RETURN json_build_object('success', false, 'message', 'Max 4 Customer Service per Super Admin');
      END IF;
    ELSIF v_parent_role = 'county_admin' THEN
      IF v_role <> 'bd' THEN
        RETURN json_build_object('success', false, 'message', 'County Admin can only create BD');
      END IF;
    ELSE
      RETURN json_build_object('success', false, 'message', 'This role cannot create staff');
    END IF;
  END IF;

  v_code := public.generate_staff_code();

  INSERT INTO public.business_staff (user_id, role, parent_staff_id, staff_code, created_by_user_id)
  VALUES (p_target_user_id, v_role, p_parent_staff_id, v_code, p_created_by_user_id)
  RETURNING id INTO v_new_id;

  -- Trigger also grants; this keeps the grant even if the trigger is absent.
  PERFORM public.safe_grant_role_bag_rewards(p_target_user_id, v_role);
  IF v_role IN ('assistant', 'customer_service') THEN
    PERFORM public.grant_staff_role_cosmetics(p_target_user_id, v_role);
  END IF;

  RETURN json_build_object(
    'success', true,
    'staff_id', v_new_id,
    'staff_code', v_code,
    'role', v_role
  );
END;
$function$;

GRANT EXECUTE ON FUNCTION public.create_business_staff(uuid, text, uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.grant_role_bag_rewards(uuid, text) TO service_role;
GRANT EXECUTE ON FUNCTION public.revoke_role_bag_rewards(uuid, text) TO service_role;
GRANT EXECUTE ON FUNCTION public.backfill_role_bag_rewards(text) TO service_role;
GRANT EXECUTE ON FUNCTION public.expire_due_role_bag_rewards() TO service_role;

CREATE OR REPLACE FUNCTION public.trg_business_staff_role_rewards()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $function$
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.is_active THEN
      PERFORM public.safe_grant_role_bag_rewards(NEW.user_id, NEW.role);
    END IF;
    RETURN NEW;
  END IF;

  IF TG_OP = 'UPDATE' THEN
    IF OLD.is_active AND NOT NEW.is_active THEN
      PERFORM public.safe_revoke_role_bag_rewards(NEW.user_id, OLD.role);
    ELSIF NOT OLD.is_active AND NEW.is_active THEN
      PERFORM public.safe_grant_role_bag_rewards(NEW.user_id, NEW.role);
    ELSIF NEW.is_active AND public.role_reward_key(OLD.role) IS DISTINCT FROM public.role_reward_key(NEW.role) THEN
      PERFORM public.safe_revoke_role_bag_rewards(NEW.user_id, OLD.role);
      PERFORM public.safe_grant_role_bag_rewards(NEW.user_id, NEW.role);
    END IF;
    RETURN NEW;
  END IF;

  IF TG_OP = 'DELETE' THEN
    IF OLD.is_active THEN
      PERFORM public.safe_revoke_role_bag_rewards(OLD.user_id, OLD.role);
    END IF;
    RETURN OLD;
  END IF;

  RETURN NULL;
END;
$function$;

DROP TRIGGER IF EXISTS business_staff_role_rewards ON public.business_staff;
CREATE TRIGGER business_staff_role_rewards
  AFTER INSERT OR UPDATE OF is_active, role OR DELETE ON public.business_staff
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_business_staff_role_rewards();

CREATE OR REPLACE FUNCTION public.trg_agencies_role_rewards()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $function$
BEGIN
  IF TG_OP = 'INSERT' THEN
    PERFORM public.safe_grant_role_bag_rewards(NEW.owner_id, 'agency_owner');
    RETURN NEW;
  END IF;

  IF TG_OP = 'UPDATE' THEN
    IF OLD.owner_id IS DISTINCT FROM NEW.owner_id THEN
      PERFORM public.safe_revoke_role_bag_rewards(OLD.owner_id, 'agency_owner');
      PERFORM public.safe_grant_role_bag_rewards(NEW.owner_id, 'agency_owner');
    END IF;
    RETURN NEW;
  END IF;

  IF TG_OP = 'DELETE' THEN
    PERFORM public.safe_revoke_role_bag_rewards(OLD.owner_id, 'agency_owner');
    RETURN OLD;
  END IF;

  RETURN NULL;
END;
$function$;

DROP TRIGGER IF EXISTS agencies_role_rewards ON public.agencies;
CREATE TRIGGER agencies_role_rewards
  AFTER INSERT OR UPDATE OF owner_id OR DELETE ON public.agencies
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_agencies_role_rewards();

CREATE OR REPLACE FUNCTION public.trg_agency_members_role_rewards()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $function$
DECLARE
  v_old text;
  v_new text;
BEGIN
  IF TG_OP = 'INSERT' THEN
    v_new := CASE WHEN NEW.role = 'admin' THEN 'agency_admin' ELSE 'host' END;
    PERFORM public.safe_grant_role_bag_rewards(NEW.user_id, v_new);
    RETURN NEW;
  END IF;

  IF TG_OP = 'UPDATE' THEN
    v_old := CASE WHEN OLD.role = 'admin' THEN 'agency_admin' ELSE 'host' END;
    v_new := CASE WHEN NEW.role = 'admin' THEN 'agency_admin' ELSE 'host' END;
    IF OLD.user_id IS DISTINCT FROM NEW.user_id THEN
      PERFORM public.safe_revoke_role_bag_rewards(OLD.user_id, v_old);
      PERFORM public.safe_grant_role_bag_rewards(NEW.user_id, v_new);
    ELSIF v_old IS DISTINCT FROM v_new THEN
      PERFORM public.safe_revoke_role_bag_rewards(NEW.user_id, v_old);
      PERFORM public.safe_grant_role_bag_rewards(NEW.user_id, v_new);
    END IF;
    RETURN NEW;
  END IF;

  IF TG_OP = 'DELETE' THEN
    v_old := CASE WHEN OLD.role = 'admin' THEN 'agency_admin' ELSE 'host' END;
    PERFORM public.safe_revoke_role_bag_rewards(OLD.user_id, v_old);
    RETURN OLD;
  END IF;

  RETURN NULL;
END;
$function$;

DROP TRIGGER IF EXISTS agency_members_role_rewards ON public.agency_members;
CREATE TRIGGER agency_members_role_rewards
  AFTER INSERT OR UPDATE OF role, user_id OR DELETE ON public.agency_members
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_agency_members_role_rewards();

CREATE OR REPLACE FUNCTION public.trg_users_role_rewards()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $function$
BEGIN
  IF COALESCE(OLD.is_merchant, false) IS DISTINCT FROM COALESCE(NEW.is_merchant, false) THEN
    IF COALESCE(NEW.is_merchant, false) THEN
      PERFORM public.safe_grant_role_bag_rewards(NEW.id, 'merchant');
    ELSE
      PERFORM public.safe_revoke_role_bag_rewards(NEW.id, 'merchant');
    END IF;
  END IF;

  IF COALESCE(OLD.is_reseller, false) IS DISTINCT FROM COALESCE(NEW.is_reseller, false) THEN
    IF COALESCE(NEW.is_reseller, false) THEN
      PERFORM public.safe_grant_role_bag_rewards(NEW.id, 'coin_seller');
    ELSE
      PERFORM public.safe_revoke_role_bag_rewards(NEW.id, 'coin_seller');
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS users_role_rewards ON public.users;
CREATE TRIGGER users_role_rewards
  AFTER UPDATE OF is_merchant, is_reseller ON public.users
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_users_role_rewards();

DO $outer$
BEGIN
  PERFORM cron.unschedule(jobid)
  FROM cron.job
  WHERE jobname = 'expire-role-bag-rewards';
EXCEPTION
  WHEN others THEN NULL;
END;
$outer$;

DO $outer$
BEGIN
  PERFORM cron.schedule(
    'expire-role-bag-rewards',
    '* * * * *',
    $cron$SELECT public.expire_due_role_bag_rewards();$cron$
  );
EXCEPTION
  WHEN others THEN
    RAISE NOTICE 'pg_cron schedule skipped: %', SQLERRM;
END;
$outer$;
