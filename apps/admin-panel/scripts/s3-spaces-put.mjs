/**
 * Minimal DigitalOcean Spaces PUT/HEAD (AWS SigV4). No extra npm deps.
 * Used by sync-all-public-assets-to-spaces.mjs
 */
import { createHash, createHmac } from "node:crypto";

export function spacesPublicBase() {
  return (
    process.env.MEDIA_PUBLIC_BASE ||
    process.env.R2_PUBLIC_BASE_URL ||
    "https://sklive.sfo3.digitaloceanspaces.com"
  ).replace(/\/$/, "");
}

export function encodeKey(key) {
  return String(key)
    .replace(/^\//, "")
    .split("/")
    .map((s) => encodeURIComponent(s))
    .join("/");
}

function sha256Hex(data) {
  return createHash("sha256").update(data).digest("hex");
}

function hmac(key, data) {
  return createHmac("sha256", key).update(data).digest();
}

function amzNow() {
  const iso = new Date().toISOString().replace(/[:-]|\.\d{3}/g, "");
  return { amzDate: iso, dateStamp: iso.slice(0, 8) };
}

function cfg() {
  const endpoint = (process.env.MEDIA_S3_ENDPOINT || "https://sfo3.digitaloceanspaces.com")
    .trim()
    .replace(/\/$/, "");
  const region = (process.env.MEDIA_S3_REGION || "sfo3").trim();
  const bucket = (process.env.MEDIA_S3_BUCKET || "sklive").trim();
  const accessKey = (process.env.MEDIA_S3_ACCESS_KEY || "").trim();
  const secretKey = (process.env.MEDIA_S3_SECRET_KEY || "").trim();
  if (!accessKey || !secretKey) {
    throw new Error("Set MEDIA_S3_ACCESS_KEY and MEDIA_S3_SECRET_KEY");
  }
  const host = `${bucket}.${new URL(endpoint).host}`;
  return { region, bucket, accessKey, secretKey, host };
}

function sign({ method, canonicalUri, extraHeaders, payloadHash, cfg: c }) {
  const { amzDate, dateStamp } = amzNow();
  const headers = {
    host: c.host,
    "x-amz-content-sha256": payloadHash,
    "x-amz-date": amzDate,
    ...extraHeaders,
  };
  const names = Object.keys(headers).sort();
  const canonicalHeaders = names.map((n) => `${n}:${headers[n]}\n`).join("");
  const signedHeaders = names.join(";");
  const canonicalRequest = [
    method,
    canonicalUri,
    "",
    canonicalHeaders,
    signedHeaders,
    payloadHash,
  ].join("\n");
  const scope = `${dateStamp}/${c.region}/s3/aws4_request`;
  const stringToSign = [
    "AWS4-HMAC-SHA256",
    amzDate,
    scope,
    sha256Hex(canonicalRequest),
  ].join("\n");
  const kDate = hmac(`AWS4${c.secretKey}`, dateStamp);
  const kRegion = hmac(kDate, c.region);
  const kService = hmac(kRegion, "s3");
  const kSigning = hmac(kService, "aws4_request");
  const signature = createHmac("sha256", kSigning).update(stringToSign).digest("hex");
  return {
    amzDate,
    payloadHash,
    authorization: `AWS4-HMAC-SHA256 Credential=${c.accessKey}/${scope}, SignedHeaders=${signedHeaders}, Signature=${signature}`,
  };
}

export async function spacesHead(key) {
  const c = cfg();
  const canonicalUri = `/${encodeKey(key)}`;
  const payloadHash = sha256Hex("");
  const signed = sign({
    method: "HEAD",
    canonicalUri,
    extraHeaders: {},
    payloadHash,
    cfg: c,
  });
  const res = await fetch(`https://${c.host}${canonicalUri}`, {
    method: "HEAD",
    headers: {
      "x-amz-content-sha256": signed.payloadHash,
      "x-amz-date": signed.amzDate,
      Authorization: signed.authorization,
    },
  });
  return res.ok;
}

export async function spacesPut(key, body, contentType) {
  const c = cfg();
  const canonicalUri = `/${encodeKey(key)}`;
  const ct = contentType || "application/octet-stream";
  const payloadHash = sha256Hex(body);
  const signed = sign({
    method: "PUT",
    canonicalUri,
    extraHeaders: {
      "content-type": ct,
      "x-amz-acl": "public-read",
      "cache-control": "public, max-age=31536000, immutable",
    },
    payloadHash,
    cfg: c,
  });
  const res = await fetch(`https://${c.host}${canonicalUri}`, {
    method: "PUT",
    headers: {
      "Content-Type": ct,
      "Cache-Control": "public, max-age=31536000, immutable",
      "x-amz-acl": "public-read",
      "x-amz-content-sha256": signed.payloadHash,
      "x-amz-date": signed.amzDate,
      Authorization: signed.authorization,
    },
    body,
  });
  if (!res.ok) {
    const text = await res.text().catch(() => "");
    throw new Error(`PUT ${res.status} ${text.slice(0, 240)}`);
  }
  return `${spacesPublicBase()}/${encodeKey(key)}`;
}

export async function spacesList(prefix = "", continuation = "") {
  const c = cfg();
  const qs = new URLSearchParams({ "list-type": "2", "max-keys": "1000" });
  if (prefix) qs.set("prefix", prefix);
  if (continuation) qs.set("continuation-token", continuation);
  const query = [...qs.entries()]
    .sort(([a], [b]) => a.localeCompare(b))
    .map(([k, v]) => `${encodeURIComponent(k)}=${encodeURIComponent(v)}`)
    .join("&");
  const payloadHash = sha256Hex("");
  const { amzDate, dateStamp } = (() => {
    const iso = new Date().toISOString().replace(/[:-]|\.\d{3}/g, "");
    return { amzDate: iso, dateStamp: iso.slice(0, 8) };
  })();
  const canonicalQuery = query;
  const canonicalHeaders = `host:${c.host}\nx-amz-content-sha256:${payloadHash}\nx-amz-date:${amzDate}\n`;
  const signedHeaders = "host;x-amz-content-sha256;x-amz-date";
  const canonicalRequest = `GET\n/\n${canonicalQuery}\n${canonicalHeaders}\n${signedHeaders}\n${payloadHash}`;
  const scope = `${dateStamp}/${c.region}/s3/aws4_request`;
  const stringToSign = `AWS4-HMAC-SHA256\n${amzDate}\n${scope}\n${sha256Hex(canonicalRequest)}`;
  const kDate = hmac(`AWS4${c.secretKey}`, dateStamp);
  const kRegion = hmac(kDate, c.region);
  const kService = hmac(kRegion, "s3");
  const kSigning = hmac(kService, "aws4_request");
  const signature = createHmac("sha256", kSigning).update(stringToSign).digest("hex");
  const res = await fetch(`https://${c.host}/?${query}`, {
    headers: {
      "x-amz-content-sha256": payloadHash,
      "x-amz-date": amzDate,
      Authorization: `AWS4-HMAC-SHA256 Credential=${c.accessKey}/${scope}, SignedHeaders=${signedHeaders}, Signature=${signature}`,
    },
  });
  const text = await res.text();
  if (!res.ok) throw new Error(`LIST ${res.status} ${text.slice(0, 240)}`);
  return text;
}
