-- Room listing cover frames (Hot / Room cards).
-- Shop category "Cover Frame" + denormalized rooms.cover_frame_* for fast feed reads.
-- Listing clients must prefer image_url (never play SVGA in scroll lists).

ALTER TABLE public.shop_items
  ADD COLUMN IF NOT EXISTS badge_tag text,
  ADD COLUMN IF NOT EXISTS display_label text;

COMMENT ON COLUMN public.shop_items.badge_tag IS
  'Short chip overlay on listing cover frame (e.g. HOT, NEW).';
COMMENT ON COLUMN public.shop_items.display_label IS
  'Optional display label for Cover Frame shop items.';

INSERT INTO public.shop_categories (name, display_order)
SELECT 'Cover Frame', 45
WHERE NOT EXISTS (
  SELECT 1 FROM public.shop_categories WHERE lower(name) = 'cover frame'
);

ALTER TABLE public.rooms
  ADD COLUMN IF NOT EXISTS cover_frame_item_id uuid REFERENCES public.shop_items(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS cover_frame_inventory_id uuid,
  ADD COLUMN IF NOT EXISTS cover_frame_url text,
  ADD COLUMN IF NOT EXISTS cover_frame_svga_url text,
  ADD COLUMN IF NOT EXISTS cover_frame_tag text,
  ADD COLUMN IF NOT EXISTS cover_frame_label text,
  ADD COLUMN IF NOT EXISTS cover_frame_expires_at timestamptz;

CREATE INDEX IF NOT EXISTS rooms_cover_frame_item_id_idx
  ON public.rooms (cover_frame_item_id)
  WHERE cover_frame_item_id IS NOT NULL;

-- Apply an owned Cover Frame inventory row onto the host's room listing.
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
  -- Feed uses static image only; fall back to svga url only when no image (clients still skip SVGA play).
  IF v_url IS NULL THEN
    v_url := v_svga;
  END IF;

  -- One equipped Cover Frame per user inventory.
  UPDATE public.user_inventory ui
  SET is_equipped = false
  WHERE ui.user_id = v_user_id
    AND ui.is_equipped = true
    AND ui.id <> p_inventory_id
    AND EXISTS (
      SELECT 1
      FROM public.shop_items si
      JOIN public.shop_categories sc ON sc.id = si.category_id
      WHERE si.id = ui.item_id
        AND lower(sc.name) LIKE '%cover frame%'
    );

  UPDATE public.user_inventory
  SET is_equipped = true
  WHERE id = p_inventory_id;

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

CREATE OR REPLACE FUNCTION public.clear_room_cover_frame(
  p_room_id uuid
)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_host_id uuid;
  v_inv_id uuid;
BEGIN
  IF v_user_id IS NULL THEN
    RETURN json_build_object('success', false, 'message', 'Not authenticated');
  END IF;

  SELECT host_id, cover_frame_inventory_id
  INTO v_host_id, v_inv_id
  FROM public.rooms
  WHERE id = p_room_id;

  IF v_host_id IS NULL THEN
    RETURN json_build_object('success', false, 'message', 'Room not found');
  END IF;
  IF v_host_id <> v_user_id THEN
    RETURN json_build_object('success', false, 'message', 'Only the room host can clear cover frame');
  END IF;

  IF v_inv_id IS NOT NULL THEN
    UPDATE public.user_inventory
    SET is_equipped = false
    WHERE id = v_inv_id AND user_id = v_user_id;
  END IF;

  UPDATE public.rooms
  SET
    cover_frame_item_id = NULL,
    cover_frame_inventory_id = NULL,
    cover_frame_url = NULL,
    cover_frame_svga_url = NULL,
    cover_frame_tag = NULL,
    cover_frame_label = NULL,
    cover_frame_expires_at = NULL
  WHERE id = p_room_id;

  RETURN json_build_object('success', true);
END;
$$;

GRANT EXECUTE ON FUNCTION public.apply_room_cover_frame(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.clear_room_cover_frame(uuid) TO authenticated;

-- Expose cover frame on active room listings (null when expired).
-- Keep ranking CTE identical to 20260922180000_ranking_trigger_no_gift_log_scan.sql.
DROP VIEW IF EXISTS public.active_rooms_with_rankings;

CREATE VIEW public.active_rooms_with_rankings AS
WITH room_seat_stats AS (
  SELECT
    s.room_id,
    COUNT(*)::int AS seated_users_count
  FROM public.room_seats s
  WHERE s.user_id IS NOT NULL
  GROUP BY s.room_id
),
room_recent_ranks AS (
  SELECT
    r.id AS room_id,
    CASE
      WHEN rs.recent_gift_window_start IS NULL
        OR rs.recent_gift_window_start < (now() - interval '30 minutes')
        THEN 0::bigint
      ELSE COALESCE(rs.recent_gift_score, 0)::bigint
    END AS ranking_score,
    COALESCE(ss.seated_users_count, 0)::int AS seated_users_count,
    ROW_NUMBER() OVER (
      ORDER BY COALESCE(ss.seated_users_count, 0) DESC,
               COALESCE(r.online_users_count, 0) DESC,
               CASE
                 WHEN rs.recent_gift_window_start IS NULL
                   OR rs.recent_gift_window_start < (now() - interval '30 minutes')
                   THEN 0::bigint
                 ELSE COALESCE(rs.recent_gift_score, 0)::bigint
               END DESC,
               r.created_at ASC,
               r.id ASC
    )::int AS recent_rank
  FROM public.rooms r
  LEFT JOIN public.room_stats rs ON rs.room_id = r.id
  LEFT JOIN room_seat_stats ss ON ss.room_id = r.id
  WHERE r.is_active = true
),
room_seat_avatars AS (
  SELECT
    room_id,
    jsonb_agg(avatar_url) AS avatars
  FROM (
    SELECT
      s.room_id,
      u.avatar_url,
      ROW_NUMBER() OVER (PARTITION BY s.room_id ORDER BY s.seat_index ASC) AS rank
    FROM public.room_seats s
    JOIN public.users u ON u.id = s.user_id
    WHERE s.user_id IS NOT NULL
  ) ranked
  WHERE rank <= 3
  GROUP BY room_id
)
SELECT
  r.id,
  r.short_id,
  r.host_id,
  r.title,
  r.theme,
  r.is_active,
  r.room_password,
  r.is_locked,
  r.created_at,
  r.room_topic,
  r.image_url,
  r.announcement,
  r.country_code,
  r.is_private,
  r.decoration_id,
  r.membership_tag_name,
  r.membership_tag_color,
  r.mic_count,
  r.party_mode,
  r.background_url,
  r.youtube_state,
  r.online_users_count,
  COALESCE(rr.seated_users_count, 0)::int AS seated_users_count,
  r.chat_cleared_at,
  r.admin_only_chat,
  r.is_pinned,
  r.pin_order,
  CASE
    WHEN nullif(trim(COALESCE(r.cover_frame_url, '')), '') IS NOT NULL
     AND (r.cover_frame_expires_at IS NULL OR r.cover_frame_expires_at > now())
    THEN r.cover_frame_url
    ELSE NULL
  END AS cover_frame_url,
  CASE
    WHEN nullif(trim(COALESCE(r.cover_frame_url, '')), '') IS NOT NULL
     AND (r.cover_frame_expires_at IS NULL OR r.cover_frame_expires_at > now())
    THEN r.cover_frame_svga_url
    ELSE NULL
  END AS cover_frame_svga_url,
  CASE
    WHEN nullif(trim(COALESCE(r.cover_frame_url, '')), '') IS NOT NULL
     AND (r.cover_frame_expires_at IS NULL OR r.cover_frame_expires_at > now())
    THEN r.cover_frame_tag
    ELSE NULL
  END AS cover_frame_tag,
  CASE
    WHEN nullif(trim(COALESCE(r.cover_frame_url, '')), '') IS NOT NULL
     AND (r.cover_frame_expires_at IS NULL OR r.cover_frame_expires_at > now())
    THEN r.cover_frame_label
    ELSE NULL
  END AS cover_frame_label,
  CASE
    WHEN nullif(trim(COALESCE(r.cover_frame_url, '')), '') IS NOT NULL
     AND (r.cover_frame_expires_at IS NULL OR r.cover_frame_expires_at > now())
    THEN r.cover_frame_expires_at
    ELSE NULL
  END AS cover_frame_expires_at,
  u.username AS host_name,
  u.avatar_url AS host_avatar,
  u.short_id AS host_short_id,
  u.vip_level AS host_vip_level,
  u.country_code AS host_country_code,
  COALESCE(vp.has_room_priority, false) AS has_room_priority,
  rr.recent_rank AS current_rank,
  rr.ranking_score,
  'daily'::text AS ranking_type,
  ra.badge_url AS rank_badge,
  ra.frame_url AS rank_frame,
  COALESCE(rsa.avatars, '[]'::jsonb) AS top_avatars
FROM public.rooms r
LEFT JOIN public.users u ON r.host_id = u.id
LEFT JOIN public.vip_plans vp ON u.vip_level = vp.level
LEFT JOIN room_recent_ranks rr ON rr.room_id = r.id
LEFT JOIN room_seat_avatars rsa ON rsa.room_id = r.id
LEFT JOIN public.ranking_assets ra
  ON rr.recent_rank = ra.rank_position
 AND ra.ranking_type = 'daily'
 AND ra.category = 'Room'
WHERE r.is_active = true;

GRANT SELECT ON public.active_rooms_with_rankings TO authenticated, anon;

NOTIFY pgrst, 'reload schema';
