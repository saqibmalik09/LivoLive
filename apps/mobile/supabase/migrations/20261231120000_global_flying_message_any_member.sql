-- World / global flying messages were host-only. Any authenticated user
-- currently in the room may send; coins, cooldown, ban, and banner config
-- stay server-side. Fan-out is unchanged: the gateway emits to every
-- connected client so other rooms see the banner.

CREATE OR REPLACE FUNCTION public.send_global_flying_message(
  p_user_id uuid,
  p_room_id uuid,
  p_content text,
  p_event_id text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_value jsonb;
  v_cfg jsonb := '{}'::jsonb;
  v_enabled boolean := false;
  v_image text := '';
  v_svga text := '';
  v_price integer := 1000;
  v_max_chars integer := 80;
  v_cooldown integer := 15;
  v_host uuid;
  v_banned boolean := false;
  v_coins bigint := 0;
  v_username text := '';
  v_avatar text;
  v_content text;
  v_event text;
  v_tx_ref uuid;
  v_existing public.global_flying_messages%ROWTYPE;
  v_last timestamptz;
  v_row public.global_flying_messages%ROWTYPE;
  v_in_room boolean := false;
BEGIN
  IF p_user_id IS NULL OR p_room_id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'message', 'Missing user or room');
  END IF;

  v_event := btrim(COALESCE(p_event_id, ''));
  IF v_event = '' OR char_length(v_event) > 80 THEN
    RETURN jsonb_build_object('success', false, 'message', 'Invalid event');
  END IF;

  SELECT * INTO v_existing
  FROM public.global_flying_messages
  WHERE event_id = v_event;
  IF FOUND THEN
    IF v_existing.host_id <> p_user_id THEN
      RETURN jsonb_build_object('success', false, 'message', 'Invalid event');
    END IF;
    RETURN jsonb_build_object(
      'success', true,
      'replayed', true,
      'id', v_existing.id,
      'event_id', v_existing.event_id,
      'room_id', v_existing.room_id,
      'user_id', v_existing.host_id,
      'username', v_existing.username,
      'avatar_url', v_existing.avatar_url,
      'content', v_existing.content,
      'image_url', v_existing.image_url,
      'svga_url', v_existing.svga_url,
      'price_coins', v_existing.price_coins,
      'created_at', v_existing.created_at
    );
  END IF;

  v_content := btrim(regexp_replace(COALESCE(p_content, ''), '[[:cntrl:]]+', ' ', 'g'));
  v_content := regexp_replace(v_content, '\s+', ' ', 'g');
  IF v_content = '' THEN
    RETURN jsonb_build_object('success', false, 'message', 'Message required');
  END IF;

  BEGIN
    SELECT value::jsonb INTO v_value
    FROM public.system_settings
    WHERE key = 'global_flying_message';
    IF v_value IS NULL THEN
      v_cfg := '{}'::jsonb;
    ELSIF jsonb_typeof(v_value) = 'string' THEN
      v_cfg := COALESCE((v_value #>> '{}')::jsonb, '{}'::jsonb);
    ELSIF jsonb_typeof(v_value) = 'object' THEN
      v_cfg := v_value;
    ELSE
      v_cfg := '{}'::jsonb;
    END IF;
  EXCEPTION WHEN others THEN
    v_cfg := '{}'::jsonb;
  END;

  v_enabled := lower(COALESCE(v_cfg->>'enabled', 'false')) IN ('true', 't', '1');
  v_image := btrim(COALESCE(v_cfg->>'image_url', ''));
  v_svga := btrim(COALESCE(v_cfg->>'svga_url', ''));
  v_price := GREATEST(0, COALESCE((v_cfg->>'price_coins')::integer, 1000));
  v_max_chars := LEAST(120, GREATEST(1, COALESCE((v_cfg->>'max_chars')::integer, 80)));
  v_cooldown := LEAST(300, GREATEST(0, COALESCE((v_cfg->>'cooldown_seconds')::integer, 15)));

  IF NOT v_enabled THEN
    RETURN jsonb_build_object('success', false, 'message', 'Flying message is disabled');
  END IF;
  IF v_image = '' AND v_svga = '' THEN
    RETURN jsonb_build_object('success', false, 'message', 'Banner is not configured');
  END IF;
  IF char_length(v_content) > v_max_chars THEN
    RETURN jsonb_build_object('success', false, 'message', 'Message too long');
  END IF;

  SELECT host_id INTO v_host
  FROM public.rooms
  WHERE id = p_room_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'Room not found');
  END IF;
  v_in_room := v_host IS NOT NULL AND v_host = p_user_id;
  IF NOT v_in_room THEN
    SELECT EXISTS (
      SELECT 1
      FROM public.room_members rm
      WHERE rm.room_id = p_room_id
        AND rm.user_id = p_user_id
    ) INTO v_in_room;
  END IF;
  IF NOT v_in_room THEN
    RETURN jsonb_build_object('success', false, 'message', 'Join the room to send');
  END IF;

  SELECT COALESCE(is_banned, false), COALESCE(coins, 0), COALESCE(username, ''), avatar_url
  INTO v_banned, v_coins, v_username, v_avatar
  FROM public.users
  WHERE id = p_user_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'message', 'User not found');
  END IF;
  IF v_banned THEN
    RETURN jsonb_build_object('success', false, 'message', 'Account restricted');
  END IF;

  IF v_cooldown > 0 THEN
    SELECT created_at INTO v_last
    FROM public.global_flying_messages
    WHERE host_id = p_user_id
    ORDER BY created_at DESC
    LIMIT 1;
    IF v_last IS NOT NULL AND v_last > now() - make_interval(secs => v_cooldown) THEN
      RETURN jsonb_build_object('success', false, 'message', 'Please wait');
    END IF;
  END IF;

  IF v_event ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    v_tx_ref := v_event::uuid;
  ELSE
    v_tx_ref := NULL;
  END IF;

  IF v_price > 0 THEN
    IF v_coins < v_price THEN
      RETURN jsonb_build_object('success', false, 'message', 'Insufficient balance');
    END IF;
    UPDATE public.users
    SET coins = coins - v_price
    WHERE id = p_user_id;
    INSERT INTO public.transactions (
      user_id, amount, transaction_type, currency_type, reference_id, description
    ) VALUES (
      p_user_id, v_price, 'purchase', 'coin', v_tx_ref,
      'Global flying message'
    );
  END IF;

  INSERT INTO public.global_flying_messages (
    event_id, room_id, host_id, content, username, avatar_url,
    image_url, svga_url, price_coins
  ) VALUES (
    v_event, p_room_id, p_user_id, v_content, COALESCE(NULLIF(v_username, ''), 'User'),
    v_avatar, v_image, v_svga, v_price
  )
  RETURNING * INTO v_row;

  RETURN jsonb_build_object(
    'success', true,
    'replayed', false,
    'id', v_row.id,
    'event_id', v_row.event_id,
    'room_id', v_row.room_id,
    'user_id', v_row.host_id,
    'username', v_row.username,
    'avatar_url', v_row.avatar_url,
    'content', v_row.content,
    'image_url', v_row.image_url,
    'svga_url', v_row.svga_url,
    'price_coins', v_row.price_coins,
    'created_at', v_row.created_at
  );
EXCEPTION
  WHEN unique_violation THEN
    SELECT * INTO v_existing
    FROM public.global_flying_messages
    WHERE event_id = v_event;
    IF FOUND AND v_existing.host_id = p_user_id THEN
      RETURN jsonb_build_object(
        'success', true,
        'replayed', true,
        'id', v_existing.id,
        'event_id', v_existing.event_id,
        'room_id', v_existing.room_id,
        'user_id', v_existing.host_id,
        'username', v_existing.username,
        'avatar_url', v_existing.avatar_url,
        'content', v_existing.content,
        'image_url', v_existing.image_url,
        'svga_url', v_existing.svga_url,
        'price_coins', v_existing.price_coins,
        'created_at', v_existing.created_at
      );
    END IF;
    RETURN jsonb_build_object('success', false, 'message', 'Send failed');
END;
$$;

REVOKE ALL ON FUNCTION public.send_global_flying_message(uuid, uuid, text, text) FROM PUBLIC;
DO $$
DECLARE
  role_name text;
BEGIN
  FOREACH role_name IN ARRAY ARRAY['postgres', 'service_role', 'supabase_admin']
  LOOP
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = role_name) THEN
      EXECUTE format(
        'GRANT EXECUTE ON FUNCTION public.send_global_flying_message(uuid, uuid, text, text) TO %I',
        role_name
      );
    END IF;
  END LOOP;
END $$;
