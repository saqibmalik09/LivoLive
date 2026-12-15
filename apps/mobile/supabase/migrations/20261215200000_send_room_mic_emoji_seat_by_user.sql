-- Mic emoji send failed when p_seat_index did not match room_seats (stale
-- client index / race). Resolve the caller's seat by user_id first.

CREATE OR REPLACE FUNCTION public.send_room_mic_emoji(
  p_room_id uuid,
  p_emoji_id uuid,
  p_seat_index int
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_emoji public.room_mic_emojis%ROWTYPE;
  v_vip_level int;
  v_seat_index int;
  v_username text;
  v_avatar text;
  v_msg_id uuid;
BEGIN
  IF v_user_id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'Not authenticated');
  END IF;

  -- Prefer the seat this user actually holds. Fall back to the requested
  -- index only when it matches them (older clients / exact index).
  SELECT rs.seat_index
  INTO v_seat_index
  FROM public.room_seats rs
  WHERE rs.room_id = p_room_id
    AND rs.user_id = v_user_id
  ORDER BY
    CASE WHEN rs.seat_index = p_seat_index THEN 0 ELSE 1 END,
    rs.seat_index
  LIMIT 1;

  IF v_seat_index IS NULL THEN
    RETURN jsonb_build_object(
      'success', false,
      'error', 'You must be on a seat to send emoji'
    );
  END IF;

  SELECT *
  INTO v_emoji
  FROM public.room_mic_emojis
  WHERE id = p_emoji_id
    AND is_active = true;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'Emoji not found');
  END IF;

  IF v_emoji.is_premium THEN
    SELECT COALESCE(u.vip_level, 0)
    INTO v_vip_level
    FROM public.users u
    WHERE u.id = v_user_id;

    IF v_vip_level <= 0 THEN
      RETURN jsonb_build_object(
        'success', false,
        'error', 'Premium emoji requires VIP'
      );
    END IF;
  END IF;

  PERFORM 1
  FROM public.room_messages rm
  WHERE rm.room_id = p_room_id
    AND rm.user_id = v_user_id
    AND rm.type = 'mic_emoji'
    AND rm.created_at > clock_timestamp() - interval '2 seconds'
  LIMIT 1;

  IF FOUND THEN
    RETURN jsonb_build_object(
      'success', false,
      'error', 'Please wait before sending another emoji'
    );
  END IF;

  SELECT u.username, u.avatar_url
  INTO v_username, v_avatar
  FROM public.users u
  WHERE u.id = v_user_id;

  INSERT INTO public.room_messages (room_id, user_id, content, type, metadata)
  VALUES (
    p_room_id,
    v_user_id,
    '',
    'mic_emoji',
    jsonb_build_object(
      'emoji_id', p_emoji_id,
      'image_url', v_emoji.image_url,
      'svga_url', v_emoji.svga_url,
      'seat_index', v_seat_index,
      'sender_username', COALESCE(v_username, 'User'),
      'sender_avatar', v_avatar
    )
  )
  RETURNING id INTO v_msg_id;

  RETURN jsonb_build_object(
    'success', true,
    'message_id', v_msg_id,
    'seat_index', v_seat_index,
    'image_url', v_emoji.image_url,
    'svga_url', v_emoji.svga_url
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.send_room_mic_emoji(uuid, uuid, int)
  TO authenticated;
