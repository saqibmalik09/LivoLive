"use client";

import { CdnImg } from "@/components/CdnImg";
import {
  saveRoleTagAsset,
  uploadRoleTagAsset,
  type RoleTagAssetRow,
} from "@/app/settings/role-tags/actions";
import { Loader2, Plus, Save, Upload } from "lucide-react";
import { useRouter } from "next/navigation";
import { useState } from "react";

export function RoleTagAssetsForm({ initial }: { initial: RoleTagAssetRow[] }) {
  const router = useRouter();
  const [roles, setRoles] = useState(initial);
  const [busyKey, setBusyKey] = useState("");
  const [error, setError] = useState("");
  const [savedKey, setSavedKey] = useState("");
  const [newKey, setNewKey] = useState("");
  const [newTitle, setNewTitle] = useState("");

  function patch(roleKey: string, next: Partial<RoleTagAssetRow>) {
    setRoles((prev) =>
      prev.map((row) => (row.role_key === roleKey ? { ...row, ...next } : row)),
    );
  }

  async function persist(row: RoleTagAssetRow) {
    setBusyKey(row.role_key);
    setError("");
    const res = await saveRoleTagAsset(row);
    setBusyKey("");
    if (!res.success) {
      setError(res.error || "Save failed");
      return;
    }
    setSavedKey(row.role_key);
    router.refresh();
  }

  async function handleUpload(
    roleKey: string,
    kind: "image" | "svga",
    file: File | undefined,
  ) {
    if (!file) return;
    setBusyKey(`${roleKey}:${kind}`);
    setError("");
    const fd = new FormData();
    fd.append("file", file);
    fd.append("kind", kind);
    const res = await uploadRoleTagAsset(fd);
    if (!res.success || !res.url) {
      setBusyKey("");
      setError(res.error || "Upload failed");
      return;
    }
    const current = roles.find((row) => row.role_key === roleKey);
    if (!current) {
      setBusyKey("");
      return;
    }
    const next = {
      ...current,
      image_url: kind === "image" ? res.url : current.image_url,
      svga_url: kind === "svga" ? res.url : current.svga_url,
    };
    patch(roleKey, next);
    const saved = await saveRoleTagAsset(next);
    setBusyKey("");
    if (!saved.success) {
      setError(saved.error || "Uploaded, but save failed");
      return;
    }
    setSavedKey(roleKey);
    router.refresh();
  }

  async function addRole(e: React.FormEvent) {
    e.preventDefault();
    const roleKey = newKey.trim().toLowerCase();
    const title = newTitle.trim();
    if (!roleKey || !title) {
      setError("Role key and title are required");
      return;
    }
    const row: RoleTagAssetRow = {
      role_key: roleKey,
      title,
      image_url: "",
      svga_url: "",
      sort_order: (roles.at(-1)?.sort_order ?? 100) + 10,
    };
    setBusyKey("new");
    const res = await saveRoleTagAsset(row);
    setBusyKey("");
    if (!res.success) {
      setError(res.error || "Could not add role");
      return;
    }
    setRoles((prev) => [...prev, row]);
    setNewKey("");
    setNewTitle("");
    router.refresh();
  }

  return (
    <div className="space-y-6">
      {error ? <p className="text-sm text-rose-300">{error}</p> : null}

      {roles.map((row) => (
        <section key={row.role_key} className="glass-card space-y-5 p-6">
          <div className="flex flex-wrap items-end gap-4">
            <label className="space-y-2 flex-1 min-w-[180px]">
              <span className="text-[10px] font-bold uppercase text-white/30 tracking-widest">
                Title
              </span>
              <input
                value={row.title}
                onChange={(e) => patch(row.role_key, { title: e.target.value })}
                className="w-full bg-black/40 border border-white/10 rounded-2xl px-4 py-3 text-sm"
              />
            </label>
            <div className="text-xs text-white/40 pb-3">{row.role_key}</div>
            <button
              type="button"
              onClick={() => persist(row)}
              disabled={busyKey === row.role_key}
              className="inline-flex items-center gap-2 rounded-2xl bg-violet-500/20 border border-violet-400/30 px-4 py-3 text-sm font-bold"
            >
              {busyKey === row.role_key ? (
                <Loader2 className="animate-spin" size={16} />
              ) : (
                <Save size={16} />
              )}
              Save
            </button>
            {savedKey === row.role_key ? (
              <span className="text-xs text-emerald-300 pb-3">Saved. App picks this up on next open.</span>
            ) : null}
          </div>

          <div className="grid grid-cols-1 md:grid-cols-2 gap-6">
            <div className="space-y-3">
              <span className="text-[10px] font-bold uppercase text-white/30 tracking-widest">
                Image or SVG
              </span>
              <label className="w-full flex items-center justify-center gap-2 rounded-2xl border border-white/10 bg-white/5 py-4 font-bold hover:bg-white/10 cursor-pointer">
                {busyKey === `${row.role_key}:image` ? (
                  <Loader2 className="animate-spin" size={16} />
                ) : (
                  <Upload size={16} />
                )}
                Upload image / SVG
                <input
                  type="file"
                  accept="image/png,image/webp,image/jpeg,image/gif,image/svg+xml,.png,.webp,.jpg,.jpeg,.gif,.svg"
                  className="hidden"
                  onChange={(e) => {
                    const file = e.target.files?.[0];
                    e.target.value = "";
                    void handleUpload(row.role_key, "image", file);
                  }}
                />
              </label>
              <input
                value={row.image_url}
                onChange={(e) => patch(row.role_key, { image_url: e.target.value })}
                placeholder="Or paste image / SVG URL"
                className="w-full bg-black/40 border border-white/10 rounded-2xl px-4 py-3 text-sm"
              />
              {row.image_url ? (
                <div className="rounded-2xl bg-black/40 border border-white/10 p-3 flex items-center gap-3">
                  <CdnImg src={row.image_url} alt={row.title} className="h-8 object-contain" />
                  <button
                    type="button"
                    className="text-xs text-white/50 hover:text-white"
                    onClick={() => {
                      const next = { ...row, image_url: "" };
                      patch(row.role_key, next);
                      void persist(next);
                    }}
                  >
                    Clear
                  </button>
                </div>
              ) : null}
            </div>

            <div className="space-y-3">
              <span className="text-[10px] font-bold uppercase text-white/30 tracking-widest">
                SVGA
              </span>
              <label className="w-full flex items-center justify-center gap-2 rounded-2xl border border-white/10 bg-white/5 py-4 font-bold hover:bg-white/10 cursor-pointer">
                {busyKey === `${row.role_key}:svga` ? (
                  <Loader2 className="animate-spin" size={16} />
                ) : (
                  <Upload size={16} />
                )}
                Upload SVGA
                <input
                  type="file"
                  accept=".svga,application/octet-stream"
                  className="hidden"
                  onChange={(e) => {
                    const file = e.target.files?.[0];
                    e.target.value = "";
                    void handleUpload(row.role_key, "svga", file);
                  }}
                />
              </label>
              <input
                value={row.svga_url}
                onChange={(e) => patch(row.role_key, { svga_url: e.target.value })}
                placeholder="Or paste SVGA URL"
                className="w-full bg-black/40 border border-white/10 rounded-2xl px-4 py-3 text-sm"
              />
              {row.svga_url ? (
                <div className="flex items-center justify-between rounded-2xl bg-black/40 border border-white/10 px-4 py-3 text-xs text-white/60">
                  <span className="truncate">{row.svga_url}</span>
                  <button
                    type="button"
                    className="text-white/50 hover:text-white"
                    onClick={() => {
                      const next = { ...row, svga_url: "" };
                      patch(row.role_key, next);
                      void persist(next);
                    }}
                  >
                    Clear
                  </button>
                </div>
              ) : null}
              <p className="text-xs text-white/40">
                SVGA plays when set. The image or SVG is used when SVGA is empty.
              </p>
            </div>
          </div>
        </section>
      ))}

      <form onSubmit={addRole} className="glass-card p-6 grid grid-cols-1 md:grid-cols-[1fr_1fr_auto] gap-4">
        <input
          value={newKey}
          onChange={(e) => setNewKey(e.target.value)}
          placeholder="role_key, e.g. host"
          className="bg-black/40 border border-white/10 rounded-2xl px-4 py-3 text-sm"
        />
        <input
          value={newTitle}
          onChange={(e) => setNewTitle(e.target.value)}
          placeholder="Title"
          className="bg-black/40 border border-white/10 rounded-2xl px-4 py-3 text-sm"
        />
        <button
          type="submit"
          disabled={busyKey === "new"}
          className="inline-flex items-center justify-center gap-2 rounded-2xl border border-white/10 px-4 py-3 text-sm font-bold"
        >
          {busyKey === "new" ? <Loader2 className="animate-spin" size={16} /> : <Plus size={16} />}
          Add role
        </button>
      </form>
    </div>
  );
}
