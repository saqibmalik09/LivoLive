"use server";
import { supabaseAdmin } from "@/lib/supabase";
import { revalidatePath } from "next/cache";
import { uploadFile } from "@/app/shop/actions";

const CATEGORY_NAME = "Cover Frame";

export async function ensureCoverFrameCategoryId(): Promise<string> {
  const { data: existing } = await supabaseAdmin
    .from("shop_categories")
    .select("id")
    .ilike("name", CATEGORY_NAME)
    .maybeSingle();
  if (existing?.id) return existing.id as string;

  const { data: created, error } = await supabaseAdmin
    .from("shop_categories")
    .insert({ name: CATEGORY_NAME, display_order: 45 })
    .select("id")
    .single();
  if (error || !created?.id) {
    throw new Error(error?.message || "Failed to create Cover Frame category");
  }
  return created.id as string;
}

export async function listCoverFrames() {
  const categoryId = await ensureCoverFrameCategoryId();
  const { data, error } = await supabaseAdmin
    .from("shop_items")
    .select(
      "id, name, description, image_url, svga_url, price_coins, duration_days, is_active, is_for_sale, badge_tag, display_label, created_at",
    )
    .eq("category_id", categoryId)
    .order("created_at", { ascending: false });
  if (error) return { success: false as const, error: error.message, items: [] as any[] };
  return { success: true as const, items: data ?? [], categoryId };
}

export async function getCoverFrame(id: string) {
  const { data, error } = await supabaseAdmin
    .from("shop_items")
    .select(
      "id, name, description, image_url, svga_url, price_coins, duration_days, is_active, is_for_sale, badge_tag, display_label, category_id",
    )
    .eq("id", id)
    .maybeSingle();
  if (error) return { success: false as const, error: error.message };
  return { success: true as const, item: data };
}

export async function upsertCoverFrame(data: {
  id?: string;
  name: string;
  display_label?: string;
  badge_tag?: string;
  description?: string;
  image_url?: string;
  svga_url?: string;
  price_coins: number;
  duration_days: number;
  is_active: boolean;
  is_for_sale: boolean;
}) {
  try {
    const categoryId = await ensureCoverFrameCategoryId();
    const imageUrl = data.image_url?.trim() || "";
    const svgaUrl = data.svga_url?.trim() || "";
    if (!imageUrl && !svgaUrl) {
      return { success: false, error: "Upload an image and/or SVGA" };
    }
    const row = {
      name: data.name.trim(),
      display_label: data.display_label?.trim() || null,
      badge_tag: data.badge_tag?.trim() || null,
      description: data.description?.trim() || "",
      image_url: imageUrl,
      svga_url: svgaUrl,
      price_coins: Math.max(0, Math.floor(data.price_coins || 0)),
      duration_days: Math.max(0, Math.floor(data.duration_days || 0)),
      is_active: data.is_active,
      is_for_sale: data.is_for_sale,
      is_gift: false,
      is_full_screen: false,
      source_type: "shop",
      required_vip_level: 0,
      required_wealth_value: 0,
      category_id: categoryId,
      sound_url: "",
    };
    let res;
    if (data.id) {
      res = await supabaseAdmin.from("shop_items").update(row).eq("id", data.id);
    } else {
      res = await supabaseAdmin.from("shop_items").insert(row);
    }
    if (res.error) throw res.error;
    revalidatePath("/settings/cover-frames");
    revalidatePath("/shop");
    if (data.id) revalidatePath(`/settings/cover-frames/${data.id}`);
    return { success: true };
  } catch (error: unknown) {
    const message = error instanceof Error ? error.message : String(error);
    return { success: false, error: message };
  }
}

export async function deleteCoverFrame(id: string) {
  try {
    const { error } = await supabaseAdmin.from("shop_items").delete().eq("id", id);
    if (error) throw error;
    revalidatePath("/settings/cover-frames");
    revalidatePath("/shop");
    return { success: true };
  } catch (error: unknown) {
    const message = error instanceof Error ? error.message : String(error);
    return { success: false, error: message };
  }
}

export async function uploadCoverFrameMedia(formData: FormData) {
  return uploadFile(formData);
}

export type NewUserCoverFramePromo = {
  enabled: boolean;
  days: number;
  source: "catalog" | "custom";
  shop_item_id: string | null;
  image_url: string;
  svga_url: string;
  badge_tag: string;
  display_label: string;
};

const PROMO_KEY = "new_user_cover_frame_promo";

const DEFAULT_PROMO: NewUserCoverFramePromo = {
  enabled: false,
  days: 7,
  source: "catalog",
  shop_item_id: null,
  image_url: "",
  svga_url: "",
  badge_tag: "NEW",
  display_label: "Welcome",
};

export async function getNewUserCoverFramePromo(): Promise<NewUserCoverFramePromo> {
  const { data } = await supabaseAdmin
    .from("system_settings")
    .select("value")
    .eq("key", PROMO_KEY)
    .maybeSingle();
  if (!data?.value) return { ...DEFAULT_PROMO };
  try {
    const parsed = typeof data.value === "string" ? JSON.parse(data.value) : data.value;
    return {
      ...DEFAULT_PROMO,
      ...parsed,
      enabled: Boolean(parsed?.enabled),
      days: Math.max(1, Number(parsed?.days) || 7),
      source: parsed?.source === "custom" ? "custom" : "catalog",
      shop_item_id: parsed?.shop_item_id || null,
      image_url: parsed?.image_url || "",
      svga_url: parsed?.svga_url || "",
      badge_tag: parsed?.badge_tag || "NEW",
      display_label: parsed?.display_label || "Welcome",
    };
  } catch {
    return { ...DEFAULT_PROMO };
  }
}

export async function saveNewUserCoverFramePromo(input: NewUserCoverFramePromo) {
  try {
    if (input.enabled) {
      if (input.source === "catalog" && !input.shop_item_id) {
        return { success: false, error: "Select a Cover Frame from the catalog" };
      }
      if (
        input.source === "custom" &&
        !input.image_url?.trim() &&
        !input.svga_url?.trim()
      ) {
        return { success: false, error: "Upload a custom image or SVGA" };
      }
    }
    const value = JSON.stringify({
      enabled: Boolean(input.enabled),
      days: Math.max(1, Math.floor(Number(input.days) || 7)),
      source: input.source === "custom" ? "custom" : "catalog",
      shop_item_id: input.source === "catalog" ? input.shop_item_id || null : null,
      image_url: input.source === "custom" ? (input.image_url || "").trim() : "",
      svga_url: input.source === "custom" ? (input.svga_url || "").trim() : "",
      badge_tag: (input.badge_tag || "").trim(),
      display_label: (input.display_label || "").trim() || "Welcome",
    });
    const { error } = await supabaseAdmin.from("system_settings").upsert(
      {
        key: PROMO_KEY,
        value,
        description:
          "Auto cover frame for new signups: enabled, days after signup, catalog or custom media.",
        updated_at: new Date().toISOString(),
      },
      { onConflict: "key" },
    );
    if (error) throw error;
    revalidatePath("/settings/cover-frames");
    return { success: true };
  } catch (error: unknown) {
    const message = error instanceof Error ? error.message : String(error);
    return { success: false, error: message };
  }
}
