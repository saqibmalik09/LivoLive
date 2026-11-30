"use server";
import { randomUUID } from "crypto";
import { supabaseAdmin } from "@/lib/supabase";
import { revalidatePath } from "next/cache";
function safeStorageObjectKey(folder: string, originalName: string, fallbackExt: string) {
  const rawExt = originalName.includes(".")
    ? originalName.split(".").pop()?.toLowerCase()
    : fallbackExt;
  const ext = (rawExt || fallbackExt).replace(/[^a-z0-9]/gi, "") || fallbackExt;
  return `${folder}${Date.now()}-${randomUUID().slice(0, 8)}.${ext}`;
}
export async function upsertRoomDecoration(data: {
  id?: string;
  name: string;
  image_url?: string;
  svga_url?: string;
  is_premium: boolean;
  price: number;
  is_active: boolean;
  sort_order: number;
}) {
  try {
    const imageUrl = data.image_url?.trim() || null;
    const svgaUrl = data.svga_url?.trim() || null;
    if (!imageUrl && !svgaUrl) {
      return {
        success: false,
        error: "Upload an image or an SVGA file",
      };
    }
    const row = {
      name: data.name,
      image_url: imageUrl,
      svga_url: svgaUrl,
      is_premium: data.is_premium,
      price: data.is_premium ? Math.max(0, data.price) : 0,
      is_active: data.is_active,
      sort_order: data.sort_order,
    };
    let res;
    if (data.id) {
      res = await supabaseAdmin.from("room_decorations").update(row).eq("id", data.id);
    } else {
      res = await supabaseAdmin.from("room_decorations").insert(row);
    }
    if (res.error) {
      const pgError = res.error as {
        message?: string;
        details?: string;
        hint?: string;
      };
      return {
        success: false,
        error: pgError.message || pgError.details || "Database save failed",
      };
    }
    revalidatePath("/settings/room-decorations");
    if (data.id) revalidatePath(`/settings/room-decorations/${data.id}`);
    return { success: true };
  } catch (error: unknown) {
    const message = error instanceof Error ? error.message : String(error);
    return { success: false, error: message };
  }
}
export async function deleteRoomDecoration(id: string) {
  try {
    const { error } = await supabaseAdmin.from("room_decorations").delete().eq("id", id);
    if (error) throw error;
    revalidatePath("/settings/room-decorations");
    return { success: true };
  } catch (error: unknown) {
    const message = error instanceof Error ? error.message : String(error);
    return { success: false, error: message };
  }
}
export async function uploadRoomDecorationImage(formData: FormData) {
  return uploadRoomDecorationAsset(formData, "image");
}
export async function uploadRoomDecorationSvga(formData: FormData) {
  return uploadRoomDecorationAsset(formData, "svga");
}
async function uploadRoomDecorationAsset(formData: FormData, kind: "image" | "svga") {
  try {
    const file = formData.get("file") as File;
    if (!file) throw new Error("No file provided");
    const isSvga = kind === "svga" || file.name.toLowerCase().endsWith(".svga");
    const folder = isSvga ? "catalog/svga/" : "catalog/";
    const fileName = safeStorageObjectKey(folder, file.name, isSvga ? "svga" : "jpg");
    const buffer = Buffer.from(await file.arrayBuffer());
    const contentType = isSvga
      ? "application/octet-stream"
      : file.type || "application/octet-stream";
    const { error } = await supabaseAdmin.storage
      .from("room_backgrounds")
      .upload(fileName, buffer, {
        contentType,
        upsert: true,
      });
    if (error) throw error;
    const {
      data: { publicUrl },
    } = supabaseAdmin.storage.from("room_backgrounds").getPublicUrl(fileName);
    return { success: true, url: publicUrl };
  } catch (error: unknown) {
    const message = error instanceof Error ? error.message : String(error);
    return { success: false, error: message };
  }
}
export async function updateCustomBackgroundPrice(coins: number) {
  try {
    const value = String(Math.max(0, Math.floor(coins)));
    const { error } = await supabaseAdmin.from("system_settings").upsert(
      {
        key: "room_custom_background_price",
        value,
        description:
          "Coins charged when a host uploads and applies their own room background (photo or SVGA) in the app",
        updated_at: new Date().toISOString(),
      },
      { onConflict: "key" },
    );
    if (error) throw error;
    revalidatePath("/settings/room-decorations");
    return { success: true };
  } catch (error: unknown) {
    const message = error instanceof Error ? error.message : String(error);
    return { success: false, error: message };
  }
}

const DEFAULT_ROOM_BG_KEY = "default_room_background_url";
const DEFAULT_ROOM_BG_DESCRIPTION =
  "Default live-room background (PNG/SVG/WebP/JPG/SVGA). Applied when the host has not set a custom background_url. Editable in Admin → Room Decorations.";

const DEFAULT_ROOM_BG_EXTS = new Set([
  "png",
  "svg",
  "jpg",
  "jpeg",
  "webp",
  "svga",
]);

function resolveDefaultRoomBgContentType(file: Blob, fileName: string): string {
  const ext = fileName.split(".").pop()?.toLowerCase() || "";
  if (ext === "svg") return "image/svg+xml";
  if (ext === "svga") return "application/octet-stream";
  if (file.type && (file.type.startsWith("image/") || file.type === "image/svg+xml")) {
    return file.type;
  }
  switch (ext) {
    case "png":
      return "image/png";
    case "jpg":
    case "jpeg":
      return "image/jpeg";
    case "webp":
      return "image/webp";
    default:
      return "application/octet-stream";
  }
}

async function upsertDefaultRoomBackgroundUrl(value: string) {
  const { error } = await supabaseAdmin.from("system_settings").upsert(
    {
      key: DEFAULT_ROOM_BG_KEY,
      value,
      description: DEFAULT_ROOM_BG_DESCRIPTION,
      updated_at: new Date().toISOString(),
    },
    { onConflict: "key" },
  );
  if (error) throw error;
  revalidatePath("/settings/room-decorations");
}

export async function updateDefaultRoomBackground(url: string) {
  try {
    const trimmed = url.trim();
    await upsertDefaultRoomBackgroundUrl(trimmed);
    return { success: true };
  } catch (error: unknown) {
    const message = error instanceof Error ? error.message : String(error);
    return { success: false, error: message };
  }
}

export async function clearDefaultRoomBackground() {
  try {
    await upsertDefaultRoomBackgroundUrl("");
    return { success: true };
  } catch (error: unknown) {
    const message = error instanceof Error ? error.message : String(error);
    return { success: false, error: message };
  }
}

export async function uploadDefaultRoomBackground(formData: FormData) {
  try {
    const fileEntry = formData.get("file");
    if (!(fileEntry instanceof Blob) || fileEntry.size === 0) {
      throw new Error("No file selected or file is empty");
    }
    const originalName =
      fileEntry instanceof File && fileEntry.name ? fileEntry.name : "default-bg.png";
    const ext = (
      originalName.includes(".")
        ? originalName.split(".").pop()?.toLowerCase() || "png"
        : "png"
    ).replace(/[^a-z0-9]/gi, "");
    if (!DEFAULT_ROOM_BG_EXTS.has(ext)) {
      throw new Error("Use PNG, SVG, WebP, JPG, or SVGA");
    }
    const fileName = safeStorageObjectKey("defaults/", originalName, ext);
    const buffer = Buffer.from(await fileEntry.arrayBuffer());
    const contentType = resolveDefaultRoomBgContentType(fileEntry, originalName);
    let uploadError = (
      await supabaseAdmin.storage.from("room_backgrounds").upload(fileName, buffer, {
        contentType,
        upsert: true,
      })
    ).error;
    if (uploadError && contentType !== "application/octet-stream") {
      uploadError = (
        await supabaseAdmin.storage.from("room_backgrounds").upload(fileName, buffer, {
          contentType: "application/octet-stream",
          upsert: true,
        })
      ).error;
    }
    if (uploadError) throw uploadError;
    const {
      data: { publicUrl },
    } = supabaseAdmin.storage.from("room_backgrounds").getPublicUrl(fileName);
    await upsertDefaultRoomBackgroundUrl(publicUrl);
    return { success: true, url: publicUrl };
  } catch (error: unknown) {
    const message = error instanceof Error ? error.message : String(error);
    return { success: false, error: message };
  }
}
