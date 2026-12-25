"use server";

import { revalidatePath } from "next/cache";
import { supabaseAdmin } from "@/lib/supabase";
import { uploadFile } from "@/app/shop/actions";

const SETTING_KEY = "global_flying_message";

export type GlobalFlyingMessageConfig = {
  enabled: boolean;
  image_url: string;
  svga_url: string;
  price_coins: number;
  max_chars: number;
  cooldown_seconds: number;
};

const DEFAULT_CONFIG: GlobalFlyingMessageConfig = {
  enabled: false,
  image_url: "",
  svga_url: "",
  price_coins: 1000,
  max_chars: 80,
  cooldown_seconds: 15,
};

function parseConfig(raw: unknown): GlobalFlyingMessageConfig {
  let parsed: unknown = raw;
  for (let i = 0; i < 3 && typeof parsed === "string" && parsed.trim(); i += 1) {
    try {
      parsed = JSON.parse(parsed);
    } catch {
      parsed = {};
      break;
    }
  }
  const row =
    parsed && typeof parsed === "object" && !Array.isArray(parsed)
      ? (parsed as Record<string, unknown>)
      : {};
  const enabledRaw = row.enabled;
  return {
    enabled: enabledRaw === true || enabledRaw === "true" || enabledRaw === 1,
    image_url: String(row.image_url || "").trim(),
    svga_url: String(row.svga_url || "").trim(),
    price_coins: Math.max(0, Math.floor(Number(row.price_coins) || 0)),
    max_chars: Math.min(120, Math.max(1, Math.floor(Number(row.max_chars) || 80))),
    cooldown_seconds: Math.min(
      300,
      Math.max(0, Math.floor(Number(row.cooldown_seconds) || 0)),
    ),
  };
}

export async function getGlobalFlyingMessageConfig(): Promise<GlobalFlyingMessageConfig> {
  const { data } = await supabaseAdmin
    .from("system_settings")
    .select("value")
    .eq("key", SETTING_KEY)
    .maybeSingle();
  if (!data?.value) return { ...DEFAULT_CONFIG };
  return parseConfig(data.value);
}

export async function uploadGlobalFlyingMedia(formData: FormData) {
  return uploadFile(formData);
}

export async function saveGlobalFlyingMessageConfig(input: GlobalFlyingMessageConfig) {
  try {
    const next = parseConfig(input);
    if (next.enabled && !next.image_url && !next.svga_url) {
      return { success: false as const, error: "Upload an image or SVGA banner" };
    }
    const value = JSON.stringify(next);
    const { error } = await supabaseAdmin.from("system_settings").upsert(
      {
        key: SETTING_KEY,
        value,
        description:
          "Global flying host message: enabled, banner image/svga, coin price, max chars, cooldown.",
        updated_at: new Date().toISOString(),
      },
      { onConflict: "key" },
    );
    if (error) throw error;
    revalidatePath("/settings/global-flying-message");
    return { success: true as const };
  } catch (error: unknown) {
    const message = error instanceof Error ? error.message : String(error);
    return { success: false as const, error: message };
  }
}
