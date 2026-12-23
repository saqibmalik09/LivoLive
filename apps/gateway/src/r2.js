const { createHash, createHmac } = require("node:crypto");

function required(name) {
  const v = (process.env[name] || "").trim();
  if (!v) throw new Error(`Missing env ${name} (R2 upload)`);
  return v;
}

function spacesEnabled() {
  return Boolean(
    (process.env.MEDIA_S3_ENDPOINT || "").trim() &&
      (process.env.MEDIA_S3_BUCKET || "").trim() &&
      (process.env.MEDIA_S3_ACCESS_KEY || "").trim() &&
      (process.env.MEDIA_S3_SECRET_KEY || "").trim(),
  );
}

function r2PublicBaseUrl() {
  const v = (
    process.env.MEDIA_PUBLIC_BASE ||
    process.env.R2_PUBLIC_BASE_URL ||
    (spacesEnabled() ? "https://sklive.sfo3.cdn.digitaloceanspaces.com" : "")
  ).trim();
  if (!v) throw new Error("Missing MEDIA_PUBLIC_BASE or R2_PUBLIC_BASE_URL");
  return v
    .replace(/\/$/, "")
    .replace(
      "https://sklive.sfo3.digitaloceanspaces.com",
      "https://sklive.sfo3.cdn.digitaloceanspaces.com",
    );
}

function encodeObjectKey(key) {
  return String(key)
    .replace(/^\//, "")
    .split("/")
    .map((s) => encodeURIComponent(s))
    .join("/");
}

function r2PublicUrlForKey(key) {
  return `${r2PublicBaseUrl()}/${encodeObjectKey(key)}`;
}

function r2KeyForPublicBucket(bucket, objectPath) {
  const path = String(objectPath || "").replace(/^\//, "");
  if (bucket === "shop_assets") return path;
  return `${bucket}/${path}`;
}

function sha256Hex(data) {
  return createHash("sha256").update(data).digest("hex");
}

function hmac(key, data) {
  return createHmac("sha256", key).update(data).digest();
}

async function uploadToSpaces({ key, body, contentType }) {
  const endpoint = (process.env.MEDIA_S3_ENDPOINT || "").trim().replace(/\/$/, "");
  const region = (process.env.MEDIA_S3_REGION || "sfo3").trim();
  const bucket = (process.env.MEDIA_S3_BUCKET || "").trim();
  const accessKey = (process.env.MEDIA_S3_ACCESS_KEY || "").trim();
  const secretKey = (process.env.MEDIA_S3_SECRET_KEY || "").trim();
  const cleanKey = String(key).replace(/^\//, "");
  const host = `${bucket}.${new URL(endpoint).host}`;
  const ct = contentType || "application/octet-stream";
  const buf = Buffer.isBuffer(body) ? body : Buffer.from(body);
  const iso = new Date().toISOString().replace(/[:-]|\.\d{3}/g, "");
  const amzDate = iso;
  const dateStamp = iso.slice(0, 8);
  const payloadHash = sha256Hex(buf);
  const canonicalUri = `/${encodeObjectKey(cleanKey)}`;
  const cacheControl = "public, max-age=31536000, immutable";
  const headers = {
    "cache-control": cacheControl,
    "content-type": ct,
    host,
    "x-amz-acl": "public-read",
    "x-amz-content-sha256": payloadHash,
    "x-amz-date": amzDate,
  };
  const names = Object.keys(headers).sort();
  const canonicalHeaders = names.map((n) => `${n}:${headers[n]}\n`).join("");
  const signedHeaders = names.join(";");
  const canonicalRequest = `PUT\n${canonicalUri}\n\n${canonicalHeaders}\n${signedHeaders}\n${payloadHash}`;
  const scope = `${dateStamp}/${region}/s3/aws4_request`;
  const stringToSign = `AWS4-HMAC-SHA256\n${amzDate}\n${scope}\n${sha256Hex(canonicalRequest)}`;
  const kDate = hmac(`AWS4${secretKey}`, dateStamp);
  const kRegion = hmac(kDate, region);
  const kService = hmac(kRegion, "s3");
  const kSigning = hmac(kService, "aws4_request");
  const signature = createHmac("sha256", kSigning).update(stringToSign).digest("hex");
  const res = await fetch(`https://${host}${canonicalUri}`, {
    method: "PUT",
    headers: {
      "Content-Type": ct,
      "Cache-Control": cacheControl,
      "x-amz-acl": "public-read",
      "x-amz-content-sha256": payloadHash,
      "x-amz-date": amzDate,
      Authorization: `AWS4-HMAC-SHA256 Credential=${accessKey}/${scope}, SignedHeaders=${signedHeaders}, Signature=${signature}`,
    },
    body: buf,
  });
  if (!res.ok) {
    const text = await res.text().catch(() => "");
    throw new Error(`Spaces PUT ${res.status} ${text.slice(0, 300)}`);
  }
  return { key: cleanKey, publicUrl: r2PublicUrlForKey(cleanKey) };
}

async function uploadToR2({ key, body, contentType }) {
  if (spacesEnabled()) {
    return uploadToSpaces({ key, body, contentType });
  }
  const accountId = required("CLOUDFLARE_ACCOUNT_ID");
  const token = required("CLOUDFLARE_API_TOKEN");
  const bucket = (process.env.R2_BUCKET || "").trim() || "sklive-shop-assets";
  const cleanKey = String(key).replace(/^\//, "");

  const res = await fetch(
    `https://api.cloudflare.com/client/v4/accounts/${accountId}/r2/buckets/${bucket}/objects/${encodeObjectKey(cleanKey)}`,
    {
      method: "PUT",
      headers: {
        Authorization: `Bearer ${token}`,
        "Content-Type": contentType || "application/octet-stream",
        "Cache-Control": "public, max-age=31536000, immutable",
      },
      body,
    },
  );

  const json = await res.json().catch(() => ({}));
  if (!res.ok || json.success === false) {
    const msg =
      (json.errors || [])
        .map((e) => e && e.message)
        .filter(Boolean)
        .join("; ") || `${res.status} ${res.statusText}`;
    throw new Error(`R2 upload failed: ${msg}`);
  }

  return { key: cleanKey, publicUrl: r2PublicUrlForKey(cleanKey) };
}

async function uploadPublicBucketToR2({ bucket, objectPath, body, contentType }) {
  const key = r2KeyForPublicBucket(bucket, objectPath);
  return uploadToR2({ key, body, contentType });
}

module.exports = {
  uploadToR2,
  uploadPublicBucketToR2,
  r2KeyForPublicBucket,
  r2PublicUrlForKey,
};
