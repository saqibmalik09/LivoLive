-- World flying banners must reach every signed-in client, including other rooms.
-- The gateway still fans out immediately. Realtime is the backup when a room
-- socket misses the gateway event. Rows stay insert-only from the send RPC.

GRANT SELECT ON TABLE public.global_flying_messages TO authenticated;

DROP POLICY IF EXISTS "Authenticated read global flying messages"
  ON public.global_flying_messages;
CREATE POLICY "Authenticated read global flying messages"
  ON public.global_flying_messages
  FOR SELECT
  TO authenticated
  USING (true);

ALTER TABLE public.global_flying_messages REPLICA IDENTITY FULL;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'global_flying_messages'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.global_flying_messages;
  END IF;
END $$;
