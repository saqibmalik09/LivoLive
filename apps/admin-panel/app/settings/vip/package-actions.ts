"use server";

import { revalidatePath } from "next/cache";
import { supabaseAdmin } from "@/lib/supabase";
import { uploadFile } from "@/app/shop/actions";
import {
  saveVipUiAsset,
  uploadVipMicWaveAsset,
  uploadVipUiAsset,
} from "@/app/settings/vip/ui-actions";
import {
  emptyVipPackageAssets,
  type VipPackageAssets,
  type VipPackageUploadKind,
} from "@/app/settings/vip/package-types";

type ShopSlot = {
  key: keyof VipPackageAssets;
  animKey?: keyof VipPackageAssets;
  categoryName: string;
  categoryMatch: string;
  loadMatch?: string;
  exactCategory?: string;
  sourceType: string;
  itemName: (level: number) => string;
};

const SHOP_SLOTS: ShopSlot[] = [
  {
    key: "frame_image_url",
    animKey: "frame_svga_url",
    categoryName: "Frame",
    categoryMatch: "frame",
    sourceType: "vip",
    itemName: (level) => `VIP ${level} Frame`,
  },
  {
    key: "bubble_image_url",
    animKey: "bubble_svga_url",
    categoryName: "Chat Bubble",
    categoryMatch: "bubble",
    sourceType: "vip",
    itemName: (level) => `VIP ${level} Bubble`,
  },
  {
    key: "entrance_image_url",
    animKey: "entrance_svga_url",
    categoryName: "Entrance Show",
    categoryMatch: "entrance show",
    exactCategory: "entrance show",
    sourceType: "vip",
    itemName: (level) => `VIP ${level} Entrance`,
  },
  {
    key: "title_image_url",
    categoryName: "VIP Titles",
    categoryMatch: "vip titles",
    loadMatch: "vip title",
    sourceType: "vip",
    itemName: (level) => `VIP ${level} Title`,
  },
  {
    key: "card_image_url",
    animKey: "card_svga_url",
    categoryName: "Profile Card Background",
    categoryMatch: "profile card background",
    loadMatch: "profile card",
    sourceType: "vip",
    itemName: (level) => `VIP ${level} Profile Card`,
  },
  {
    key: "medal_image_url",
    categoryName: "Medal",
    categoryMatch: "medal",
    sourceType: "medal",
    itemName: (level) => `VIP ${level} Medal`,
  },
];

type ShopItemRow = {
  id: string;
  name?: string | null;
  image_url?: string | null;
  svga_url?: string | null;
  required_vip_level?: number | null;
  source_type?: string | null;
  shop_categories?: { name?: string } | { name?: string }[] | null;
};

function cleanUrl(value: unknown): string {
  return String(value ?? "").trim();
}

function categoryNameOf(row: ShopItemRow) {
  const raw = row.shop_categories;
  if (Array.isArray(raw)) return String(raw[0]?.name ?? "").toLowerCase();
  return String(raw?.name ?? "").toLowerCase();
}

function slotMatchesCategory(slot: ShopSlot, categoryName: string, forLoad = false) {
  if (forLoad && slot.loadMatch) return categoryName.includes(slot.loadMatch);
  if (slot.exactCategory) return categoryName === slot.exactCategory;
  return categoryName.includes(slot.categoryMatch);
}

async function ensureShopCategory(slot: ShopSlot): Promise<string> {
  const { data: rows } = await supabaseAdmin
    .from("shop_categories")
    .select("id, name")
    .limit(200);
  const list = rows ?? [];
  const exact = list.find(
    (row) => String(row.name).toLowerCase() === slot.categoryName.toLowerCase(),
  );
  if (exact?.id) return String(exact.id);
  const partial = list.find((row) =>
    String(row.name).toLowerCase().includes(slot.categoryMatch) &&
    (!slot.exactCategory ||
      String(row.name).toLowerCase() === slot.exactCategory),
  );
  if (partial?.id) return String(partial.id);
  const { data: created, error } = await supabaseAdmin
    .from("shop_categories")
    .insert({ name: slot.categoryName })
    .select("id")
    .single();
  if (error) throw error;
  return String(created.id);
}

function itemLevel(row: { required_vip_level?: number | null; name?: string | null }) {
  const required = Number(row.required_vip_level) || 0;
  if (required > 0) return required;
  const match = String(row.name ?? "").match(/VIP\s*(\d+)/i);
  return match ? Number(match[1]) : 0;
}

async function listVipShopItems(level: number): Promise<ShopItemRow[]> {
  const { data, error } = await supabaseAdmin
    .from("shop_items")
    .select(
      "id, name, image_url, svga_url, required_vip_level, source_type, shop_categories(name)",
    )
    .or(
      `required_vip_level.eq.${level},name.ilike.VIP%,source_type.eq.vip,source_type.eq.medal`,
    );
  if (error) throw error;
  return ((data ?? []) as ShopItemRow[]).filter((row) => itemLevel(row) === level);
}

export async function loadVipPackageAssets(level: number, badgeUrl = "") {
  const assets = emptyVipPackageAssets();
  assets.badge_url = cleanUrl(badgeUrl);

  const [items, ui] = await Promise.all([
    listVipShopItems(level),
    supabaseAdmin
      .from("vip_ui_assets")
      .select("listing_bg_url, title_url, divider_url, mic_wave_url")
      .eq("level", level)
      .maybeSingle(),
  ]);

  for (const slot of SHOP_SLOTS) {
    const match = items.find((row) =>
      slotMatchesCategory(slot, categoryNameOf(row), true),
    );
    if (!match) continue;
    assets[slot.key] = cleanUrl(match.image_url);
    if (slot.animKey) assets[slot.animKey] = cleanUrl(match.svga_url);
  }

  if (ui.data) {
    assets.listing_bg_url = cleanUrl(ui.data.listing_bg_url);
    assets.title_url = cleanUrl(ui.data.title_url);
    assets.divider_url = cleanUrl(ui.data.divider_url);
    assets.mic_wave_url = cleanUrl(ui.data.mic_wave_url);
  }
  return assets;
}

async function upsertVipShopItem(
  level: number,
  slot: ShopSlot,
  imageUrl: string,
  svgaUrl: string,
) {
  const existing = (await listVipShopItems(level)).find((row) =>
    slotMatchesCategory(slot, categoryNameOf(row), true),
  );

  if (!imageUrl && !svgaUrl) {
    if (existing?.id) {
      const { error } = await supabaseAdmin
        .from("shop_items")
        .update({ image_url: "", svga_url: "", is_active: false })
        .eq("id", existing.id);
      if (error) throw error;
    }
    return;
  }

  const categoryId = await ensureShopCategory(slot);
  const existingName = String(existing?.name ?? "").trim();
  const keepName =
    existingName.length > 0 &&
    itemLevel(existing ?? {}) === level &&
    /^vip/i.test(existingName);
  const media = {
    name: keepName ? existingName : slot.itemName(level),
    category_id: categoryId,
    image_url: imageUrl,
    svga_url: svgaUrl,
    is_active: true,
    is_for_sale: false,
    is_gift: false,
    source_type: slot.sourceType,
    required_vip_level: level,
    required_wealth_value: 0,
  };
  if (existing?.id) {
    const { error } = await supabaseAdmin
      .from("shop_items")
      .update(media)
      .eq("id", existing.id);
    if (error) throw error;
    return;
  }
  const { error } = await supabaseAdmin.from("shop_items").insert({
    ...media,
    price_coins: 0,
    duration_days: 30,
  });
  if (error) throw error;
}

export async function saveVipPackageAssets(level: number, input: VipPackageAssets) {
  try {
    if (!Number.isInteger(level) || level < 1 || level > 20) {
      throw new Error("VIP level must be between 1 and 20");
    }
    const assets = emptyVipPackageAssets();
    (Object.keys(assets) as (keyof VipPackageAssets)[]).forEach((key) => {
      assets[key] = cleanUrl(input[key]);
    });

    const { error: badgeErr } = await supabaseAdmin
      .from("vip_plans")
      .update({ image_url: assets.badge_url || null })
      .eq("level", level);
    if (badgeErr) throw badgeErr;

    for (const slot of SHOP_SLOTS) {
      await upsertVipShopItem(
        level,
        slot,
        assets[slot.key],
        slot.animKey ? assets[slot.animKey] : "",
      );
    }

    const { data: existingUi } = await supabaseAdmin
      .from("vip_ui_assets")
      .select("page_bg_url")
      .eq("level", level)
      .maybeSingle();
    const ui = await saveVipUiAsset({
      level,
      page_bg_url: cleanUrl(existingUi?.page_bg_url),
      listing_bg_url: assets.listing_bg_url,
      title_url: assets.title_url,
      divider_url: assets.divider_url,
      mic_wave_url: assets.mic_wave_url,
    });
    if (!ui.success) throw new Error(ui.error || "Could not save VIP art");

    revalidatePath("/settings/vip");
    revalidatePath("/shop");
    return { success: true as const, assets };
  } catch (error: unknown) {
    const message = error instanceof Error ? error.message : String(error);
    return { success: false as const, error: message };
  }
}

export async function uploadVipPackageFile(
  formData: FormData,
  kind: VipPackageUploadKind = "shop",
) {
  if (kind === "ui") return uploadVipUiAsset(formData);
  if (kind === "mic_wave") return uploadVipMicWaveAsset(formData);
  return uploadFile(formData);
}
