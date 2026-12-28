"use server";

import { revalidatePath } from "next/cache";
import { supabaseAdmin } from "@/lib/supabase";
import { uploadPublicBucketToR2 } from "@/lib/r2";

export type VipUiAssetRow = {
  level: number;
  page_bg_url: string;
  listing_bg_url: string;
  title_url: string;
  divider_url: string;
};

function cleanUrl(value: string | null | undefined): string {
  return (value ?? "").trim();
}

export async function listVipUiAssets() {
  const { data, error } = await supabaseAdmin
    .from("vip_ui_assets")
    .select("level, page_bg_url, listing_bg_url, title_url, divider_url")
    .order("level", { ascending: true });
  if (error) {
    return {
      success: false as const,
      error: error.message,
      rows: [] as VipUiAssetRow[],
    };
  }
  return { success: true as const, rows: (data ?? []) as VipUiAssetRow[] };
}

export async function saveVipUiAsset(input: VipUiAssetRow) {
  try {
    const level = Number(input.level);
    if (!Number.isInteger(level) || level < 0 || level > 20) {
      throw new Error("VIP level must be between 0 and 20");
    }
    const row = {
      level,
      page_bg_url: cleanUrl(input.page_bg_url),
      listing_bg_url: cleanUrl(input.listing_bg_url),
      title_url: cleanUrl(input.title_url),
      divider_url: cleanUrl(input.divider_url),
      updated_at: new Date().toISOString(),
    };
    const { error } = await supabaseAdmin.from("vip_ui_assets").upsert(row, {
      onConflict: "level",
    });
    if (error) throw error;
    revalidatePath("/settings/vip");
    return { success: true as const };
  } catch (error: unknown) {
    const message = error instanceof Error ? error.message : String(error);
    return { success: false as const, error: message };
  }
}

export async function uploadVipUiAsset(formData: FormData) {
  try {
    const fileEntry = formData.get("file");
    if (!(fileEntry instanceof Blob) || fileEntry.size === 0) {
      throw new Error("No file selected");
    }
    if (fileEntry.size > 8 * 1024 * 1024) {
      throw new Error("File must be 8 MB or smaller");
    }
    const originalName =
      fileEntry instanceof File && fileEntry.name ? fileEntry.name : "vip.png";
    const ext = originalName.split(".").pop()?.toLowerCase() || "png";
    if (!["png", "jpg", "jpeg", "webp", "gif"].includes(ext)) {
      throw new Error("Use a PNG, JPG, WEBP, or GIF image");
    }
    const buffer = Buffer.from(await fileEntry.arrayBuffer());
    const safeName = originalName.replace(/\s+/g, "_").replace(/\.[^.]+$/, "");
    const fileName = `vip-ui/${Date.now()}-${safeName}.${ext}`;
    const contentType =
      fileEntry instanceof File && fileEntry.type
        ? fileEntry.type
        : `image/${ext === "jpg" ? "jpeg" : ext}`;
    const { publicUrl } = await uploadPublicBucketToR2({
      bucket: "app_assets",
      objectPath: fileName,
      body: buffer,
      contentType,
    });
    return { success: true as const, url: publicUrl };
  } catch (error: unknown) {
    const message = error instanceof Error ? error.message : String(error);
    return { success: false as const, error: message };
  }
}
