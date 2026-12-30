"use server";

import { revalidatePath } from "next/cache";
import { supabaseAdmin } from "@/lib/supabase";
import { uploadPublicBucketToR2 } from "@/lib/r2";
import {
  isSvgaRankingAsset,
  resolveRankingAssetContentType,
} from "@/lib/ranking-asset-media";

export type VipUiAssetRow = {
  level: number;
  page_bg_url: string;
  listing_bg_url: string;
  title_url: string;
  divider_url: string;
  mic_wave_url: string;
};

function cleanUrl(value: string | null | undefined): string {
  return (value ?? "").trim();
}

function withMicWave(row: Record<string, unknown>): VipUiAssetRow {
  return {
    level: Number(row.level) || 0,
    page_bg_url: cleanUrl(row.page_bg_url as string | null),
    listing_bg_url: cleanUrl(row.listing_bg_url as string | null),
    title_url: cleanUrl(row.title_url as string | null),
    divider_url: cleanUrl(row.divider_url as string | null),
    mic_wave_url: cleanUrl(row.mic_wave_url as string | null),
  };
}

function emptyAssetRow(level: number): VipUiAssetRow {
  return {
    level,
    page_bg_url: "",
    listing_bg_url: "",
    title_url: "",
    divider_url: "",
    mic_wave_url: "",
  };
}

async function withPlanLevels(rows: VipUiAssetRow[]): Promise<VipUiAssetRow[]> {
  const byLevel = new Map(rows.map((row) => [row.level, row]));
  const levels = new Set<number>([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
  const { data: plans } = await supabaseAdmin.from("vip_plans").select("level");
  for (const plan of plans ?? []) {
    const level = Number(plan.level);
    if (Number.isInteger(level) && level >= 1 && level <= 20) levels.add(level);
  }
  return [...levels]
    .sort((a, b) => a - b)
    .map((level) => byLevel.get(level) ?? emptyAssetRow(level));
}

export async function listVipUiAssets() {
  const full = await supabaseAdmin
    .from("vip_ui_assets")
    .select(
      "level, page_bg_url, listing_bg_url, title_url, divider_url, mic_wave_url",
    )
    .order("level", { ascending: true });
  if (!full.error) {
    return {
      success: true as const,
      rows: await withPlanLevels(
        ((full.data ?? []) as Record<string, unknown>[]).map(withMicWave),
      ),
    };
  }
  const legacy = await supabaseAdmin
    .from("vip_ui_assets")
    .select("level, page_bg_url, listing_bg_url, title_url, divider_url")
    .order("level", { ascending: true });
  if (legacy.error) {
    return {
      success: false as const,
      error: legacy.error.message,
      rows: [] as VipUiAssetRow[],
    };
  }
  return {
    success: true as const,
    rows: await withPlanLevels(
      ((legacy.data ?? []) as Record<string, unknown>[]).map(withMicWave),
    ),
  };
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
      mic_wave_url: cleanUrl(input.mic_wave_url),
      updated_at: new Date().toISOString(),
    };
    const { error } = await supabaseAdmin.from("vip_ui_assets").upsert(row, {
      onConflict: "level",
    });
    if (error) {
      const missingMicWave = /mic_wave_url/i.test(error.message);
      if (!missingMicWave) throw error;
      if (row.mic_wave_url) {
        throw new Error(
          "Apply migration 20261228220000_vip_mic_wave.sql, then save the mic wave again.",
        );
      }
      const { mic_wave_url, ...legacyRow } = row;
      void mic_wave_url;
      const legacy = await supabaseAdmin.from("vip_ui_assets").upsert(legacyRow, {
        onConflict: "level",
      });
      if (legacy.error) throw legacy.error;
    }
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

export async function uploadVipMicWaveAsset(formData: FormData) {
  try {
    const fileEntry = formData.get("file");
    if (!(fileEntry instanceof Blob) || fileEntry.size === 0) {
      throw new Error("No file selected");
    }
    const originalName =
      fileEntry instanceof File && fileEntry.name ? fileEntry.name : "wave.svga";
    const fileType = fileEntry instanceof File ? fileEntry.type : "";
    const isSvga = isSvgaRankingAsset(originalName, fileType);
    const ext = isSvga
      ? "svga"
      : originalName.split(".").pop()?.toLowerCase() || "png";
    if (!["svga", "svg", "gif", "png", "jpg", "jpeg", "webp"].includes(ext)) {
      throw new Error("Use an SVGA, SVG, GIF, PNG, JPG, or WEBP file");
    }
    const maxBytes = isSvga ? 12 * 1024 * 1024 : 8 * 1024 * 1024;
    if (fileEntry.size > maxBytes) {
      throw new Error(
        isSvga ? "SVGA must be 12 MB or smaller" : "File must be 8 MB or smaller",
      );
    }
    const buffer = Buffer.from(await fileEntry.arrayBuffer());
    const safeName = originalName.replace(/\s+/g, "_").replace(/\.[^.]+$/, "");
    const fileName = `vip-ui/mic-wave/${Date.now()}-${safeName}.${ext}`;
    const contentType = isSvga
      ? "application/octet-stream"
      : resolveRankingAssetContentType(fileEntry, originalName);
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
