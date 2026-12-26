export function isSvgaAssetUrl(url?: string | null): boolean {
  if (!url) return false;
  try {
    return new URL(url.trim()).pathname.toLowerCase().endsWith(".svga");
  } catch {
    return url.trim().toLowerCase().includes(".svga");
  }
}
export function isSvgaRankingAsset(fileName: string, fileType = ""): boolean {
  const lowerName = fileName.toLowerCase();
  const lowerType = fileType.toLowerCase();
  return (
    lowerName.endsWith(".svga") ||
    lowerType.includes("svga") ||
    (lowerType === "application/octet-stream" && lowerName.endsWith(".svga"))
  );
}
export function resolveRankingAssetContentType(file: Blob, fileName: string): string {
  if (isSvgaRankingAsset(fileName, file.type)) {
    return "application/octet-stream";
  }
  if (file.type && file.type !== "application/octet-stream") return file.type;
  const ext = fileName.split(".").pop()?.toLowerCase();
  switch (ext) {
    case "png":
      return "image/png";
    case "jpg":
    case "jpeg":
      return "image/jpeg";
    case "webp":
      return "image/webp";
    case "gif":
      return "image/gif";
    case "svg":
      return "image/svg+xml";
    case "apng":
      return "image/apng";
    case "mp4":
    case "m4v":
      return "video/mp4";
    case "mov":
      return "video/quicktime";
    case "webm":
      return "video/webm";
    case "mp3":
    case "mpeg":
      return "audio/mpeg";
    case "m4a":
    case "aac":
      return "audio/mp4";
    case "ogg":
      return "audio/ogg";
    case "wav":
      return "audio/wav";
    case "json":
      return "application/json";
    case "svga":
      return "application/octet-stream";
    default:
      return "application/octet-stream";
  }
}
export function resolveRankingAssetExtension(fileName: string, fileType = ""): string {
  if (isSvgaRankingAsset(fileName, fileType)) {
    return "svga";
  }
  const ext = fileName.split(".").pop()?.toLowerCase();
  const allowed = new Set(["png", "jpg", "jpeg", "webp", "gif", "svg", "svga"]);
  if (ext && allowed.has(ext)) return ext;
  // Keep animated GIF bytes addressable as .gif so the app skips WebP resize.
  if (fileType.toLowerCase().includes("gif")) return "gif";
  return "png";
}
