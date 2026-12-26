"use server";

import { revalidatePath } from "next/cache";
import { supabaseAdmin } from "@/lib/supabase";
import { uploadFile } from "@/app/shop/actions";
import type { LiveMusicTrack } from "@/app/settings/live-music/types";

const AUDIO_EXT = new Set(["mp3", "m4a", "aac", "ogg", "wav"]);
const MAX_BYTES = 20 * 1024 * 1024;

export async function listLiveMusicTracks() {
  const { data, error } = await supabaseAdmin
    .from("live_music_tracks")
    .select("id, title, file_url, mime, duration_ms, status, sort_order")
    .order("sort_order", { ascending: true })
    .order("created_at", { ascending: false })
    .limit(200);
  if (error) {
    return { success: false as const, error: error.message, tracks: [] as LiveMusicTrack[] };
  }
  return { success: true as const, tracks: (data ?? []) as LiveMusicTrack[] };
}

export async function uploadLiveMusicFile(formData: FormData) {
  const file = formData.get("file");
  if (!(file instanceof File) || file.size === 0) {
    return { success: false as const, error: "Choose an audio file" };
  }
  if (file.size > MAX_BYTES) {
    return { success: false as const, error: "Audio must be 20 MB or smaller" };
  }
  const ext = file.name.includes(".") ? file.name.split(".").pop()!.toLowerCase() : "";
  if (!AUDIO_EXT.has(ext)) {
    return { success: false as const, error: "Use an MP3, AAC, M4A, OGG, or WAV file" };
  }
  const uploaded = await uploadFile(formData);
  if (!uploaded.success || !uploaded.url) {
    return { success: false as const, error: uploaded.error || "Upload failed" };
  }
  return {
    success: true as const,
    url: uploaded.url,
    mime: file.type || `audio/${ext}`,
    title: file.name.replace(/\.[^.]+$/, ""),
  };
}

export async function saveLiveMusicTrack(input: {
  id?: string;
  title: string;
  file_url: string;
  mime: string;
  status: number;
  sort_order: number;
}) {
  const title = input.title.trim();
  const fileUrl = input.file_url.trim();
  const mime = input.mime.trim();
  if (!title) throw new Error("Title is required");
  if (title.length > 120) throw new Error("Title must be 120 characters or fewer");
  if (!fileUrl) throw new Error("Upload an audio file first");
  if (!fileUrl.startsWith("https://")) throw new Error("Song file must be an HTTPS link");
  if (mime && !mime.startsWith("audio/") && mime !== "application/octet-stream") {
    throw new Error("Use an MP3, AAC, M4A, OGG, or WAV file");
  }
  const row = {
    title,
    file_url: fileUrl,
    mime,
    status: input.status === 0 ? 0 : 1,
    sort_order: Number.isFinite(input.sort_order) ? Math.floor(input.sort_order) : 0,
    updated_at: new Date().toISOString(),
  };
  const query = input.id
    ? supabaseAdmin.from("live_music_tracks").update(row).eq("id", input.id)
    : supabaseAdmin.from("live_music_tracks").insert(row);
  const { error } = await query;
  if (error) throw new Error(error.message);
  revalidatePath("/settings/live-music");
}

export async function deleteLiveMusicTrack(id: string) {
  const { error } = await supabaseAdmin.from("live_music_tracks").delete().eq("id", id);
  if (error) throw new Error(error.message);
  revalidatePath("/settings/live-music");
}
