-- Manual wealth (sender) and charm (receiver) levels must not drop when a
-- later gift recalculates the ladder from EXP. Gift EXP can still raise them.

CREATE OR REPLACE FUNCTION public.keep_assigned_ladder_levels()
RETURNS trigger
LANGUAGE plpgsql
AS $function$
BEGIN
  IF TG_OP <> 'UPDATE' THEN
    RETURN NEW;
  END IF;

  -- A gift or shop spend raises EXP. Keep the higher of the recalculated
  -- ladder and the level already on the account, including a dashboard assign.
  IF COALESCE(NEW.wealth_value, 0) >= COALESCE(OLD.wealth_value, 0) THEN
    NEW.wealth_level := GREATEST(
      COALESCE(NEW.wealth_level, 1),
      COALESCE(OLD.wealth_level, 1),
      public.calc_wealth_level(COALESCE(NEW.wealth_value, 0))
    );
  END IF;

  IF COALESCE(NEW.charm_value, 0) >= COALESCE(OLD.charm_value, 0) THEN
    NEW.charm_level := GREATEST(
      COALESCE(NEW.charm_level, 1),
      COALESCE(OLD.charm_level, 1),
      public.calc_charm_level(COALESCE(NEW.charm_value, 0))
    );
  END IF;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_users_keep_ladder_floor ON public.users;
CREATE TRIGGER trg_users_keep_ladder_floor
  BEFORE UPDATE OF wealth_level, wealth_value, charm_level, charm_value
  ON public.users
  FOR EACH ROW
  EXECUTE FUNCTION public.keep_assigned_ladder_levels();
