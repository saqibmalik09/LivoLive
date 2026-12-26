"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { toast } from "sonner";
import {
  deleteLiveMusicTrack,
  saveLiveMusicTrack,
  uploadLiveMusicFile,
} from "@/app/settings/live-music/actions";
import type { LiveMusicTrack } from "@/app/settings/live-music/types";

export function LiveMusicAdmin({ tracks }: { tracks: LiveMusicTrack[] }) {
  const router = useRouter();
  const [title, setTitle] = useState("");
  const [fileUrl, setFileUrl] = useState("");
  const [mime, setMime] = useState("");
  const [status, setStatus] = useState(1);
  const [sortOrder, setSortOrder] = useState(0);
  const [editingId, setEditingId] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  function reset() {
    setEditingId(null);
    setTitle("");
    setFileUrl("");
    setMime("");
    setStatus(1);
    setSortOrder(0);
  }

  async function onPick(file: File | null) {
    if (!file) return;
    setBusy(true);
    try {
      const fd = new FormData();
      fd.set("file", file);
      const uploaded = await uploadLiveMusicFile(fd);
      if (!uploaded.success) throw new Error(uploaded.error);
      setFileUrl(uploaded.url);
      setMime(uploaded.mime);
      if (!title.trim()) setTitle(uploaded.title);
      toast.success("Audio uploaded");
    } catch (error: unknown) {
      toast.error(error instanceof Error ? error.message : "Upload failed");
    } finally {
      setBusy(false);
    }
  }

  async function onSave() {
    setBusy(true);
    try {
      await saveLiveMusicTrack({
        id: editingId ?? undefined,
        title,
        file_url: fileUrl,
        mime,
        status,
        sort_order: sortOrder,
      });
      toast.success(editingId ? "Song updated" : "Song added. Hosts can play it from the live Library tab.");
      reset();
      router.refresh();
    } catch (error: unknown) {
      toast.error(error instanceof Error ? error.message : "Save failed");
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="space-y-6">
      <section className="rounded-3xl border border-white/10 bg-white/5 p-6 space-y-4">
        <h2 className="text-xl font-bold">{editingId ? "Edit song" : "Add song"}</h2>
        <p className="text-sm text-white/50">Audio file (MP3, AAC, M4A, OGG, WAV — up to 20 MB)</p>
        <input
          type="file"
          accept="audio/*,.mp3,.m4a,.aac,.ogg,.wav"
          disabled={busy}
          onChange={(event) => {
            const file = event.target.files?.[0] ?? null;
            event.target.value = "";
            void onPick(file);
          }}
        />
        {fileUrl ? <audio controls src={fileUrl} className="w-full" /> : null}
        <div className="grid gap-3 md:grid-cols-3">
          <label className="text-xs text-white/50">
            Title
            <input
              value={title}
              onChange={(event) => setTitle(event.target.value)}
              className="mt-1 w-full rounded-xl bg-black/40 border border-white/10 px-3 py-2 text-sm"
            />
          </label>
          <label className="text-xs text-white/50">
            Sort order
            <input
              type="number"
              value={sortOrder}
              onChange={(event) => setSortOrder(Number(event.target.value))}
              className="mt-1 w-full rounded-xl bg-black/40 border border-white/10 px-3 py-2 text-sm"
            />
          </label>
          <label className="text-xs text-white/50">
            Status
            <select
              value={status}
              onChange={(event) => setStatus(Number(event.target.value))}
              className="mt-1 w-full rounded-xl bg-black/40 border border-white/10 px-3 py-2 text-sm"
            >
              <option value={1}>Active</option>
              <option value={0}>Off</option>
            </select>
          </label>
        </div>
        <div className="flex gap-3">
          <button
            type="button"
            disabled={busy}
            onClick={() => void onSave()}
            className="rounded-xl bg-violet-500 px-4 py-2 text-sm font-bold disabled:opacity-50"
          >
            {editingId ? "Save" : "Add to library"}
          </button>
          {editingId ? (
            <button type="button" onClick={reset} className="rounded-xl bg-white/10 px-4 py-2 text-sm font-bold">
              Cancel
            </button>
          ) : null}
        </div>
      </section>

      <section className="space-y-3">
        {tracks.length === 0 ? (
          <p className="text-sm text-white/40">No songs in the library yet.</p>
        ) : null}
        {tracks.map((track) => (
          <div key={track.id} className="rounded-2xl bg-black/30 p-4 flex flex-wrap items-center gap-4">
            <div className="min-w-0 flex-1">
              <p className="font-bold truncate">{track.title}</p>
              <p className="text-xs text-white/40">
                {track.status === 1 ? "Active" : "Off"} · order {track.sort_order}
              </p>
              <audio controls src={track.file_url} className="mt-2 w-full max-w-md" />
            </div>
            <button
              type="button"
              className="text-sm font-bold text-violet-300"
              onClick={() => {
                setEditingId(track.id);
                setTitle(track.title);
                setFileUrl(track.file_url);
                setMime(track.mime);
                setStatus(track.status);
                setSortOrder(track.sort_order);
              }}
            >
              Edit
            </button>
            <button
              type="button"
              className="text-sm font-bold text-rose-300"
              onClick={() => {
                if (!confirm(`Delete "${track.title}"?`)) return;
                void deleteLiveMusicTrack(track.id)
                  .then(() => {
                    toast.success("Song deleted");
                    router.refresh();
                  })
                  .catch((error: unknown) => {
                    toast.error(error instanceof Error ? error.message : "Delete failed");
                  });
              }}
            >
              Delete
            </button>
          </div>
        ))}
      </section>
    </div>
  );
}
