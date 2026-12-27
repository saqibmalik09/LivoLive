-- Anyone in the room, including the sender, can open a lucky bag once.

UPDATE public.lucky_bag_rules
SET rules = '[
  "Lucky bags can be sent to other users. Room lucky bags are only displayed and collected in the current room.",
  "World blessing bags are displayed outside the room with a floating banner. Tap it to enter the room and claim.",
  "Choose the bag amount, number of recipients, and countdown. After the countdown anyone in the room can open it.",
  "Claimers randomly receive gold coins from the pool. The sender can also open their own bag.",
  "Sending lucky bags does not increase charm value."
]'::jsonb,
    updated_at = now()
WHERE id = 1;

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

GRANT EXECUTE ON FUNCTION public.claim_lucky_bag(uuid) TO authenticated;
