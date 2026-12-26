-- Live refresh when a grant changes. Expand only: new publication tables,
-- replica identity, and notify triggers. Old clients ignore the extra events.

DO $$
DECLARE
  t text;
  tables text[] := ARRAY[
    'room_members',
    'agency_members',
    'agencies',
    'business_staff',
    'user_inventory'
  ];
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    CREATE PUBLICATION supabase_realtime;
  END IF;

  FOREACH t IN ARRAY tables LOOP
    IF to_regclass('public.' || t) IS NULL THEN
      RAISE NOTICE 'skip missing table: %', t;
      CONTINUE;
    END IF;

    EXECUTE format('ALTER TABLE public.%I REPLICA IDENTITY FULL', t);

    IF NOT EXISTS (
      SELECT 1
      FROM pg_publication_rel pr
      JOIN pg_publication p ON p.oid = pr.prpubid
      JOIN pg_class c ON c.oid = pr.prrelid
      JOIN pg_namespace n ON n.oid = c.relnamespace
      WHERE p.pubname = 'supabase_realtime'
        AND n.nspname = 'public'
        AND c.relname = t
    ) THEN
      EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', t);
    END IF;
  END LOOP;
END $$;

CREATE OR REPLACE FUNCTION public.notify_profile_changed()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  uid uuid;
BEGIN
  IF TG_TABLE_NAME = 'agencies' THEN
    uid := COALESCE(NEW.owner_id, OLD.owner_id);
  ELSIF TG_TABLE_NAME = 'users' THEN
    uid := COALESCE(NEW.id, OLD.id);
  ELSE
    uid := COALESCE(NEW.user_id, OLD.user_id);
  END IF;
  IF uid IS NULL THEN
    RETURN COALESCE(NEW, OLD);
  END IF;
  PERFORM pg_notify(
    'sklive_profile',
    json_build_object('user_id', uid, 'source', TG_TABLE_NAME)::text
  );
  RETURN COALESCE(NEW, OLD);
END;
$$;

CREATE OR REPLACE FUNCTION public.notify_room_role_changed()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  rid uuid;
  uid uuid;
  new_role text;
BEGIN
  IF TG_OP = 'UPDATE' AND OLD.role IS NOT DISTINCT FROM NEW.role THEN
    RETURN NEW;
  END IF;
  rid := COALESCE(NEW.room_id, OLD.room_id);
  uid := COALESCE(NEW.user_id, OLD.user_id);
  new_role := CASE WHEN TG_OP = 'DELETE' THEN 'member' ELSE NEW.role END;
  IF rid IS NULL OR uid IS NULL THEN
    RETURN COALESCE(NEW, OLD);
  END IF;
  PERFORM pg_notify(
    'sklive_room_role',
    json_build_object(
      'room_id', rid,
      'user_id', uid,
      'role', new_role
    )::text
  );
  RETURN COALESCE(NEW, OLD);
END;
$$;

DROP TRIGGER IF EXISTS agency_members_profile_notify ON public.agency_members;
CREATE TRIGGER agency_members_profile_notify
  AFTER INSERT OR UPDATE OR DELETE ON public.agency_members
  FOR EACH ROW
  EXECUTE FUNCTION public.notify_profile_changed();

DROP TRIGGER IF EXISTS agencies_profile_notify ON public.agencies;
CREATE TRIGGER agencies_profile_notify
  AFTER INSERT OR UPDATE OR DELETE ON public.agencies
  FOR EACH ROW
  EXECUTE FUNCTION public.notify_profile_changed();

DROP TRIGGER IF EXISTS business_staff_profile_notify ON public.business_staff;
CREATE TRIGGER business_staff_profile_notify
  AFTER INSERT OR UPDATE OR DELETE ON public.business_staff
  FOR EACH ROW
  EXECUTE FUNCTION public.notify_profile_changed();

DROP TRIGGER IF EXISTS user_inventory_profile_notify ON public.user_inventory;
CREATE TRIGGER user_inventory_profile_notify
  AFTER INSERT OR UPDATE OR DELETE ON public.user_inventory
  FOR EACH ROW
  EXECUTE FUNCTION public.notify_profile_changed();

DROP TRIGGER IF EXISTS room_members_role_notify ON public.room_members;
CREATE TRIGGER room_members_role_notify
  AFTER INSERT OR UPDATE OF role OR DELETE ON public.room_members
  FOR EACH ROW
  EXECUTE FUNCTION public.notify_room_role_changed();

DO $$
DECLARE
  cols text[] := ARRAY[]::text[];
  col text;
BEGIN
  FOREACH col IN ARRAY ARRAY['is_merchant', 'is_reseller', 'vip_level'] LOOP
    IF EXISTS (
      SELECT 1
      FROM information_schema.columns
      WHERE table_schema = 'public'
        AND table_name = 'users'
        AND column_name = col
    ) THEN
      cols := cols || col;
    END IF;
  END LOOP;
  IF array_length(cols, 1) IS NULL THEN
    RETURN;
  END IF;
  DROP TRIGGER IF EXISTS users_profile_notify ON public.users;
  EXECUTE format(
    'CREATE TRIGGER users_profile_notify
       AFTER UPDATE OF %s ON public.users
       FOR EACH ROW
       EXECUTE FUNCTION public.notify_profile_changed()',
    (SELECT string_agg(format('%I', c), ', ') FROM unnest(cols) AS c)
  );
END $$;
