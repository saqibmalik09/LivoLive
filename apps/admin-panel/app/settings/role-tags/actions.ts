"use server";

import { revalidatePath } from "next/cache";
import { supabaseAdmin } from "@/lib/supabase";
import { uploadPublicBucketToR2 } from "@/lib/r2";
import {
  isSvgaRankingAsset,
  resolveRankingAssetContentType,
  resolveRankingAssetExtension,
} from "@/lib/ranking-asset-media";

export type RoleTagAssetRow = {
  role_key: string;
  title: string;
  image_url: string;
  svga_url: string;
  sort_order: number;
};

const ROLE_KEY = /^[a-z0-9_]{1,40}$/;

function cleanUrl(value: string | null | undefined): string {
  return (value ?? "").trim();
}

export async function listRoleTagAssets() {
  const { data, error } = await supabaseAdmin
    .from("role_tag_assets")
    .select("role_key, title, image_url, svga_url, sort_order")
    .order("sort_order", { ascending: true })
    .order("role_key", { ascending: true });
  if (error) {
    return { success: false as const, error: error.message, roles: [] as RoleTagAssetRow[] };
  }
  return { success: true as const, roles: (data ?? []) as RoleTagAssetRow[] };
}

export async function saveRoleTagAsset(input: {
  role_key: string;
  title: string;
  image_url: string;
  svga_url: string;
  sort_order?: number;
}) {
  try {
    const roleKey = input.role_key.trim().toLowerCase();
    const title = input.title.trim();
    if (!ROLE_KEY.test(roleKey)) {
      throw new Error("Role key must be lowercase letters, numbers, or underscore");
    }
    if (!title) throw new Error("Title is required");
    const row = {
      role_key: roleKey,
      title,
      image_url: cleanUrl(input.image_url),
      svga_url: cleanUrl(input.svga_url),
      sort_order: Number.isFinite(input.sort_order) ? Number(input.sort_order) : 0,
      updated_at: new Date().toISOString(),
    };
    const { error } = await supabaseAdmin.from("role_tag_assets").upsert(row, {
      onConflict: "role_key",
    });
    if (error) throw error;
    revalidatePath("/settings/role-tags");
    return { success: true as const };
  } catch (error: unknown) {
    const message = error instanceof Error ? error.message : String(error);
    return { success: false as const, error: message };
  }
}

export async function uploadRoleTagAsset(formData: FormData) {
  try {
    const fileEntry = formData.get("file");
    const kind = (formData.get("kind") as string) || "image";
    if (!(fileEntry instanceof Blob) || fileEntry.size === 0) {
      throw new Error("No file selected");
    }
    if (fileEntry.size > 8 * 1024 * 1024) {
      throw new Error("File must be 8 MB or smaller");
    }
    const originalName =
      fileEntry instanceof File && fileEntry.name ? fileEntry.name : `${kind}.png`;
    const fileType = fileEntry instanceof File ? fileEntry.type : "";
    const isSvga = kind === "svga" || isSvgaRankingAsset(originalName, fileType);
    if (kind === "svga" && !isSvga) {
      throw new Error("SVGA upload needs a .svga file");
    }
    if (kind !== "svga" && isSvga) {
      throw new Error("Put SVGA in the SVGA slot");
    }
    const ext = isSvga ? "svga" : resolveRankingAssetExtension(originalName, fileType);
    const contentType = resolveRankingAssetContentType(fileEntry, originalName);
    const buffer = Buffer.from(await fileEntry.arrayBuffer());
    const safeName = originalName.replace(/\s+/g, "_").replace(/\.[^.]+$/, "");
    const fileName = `role-tags/${Date.now()}-${safeName}.${ext}`;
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
