"use client";
import { useRef, useState } from "react";
import { useRouter } from "next/navigation";
import {
  clearDefaultRoomBackground,
  updateDefaultRoomBackground,
  uploadDefaultRoomBackground,
} from "@/app/settings/room-decorations/actions";
import {
  CheckCircle2,
  Image as ImageIcon,
  Loader2,
  Trash2,
  Upload,
} from "lucide-react";
import { publicMediaUrl } from "@/lib/media-url";

const ACCEPT =
  ".png,.svg,.jpg,.jpeg,.webp,.svga,image/png,image/svg+xml,image/jpeg,image/webp,image/jpg";

export function DefaultRoomBackgroundForm({
  initialUrl,
}: {
  initialUrl: string;
}) {
  const router = useRouter();
  const inputRef = useRef<HTMLInputElement>(null);
  const [url, setUrl] = useState(initialUrl || "");
  const [uploading, setUploading] = useState(false);
  const [saving, setSaving] = useState(false);
  const [clearing, setClearing] = useState(false);
  const [success, setSuccess] = useState(false);
  const [error, setError] = useState("");

  async function handleUpload(e: React.ChangeEvent<HTMLInputElement>) {
    const file = e.target.files?.[0];
    if (!file) return;
    setUploading(true);
    setError("");
    const formData = new FormData();
    formData.append("file", file);
    const res = await uploadDefaultRoomBackground(formData);
    if (res.success && res.url) {
      setUrl(res.url);
      setSuccess(true);
      setTimeout(() => setSuccess(false), 2000);
      router.refresh();
    } else {
      setError(res.error || "Upload failed");
    }
    setUploading(false);
    e.target.value = "";
  }

  async function handleSave() {
    setSaving(true);
    setError("");
    const res = await updateDefaultRoomBackground(url);
    if (res.success) {
      setSuccess(true);
      setTimeout(() => setSuccess(false), 2000);
      router.refresh();
    } else {
      setError(res.error || "Save failed");
    }
    setSaving(false);
  }

  async function handleClear() {
    if (!confirm("Clear the platform default room background?")) return;
    setClearing(true);
    setError("");
    const res = await clearDefaultRoomBackground();
    if (res.success) {
      setUrl("");
      router.refresh();
    } else {
      setError(res.error || "Clear failed");
    }
    setClearing(false);
  }

  const isSvga = url.toLowerCase().includes(".svga");
  const isSvg = /\.svg(\?|$)/i.test(url);

  return (
    <div className="glass-card p-8 space-y-6">
      <div className="flex items-start justify-between gap-4">
        <div className="space-y-2">
          <div className="flex items-center gap-2 text-emerald-400">
            <ImageIcon size={20} />
            <h3 className="text-lg font-black">Default room background</h3>
          </div>
          <p className="text-sm text-white/40 max-w-2xl">
            Shown in live rooms only when the host has not set their own background.
            Host custom / catalog backgrounds always win. PNG and SVG preferred; WebP,
            JPG, and SVGA also work.
          </p>
        </div>
        {url ? <CheckCircle2 size={18} className="text-emerald-500 shrink-0" /> : null}
      </div>

      <div className="flex flex-col md:flex-row gap-3">
        <input
          value={url}
          onChange={(e) => setUrl(e.target.value)}
          placeholder="https://… or upload a file"
          className="flex-1 bg-black/40 border border-white/10 rounded-xl px-4 py-3 text-xs font-mono focus:outline-none focus:border-emerald-500/50"
        />
        <button
          type="button"
          onClick={() => inputRef.current?.click()}
          disabled={uploading}
          className="px-4 py-3 rounded-xl bg-white/5 border border-white/10 hover:bg-white/10 disabled:opacity-40 flex items-center justify-center gap-2"
        >
          {uploading ? (
            <Loader2 size={16} className="animate-spin" />
          ) : (
            <Upload size={16} />
          )}
          <span className="text-xs font-bold uppercase tracking-widest">Upload</span>
        </button>
        <input
          ref={inputRef}
          type="file"
          accept={ACCEPT}
          className="hidden"
          onChange={handleUpload}
        />
      </div>

      {url ? (
        <div className="relative w-full max-w-xs aspect-[9/16] rounded-2xl overflow-hidden bg-black/40 border border-white/5 mx-auto md:mx-0">
          {isSvga ? (
            <div className="w-full h-full flex flex-col items-center justify-center gap-2 text-blue-300/70 bg-gradient-to-b from-indigo-950/40 to-black/60">
              <ImageIcon size={28} className="opacity-60" />
              <span className="text-[10px] font-black uppercase tracking-widest">SVGA</span>
            </div>
          ) : (
            // eslint-disable-next-line @next/next/no-img-element
            <img
              src={publicMediaUrl(url)}
              alt="Default room background preview"
              className="w-full h-full object-cover"
            />
          )}
          {isSvg ? (
            <span className="absolute top-2 left-2 px-2 py-1 rounded-lg bg-emerald-500/80 text-[10px] font-black uppercase">
              SVG
            </span>
          ) : null}
        </div>
      ) : (
        <p className="text-xs text-white/30 italic">
          No dashboard default set — rooms without a host background use the app bundle
          fallback.
        </p>
      )}

      {error ? <p className="text-sm text-red-400">{error}</p> : null}

      <div className="flex flex-wrap items-center gap-3">
        <button
          type="button"
          onClick={handleSave}
          disabled={saving}
          className="flex items-center gap-2 bg-emerald-500 text-black font-black uppercase tracking-widest px-6 py-3 rounded-2xl hover:scale-[1.02] transition-all disabled:opacity-50"
        >
          {saving ? (
            <Loader2 size={16} className="animate-spin" />
          ) : success ? (
            <CheckCircle2 size={16} />
          ) : null}
          Save default
        </button>
        <button
          type="button"
          onClick={handleClear}
          disabled={clearing || !url}
          className="flex items-center gap-2 px-5 py-3 rounded-2xl bg-white/5 border border-white/10 text-white/70 hover:bg-red-500/20 hover:text-red-300 disabled:opacity-30"
        >
          {clearing ? (
            <Loader2 size={16} className="animate-spin" />
          ) : (
            <Trash2 size={16} />
          )}
          Clear
        </button>
      </div>
    </div>
  );
}
