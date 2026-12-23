/**
 * DigitalOcean Spaces (S3 API, SigV4). Same public key layout as R2:
 *   shop_assets/foo → foo
 *   other buckets   → bucket/foo
 *
 * Env:
 *   MEDIA_S3_ENDPOINT     https://sfo3.digitaloceanspaces.com
 *   MEDIA_S3_REGION       sfo3
 *   MEDIA_S3_BUCKET       sklive
 *   MEDIA_S3_ACCESS_KEY
 *   MEDIA_S3_SECRET_KEY
 *   MEDIA_PUBLIC_BASE     https://sklive.sfo3.digitaloceanspaces.com
 *                         (or *.cdn.digitaloceanspaces.com once CDN is on)
 */
import { createHash, createHmac } from "node:crypto";

export function spacesEnabled(): boolean {
  return Boolean(
    process.env.MEDIA_S3_ENDPOINT?.trim() &&
      process.env.MEDIA_S3_BUCKET?.trim() &&
      process.env.MEDIA_S3_ACCESS_KEY?.trim() &&
      process.env.MEDIA_S3_SECRET_KEY?.trim(),
  );
}

export function spacesPublicBaseUrl(): string {
  const raw = (
    process.env.MEDIA_PUBLIC_BASE ||
    process.env.R2_PUBLIC_BASE_URL ||
    "https://sklive.sfo3.cdn.digitaloceanspaces.com"
  ).trim();
  return raw
    .replace(/\/$/, "")
    .replace(
      "https://sklive.sfo3.digitaloceanspaces.com",
      "https://sklive.sfo3.cdn.digitaloceanspaces.com",
    );
}

function encodeKey(key: string): string {
  return key
    .replace(/^\//, "")
    .split("/")
    .map((s) => encodeURIComponent(s))
    .join("/");
}

function sha256Hex(data: Buffer | string): string {
  return createHash("sha256").update(data).digest("hex");
}

function hmac(key: Buffer | string, data: string): Buffer {
  return createHmac("sha256", key).update(data).digest();
}

function amzDate(now = new Date()): { amzDate: string; dateStamp: string } {
  const iso = now.toISOString().replace(/[:-]|\.\d{3}/g, "");
  return { amzDate: iso, dateStamp: iso.slice(0, 8) };
}

export async function uploadToSpaces(opts: {
  key: string;
  body: Buffer;
  contentType: string;
}): Promise<{ key: string; publicUrl: string }> {
  const endpoint = (process.env.MEDIA_S3_ENDPOINT || "").trim().replace(/\/$/, "");
  const region = (process.env.MEDIA_S3_REGION || "sfo3").trim();
  const bucket = (process.env.MEDIA_S3_BUCKET || "").trim();
  const accessKey = (process.env.MEDIA_S3_ACCESS_KEY || "").trim();
  const secretKey = (process.env.MEDIA_S3_SECRET_KEY || "").trim();
  if (!endpoint || !bucket || !accessKey || !secretKey) {
    throw new Error("Spaces env missing (MEDIA_S3_ENDPOINT/BUCKET/ACCESS_KEY/SECRET_KEY)");
  }

  const key = opts.key.replace(/^\//, "");
  const host = `${bucket}.${new URL(endpoint).host}`;
  const contentType = opts.contentType || "application/octet-stream";
  const { amzDate: date, dateStamp } = amzDate();
  const payloadHash = sha256Hex(opts.body);
  const canonicalUri = `/${encodeKey(key)}`;
  const cacheControl = "public, max-age=31536000, immutable";

  const headers: Record<string, string> = {
    "content-type": contentType,
    host,
    "x-amz-acl": "public-read",
    "x-amz-content-sha256": payloadHash,
    "x-amz-date": date,
    "cache-control": cacheControl,
  };
  const signedHeaderNames = Object.keys(headers).sort();
  const canonicalHeaders = signedHeaderNames
    .map((n) => `${n}:${headers[n]}\n`)
    .join("");
  const signedHeaders = signedHeaderNames.join(";");
  const canonicalRequest = [
    "PUT",
    canonicalUri,
    "",
    canonicalHeaders,
    signedHeaders,
    payloadHash,
  ].join("\n");
  const scope = `${dateStamp}/${region}/s3/aws4_request`;
  const stringToSign = [
    "AWS4-HMAC-SHA256",
    date,
    scope,
    sha256Hex(canonicalRequest),
  ].join("\n");
  const kDate = hmac(`AWS4${secretKey}`, dateStamp);
  const kRegion = hmac(kDate, region);
  const kService = hmac(kRegion, "s3");
  const kSigning = hmac(kService, "aws4_request");
  const signature = createHmac("sha256", kSigning).update(stringToSign).digest("hex");

  const url = `https://${host}${canonicalUri}`;
  const res = await fetch(url, {
    method: "PUT",
    headers: {
      "Content-Type": contentType,
      "Cache-Control": cacheControl,
      "x-amz-acl": "public-read",
      "x-amz-content-sha256": payloadHash,
      "x-amz-date": date,
      Authorization: `AWS4-HMAC-SHA256 Credential=${accessKey}/${scope}, SignedHeaders=${signedHeaders}, Signature=${signature}`,
    },
    body: new Uint8Array(opts.body),
  });
  if (!res.ok) {
    const text = await res.text().catch(() => "");
    throw new Error(`Spaces PUT ${res.status} ${res.statusText} ${text.slice(0, 300)}`);
  }
  const encoded = encodeKey(key);
  return { key, publicUrl: `${spacesPublicBaseUrl()}/${encoded}` };
}
