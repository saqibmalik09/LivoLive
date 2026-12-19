"use client";

import { CdnImg } from "@/components/CdnImg";
import {
  saveGlobalFlyingMessageConfig,
  uploadGlobalFlyingMedia,
  type GlobalFlyingMessageConfig,
} from "@/app/settings/global-flying-message/actions";
import { CheckCircle2, Loader2, Save, Upload } from "lucide-react";
import { useRouter } from "next/navigation";
import { useRef, useState } from "react";

export function GlobalFlyingMessageForm({
  initial,
}: {
  initial: GlobalFlyingMessageConfig;
}) {
  const router = useRouter();
  const imageRef = useRef<HTMLInputElement>(null);
  const svgaRef = useRef<HTMLInputElement>(null);
  const [saving, setSaving] = useState(false);
  const [uploadingImage, setUploadingImage] = useState(false);
  const [uploadingSvga, setUploadingSvga] = useState(false);
  const [error, setError] = useState("");
  const [enabled, setEnabled] = useState(initial.enabled);
  const [imageUrl, setImageUrl] = useState(initial.image_url || "");
  const [svgaUrl, setSvgaUrl] = useState(initial.svga_url || "");
  const [price, setPrice] = useState(String(initial.price_coins ?? 1000));
  const [maxChars, setMaxChars] = useState(String(initial.max_chars ?? 80));
  const [cooldown, setCooldown] = useState(String(initial.cooldown_seconds ?? 15));

  async function handleUpload(
    e: React.ChangeEvent<HTMLInputElement>,
    kind: "image" | "svga",
  ) {
    const file = e.target.files?.[0];
    if (!file) return;
    if (kind === "image") setUploadingImage(true);
    else setUploadingSvga(true);
    const fd = new FormData();
    fd.append("file", file);
    const res = await uploadGlobalFlyingMedia(fd);
    if (kind === "image") setUploadingImage(false);
    else setUploadingSvga(false);
    e.target.value = "";
    if (!res.success || !("url" in res) || !res.url) {
      setError(("error" in res && res.error) || "Upload failed");
      return;
    }
    if (kind === "svga") setSvgaUrl(res.url);
    else setImageUrl(res.url);
    setError("");
  }

  async function handleSave(e: React.FormEvent) {
    e.preventDefault();
    setError("");
    setSaving(true);
    const res = await saveGlobalFlyingMessageConfig({
      enabled,
      image_url: imageUrl,
      svga_url: svgaUrl,
      price_coins: Math.max(0, parseInt(price || "0", 10) || 0),
      max_chars: Math.min(120, Math.max(1, parseInt(maxChars || "80", 10) || 80)),
      cooldown_seconds: Math.min(300, Math.max(0, parseInt(cooldown || "0", 10) || 0)),
    });
    setSaving(false);
    if (!res.success) {
      setError(res.error || "Save failed");
      return;
    }
    router.refresh();
  }

  return (
    <form onSubmit={handleSave} className="glass-card space-y-6 p-8">
      <label className="flex items-center gap-3 text-sm font-bold">
        <input
          type="checkbox"
          checked={enabled}
          onChange={(e) => setEnabled(e.target.checked)}
        />
        Enable global flying message
      </label>

      <div className="grid grid-cols-1 md:grid-cols-2 gap-6">
        <div className="space-y-3">
          <label className="text-[10px] font-bold uppercase text-white/30 tracking-widest flex items-center gap-2">
            Banner image {imageUrl && <CheckCircle2 size={12} className="text-emerald-400" />}
          </label>
          <input
            ref={imageRef}
            type="file"
            accept="image/png,image/webp,image/jpeg,image/gif,.png,.webp,.jpg,.jpeg"
            className="hidden"
            onChange={(e) => handleUpload(e, "image")}
          />
          <button
            type="button"
            onClick={() => imageRef.current?.click()}
            disabled={uploadingImage}
            className="w-full flex items-center justify-center gap-2 rounded-2xl border border-white/10 bg-white/5 py-4 font-bold hover:bg-white/10"
          >
            {uploadingImage ? <Loader2 className="animate-spin" size={16} /> : <Upload size={16} />}
            {uploadingImage ? "Uploading…" : "Upload image"}
          </button>
          <input
            value={imageUrl}
            onChange={(e) => setImageUrl(e.target.value)}
            placeholder="Or paste image URL"
            className="w-full bg-black/40 border border-white/10 rounded-2xl px-4 py-3 text-sm"
          />
          {imageUrl ? (
            <div className="rounded-2xl bg-black/40 border border-white/10 p-3">
              <CdnImg src={imageUrl} alt="Flying banner" className="w-full h-24 object-contain" />
            </div>
          ) : null}
        </div>

        <div className="space-y-3">
          <label className="text-[10px] font-bold uppercase text-white/30 tracking-widest flex items-center gap-2">
            Banner SVGA {svgaUrl && <CheckCircle2 size={12} className="text-blue-400" />}
          </label>
          <input
            ref={svgaRef}
            type="file"
            accept=".svga,application/octet-stream"
            className="hidden"
            onChange={(e) => handleUpload(e, "svga")}
          />
          <button
            type="button"
            onClick={() => svgaRef.current?.click()}
            disabled={uploadingSvga}
            className="w-full flex items-center justify-center gap-2 rounded-2xl border border-white/10 bg-white/5 py-4 font-bold hover:bg-white/10"
          >
            {uploadingSvga ? <Loader2 className="animate-spin" size={16} /> : <Upload size={16} />}
            {uploadingSvga ? "Uploading…" : "Upload SVGA"}
          </button>
          <input
            value={svgaUrl}
            onChange={(e) => setSvgaUrl(e.target.value)}
            placeholder="Or paste SVGA URL"
            className="w-full bg-black/40 border border-white/10 rounded-2xl px-4 py-3 text-sm"
          />
          <p className="text-xs text-white/40">
            SVGA plays when present. The image is the fallback if the animation cannot load.
            Example size: 750×238.
          </p>
        </div>
      </div>

      <div className="grid grid-cols-1 md:grid-cols-3 gap-4">
        <label className="space-y-2">
          <span className="text-[10px] font-bold uppercase text-white/30 tracking-widest">
            Price (coins)
          </span>
          <input
            value={price}
            onChange={(e) => setPrice(e.target.value)}
            inputMode="numeric"
            className="w-full bg-black/40 border border-white/10 rounded-2xl px-4 py-3 text-sm"
          />
        </label>
        <label className="space-y-2">
          <span className="text-[10px] font-bold uppercase text-white/30 tracking-widest">
            Max characters
          </span>
          <input
            value={maxChars}
            onChange={(e) => setMaxChars(e.target.value)}
            inputMode="numeric"
            className="w-full bg-black/40 border border-white/10 rounded-2xl px-4 py-3 text-sm"
          />
        </label>
        <label className="space-y-2">
          <span className="text-[10px] font-bold uppercase text-white/30 tracking-widest">
            Cooldown (seconds)
          </span>
          <input
            value={cooldown}
            onChange={(e) => setCooldown(e.target.value)}
            inputMode="numeric"
            className="w-full bg-black/40 border border-white/10 rounded-2xl px-4 py-3 text-sm"
          />
        </label>
      </div>

      {error ? <p className="text-sm text-rose-300">{error}</p> : null}

      <button
        type="submit"
        disabled={saving}
        className="inline-flex items-center gap-2 rounded-2xl bg-amber-400 px-6 py-3 font-black text-black disabled:opacity-60"
      >
        {saving ? <Loader2 className="animate-spin" size={16} /> : <Save size={16} />}
        Save
      </button>
    </form>
  );
}
