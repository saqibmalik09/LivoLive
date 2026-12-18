"use client";
import { useRef, useState } from "react";
import {
  createLuckyGiftCountSvga,
  deleteLuckyGiftCountSvga,
  setLuckyGiftCountSvgaEnabled,
  updateLuckyGiftCountSvga,
  uploadLuckyGiftCountMedia,
} from "@/app/settings/lucky-gifts/actions";
import { Loader2, Plus, Trash2, Hash } from "lucide-react";

export type LuckyGiftCountSvgaRow = {
  id: string;
  gift_count: number;
  label: string;
  media_url: string;
  is_enabled: boolean;
  applies_to: "lucky" | "lucky_pro" | "both" | string;
};

export function LuckyGiftCountSvgasPanel({ rows }: { rows: LuckyGiftCountSvgaRow[] }) {
  const [busyId, setBusyId] = useState<string | null>(null);
  const [local, setLocal] = useState(rows);
  const [adding, setAdding] = useState(false);
  const [draftCount, setDraftCount] = useState(10);
  const [draftLabel, setDraftLabel] = useState("");
  const [draftApplies, setDraftApplies] = useState<"lucky" | "lucky_pro" | "both">("both");
  const [draftUrl, setDraftUrl] = useState("");
  const fileRefs = useRef<Record<string, HTMLInputElement | null>>({});

  async function toggle(row: LuckyGiftCountSvgaRow) {
    setBusyId(row.id);
    const next = !row.is_enabled;
    const res = await setLuckyGiftCountSvgaEnabled(row.id, next);
    if (!res.success) alert(res.error);
    else {
      setLocal((prev) => prev.map((r) => (r.id === row.id ? { ...r, is_enabled: next } : r)));
    }
    setBusyId(null);
  }

  async function save(row: LuckyGiftCountSvgaRow) {
    setBusyId(row.id);
    const res = await updateLuckyGiftCountSvga({
      id: row.id,
      gift_count: Number(row.gift_count),
      label: row.label,
      applies_to: (row.applies_to as "lucky" | "lucky_pro" | "both") || "both",
      media_url: row.media_url,
    });
    if (!res.success) alert(res.error);
    setBusyId(null);
  }

  async function remove(row: LuckyGiftCountSvgaRow) {
    if (!confirm(`Remove count ${row.gift_count} media?`)) return;
    setBusyId(row.id);
    const res = await deleteLuckyGiftCountSvga(row.id);
    if (!res.success) alert(res.error);
    else setLocal((prev) => prev.filter((r) => r.id !== row.id));
    setBusyId(null);
  }

  async function add() {
    const count = Number(draftCount);
    if (!Number.isFinite(count) || count < 1) {
      alert("Gift count must be 1 or more");
      return;
    }
    if (!draftUrl.trim()) {
      alert("Upload or paste a media URL (SVGA, SVG, PNG, WebP, GIF)");
      return;
    }
    setAdding(true);
    const res = await createLuckyGiftCountSvga({
      gift_count: count,
      label: draftLabel,
      applies_to: draftApplies,
      media_url: draftUrl.trim(),
    });
    if (!res.success) alert(res.error);
    else if (res.row) {
      setLocal((prev) =>
        [...prev, res.row as LuckyGiftCountSvgaRow].sort((a, b) => a.gift_count - b.gift_count),
      );
      setDraftCount(10);
      setDraftLabel("");
      setDraftUrl("");
      setDraftApplies("both");
    }
    setAdding(false);
  }

  async function onFile(id: string | "draft", file: File | undefined) {
    if (!file) return;
    const form = new FormData();
    form.set("file", file);
    setBusyId(id);
    const res = await uploadLuckyGiftCountMedia(form);
    if (!res.success) {
      alert(res.error);
      setBusyId(null);
      return;
    }
    if (id === "draft") setDraftUrl(res.url);
    else {
      setLocal((prev) => prev.map((r) => (r.id === id ? { ...r, media_url: res.url } : r)));
    }
    setBusyId(null);
  }

  function patch(id: string, next: Partial<LuckyGiftCountSvgaRow>) {
    setLocal((prev) => prev.map((r) => (r.id === id ? { ...r, ...next } : r)));
  }

  return (
    <div className="glass-card p-8 space-y-6">
      <div className="flex items-center gap-3">
        <Hash className="text-amber-400" />
        <div>
          <h2 className="text-2xl font-black tracking-tight">Lucky gift count reached</h2>
          <p className="text-white/50 text-sm mt-1">
            Center SVGA / SVG / image when a sender hits their Nth Lucky / Lucky
            Pro <strong className="text-white/70">backup win</strong> in the room
            (5 = 5th win, 10 = 10th win). Not on send combo. Different from fanbi
            and bonus multiplier (xN) SVGAs. Highest win-count crossed on that
            win plays.
          </p>
        </div>
      </div>

      <div className="overflow-x-auto rounded-2xl border border-white/10">
        <table className="w-full text-sm">
          <thead className="bg-white/5 text-white/50 uppercase tracking-wider text-[11px]">
            <tr>
              <th className="text-left p-3">Count</th>
              <th className="text-left p-3">Label</th>
              <th className="text-left p-3">Applies</th>
              <th className="text-left p-3">Media URL</th>
              <th className="text-left p-3">On</th>
              <th className="text-right p-3">Actions</th>
            </tr>
          </thead>
          <tbody>
            {local.map((row) => {
              const busy = busyId === row.id;
              return (
                <tr key={row.id} className="border-t border-white/5">
                  <td className="p-3">
                    <input
                      type="number"
                      min={1}
                      className="w-20 bg-black/30 border border-white/10 rounded-lg px-2 py-1"
                      value={row.gift_count}
                      onChange={(e) => patch(row.id, { gift_count: Number(e.target.value) })}
                    />
                  </td>
                  <td className="p-3">
                    <input
                      className="w-24 bg-black/30 border border-white/10 rounded-lg px-2 py-1"
                      value={row.label}
                      onChange={(e) => patch(row.id, { label: e.target.value })}
                    />
                  </td>
                  <td className="p-3">
                    <select
                      className="bg-black/30 border border-white/10 rounded-lg px-2 py-1"
                      value={row.applies_to}
                      onChange={(e) => patch(row.id, { applies_to: e.target.value })}
                    >
                      <option value="both">Both</option>
                      <option value="lucky">Lucky</option>
                      <option value="lucky_pro">Lucky Pro</option>
                    </select>
                  </td>
                  <td className="p-3 min-w-[220px]">
                    <input
                      className="w-full bg-black/30 border border-white/10 rounded-lg px-2 py-1 text-xs mb-1"
                      value={row.media_url}
                      onChange={(e) => patch(row.id, { media_url: e.target.value })}
                    />
                    <input
                      ref={(el) => {
                        fileRefs.current[row.id] = el;
                      }}
                      type="file"
                      accept=".svga,.svg,.png,.webp,.gif,.jpg,.jpeg,image/*,application/octet-stream"
                      className="hidden"
                      onChange={(e) => onFile(row.id, e.target.files?.[0])}
                    />
                    <button
                      type="button"
                      disabled={busy}
                      onClick={() => fileRefs.current[row.id]?.click()}
                      className="text-[11px] text-amber-300/80 hover:text-amber-200"
                    >
                      {busy ? "Uploading…" : "Upload file"}
                    </button>
                  </td>
                  <td className="p-3">
                    <button
                      type="button"
                      disabled={busy}
                      onClick={() => toggle(row)}
                      className={`px-3 py-1 rounded-full text-xs font-bold ${
                        row.is_enabled
                          ? "bg-emerald-500/20 text-emerald-300"
                          : "bg-white/10 text-white/40"
                      }`}
                    >
                      {row.is_enabled ? "ON" : "OFF"}
                    </button>
                  </td>
                  <td className="p-3 text-right space-x-2 whitespace-nowrap">
                    <button
                      type="button"
                      disabled={busy}
                      onClick={() => save(row)}
                      className="px-3 py-1 rounded-lg bg-amber-500/20 text-amber-200 text-xs font-bold"
                    >
                      {busy ? <Loader2 className="inline animate-spin" size={14} /> : "Save"}
                    </button>
                    <button
                      type="button"
                      disabled={busy}
                      onClick={() => remove(row)}
                      className="px-2 py-1 rounded-lg bg-red-500/15 text-red-300"
                    >
                      <Trash2 size={14} />
                    </button>
                  </td>
                </tr>
              );
            })}
            {local.length === 0 && (
              <tr>
                <td colSpan={6} className="p-6 text-center text-white/40">
                  No count media yet. Add a count and upload SVGA / SVG / image below.
                </td>
              </tr>
            )}
          </tbody>
        </table>
      </div>

      <div className="rounded-2xl border border-dashed border-white/15 p-4 grid grid-cols-1 md:grid-cols-5 gap-3 items-end">
        <label className="text-xs text-white/50 space-y-1">
          Count
          <input
            type="number"
            min={1}
            className="w-full bg-black/30 border border-white/10 rounded-lg px-2 py-2 text-sm"
            value={draftCount}
            onChange={(e) => setDraftCount(Number(e.target.value))}
          />
        </label>
        <label className="text-xs text-white/50 space-y-1">
          Label
          <input
            className="w-full bg-black/30 border border-white/10 rounded-lg px-2 py-2 text-sm"
            value={draftLabel}
            placeholder="x10"
            onChange={(e) => setDraftLabel(e.target.value)}
          />
        </label>
        <label className="text-xs text-white/50 space-y-1">
          Applies
          <select
            className="w-full bg-black/30 border border-white/10 rounded-lg px-2 py-2 text-sm"
            value={draftApplies}
            onChange={(e) =>
              setDraftApplies(e.target.value as "lucky" | "lucky_pro" | "both")
            }
          >
            <option value="both">Both</option>
            <option value="lucky">Lucky</option>
            <option value="lucky_pro">Lucky Pro</option>
          </select>
        </label>
        <label className="text-xs text-white/50 space-y-1 md:col-span-1">
          Media
          <input
            className="w-full bg-black/30 border border-white/10 rounded-lg px-2 py-2 text-xs"
            value={draftUrl}
            placeholder="URL or upload"
            onChange={(e) => setDraftUrl(e.target.value)}
          />
          <input
            type="file"
            accept=".svga,.svg,.png,.webp,.gif,.jpg,.jpeg,image/*,application/octet-stream"
            className="mt-1 block text-[11px] text-white/40"
            onChange={(e) => onFile("draft", e.target.files?.[0])}
          />
        </label>
        <button
          type="button"
          disabled={adding}
          onClick={add}
          className="inline-flex items-center justify-center gap-2 px-4 py-2 rounded-xl bg-amber-500/20 text-amber-200 text-sm font-bold"
        >
          {adding ? <Loader2 className="animate-spin" size={16} /> : <Plus size={16} />}
          Add
        </button>
      </div>
    </div>
  );
}
