"use client";
import { CdnImg } from "@/components/CdnImg";
import {
  saveNewUserCoverFramePromo,
  uploadCoverFrameMedia,
  type NewUserCoverFramePromo,
} from "@/app/settings/cover-frames/actions";
import { Loader2, Save, Sparkles, Upload } from "lucide-react";
import { useRouter } from "next/navigation";
import { useRef, useState } from "react";

type CatalogItem = {
  id: string;
  name: string;
  display_label?: string | null;
  image_url?: string | null;
  badge_tag?: string | null;
};

export function NewUserCoverFramePromoForm({
  initial,
  catalog,
}: {
  initial: NewUserCoverFramePromo;
  catalog: CatalogItem[];
}) {
  const router = useRouter();
  const [saving, setSaving] = useState(false);
  const [uploading, setUploading] = useState(false);
  const [error, setError] = useState("");
  const [enabled, setEnabled] = useState(initial.enabled);
  const [days, setDays] = useState(String(initial.days || 7));
  const [source, setSource] = useState<"catalog" | "custom">(
    initial.source === "custom" ? "custom" : "catalog",
  );
  const [shopItemId, setShopItemId] = useState(initial.shop_item_id || "");
  const [imageUrl, setImageUrl] = useState(initial.image_url || "");
  const [svgaUrl, setSvgaUrl] = useState(initial.svga_url || "");
  const [tag, setTag] = useState(initial.badge_tag || "NEW");
  const [label, setLabel] = useState(initial.display_label || "Welcome");
  const imageRef = useRef<HTMLInputElement>(null);

  async function handleUpload(e: React.ChangeEvent<HTMLInputElement>) {
    const file = e.target.files?.[0];
    if (!file) return;
    setUploading(true);
    const fd = new FormData();
    fd.append("file", file);
    const res = await uploadCoverFrameMedia(fd);
    setUploading(false);
    if (res.success && "url" in res && res.url) {
      const name = file.name.toLowerCase();
      if (name.endsWith(".svga") || name.endsWith(".mp4")) setSvgaUrl(res.url);
      else setImageUrl(res.url);
      setError("");
    } else {
      setError(("error" in res && res.error) || "Upload failed");
    }
    e.target.value = "";
  }

  async function handleSave(e: React.FormEvent) {
    e.preventDefault();
    setError("");
    setSaving(true);
    const res = await saveNewUserCoverFramePromo({
      enabled,
      days: Math.max(1, parseInt(days || "7", 10) || 7),
      source,
      shop_item_id: source === "catalog" ? shopItemId || null : null,
      image_url: source === "custom" ? imageUrl : "",
      svga_url: source === "custom" ? svgaUrl : "",
      badge_tag: tag,
      display_label: label,
    });
    setSaving(false);
    if (!res.success) {
      setError(res.error || "Save failed");
      return;
    }
    router.refresh();
  }

  const selected = catalog.find((c) => c.id === shopItemId);

  return (
    <form onSubmit={handleSave} className="glass-card space-y-6 p-8">
      <div className="flex items-start gap-4">
        <div className="w-12 h-12 rounded-2xl bg-amber-500/15 border border-amber-500/20 flex items-center justify-center text-amber-300">
          <Sparkles size={22} />
        </div>
        <div className="flex-1">
          <h2 className="text-2xl font-black tracking-tight">New signup promo frame</h2>
          <p className="text-white/50 text-sm mt-1 max-w-2xl">
            For the first <strong className="text-white/80">X days</strong> after signup, every new
            host room automatically gets this listing cover frame — no tap required. Expires at
            signup + X days.
          </p>
        </div>
        <label className="flex items-center gap-3 rounded-2xl bg-white/5 border border-white/10 px-4 py-3">
          <span className="text-xs font-black uppercase tracking-widest text-white/50">On</span>
          <input
            type="checkbox"
            checked={enabled}
            onChange={(e) => setEnabled(e.target.checked)}
            className="h-5 w-5"
          />
        </label>
      </div>

      {error && (
        <div className="rounded-2xl border border-red-500/40 bg-red-500/10 px-4 py-3 text-sm text-red-200">
          {error}
        </div>
      )}

      <div className="grid grid-cols-1 md:grid-cols-3 gap-6">
        <div className="space-y-2">
          <label className="text-[10px] font-bold uppercase text-white/30 tracking-widest">
            Days after signup
          </label>
          <input
            type="number"
            min={1}
            value={days}
            onChange={(e) => setDays(e.target.value)}
            className="w-full bg-black/40 border border-white/10 rounded-2xl px-5 py-4 font-mono text-xl font-black"
          />
        </div>
        <div className="space-y-2 md:col-span-2">
          <label className="text-[10px] font-bold uppercase text-white/30 tracking-widest">
            Frame source
          </label>
          <div className="flex gap-3">
            <button
              type="button"
              onClick={() => setSource("catalog")}
              className={`flex-1 rounded-2xl px-4 py-4 font-bold border ${
                source === "catalog"
                  ? "bg-teal-500 text-black border-teal-400"
                  : "bg-white/5 border-white/10 text-white/70"
              }`}
            >
              From Cover Frames list
            </button>
            <button
              type="button"
              onClick={() => setSource("custom")}
              className={`flex-1 rounded-2xl px-4 py-4 font-bold border ${
                source === "custom"
                  ? "bg-teal-500 text-black border-teal-400"
                  : "bg-white/5 border-white/10 text-white/70"
              }`}
            >
              Custom upload
            </button>
          </div>
        </div>
      </div>

      {source === "catalog" ? (
        <div className="grid grid-cols-1 md:grid-cols-[1fr_140px] gap-6 items-start">
          <div className="space-y-2">
            <label className="text-[10px] font-bold uppercase text-white/30 tracking-widest">
              Catalog frame
            </label>
            <select
              value={shopItemId}
              onChange={(e) => setShopItemId(e.target.value)}
              className="w-full bg-black/40 border border-white/10 rounded-2xl px-5 py-4 font-bold appearance-none"
            >
              <option value="">Select a Cover Frame…</option>
              {catalog.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.display_label || c.name}
                  {c.badge_tag ? ` · ${c.badge_tag}` : ""}
                </option>
              ))}
            </select>
            {catalog.length === 0 && (
              <p className="text-xs text-amber-300/80">
                Add at least one Cover Frame above, then select it here.
              </p>
            )}
          </div>
          <div className="aspect-square rounded-2xl bg-black/40 border border-white/10 overflow-hidden">
            {selected?.image_url ? (
              <CdnImg src={selected.image_url} alt="" className="w-full h-full object-contain" />
            ) : (
              <div className="w-full h-full flex items-center justify-center text-white/30 text-[10px] font-bold uppercase">
                Preview
              </div>
            )}
          </div>
        </div>
      ) : (
        <div className="grid grid-cols-1 md:grid-cols-2 gap-6">
          <div className="space-y-3">
            <label className="text-[10px] font-bold uppercase text-white/30 tracking-widest">
              Custom listing image
            </label>
            <input
              ref={imageRef}
              type="file"
              accept="image/*,.svga,.mp4,.webp,.png"
              className="hidden"
              onChange={handleUpload}
            />
            <button
              type="button"
              onClick={() => imageRef.current?.click()}
              disabled={uploading}
              className="w-full flex items-center justify-center gap-2 rounded-2xl border border-white/10 bg-white/5 py-4 font-bold"
            >
              {uploading ? <Loader2 className="animate-spin" size={16} /> : <Upload size={16} />}
              {uploading ? "Uploading…" : "Upload image / SVGA"}
            </button>
            <input
              value={imageUrl}
              onChange={(e) => setImageUrl(e.target.value)}
              placeholder="Image URL"
              className="w-full bg-black/40 border border-white/10 rounded-2xl px-4 py-3 text-sm"
            />
            <input
              value={svgaUrl}
              onChange={(e) => setSvgaUrl(e.target.value)}
              placeholder="Optional SVGA URL"
              className="w-full bg-black/40 border border-white/10 rounded-2xl px-4 py-3 text-sm"
            />
          </div>
          <div className="aspect-square rounded-2xl bg-black/40 border border-white/10 overflow-hidden relative">
            {imageUrl ? (
              <CdnImg src={imageUrl} alt="" className="w-full h-full object-contain" />
            ) : (
              <div className="w-full h-full flex items-center justify-center text-white/30 text-[10px] font-bold uppercase">
                Preview
              </div>
            )}
            {tag.trim() && (
              <span className="absolute top-3 left-3 rounded-full bg-amber-500 text-black text-[10px] font-black px-2 py-1 uppercase">
                {tag.trim()}
              </span>
            )}
          </div>
        </div>
      )}

      <div className="grid grid-cols-1 md:grid-cols-2 gap-6">
        <div className="space-y-2">
          <label className="text-[10px] font-bold uppercase text-white/30 tracking-widest">
            Tag overlay
          </label>
          <input
            value={tag}
            onChange={(e) => setTag(e.target.value)}
            maxLength={16}
            className="w-full bg-black/40 border border-white/10 rounded-2xl px-5 py-4 font-black uppercase"
          />
        </div>
        <div className="space-y-2">
          <label className="text-[10px] font-bold uppercase text-white/30 tracking-widest">
            Label
          </label>
          <input
            value={label}
            onChange={(e) => setLabel(e.target.value)}
            className="w-full bg-black/40 border border-white/10 rounded-2xl px-5 py-4"
          />
        </div>
      </div>

      <button
        type="submit"
        disabled={saving}
        className="inline-flex items-center gap-2 rounded-2xl bg-amber-500 px-8 py-4 font-black uppercase tracking-widest text-black disabled:opacity-60"
      >
        {saving ? <Loader2 className="animate-spin" size={18} /> : <Save size={18} />}
        Save promo
      </button>
    </form>
  );
}
