-- Cover Frame is a room listing asset (Hot/Room cards), not a seat profile
-- ring. Stop marking Cover Frame inventory as is_equipped so seat-wear
-- attach cannot pick it up even on older gateways.

CREATE OR REPLACE FUNCTION public.apply_room_cover_frame(
  p_room_id uuid,
  p_inventory_id uuid
)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_host_id uuid;
  v_inv record;
  v_item record;
  v_cat text;
  v_url text;
  v_svga text;
BEGIN
  IF v_user_id IS NULL THEN
    RETURN json_build_object('success', false, 'message', 'Not authenticated');
  END IF;

  SELECT host_id INTO v_host_id FROM public.rooms WHERE id = p_room_id;
  IF v_host_id IS NULL THEN
    RETURN json_build_object('success', false, 'message', 'Room not found');
  END IF;
  IF v_host_id <> v_user_id THEN
    RETURN json_build_object('success', false, 'message', 'Only the room host can set cover frame');
  END IF;

  SELECT ui.id, ui.user_id, ui.item_id, ui.expires_at, ui.is_equipped
  INTO v_inv
  FROM public.user_inventory ui
  WHERE ui.id = p_inventory_id
  FOR UPDATE;

  IF v_inv.id IS NULL THEN
    RETURN json_build_object('success', false, 'message', 'Inventory item not found');
  END IF;
  IF v_inv.user_id <> v_user_id THEN
    RETURN json_build_object('success', false, 'message', 'Not your inventory item');
  END IF;
  IF v_inv.expires_at IS NOT NULL AND v_inv.expires_at <= now() THEN
    RETURN json_build_object('success', false, 'message', 'Item expired');
  END IF;

  SELECT si.id, si.image_url, si.svga_url, si.badge_tag, si.display_label, si.name,
         lower(COALESCE(sc.name, '')) AS category_name
  INTO v_item
  FROM public.shop_items si
  LEFT JOIN public.shop_categories sc ON sc.id = si.category_id
  WHERE si.id = v_inv.item_id;

  IF v_item.id IS NULL THEN
    RETURN json_build_object('success', false, 'message', 'Shop item not found');
  END IF;

  v_cat := COALESCE(v_item.category_name, '');
  IF position('cover frame' in v_cat) = 0 AND position('cover_frame' in v_cat) = 0 THEN
    RETURN json_build_object('success', false, 'message', 'Not a Cover Frame item');
  END IF;

  v_url := nullif(trim(COALESCE(v_item.image_url, '')), '');
  v_svga := nullif(trim(COALESCE(v_item.svga_url, '')), '');
  IF v_url IS NULL AND v_svga IS NULL THEN
    RETURN json_build_object('success', false, 'message', 'Frame has no media');
  END IF;
  IF v_url IS NULL THEN
    v_url := v_svga;
  END IF;

  -- Active cover is stored on rooms.* only. Do not flip is_equipped — that
  -- flag is for seat/profile wear and made Cover Frames show over seats.
  UPDATE public.user_inventory ui
  SET is_equipped = false
  WHERE ui.user_id = v_user_id
    AND ui.is_equipped = true
    AND EXISTS (
      SELECT 1
      FROM public.shop_items si
      JOIN public.shop_categories sc ON sc.id = si.category_id
      WHERE si.id = ui.item_id
        AND lower(sc.name) LIKE '%cover frame%'
    );

  UPDATE public.rooms
  SET
    cover_frame_item_id = v_item.id,
    cover_frame_inventory_id = p_inventory_id,
    cover_frame_url = v_url,
    cover_frame_svga_url = v_svga,
    cover_frame_tag = nullif(trim(COALESCE(v_item.badge_tag, '')), ''),
    cover_frame_label = COALESCE(
      nullif(trim(COALESCE(v_item.display_label, '')), ''),
      nullif(trim(COALESCE(v_item.name, '')), '')
    ),
    cover_frame_expires_at = v_inv.expires_at
  WHERE id = p_room_id;

  RETURN json_build_object(
    'success', true,
    'cover_frame_url', v_url,
    'cover_frame_svga_url', v_svga,
    'cover_frame_tag', nullif(trim(COALESCE(v_item.badge_tag, '')), ''),
    'cover_frame_label', COALESCE(
      nullif(trim(COALESCE(v_item.display_label, '')), ''),
      nullif(trim(COALESCE(v_item.name, '')), '')
    ),
    'cover_frame_expires_at', v_inv.expires_at
  );
END;
$$;

-- One-shot: clear any Cover Frame rows still marked equipped from older applies.
UPDATE public.user_inventory ui
SET is_equipped = false
WHERE ui.is_equipped = true
  AND EXISTS (
    SELECT 1
    FROM public.shop_items si
    JOIN public.shop_categories sc ON sc.id = si.category_id
    WHERE si.id = ui.item_id
      AND lower(sc.name) LIKE '%cover frame%'
  );

GRANT EXECUTE ON FUNCTION public.apply_room_cover_frame(uuid, uuid) TO authenticated;
