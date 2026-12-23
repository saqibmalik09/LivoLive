/**
 * Public media URLs → DigitalOcean Spaces CDN.
 * KYC / private URLs stay on storage.
 */

const LEGACY_STORAGE_HOSTS: Record<string, string> = {
  "sklive.sin.baas.zuvodev.com": "api.skliveparty.online",
  "pbobnvkscssgfpynmdhl.supabase.co": "api.skliveparty.online",
  "wbwvtsnuvenxvetbhupf.supabase.co": "api.skliveparty.online",
  "supabasekong-mnq3vesx0syflb0m0bot3oa2.51.222.81.97.sslip.io":
    "api.skliveparty.online",
};

const OBJECT_PATH = "/storage/v1/object/public/";
const RENDER_PATH = "/storage/v1/render/image/public/";
const LEGACY_R2_DEV_HOST = "pub-80dc1ca1b3fa42ebbe92e1941dfccda2.r2.dev";
const SPACES_ORIGIN_HOST = "sklive.sfo3.digitaloceanspaces.com";
const SPACES_CDN_HOST = "sklive.sfo3.cdn.digitaloceanspaces.com";
const CDN_BASE = "https://sklive.sfo3.cdn.digitaloceanspaces.com";

function encodePathname(pathname: string): string {
  return pathname
    .split("/")
    .map((seg) => {
      if (!seg) return seg;
      try {
        return encodeURIComponent(decodeURIComponent(seg));
      } catch {
        return encodeURIComponent(seg);
      }
    })
    .join("/");
}

export function rewriteStorageHost(url: string): string {
  const trimmed = url.trim();
  if (!trimmed) return trimmed;
  try {
    const uri = new URL(trimmed);
    const replacement = LEGACY_STORAGE_HOSTS[uri.hostname.toLowerCase()];
    if (!replacement) return trimmed;
    uri.hostname = replacement;
    uri.protocol = "https:";
    return uri.toString();
  } catch {
    return trimmed;
  }
}

export function rewritePublicAssetsToCdn(url: string): string {
  try {
    const uri = new URL(url);
    const host = uri.hostname.toLowerCase();
    if (host === LEGACY_R2_DEV_HOST || host === SPACES_ORIGIN_HOST) {
      const path = uri.pathname.replace(/^\//, "");
      return `${CDN_BASE}/${path}${uri.search}`;
    }
    if (host === SPACES_CDN_HOST) return url;

    const path = uri.pathname;
    let idx = path.indexOf(OBJECT_PATH);
    let marker = OBJECT_PATH;
    if (idx === -1) {
      idx = path.indexOf(RENDER_PATH);
      marker = RENDER_PATH;
    }
    if (idx === -1) return url;
    const rest = path.slice(idx + marker.length);
    if (!rest) return url;
    if (rest.startsWith("real_name_kyc/")) return url;
    if (rest.startsWith("shop_assets/")) {
      const key = rest.slice("shop_assets/".length);
      if (!key) return url;
      return `${CDN_BASE}/${encodePathname(key)}`;
    }
    return `${CDN_BASE}/${encodePathname(rest)}`;
  } catch {
    return url;
  }
}

function isSvgaUrl(url: string): boolean {
  try {
    return new URL(url).pathname.toLowerCase().endsWith(".svga");
  } catch {
    return url.toLowerCase().includes(".svga");
  }
}

export function publicMediaUrl(url: string | null | undefined): string {
  if (!url?.trim()) return "";
  let rewritten = rewriteStorageHost(url.trim());
  rewritten = rewritePublicAssetsToCdn(rewritten);
  try {
    const uri = new URL(rewritten);
    uri.pathname = encodePathname(uri.pathname);
    return uri.toString();
  } catch {
    return rewritten;
  }
}

export function storageThumbUrl(
  url: string | null | undefined,
  width = 256,
  quality = 80,
): string {
  const rewritten = publicMediaUrl(url);
  if (!rewritten || isSvgaUrl(rewritten)) return rewritten;
  try {
    const uri = new URL(rewritten);
    if (
      uri.hostname === SPACES_CDN_HOST ||
      uri.hostname === SPACES_ORIGIN_HOST ||
      uri.hostname === LEGACY_R2_DEV_HOST
    ) {
      return rewritten;
    }
    const idx = uri.pathname.indexOf(OBJECT_PATH);
    if (idx === -1) return rewritten;
    const rest = uri.pathname.slice(idx + OBJECT_PATH.length);
    return `${uri.origin}${RENDER_PATH}${rest}?width=${width}&quality=${quality}&format=webp`;
  } catch {
    return rewritten;
  }
}
