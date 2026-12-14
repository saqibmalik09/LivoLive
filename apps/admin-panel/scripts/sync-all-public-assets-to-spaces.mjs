/**
 * Copy public Supabase Storage objects → DigitalOcean Spaces.
 * Runs on a machine WITH disk (your PC). Does not write files on Hostinger.
 *
 * Key layout (same as R2 / MediaUrlUtil):
 *   shop_assets/<path>  →  <path>
 *   other buckets       →  <bucket>/<path>
 * Skips real_name_kyc unless --include-private-kyc
 *
 *   set MEDIA_S3_* and SUPABASE_* then:
 *   node scripts/sync-all-public-assets-to-spaces.mjs
 *   node scripts/sync-all-public-assets-to-spaces.mjs --buckets=profiles,shop_assets
 */
import { readFileSync, existsSync } from "node:fs";
import { resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { spacesHead, spacesPut, spacesPublicBase } from "./s3-spaces-put.mjs";

const __dirname = dirname(fileURLToPath(import.meta.url));
function loadEnvFile(path) {
  if (!existsSync(path)) return;
  for (const line of readFileSync(path, "utf8").split("\n")) {
    const m = line.match(/^([A-Z0-9_]+)=(.*)$/);
    if (!m || process.env[m[1]]) continue;
    process.env[m[1]] = m[2].replace(/^["']|["']$/g, "");
  }
}
loadEnvFile(resolve(__dirname, "../.env.local"));
loadEnvFile(resolve(__dirname, "../.env"));
loadEnvFile(resolve(__dirname, ".env"));

const SUPABASE_URL = (process.env.NEXT_PUBLIC_SUPABASE_URL || "").replace(/\/$/, "");
const SERVICE_KEY = process.env.SUPABASE_SERVICE_ROLE_KEY || "";
const CONCURRENCY = Number(process.env.R2_SYNC_CONCURRENCY || 8);
const NEVER_BY_DEFAULT = new Set(["real_name_kyc"]);

if (!SUPABASE_URL || !SERVICE_KEY) {
  console.error("Need NEXT_PUBLIC_SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY");
  process.exit(1);
}
if (!process.env.MEDIA_S3_ACCESS_KEY || !process.env.MEDIA_S3_SECRET_KEY) {
  console.error("Need MEDIA_S3_ACCESS_KEY and MEDIA_S3_SECRET_KEY");
  process.exit(1);
}

const authHeaders = {
  Authorization: `Bearer ${SERVICE_KEY}`,
  apikey: SERVICE_KEY,
};

function encodeObjectKey(key) {
  return key
    .replace(/^\//, "")
    .split("/")
    .map((s) => encodeURIComponent(s))
    .join("/");
}

function contentTypeFor(path) {
  const lower = path.toLowerCase();
  if (lower.endsWith(".svga")) return "application/octet-stream";
  if (lower.endsWith(".png")) return "image/png";
  if (lower.endsWith(".webp")) return "image/webp";
  if (lower.endsWith(".jpg") || lower.endsWith(".jpeg")) return "image/jpeg";
  if (lower.endsWith(".gif")) return "image/gif";
  if (lower.endsWith(".mp3")) return "audio/mpeg";
  if (lower.endsWith(".mp4")) return "video/mp4";
  if (lower.endsWith(".svg")) return "image/svg+xml";
  if (lower.endsWith(".json")) return "application/json";
  return "application/octet-stream";
}

function toSpacesKey(bucket, objectPath) {
  if (bucket === "shop_assets") return objectPath;
  return `${bucket}/${objectPath}`;
}

async function listAllBuckets() {
  const res = await fetch(`${SUPABASE_URL}/storage/v1/bucket`, { headers: authHeaders });
  if (!res.ok) throw new Error(`bucket list ${res.status} ${await res.text()}`);
  return res.json();
}

async function listFolder(bucket, prefix, offset, limit) {
  const res = await fetch(
    `${SUPABASE_URL}/storage/v1/object/list/${encodeURIComponent(bucket)}`,
    {
      method: "POST",
      headers: { ...authHeaders, "Content-Type": "application/json" },
      body: JSON.stringify({
        prefix: prefix ? `${prefix}/` : "",
        limit,
        offset,
        sortBy: { column: "name", order: "asc" },
      }),
    },
  );
  if (!res.ok) {
    throw new Error(`list ${bucket}/${prefix}: ${res.status} ${await res.text()}`);
  }
  return res.json();
}

async function listBucketObjects(bucket) {
  const files = [];
  async function walk(prefix = "") {
    let offset = 0;
    const limit = 1000;
    for (;;) {
      const rows = await listFolder(bucket, prefix, offset, limit);
      if (!Array.isArray(rows)) throw new Error(`unexpected list for ${bucket}/${prefix}`);
      for (const item of rows) {
        const name = item.name;
        if (!name || name === ".emptyFolderPlaceholder") continue;
        const path = prefix ? `${prefix}/${name}` : name;
        const isFolder = item.id == null || item.metadata == null;
        if (isFolder) await walk(path);
        else files.push(path);
      }
      if (rows.length < limit) break;
      offset += limit;
    }
  }
  await walk("");
  return [...new Set(files)];
}

async function downloadObject(bucket, objectPath) {
  const res = await fetch(
    `${SUPABASE_URL}/storage/v1/object/${encodeURIComponent(bucket)}/${encodeObjectKey(objectPath)}`,
    { headers: authHeaders },
  );
  if (!res.ok) throw new Error(`download ${res.status}`);
  return Buffer.from(await res.arrayBuffer());
}

async function mapPool(items, limit, fn) {
  let i = 0;
  const workers = Array.from({ length: Math.min(limit, Math.max(items.length, 1)) }, async () => {
    while (i < items.length) {
      const idx = i++;
      await fn(items[idx], idx);
    }
  });
  await Promise.all(workers);
}

function parseBucketsArg(allPublicNames) {
  const arg = process.argv.find((a) => a.startsWith("--buckets="));
  if (!arg) return allPublicNames;
  return arg
    .slice("--buckets=".length)
    .split(",")
    .map((s) => s.trim())
    .filter(Boolean);
}

async function syncBucket(bucket) {
  console.log(`\n===== ${bucket} =====`);
  const objects = await listBucketObjects(bucket);
  console.log(`[list] ${objects.length} object(s)`);
  let uploaded = 0;
  let skipped = 0;
  let failed = 0;
  await mapPool(objects, CONCURRENCY, async (objectPath) => {
    const key = toSpacesKey(bucket, objectPath);
    try {
      if (await spacesHead(key)) {
        skipped++;
        return;
      }
      const buf = await downloadObject(bucket, objectPath);
      if (!buf.length) {
        failed++;
        return;
      }
      await spacesPut(key, buf, contentTypeFor(objectPath));
      uploaded++;
      if (uploaded % 25 === 0) {
        console.log(
          `[progress] ${bucket} uploaded=${uploaded} skipped=${skipped} failed=${failed}`,
        );
      }
    } catch (e) {
      console.warn(`[fail] ${key}:`, e.message || e);
      failed++;
    }
  });
  console.log(`[done] ${bucket} uploaded=${uploaded} skipped=${skipped} failed=${failed}`);
  return { bucket, total: objects.length, uploaded, skipped, failed };
}

async function main() {
  const includeKyc = process.argv.includes("--include-private-kyc");
  const allBuckets = await listAllBuckets();
  const publicNames = allBuckets
    .filter((b) => b && b.public === true)
    .map((b) => b.name || b.id)
    .filter(Boolean)
    .sort();
  let buckets = parseBucketsArg(publicNames);
  if (!includeKyc) buckets = buckets.filter((b) => !NEVER_BY_DEFAULT.has(b));

  console.log(`Spaces public=${spacesPublicBase()}`);
  console.log(`Supabase=${SUPABASE_URL}`);
  console.log(`Syncing: ${buckets.join(", ")}`);
  console.log(`Concurrency=${CONCURRENCY}`);

  const summaries = [];
  for (const bucket of buckets) {
    try {
      summaries.push(await syncBucket(bucket));
    } catch (e) {
      console.error(`[bucket-fail] ${bucket}:`, e.message || e);
      summaries.push({ bucket, total: 0, uploaded: 0, skipped: 0, failed: 1 });
    }
  }
  console.log("\n========== SUMMARY ==========");
  let u = 0;
  let s = 0;
  let f = 0;
  let t = 0;
  for (const row of summaries) {
    console.log(
      `${row.bucket}: total=${row.total} uploaded=${row.uploaded} skipped=${row.skipped} failed=${row.failed}`,
    );
    u += row.uploaded;
    s += row.skipped;
    f += row.failed;
    t += row.total;
  }
  console.log(`ALL: objects=${t} uploaded=${u} skipped=${s} failed=${f}`);
  if (f > 0) process.exitCode = 2;
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
