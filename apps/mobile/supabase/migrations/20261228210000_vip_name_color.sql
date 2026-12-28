-- Each VIP package can paint the holder's full name in its own color.
-- NULL / empty keeps the current name appearance.

ALTER TABLE public.vip_plans
  ADD COLUMN IF NOT EXISTS name_color text;

COMMENT ON COLUMN public.vip_plans.name_color IS
  'Optional name color for this VIP package (#RGB, #RRGGBB, #RRGGBBAA, or rgb()). Empty keeps the default name color.';

-- County admin BD rows currently omit the user id. Name color needs it.
CREATE OR REPLACE FUNCTION public.get_my_county_admin_center()
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_staff public.business_staff%ROWTYPE;
  v_bds json;
  v_agencies json;
BEGIN
  IF v_uid IS NULL THEN
    RETURN json_build_object('success', false, 'message', 'Not authenticated');
  END IF;

  SELECT * INTO v_staff FROM public.business_staff
  WHERE user_id = v_uid AND is_active = true
    AND public.normalize_staff_role(role) = 'county_admin'
  LIMIT 1;

  IF v_staff.id IS NULL THEN
    RETURN json_build_object('success', false, 'message', 'County Admin only');
  END IF;

  SELECT COALESCE(json_agg(row_to_json(t)), '[]'::json) INTO v_bds
  FROM (
    SELECT bs.id, bs.user_id, bs.staff_code, bs.role, u.username, u.short_id, u.avatar_url
    FROM public.business_staff bs
    JOIN public.users u ON u.id = bs.user_id
    WHERE bs.parent_staff_id = v_staff.id AND bs.is_active
      AND public.normalize_staff_role(bs.role) = 'bd'
    ORDER BY bs.created_at DESC
  ) t;

  SELECT COALESCE(json_agg(row_to_json(t)), '[]'::json) INTO v_agencies
  FROM (
    SELECT a.id, a.name, a.agency_code, a.is_active, a.sponsor_staff_id, bs.staff_code AS bd_code
    FROM public.agencies a
    JOIN public.business_staff bs ON bs.id = a.sponsor_staff_id
    WHERE bs.parent_staff_id = v_staff.id AND a.is_active
    ORDER BY a.created_at DESC
  ) t;

  RETURN json_build_object(
    'success', true,
    'staff', json_build_object(
      'id', v_staff.id,
      'staff_code', v_staff.staff_code,
      'role', 'county_admin'
    ),
    'bds', v_bds,
    'agencies', v_agencies
  );
END;
$function$;

GRANT EXECUTE ON FUNCTION public.get_my_county_admin_center() TO authenticated;
