"use client";

import { CdnImg } from "@/components/CdnImg";
import { SvgaPreview } from "@/components/SvgaPreview";
import {
  saveVipUiAsset,
  uploadVipMicWaveAsset,
  uploadVipUiAsset,
  type VipUiAssetRow,
} from "@/app/settings/vip/ui-actions";
import { Loader2, Save, Upload } from "lucide-react";
import { useRouter } from "next/navigation";
import { useState } from "react";

const FIELDS: Array<{
  key: keyof Omit<VipUiAssetRow, "level">;
  label: string;
  pageOnly?: boolean;
  levelOnly?: boolean;
}> = [
  { key: "page_bg_url", label: "Page background", pageOnly: true },
  { key: "listing_bg_url", label: "Listing banner", levelOnly: true },
  { key: "title_url", label: "VIP title", levelOnly: true },
  { key: "divider_url", label: "Privilege divider", levelOnly: true },
  { key: "mic_wave_url", label: "Mic speaking wave", levelOnly: true },
];

function isSvgaUrl(url: string): boolean {
  return url.toLowerCase().includes(".svga");
}

export function VipUiAssetsForm({ initial }: { initial: VipUiAssetRow[] }) {
  const router = useRouter();
  const [rows, setRows] = useState(initial);
  const [busy, setBusy] = useState("");
  const [error, setError] = useState("");
  const [saved, setSaved] = useState<number | null>(null);

  function patch(level: number, next: Partial<VipUiAssetRow>) {
    setRows((prev) =>
      prev.map((row) => (row.level === level ? { ...row, ...next } : row)),
    );
  }

  async function persist(row: VipUiAssetRow) {
    setBusy(`save-${row.level}`);
    setError("");
    const res = await saveVipUiAsset(row);
    setBusy("");
    if (!res.success) {
      setError(res.error || "Save failed");
      return;
    }
    setSaved(row.level);
    router.refresh();
  }

  async function handleUpload(
    row: VipUiAssetRow,
    key: keyof Omit<VipUiAssetRow, "level">,
    file: File | undefined,
  ) {
    if (!file) return;
    setBusy(`${row.level}:${key}`);
    setError("");
    const fd = new FormData();
    fd.append("file", file);
    const uploaded =
      key === "mic_wave_url"
        ? await uploadVipMicWaveAsset(fd)
        : await uploadVipUiAsset(fd);
    if (!uploaded.success || !uploaded.url) {
      setBusy("");
      setError(uploaded.error || "Upload failed");
      return;
    }
    const next = { ...row, [key]: uploaded.url };
    patch(row.level, next);
    const savedRes = await saveVipUiAsset(next);
    setBusy("");
    if (!savedRes.success) {
      setError(savedRes.error || "Uploaded, but save failed");
      return;
    }
    setSaved(row.level);
    router.refresh();
  }

  return (
    <div className="space-y-6">
      <div>
        <h2 className="text-2xl font-black tracking-tight">VIP page art</h2>
        <p className="text-white/50 mt-1 text-sm max-w-3xl">
          Set the curtain background, each VIP listing banner, title, privilege
          divider, and mic speaking wave. Leave a field empty to keep the
          bundled app art. An empty mic wave keeps the normal speaking waves.
          An uploaded SVGA, SVG, or GIF plays behind those waves at the same
          size while that VIP is speaking.
        </p>
      </div>

      {error ? (
        <div className="rounded-2xl border border-rose-500/30 bg-rose-500/10 px-4 py-3 text-sm text-rose-200">
          {error}
        </div>
      ) : null}

      <div className="space-y-4">
        {rows.map((row) => (
          <div key={row.level} className="glass-card space-y-4">
            <div className="flex items-center justify-between gap-4">
              <h3 className="text-lg font-black">
                {row.level === 0 ? "Shared page" : `VIP ${row.level}`}
              </h3>
              <button
                type="button"
                onClick={() => persist(row)}
                disabled={busy.startsWith("save-") || busy.startsWith(`${row.level}:`)}
                className="inline-flex items-center gap-2 rounded-xl bg-amber-500 px-4 py-2 text-sm font-black text-black disabled:opacity-50"
              >
                {busy === `save-${row.level}` ? (
                  <Loader2 size={16} className="animate-spin" />
                ) : (
                  <Save size={16} />
                )}
                {saved === row.level ? "Saved" : "Save"}
              </button>
            </div>

            <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
              {FIELDS.filter((field) =>
                row.level === 0 ? field.pageOnly : field.levelOnly,
              ).map((field) => {
                const value = row[field.key];
                const micWave = field.key === "mic_wave_url";
                return (
                  <div key={field.key} className="space-y-2">
                    <label className="text-[10px] font-bold uppercase tracking-widest text-white/30">
                      {field.label}
                    </label>
                    <div className="flex gap-2">
                      <input
                        value={value}
                        onChange={(e) =>
                          patch(row.level, { [field.key]: e.target.value })
                        }
                        placeholder="https://..."
                        className="flex-1 bg-black/40 border border-white/10 rounded-xl px-3 py-2 text-sm focus:outline-none focus:border-amber-500/50"
                      />
                      <label className="inline-flex cursor-pointer items-center gap-2 rounded-xl border border-white/10 px-3 py-2 text-xs font-bold text-white/70 hover:border-amber-500/40">
                        {busy === `${row.level}:${field.key}` ? (
                          <Loader2 size={14} className="animate-spin" />
                        ) : (
                          <Upload size={14} />
                        )}
                        Upload
                        <input
                          type="file"
                          accept={
                            micWave
                              ? "image/png,image/jpeg,image/webp,image/gif,image/svg+xml,.svga"
                              : "image/png,image/jpeg,image/webp,image/gif"
                          }
                          className="hidden"
                          onChange={(e) =>
                            handleUpload(row, field.key, e.target.files?.[0])
                          }
                        />
                      </label>
                    </div>
                    {value ? (
                      micWave && isSvgaUrl(value) ? (
                        <SvgaPreview
                          src={value}
                          className="h-28 w-28 rounded-xl bg-black/40"
                        />
                      ) : (
                        <CdnImg
                          src={value}
                          alt=""
                          className={
                            micWave
                              ? "h-28 w-28 rounded-xl object-contain bg-black/40"
                              : "h-20 w-full rounded-xl object-contain bg-black/40"
                          }
                        />
                      )
                    ) : null}
                  </div>
                );
              })}
            </div>
          </div>
        ))}
      </div>
    </div>
  );
}
