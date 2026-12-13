"use server";
import { supabaseAdmin } from "@/lib/supabase";
import { uploadPublicBucketToR2 } from "@/lib/r2";
import { publicMediaUrl } from "@/lib/media-url";
import { revalidatePath } from "next/cache";
export type GiftBonusConfigInput = {
  receiver_percent: number;
  gifts_for_bonus_min: number;
  gifts_for_bonus_max: number;
  bonus_multiplier_min: number;
  bonus_multiplier_max: number;
  bonus_chance_percent: number;
  bonus_trigger_mode: "same_receiver" | "random" | "both";
};
async function upsertGiftBonusConfig(
  table: "lucky_gift_config" | "lucky_pro_gift_config",
  data: GiftBonusConfigInput,
) {
  const { error } = await supabaseAdmin.from(table).upsert({
    id: 1,
    ...data,
    updated_at: new Date().toISOString(),
  });
  if (error) throw error;
}
export async function updateLuckyGiftConfig(data: GiftBonusConfigInput) {
  try {
    await upsertGiftBonusConfig("lucky_gift_config", data);
    revalidatePath("/settings/lucky-gifts");
    return { success: true };
  } catch (error: any) {
    console.error("Error updating lucky gift config:", error);
    return { success: false, error: error.message };
  }
}
export async function updateLuckyProGiftConfig(data: GiftBonusConfigInput) {
  try {
    await upsertGiftBonusConfig("lucky_pro_gift_config", data);
    revalidatePath("/settings/lucky-gifts");
    return { success: true };
  } catch (error: any) {
    console.error("Error updating lucky pro gift config:", error);
    return { success: false, error: error.message };
  }
}
export async function setLuckyRoomFanbiSvgaEnabled(enabled: boolean) {
  try {
    const { error } = await supabaseAdmin.from("system_settings").upsert(
      {
        key: "lucky_room_fanbi_svga_enabled",
        value: enabled ? "true" : "false",
        description:
          "Room fanbi SVGA (beaver) after Lucky/Lucky Pro bonus. Independent of multiplier SVGA.",
        updated_at: new Date().toISOString(),
      },
      { onConflict: "key" },
    );
    if (error) throw error;
    revalidatePath("/settings/lucky-gifts");
    revalidatePath("/settings/general");
    return { success: true as const };
  } catch (error: any) {
    return { success: false as const, error: error.message };
  }
}
export async function setLuckyRoomMultiplierSvgaEnabled(enabled: boolean) {
  try {
    const { error } = await supabaseAdmin.from("system_settings").upsert(
      {
        key: "lucky_room_multiplier_svga_enabled",
        value: enabled ? "true" : "false",
        description:
          "Master switch for all room multiplier (xN) SVGAs after Lucky/Lucky Pro bonus. Individual rows still need is_enabled=true.",
        updated_at: new Date().toISOString(),
      },
      { onConflict: "key" },
    );
    if (error) throw error;
    revalidatePath("/settings/lucky-gifts");
    revalidatePath("/settings/general");
    return { success: true as const };
  } catch (error: any) {
    return { success: false as const, error: error.message };
  }
}
const LUCKY_COMBO_STRIP_KEYS = {
  lucky: "lucky_combo_strip_url",
  lucky_pro: "lucky_pro_combo_strip_url",
  lucky_tap: "lucky_combo_tap_strip_url",
  lucky_pro_tap: "lucky_pro_combo_tap_strip_url",
} as const;

const LUCKY_COMBO_STRIP_DESCRIPTIONS: Record<keyof typeof LUCKY_COMBO_STRIP_KEYS, string> = {
  lucky:
    "Lucky bonus-win center strip (PNG/SVGA). Shows +amount when the bonus is paid. Empty = bundled bar.",
  lucky_pro:
    "Lucky Pro bonus-win center strip. Empty falls back to lucky_combo_strip_url.",
  lucky_tap:
    "Lucky tap combo strip (no win). Center bar with x1/x2 while tapping. Empty = hidden (combo stays on the send button).",
  lucky_pro_tap:
    "Lucky Pro tap combo strip (no win). Empty falls back to lucky_combo_tap_strip_url.",
};

export async function setLuckyComboStripUrl(
  variant: keyof typeof LUCKY_COMBO_STRIP_KEYS,
  url: string,
) {
  try {
    const key = LUCKY_COMBO_STRIP_KEYS[variant];
    const trimmed = publicMediaUrl(url.trim());
    const { error } = await supabaseAdmin.from("system_settings").upsert(
      {
        key,
        value: trimmed,
        description: LUCKY_COMBO_STRIP_DESCRIPTIONS[variant],
        updated_at: new Date().toISOString(),
      },
      { onConflict: "key" },
    );
    if (error) throw error;
    revalidatePath("/settings/lucky-gifts");
    return { success: true as const };
  } catch (error: any) {
    return { success: false as const, error: error.message };
  }
}

/** Shop and gifts already live on Cloudflare R2. MinIO on this host is full
 *  (XMinioStorageFull) even when `df` still shows some free space, because
 *  MinIO stops writes near its fill watermark. */
async function uploadLuckyPublicAsset(
  fileName: string,
  buffer: Buffer,
  contentType: string,
  ext: string,
) {
  try {
    const { publicUrl } = await uploadPublicBucketToR2({
      bucket: "app_assets",
      objectPath: fileName,
      body: buffer,
      contentType,
    });
    return publicMediaUrl(publicUrl);
  } catch (r2Err: any) {
    const bucket = supabaseAdmin.storage.from("app_assets");
    let uploadError = (await bucket.upload(fileName, buffer, { contentType, upsert: true }))
      .error;
    if (uploadError && ext === "svga") {
      uploadError = (await bucket.upload(fileName, buffer, { upsert: true })).error;
    }
    if (uploadError) {
      throw new Error(
        `${uploadError.message} (R2: ${r2Err?.message || r2Err})`,
      );
    }
    return bucket.getPublicUrl(fileName).data.publicUrl;
  }
}

export async function uploadLuckyComboStripMedia(formData: FormData) {
  try {
    const fileEntry = formData.get("file");
    if (!(fileEntry instanceof Blob) || fileEntry.size === 0) {
      throw new Error("No file selected");
    }
    const originalName =
      fileEntry instanceof File && fileEntry.name ? fileEntry.name : "strip.png";
    const fileType = fileEntry instanceof File ? fileEntry.type : "";
    const ext = resolveLuckyCountMediaExtension(originalName, fileType);
    const contentType = resolveLuckyCountMediaContentType(fileEntry, originalName);
    const buffer = Buffer.from(await fileEntry.arrayBuffer());
    const safeBase = originalName
      .replace(/\s+/g, "_")
      .replace(/\.[^.]+$/, "")
      .replace(/[^a-zA-Z0-9_-]/g, "")
      .slice(0, 48);
    const fileName = `lucky-combo-strip/${Date.now()}-${safeBase || "strip"}.${ext}`;
    const publicUrl = await uploadLuckyPublicAsset(fileName, buffer, contentType, ext);
    return { success: true as const, url: publicUrl };
  } catch (error: any) {
    return { success: false as const, error: error.message, url: "" };
  }
}

export async function setLuckyRoomWinSvgaEnabled(enabled: boolean) {
  const a = await setLuckyRoomFanbiSvgaEnabled(enabled);
  if (!a.success) return a;
  return setLuckyRoomMultiplierSvgaEnabled(enabled);
}
export async function setLuckyBonusMultiplierSvgaEnabled(id: string, isEnabled: boolean) {
  try {
    const { error } = await supabaseAdmin
      .from("lucky_bonus_multiplier_svgas")
      .update({ is_enabled: isEnabled, updated_at: new Date().toISOString() })
      .eq("id", id);
    if (error) throw error;
    revalidatePath("/settings/lucky-gifts");
    return { success: true as const };
  } catch (error: any) {
    return { success: false as const, error: error.message };
  }
}
export async function updateLuckyBonusMultiplierSvga(data: {
  id: string;
  multiplier: number;
  label: string;
  applies_to: "lucky" | "lucky_pro" | "both";
  svga_url: string;
}) {
  try {
    const { error } = await supabaseAdmin
      .from("lucky_bonus_multiplier_svgas")
      .update({
        multiplier: data.multiplier,
        label: data.label,
        applies_to: data.applies_to,
        svga_url: data.svga_url,
        updated_at: new Date().toISOString(),
      })
      .eq("id", data.id);
    if (error) throw error;
    revalidatePath("/settings/lucky-gifts");
    return { success: true as const };
  } catch (error: any) {
    return { success: false as const, error: error.message };
  }
}
export async function deleteLuckyBonusMultiplierSvga(id: string) {
  try {
    const { error } = await supabaseAdmin
      .from("lucky_bonus_multiplier_svgas")
      .delete()
      .eq("id", id);
    if (error) throw error;
    revalidatePath("/settings/lucky-gifts");
    return { success: true as const };
  } catch (error: any) {
    return { success: false as const, error: error.message };
  }
}

type LuckyGiftCountApplies = "lucky" | "lucky_pro" | "both";

export async function createLuckyGiftCountSvga(data: {
  gift_count: number;
  label: string;
  applies_to: LuckyGiftCountApplies;
  media_url: string;
}) {
  try {
    const count = Math.floor(Number(data.gift_count));
    if (!Number.isFinite(count) || count < 1) {
      throw new Error("Gift count must be 1 or more");
    }
    const mediaUrl = data.media_url?.trim() ?? "";
    if (!mediaUrl) throw new Error("Media URL is required");
    const { data: row, error } = await supabaseAdmin
      .from("lucky_gift_count_svgas")
      .insert({
        gift_count: count,
        label: data.label?.trim() ?? "",
        applies_to: data.applies_to || "both",
        media_url: mediaUrl,
        is_enabled: true,
        sort_order: count,
        updated_at: new Date().toISOString(),
      })
      .select("id, gift_count, label, media_url, is_enabled, applies_to")
      .single();
    if (error) throw error;
    revalidatePath("/settings/lucky-gifts");
    return { success: true as const, row };
  } catch (error: any) {
    return { success: false as const, error: error.message, row: null };
  }
}

export async function setLuckyGiftCountSvgaEnabled(id: string, isEnabled: boolean) {
  try {
    const { error } = await supabaseAdmin
      .from("lucky_gift_count_svgas")
      .update({ is_enabled: isEnabled, updated_at: new Date().toISOString() })
      .eq("id", id);
    if (error) throw error;
    revalidatePath("/settings/lucky-gifts");
    return { success: true as const };
  } catch (error: any) {
    return { success: false as const, error: error.message };
  }
}

export async function updateLuckyGiftCountSvga(data: {
  id: string;
  gift_count: number;
  label: string;
  applies_to: LuckyGiftCountApplies;
  media_url: string;
}) {
  try {
    const count = Math.floor(Number(data.gift_count));
    if (!Number.isFinite(count) || count < 1) {
      throw new Error("Gift count must be 1 or more");
    }
    const { error } = await supabaseAdmin
      .from("lucky_gift_count_svgas")
      .update({
        gift_count: count,
        label: data.label?.trim() ?? "",
        applies_to: data.applies_to || "both",
        media_url: data.media_url?.trim() ?? "",
        sort_order: count,
        updated_at: new Date().toISOString(),
      })
      .eq("id", data.id);
    if (error) throw error;
    revalidatePath("/settings/lucky-gifts");
    return { success: true as const };
  } catch (error: any) {
    return { success: false as const, error: error.message };
  }
}

export async function deleteLuckyGiftCountSvga(id: string) {
  try {
    const { error } = await supabaseAdmin.from("lucky_gift_count_svgas").delete().eq("id", id);
    if (error) throw error;
    revalidatePath("/settings/lucky-gifts");
    return { success: true as const };
  } catch (error: any) {
    return { success: false as const, error: error.message };
  }
}

export async function uploadLuckyGiftCountMedia(formData: FormData) {
  try {
    const fileEntry = formData.get("file");
    if (!(fileEntry instanceof Blob) || fileEntry.size === 0) {
      throw new Error("No file selected");
    }
    const originalName =
      fileEntry instanceof File && fileEntry.name ? fileEntry.name : "count-media.png";
    const fileType = fileEntry instanceof File ? fileEntry.type : "";
    const ext = resolveLuckyCountMediaExtension(originalName, fileType);
    const contentType = resolveLuckyCountMediaContentType(fileEntry, originalName);
    const buffer = Buffer.from(await fileEntry.arrayBuffer());
    const safeBase = originalName
      .replace(/\s+/g, "_")
      .replace(/\.[^.]+$/, "")
      .replace(/[^a-zA-Z0-9_-]/g, "")
      .slice(0, 48);
    const fileName = `lucky-gift-count/${Date.now()}-${safeBase || "media"}.${ext}`;
    const publicUrl = await uploadLuckyPublicAsset(fileName, buffer, contentType, ext);
    return { success: true as const, url: publicUrl };
  } catch (error: any) {
    return { success: false as const, error: error.message, url: "" };
  }
}

function resolveLuckyCountMediaExtension(fileName: string, fileType = "") {
  const lower = fileName.toLowerCase();
  if (lower.endsWith(".svga") || fileType.toLowerCase().includes("svga")) return "svga";
  const ext = fileName.split(".").pop()?.toLowerCase();
  const allowed = new Set(["png", "jpg", "jpeg", "webp", "gif", "svg", "svga"]);
  if (ext && allowed.has(ext)) return ext;
  return "png";
}

function resolveLuckyCountMediaContentType(file: Blob, fileName: string) {
  const lower = fileName.toLowerCase();
  if (lower.endsWith(".svga")) return "application/octet-stream";
  if (lower.endsWith(".svg")) return "image/svg+xml";
  if (file.type) return file.type;
  return "application/octet-stream";
}
export async function resetLuckyDailyCaps(scope: "lucky" | "lucky_pro" | "both" = "both") {
  try {
    const now = new Date().toISOString();
    const doLucky = scope === "lucky" || scope === "both";
    const doPro = scope === "lucky_pro" || scope === "both";
    if (doLucky) {
      const { error } = await supabaseAdmin
        .from("lucky_gift_config")
        .update({ daily_cap_window_start: now, updated_at: now })
        .eq("id", 1);
      if (error) throw error;
      const { error: c1 } = await supabaseAdmin
        .from("lucky_gift_counters")
        .delete()
        .gte("gift_count", 0);
      if (c1) throw c1;
      const { error: c2 } = await supabaseAdmin
        .from("lucky_gift_sender_counters")
        .delete()
        .gte("gift_count", 0);
      if (c2) throw c2;
    }
    if (doPro) {
      const { error } = await supabaseAdmin
        .from("lucky_pro_gift_config")
        .update({ daily_cap_window_start: now, updated_at: now })
        .eq("id", 1);
      if (error) throw error;
      const { error: c1 } = await supabaseAdmin
        .from("lucky_pro_gift_counters")
        .delete()
        .gte("gift_count", 0);
      if (c1) throw c1;
      const { error: c2 } = await supabaseAdmin
        .from("lucky_pro_gift_sender_counters")
        .delete()
        .gte("gift_count", 0);
      if (c2) throw c2;
    }
    revalidatePath("/settings/lucky-gifts");
    return { success: true as const };
  } catch (error: any) {
    console.error("resetLuckyDailyCaps:", error);
    return { success: false as const, error: error.message };
  }
}
