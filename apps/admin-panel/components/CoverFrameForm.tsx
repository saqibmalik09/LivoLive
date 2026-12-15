"use client";
import { CdnImg } from "@/components/CdnImg";
import { useRef, useState } from "react";
import { useRouter } from "next/navigation";
import {
  deleteCoverFrame,
  uploadCoverFrameMedia,
  upsertCoverFrame,
} from "@/app/settings/cover-frames/actions";
import {
  CheckCircle2,
  Clock,
  Coins,
  Loader2,
  Save,
  Sparkles,
  Trash2,
  Upload,
} from "lucide-react";

const DURATION_PRESETS = [
  { days: 0, label: "All time (permanent)" },
  { days: 1, label: "Daily (1 day)" },
  { days: 7, label: "Weekly (7 days)" },
  { days: 30, label: "Monthly (30 days)" },
] as const;

type CoverFrameItem = {
  id: string;
  name: string;
  display_label?: string | null;
  badge_tag?: string | null;
  description?: string | null;
  image_url?: string | null;
  svga_url?: string | null;
  price_coins?: number | null;
  duration_days?: number | null;
  is_active?: boolean | null;
  is_for_sale?: boolean | null;
};

export function CoverFrameForm({ item }: { item?: CoverFrameItem }) {
  const router = useRouter();
  const [loading, setLoading] = useState(false);
  const [deleting, setDeleting] = useState(false);
  const [error, setError] = useState("");
  const [name, setName] = useState(item?.name || "");
  const [label, setLabel] = useState(item?.display_label || "");
  const [tag, setTag] = useState(item?.badge_tag || "");
  const [description, setDescription] = useState(item?.description || "");
  const [imageUrl, setImageUrl] = useState(item?.image_url || "");
  const [svgaUrl, setSvgaUrl] = useState(item?.svga_url || "");
  const [price, setPrice] = useState(String(item?.price_coins ?? 0));
  const [durationDays, setDurationDays] = useState(
    String(item?.duration_days ?? 0),
  );
  const [isActive, setIsActive] = useState(item?.is_active ?? true);
  const [isForSale, setIsForSale] = useState(item?.is_for_sale ?? true);
  const [uploadingImage, setUploadingImage] = useState(false);
  const [uploadingSvga, setUploadingSvga] = useState(false);
  const imageRef = useRef<HTMLInputElement>(null);
  const svgaRef = useRef<HTMLInputElement>(null);

  async function handleUpload(
    e: React.ChangeEvent<HTMLInputElement>,
    kind: "image" | "svga",
  ) {
    const file = e.target.files?.[0];
    if (!file) return;
    if (kind === "image") setUploadingImage(true);
    else setUploadingSvga(true);
    const formData = new FormData();
    formData.append("file", file);
    const res = await uploadCoverFrameMedia(formData);
    if (res.success && "url" in res && res.url) {
      if (kind === "image") setImageUrl(res.url);
      else setSvgaUrl(res.url);
      setError("");
    } else {
      setError(`Upload failed: ${("error" in res && res.error) || "Unknown"}`);
    }
    if (kind === "image") setUploadingImage(false);
    else setUploadingSvga(false);
    e.target.value = "";
  }

  async function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    setError("");
    if (!name.trim()) {
      setError("Name is required");
      return;
    }
    if (!imageUrl.trim() && !svgaUrl.trim()) {
      setError("Upload a listing image (preferred) and/or SVGA");
      return;
    }
    setLoading(true);
    const res = await upsertCoverFrame({
      id: item?.id,
      name: name.trim(),
      display_label: label.trim(),
      badge_tag: tag.trim(),
      description: description.trim(),
      image_url: imageUrl.trim(),
      svga_url: svgaUrl.trim(),
      price_coins: parseInt(price || "0", 10) || 0,
      duration_days: parseInt(durationDays || "0", 10) || 0,
      is_active: isActive,
      is_for_sale: isForSale,
    });
    setLoading(false);
    if (res.success) {
      router.push("/settings/cover-frames");
      router.refresh();
      return;
    }
    setError(res.error || "Save failed");
  }

  async function handleDelete() {
    if (!item?.id) return;
    if (!confirm("Delete this cover frame?")) return;
    setDeleting(true);
    const res = await deleteCoverFrame(item.id);
    setDeleting(false);
    if (res.success) {
      router.push("/settings/cover-frames");
      router.refresh();
    } else {
      alert(res.error || "Delete failed");
    }
  }

  const free = (parseInt(price || "0", 10) || 0) <= 0;

  return (
    <form onSubmit={handleSubmit} className="grid grid-cols-1 lg:grid-cols-3 gap-10">
      {error && (
        <div className="lg:col-span-3 rounded-2xl border border-red-500/40 bg-red-500/10 px-6 py-4 text-sm text-red-200">
          {error}
        </div>
      )}

      <div className="space-y-6">
        <div className="glass-card overflow-hidden p-0">
          <div className="aspect-square bg-black/60 relative flex items-center justify-center">
            {imageUrl ? (
              <CdnImg src={imageUrl} alt={name || "frame"} className="w-full h-full object-contain" />
            ) : (
              <span className="text-white/30 text-xs font-bold uppercase tracking-widest">
                Listing preview
              </span>
            )}
            {tag.trim() && (
              <span className="absolute top-3 left-3 rounded-full bg-amber-500 text-black text-[10px] font-black px-2 py-1 uppercase">
                {tag.trim()}
              </span>
            )}
          </div>
          <p className="p-4 text-xs text-white/50">
            Feed uses the <strong className="text-white/80">image</strong> (compressed CDN). SVGA
            is optional for in-room preview only — never played on Hot scroll.
          </p>
        </div>
      </div>

      <div className="lg:col-span-2 space-y-6">
        <div className="glass-card space-y-6 p-8">
          <div className="grid grid-cols-1 md:grid-cols-2 gap-6">
            <div className="space-y-2">
              <label className="text-[10px] font-bold uppercase text-white/30 tracking-widest">
                Name
              </label>
              <input
                value={name}
                onChange={(e) => setName(e.target.value)}
                required
                className="w-full bg-black/40 border border-white/10 rounded-2xl px-5 py-4 font-bold"
              />
            </div>
            <div className="space-y-2">
              <label className="text-[10px] font-bold uppercase text-white/30 tracking-widest">
                Label
              </label>
              <input
                value={label}
                onChange={(e) => setLabel(e.target.value)}
                placeholder="Shown in store / sheet"
                className="w-full bg-black/40 border border-white/10 rounded-2xl px-5 py-4"
              />
            </div>
          </div>

          <div className="grid grid-cols-1 md:grid-cols-2 gap-6">
            <div className="space-y-2">
              <label className="text-[10px] font-bold uppercase text-white/30 tracking-widest flex items-center gap-2">
                <Sparkles size={10} /> Tag overlay
              </label>
              <input
                value={tag}
                onChange={(e) => setTag(e.target.value)}
                placeholder="HOT / NEW / VIP"
                maxLength={16}
                className="w-full bg-black/40 border border-white/10 rounded-2xl px-5 py-4 font-black uppercase tracking-wider"
              />
            </div>
            <div className="space-y-2">
              <label className="text-[10px] font-bold uppercase text-white/30 tracking-widest">
                Description
              </label>
              <input
                value={description}
                onChange={(e) => setDescription(e.target.value)}
                className="w-full bg-black/40 border border-white/10 rounded-2xl px-5 py-4"
              />
            </div>
          </div>

          <div className="grid grid-cols-1 md:grid-cols-2 gap-6">
            <div className="space-y-3">
              <label className="text-[10px] font-bold uppercase text-white/30 tracking-widest flex items-center gap-2">
                Listing image {imageUrl && <CheckCircle2 size={12} className="text-emerald-400" />}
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
            </div>
            <div className="space-y-3">
              <label className="text-[10px] font-bold uppercase text-white/30 tracking-widest flex items-center gap-2">
                SVGA / animation {svgaUrl && <CheckCircle2 size={12} className="text-blue-400" />}
              </label>
              <input
                ref={svgaRef}
                type="file"
                accept=".svga,.mp4,.webm,.gif,.webp,application/octet-stream,video/*"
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
            </div>
          </div>

          <div className="grid grid-cols-1 md:grid-cols-2 gap-6">
            <div className="space-y-2">
              <label className="text-[10px] font-bold uppercase text-white/30 tracking-widest flex items-center gap-2">
                <Coins size={10} /> Price (0 = free)
              </label>
              <input
                type="number"
                min={0}
                value={price}
                onChange={(e) => setPrice(e.target.value)}
                className="w-full bg-black/40 border border-white/10 rounded-2xl px-5 py-4 font-mono text-2xl font-black"
              />
              <p className="text-[11px] text-white/40">{free ? "Free item" : "Paid with coins"}</p>
            </div>
            <div className="space-y-2">
              <label className="text-[10px] font-bold uppercase text-white/30 tracking-widest flex items-center gap-2">
                <Clock size={10} /> Duration
              </label>
              <select
                value={durationDays}
                onChange={(e) => setDurationDays(e.target.value)}
                className="w-full bg-black/40 border border-white/10 rounded-2xl px-5 py-4 font-bold appearance-none"
              >
                {DURATION_PRESETS.map((p) => (
                  <option key={p.days} value={p.days}>
                    {p.label}
                  </option>
                ))}
              </select>
            </div>
          </div>

          <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
            <label className="flex items-center justify-between p-5 rounded-2xl bg-white/5 border border-white/5">
              <span className="text-sm font-bold">Active in store</span>
              <input
                type="checkbox"
                checked={isActive}
                onChange={(e) => setIsActive(e.target.checked)}
                className="h-5 w-5"
              />
            </label>
            <label className="flex items-center justify-between p-5 rounded-2xl bg-white/5 border border-white/5">
              <span className="text-sm font-bold">For sale</span>
              <input
                type="checkbox"
                checked={isForSale}
                onChange={(e) => setIsForSale(e.target.checked)}
                className="h-5 w-5"
              />
            </label>
          </div>
        </div>

        <div className="flex flex-wrap gap-4">
          <button
            type="submit"
            disabled={loading}
            className="inline-flex items-center gap-2 rounded-2xl bg-teal-500 px-8 py-4 font-black uppercase tracking-widest text-black hover:scale-[1.02] transition disabled:opacity-60"
          >
            {loading ? <Loader2 className="animate-spin" size={18} /> : <Save size={18} />}
            Save frame
          </button>
          {item?.id && (
            <button
              type="button"
              onClick={handleDelete}
              disabled={deleting}
              className="inline-flex items-center gap-2 rounded-2xl border border-red-500/40 bg-red-500/10 px-6 py-4 font-bold text-red-200"
            >
              {deleting ? <Loader2 className="animate-spin" size={18} /> : <Trash2 size={18} />}
              Delete
            </button>
          )}
        </div>
      </div>
    </form>
  );
}
