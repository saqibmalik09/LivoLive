-- Lucky bag wait countdown, room comment, and claim window.
-- Sender picks 0/1/3/5 minutes. Claim stays locked until open_at.
-- After open, leftover coins refund when the 2-minute claim window ends.

ALTER TABLE public.lucky_bags
  ADD COLUMN IF NOT EXISTS countdown_minutes integer NOT NULL DEFAULT 0;

ALTER TABLE public.lucky_bags
  ADD COLUMN IF NOT EXISTS open_at timestamptz;

UPDATE public.lucky_bags
SET open_at = created_at
WHERE open_at IS NULL;

ALTER TABLE public.lucky_bags
  ALTER COLUMN open_at SET DEFAULT now();

ALTER TABLE public.lucky_bags
  ALTER COLUMN open_at SET NOT NULL;

ALTER TABLE public.lucky_bags
  DROP CONSTRAINT IF EXISTS lucky_bags_countdown_minutes_check;

ALTER TABLE public.lucky_bags
  ADD CONSTRAINT lucky_bags_countdown_minutes_check
  CHECK (countdown_minutes IN (0, 1, 3, 5));

UPDATE public.lucky_bag_rules
SET rules = '[
  "Lucky bags can be sent to other users. Room lucky bags are only displayed and collected in the current room.",
  "World blessing bags are displayed outside the room with a floating banner. Tap it to enter the room and claim.",
  "Choose the bag amount, number of recipients, and countdown. After the countdown anyone in the room can open it.",
  "Claimers randomly receive gold coins from the pool. The sender cannot claim their own bag.",
  "Sending lucky bags does not increase charm value."
]'::jsonb,
    updated_at = now()
WHERE id = 1;

CREATE OR REPLACE FUNCTION public.create_lucky_bag(
  p_room_id uuid,
  p_scope text,
  p_tier_id uuid,
  p_recipient_count integer,
  p_countdown_minutes integer DEFAULT 0
)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_tier public.lucky_bag_tiers%ROWTYPE;
  v_sender_coins bigint;
  v_splits integer[];
  v_bag_id uuid;
  v_sender_name text;
  v_countdown integer := COALESCE(p_countdown_minutes, 0);
  v_open_at timestamptz;
  v_expires_at timestamptz;
BEGIN
  IF v_user_id IS NULL THEN
    RETURN json_build_object('success', false, 'message', 'Not authenticated');
  END IF;

  IF p_scope NOT IN ('room', 'world') THEN
    RETURN json_build_object('success', false, 'message', 'Invalid scope');
  END IF;

  IF v_countdown NOT IN (0, 1, 3, 5) THEN
    RETURN json_build_object('success', false, 'message', 'Invalid countdown');
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.rooms WHERE id = p_room_id) THEN
    RETURN json_build_object('success', false, 'message', 'Room not found');
  END IF;

  SELECT * INTO v_tier
  FROM public.lucky_bag_tiers
  WHERE id = p_tier_id AND is_active = TRUE;

  IF NOT FOUND THEN
    RETURN json_build_object('success', false, 'message', 'Tier not found');
  END IF;

  IF NOT (p_recipient_count = ANY (v_tier.recipient_options)) THEN
    RETURN json_build_object('success', false, 'message', 'Invalid recipient count');
  END IF;

  SELECT coins INTO v_sender_coins
  FROM public.users
  WHERE id = v_user_id
  FOR UPDATE;

  IF COALESCE(v_sender_coins, 0) < v_tier.total_coins THEN
    RETURN json_build_object('success', false, 'message', 'Insufficient coins');
  END IF;

  v_splits := public.generate_lucky_bag_splits(v_tier.total_coins, p_recipient_count);
  v_open_at := now() + make_interval(mins => v_countdown);
  v_expires_at := v_open_at + interval '2 minutes';

  UPDATE public.users
  SET coins = coins - v_tier.total_coins
  WHERE id = v_user_id;

  INSERT INTO public.lucky_bags (
    room_id, sender_id, scope, tier_id, total_coins, recipient_count,
    remaining_coins, coin_splits, countdown_minutes, open_at, expires_at
  )
  VALUES (
    p_room_id, v_user_id, p_scope, p_tier_id, v_tier.total_coins, p_recipient_count,
    v_tier.total_coins, v_splits, v_countdown, v_open_at, v_expires_at
  )
  RETURNING id INTO v_bag_id;

  SELECT username INTO v_sender_name FROM public.users WHERE id = v_user_id;

  INSERT INTO public.room_messages (room_id, user_id, content, type, metadata)
  VALUES (
    p_room_id,
    v_user_id,
    'Lucky Bag',
    'lucky_bag',
    jsonb_build_object(
      'event_id', v_bag_id::text,
      'bag_id', v_bag_id::text,
      'scope', p_scope,
      'total_coins', v_tier.total_coins,
      'recipient_count', p_recipient_count,
      'countdown_minutes', v_countdown,
      'open_at', v_open_at,
      'expires_at', v_expires_at
    )
  );

  RETURN json_build_object(
    'success', true,
    'bag_id', v_bag_id,
    'scope', p_scope,
    'total_coins', v_tier.total_coins,
    'recipient_count', p_recipient_count,
    'countdown_minutes', v_countdown,
    'open_at', v_open_at,
    'expires_at', v_expires_at,
    'sender_name', COALESCE(v_sender_name, 'User')
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.claim_lucky_bag(p_bag_id uuid)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_bag public.lucky_bags%ROWTYPE;
  v_claim_amount integer;
  v_claim_index integer;
BEGIN
  IF v_user_id IS NULL THEN
    RETURN json_build_object('success', false, 'message', 'Not authenticated');
  END IF;

  SELECT * INTO v_bag
  FROM public.lucky_bags
  WHERE id = p_bag_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN json_build_object('success', false, 'message', 'Bag not found');
  END IF;

  IF v_bag.status <> 'active' THEN
    RETURN json_build_object('success', false, 'message', 'Bag is no longer active');
  END IF;

  IF v_bag.expires_at <= now() THEN
    PERFORM public.expire_lucky_bag(p_bag_id);
    RETURN json_build_object('success', false, 'message', 'Bag expired');
  END IF;

  IF v_bag.open_at > now() THEN
    RETURN json_build_object('success', false, 'message', 'Bag is not open yet');
  END IF;

  IF v_bag.claimed_count >= v_bag.recipient_count THEN
    UPDATE public.lucky_bags SET status = 'finished' WHERE id = p_bag_id;
    RETURN json_build_object('success', false, 'message', 'Bag fully claimed');
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.lucky_bag_claims
    WHERE bag_id = p_bag_id AND user_id = v_user_id
  ) THEN
    RETURN json_build_object('success', false, 'message', 'Already claimed');
  END IF;

  IF v_bag.sender_id = v_user_id THEN
    RETURN json_build_object('success', false, 'message', 'Sender cannot claim own bag');
  END IF;

  v_claim_index := v_bag.claimed_count + 1;
  v_claim_amount := v_bag.coin_splits[v_claim_index];

  INSERT INTO public.lucky_bag_claims (bag_id, user_id, coins)
  VALUES (p_bag_id, v_user_id, v_claim_amount);

  UPDATE public.users
  SET coins = coins + v_claim_amount
  WHERE id = v_user_id;

  UPDATE public.lucky_bags
  SET
    claimed_count = claimed_count + 1,
    remaining_coins = remaining_coins - v_claim_amount,
    status = CASE
      WHEN claimed_count + 1 >= recipient_count THEN 'finished'
      ELSE status
    END
  WHERE id = p_bag_id;

  RETURN json_build_object(
    'success', true,
    'coins', v_claim_amount,
    'remaining_slots', v_bag.recipient_count - v_bag.claimed_count - 1
  );
END;
$function$;

-- Old app builds still call the 4-arg RPC. Keep it and default countdown to 0.
CREATE OR REPLACE FUNCTION public.create_lucky_bag(
  p_room_id uuid,
  p_scope text,
  p_tier_id uuid,
  p_recipient_count integer
)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $function$
BEGIN
  RETURN public.create_lucky_bag(
    p_room_id,
    p_scope,
    p_tier_id,
    p_recipient_count,
    0
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.create_lucky_bag(uuid, text, uuid, integer, integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.create_lucky_bag(uuid, text, uuid, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_lucky_bag(uuid, text, uuid, integer, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.create_lucky_bag(uuid, text, uuid, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.claim_lucky_bag(uuid) TO authenticated;
