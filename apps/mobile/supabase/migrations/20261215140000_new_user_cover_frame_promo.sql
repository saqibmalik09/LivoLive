-- New-signup promotional listing cover frame (auto-applied for X days).
-- Config in system_settings.new_user_cover_frame_promo (JSON).
-- Applied on rooms INSERT so hosts never have to open the sheet.

INSERT INTO public.system_settings (key, value, description)
VALUES (
  'new_user_cover_frame_promo',
  '{"enabled":false,"days":7,"source":"catalog","shop_item_id":null,"image_url":"","svga_url":"","badge_tag":"NEW","display_label":"Welcome"}',
  'Auto cover frame for new signups: enabled, days after signup, catalog shop_item_id or custom image/svga/tag/label.'
)
ON CONFLICT (key) DO NOTHING;

CREATE OR REPLACE FUNCTION public.apply_new_user_promo_cover_frame(p_room_id uuid)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_cfg jsonb;
  v_enabled boolean;
  v_days int;
  v_source text;
  v_item_id uuid;
  v_image text;
  v_svga text;
  v_tag text;
  v_label text;
  v_host_id uuid;
  v_user_created timestamptz;
  v_expires timestamptz;
  v_existing_url text;
  v_inv_id uuid;
  v_url text;
BEGIN
  SELECT COALESCE(value::jsonb, '{}'::jsonb)
  INTO v_cfg
  FROM public.system_settings
  WHERE key = 'new_user_cover_frame_promo';

  IF v_cfg IS NULL THEN
    RETURN json_build_object('success', false, 'message', 'No promo config');
  END IF;

  v_enabled := COALESCE((v_cfg->>'enabled')::boolean, false);
  IF NOT v_enabled THEN
    RETURN json_build_object('success', false, 'message', 'Promo disabled');
  END IF;

  v_days := GREATEST(1, COALESCE((v_cfg->>'days')::int, 7));
  v_source := COALESCE(nullif(trim(v_cfg->>'source'), ''), 'catalog');
  v_item_id := nullif(trim(COALESCE(v_cfg->>'shop_item_id', '')), '')::uuid;
  v_image := nullif(trim(COALESCE(v_cfg->>'image_url', '')), '');
  v_svga := nullif(trim(COALESCE(v_cfg->>'svga_url', '')), '');
  v_tag := nullif(trim(COALESCE(v_cfg->>'badge_tag', '')), '');
  v_label := nullif(trim(COALESCE(v_cfg->>'display_label', '')), '');

  SELECT host_id, cover_frame_url
  INTO v_host_id, v_existing_url
  FROM public.rooms
  WHERE id = p_room_id;

  IF v_host_id IS NULL THEN
    RETURN json_build_object('success', false, 'message', 'Room not found');
  END IF;

  -- Do not override a host-chosen frame.
  IF nullif(trim(COALESCE(v_existing_url, '')), '') IS NOT NULL THEN
    RETURN json_build_object('success', false, 'message', 'Room already has a cover frame');
  END IF;

  -- Signup clock from auth.users (always present).
  SELECT created_at INTO v_user_created
  FROM auth.users
  WHERE id = v_host_id;

  IF v_user_created IS NULL THEN
    SELECT COALESCE(u.created_at, now())
    INTO v_user_created
    FROM public.users u
    WHERE u.id = v_host_id;
  END IF;

  IF v_user_created IS NULL THEN
    RETURN json_build_object('success', false, 'message', 'Host user missing');
  END IF;

  v_expires := v_user_created + make_interval(days => v_days);
  IF v_expires <= now() THEN
    RETURN json_build_object('success', false, 'message', 'Promo window ended');
  END IF;

  IF v_source = 'catalog' THEN
    IF v_item_id IS NULL THEN
      RETURN json_build_object('success', false, 'message', 'No catalog frame selected');
    END IF;

    SELECT
      nullif(trim(COALESCE(si.image_url, '')), ''),
      nullif(trim(COALESCE(si.svga_url, '')), ''),
      COALESCE(nullif(trim(COALESCE(si.badge_tag, '')), ''), v_tag),
      COALESCE(
        nullif(trim(COALESCE(si.display_label, '')), ''),
        nullif(trim(COALESCE(si.name, '')), ''),
        v_label
      )
    INTO v_image, v_svga, v_tag, v_label
    FROM public.shop_items si
    LEFT JOIN public.shop_categories sc ON sc.id = si.category_id
    WHERE si.id = v_item_id
      AND COALESCE(si.is_active, true) = true
      AND lower(COALESCE(sc.name, '')) LIKE '%cover frame%';

    IF v_image IS NULL AND v_svga IS NULL THEN
      RETURN json_build_object('success', false, 'message', 'Catalog frame has no media');
    END IF;

    -- Grant inventory once (idempotent).
    SELECT ui.id INTO v_inv_id
    FROM public.user_inventory ui
    WHERE ui.user_id = v_host_id AND ui.item_id = v_item_id
    ORDER BY ui.id DESC
    LIMIT 1;

    IF v_inv_id IS NULL THEN
      INSERT INTO public.user_inventory (user_id, item_id, is_equipped, expires_at, source)
      VALUES (v_host_id, v_item_id, true, v_expires, 'promo')
      RETURNING id INTO v_inv_id;
    ELSE
      UPDATE public.user_inventory
      SET
        is_equipped = true,
        expires_at = CASE
          WHEN expires_at IS NULL OR expires_at < v_expires THEN v_expires
          ELSE expires_at
        END
      WHERE id = v_inv_id;
    END IF;

    -- Unequip other cover frames.
    UPDATE public.user_inventory ui
    SET is_equipped = false
    WHERE ui.user_id = v_host_id
      AND ui.id <> v_inv_id
      AND ui.is_equipped = true
      AND EXISTS (
        SELECT 1
        FROM public.shop_items si
        JOIN public.shop_categories sc ON sc.id = si.category_id
        WHERE si.id = ui.item_id
          AND lower(sc.name) LIKE '%cover frame%'
      );
  ELSE
    -- Custom promo media (not tied to a shop SKU).
    IF v_image IS NULL AND v_svga IS NULL THEN
      RETURN json_build_object('success', false, 'message', 'Custom promo has no media');
    END IF;
    v_inv_id := NULL;
    v_item_id := NULL;
  END IF;

  v_url := COALESCE(v_image, v_svga);

  UPDATE public.rooms
  SET
    cover_frame_item_id = v_item_id,
    cover_frame_inventory_id = v_inv_id,
    cover_frame_url = v_url,
    cover_frame_svga_url = v_svga,
    cover_frame_tag = v_tag,
    cover_frame_label = COALESCE(v_label, 'Welcome'),
    cover_frame_expires_at = v_expires
  WHERE id = p_room_id;

  RETURN json_build_object(
    'success', true,
    'cover_frame_url', v_url,
    'cover_frame_expires_at', v_expires,
    'source', v_source
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.apply_new_user_promo_cover_frame(uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.trg_rooms_apply_new_user_cover_frame()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  PERFORM public.apply_new_user_promo_cover_frame(NEW.id);
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  RAISE WARNING 'new user cover frame promo failed for room %: %', NEW.id, SQLERRM;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS rooms_apply_new_user_cover_frame ON public.rooms;
CREATE TRIGGER rooms_apply_new_user_cover_frame
  AFTER INSERT ON public.rooms
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_rooms_apply_new_user_cover_frame();

NOTIFY pgrst, 'reload schema';
