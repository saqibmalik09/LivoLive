const { Client } = require("pg");

/**
 * Postgres NOTIFY -> live room/profile refresh.
 * A dropped LISTEN connection reconnects; the request pool is left alone
 * because a pooled connection cannot stay in LISTEN.
 */
function startProfileNotify({
  databaseUrl,
  onProfile,
  onRoomRole,
  log = console,
}) {
  if (!databaseUrl) {
    log.warn("[profile-notify] DATABASE_URL missing — live grants stay cached");
    return { stop() {} };
  }

  let client = null;
  let stopped = false;
  let retry = null;

  async function connect() {
    if (stopped) return;
    const next = new Client({
      connectionString: databaseUrl,
      ssl: databaseUrl.includes("supabase.com")
        ? { rejectUnauthorized: false }
        : undefined,
    });
    next.on("error", (err) => {
      log.warn("[profile-notify] connection error:", err.message);
      scheduleReconnect();
    });
    next.on("notification", (msg) => {
      let payload = null;
      try {
        payload = JSON.parse(msg.payload || "{}");
      } catch (_) {
        return;
      }
      if (!payload || typeof payload !== "object") return;
      if (msg.channel === "sklive_profile") {
        Promise.resolve(onProfile(payload)).catch((err) =>
          log.warn("[profile-notify] profile:", err.message),
        );
      } else if (msg.channel === "sklive_room_role") {
        Promise.resolve(onRoomRole(payload)).catch((err) =>
          log.warn("[profile-notify] room role:", err.message),
        );
      }
    });
    try {
      await next.connect();
      await next.query("LISTEN sklive_profile");
      await next.query("LISTEN sklive_room_role");
      client = next;
      log.log("[profile-notify] listening");
    } catch (err) {
      log.warn("[profile-notify] listen failed:", err.message);
      try {
        await next.end();
      } catch (_) {}
      scheduleReconnect();
    }
  }

  function scheduleReconnect() {
    if (stopped || retry) return;
    const old = client;
    client = null;
    if (old) {
      old.removeAllListeners();
      old.end().catch(() => {});
    }
    retry = setTimeout(() => {
      retry = null;
      connect();
    }, 2000);
    if (typeof retry.unref === "function") retry.unref();
  }

  connect();

  return {
    stop() {
      stopped = true;
      if (retry) clearTimeout(retry);
      const old = client;
      client = null;
      if (old) old.end().catch(() => {});
    },
  };
}

module.exports = { startProfileNotify };
