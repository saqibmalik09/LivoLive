"use server";
import { supabaseAdmin } from "@/lib/supabase";
import { revalidatePath } from "next/cache";

function normalizeVipNameColor(value: unknown): string | null {
  if (value == null) return null;
  const raw = String(value).trim();
  if (!raw) return null;

  const rgb = raw.match(
    /^rgba?\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})(?:\s*,\s*([01]?(?:\.\d+)?))?\s*\)$/i,
  );
  if (rgb) {
    const r = Number(rgb[1]);
    const g = Number(rgb[2]);
    const b = Number(rgb[3]);
    if (r > 255 || g > 255 || b > 255) {
      throw new Error("Name color is not a valid color");
    }
    if (rgb[4] != null) {
      const alpha = Number(rgb[4]);
      if (!Number.isFinite(alpha) || alpha < 0 || alpha > 1) {
        throw new Error("Name color is not a valid color");
      }
      return `rgba(${r}, ${g}, ${b}, ${alpha})`;
    }
    return `rgb(${r}, ${g}, ${b})`;
  }

  let hex = raw.startsWith("#") ? raw.slice(1) : raw;
  if (hex.length === 3 || hex.length === 4) {
    hex = hex
      .split("")
      .map((part) => part + part)
      .join("");
  }
  if (!/^[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$/.test(hex)) {
    throw new Error("Name color must be empty, #hex, or rgb()");
  }
  return `#${hex.toUpperCase()}`;
}

const VIP_FEATURE_KEYS = [
  "has_vip_title",
  "has_exclusive_frame",
  "has_chat_bubble",
  "has_entrance_show",
  "has_distinguished_card",
  "has_room_priority",
  "has_free_family",
  "has_anti_blocking",
  "has_kicking_defence",
  "has_refuse_strangers",
] as const;

const VIP_LEVEL_MIN = 1;
const VIP_LEVEL_MAX = 20;

function asPositiveInt(value: unknown, label: string): number {
  const n = typeof value === "number" ? value : Number(value);
  if (!Number.isInteger(n) || n < 1) {
    throw new Error(`${label} must be a whole number of 1 or more`);
  }
  return n;
}

function asNonNegativeInt(value: unknown, label: string): number {
  const n = typeof value === "number" ? value : Number(value);
  if (!Number.isInteger(n) || n < 0) {
    throw new Error(`${label} must be a whole number of 0 or more`);
  }
  return n;
}

function planPayload(data: Record<string, unknown>) {
  const name = String(data.name ?? "").trim();
  if (!name) throw new Error("VIP name is required");
  const payload: Record<string, unknown> = {
    name,
    price_coins: asNonNegativeInt(data.price_coins, "Price"),
    duration_days: asPositiveInt(data.duration_days, "Duration"),
    name_color: normalizeVipNameColor(data.name_color),
  };
  for (const key of VIP_FEATURE_KEYS) {
    payload[key] = data[key] === true;
  }
  return payload;
}

async function ensureVipUiAssetRow(level: number) {
  const { error } = await supabaseAdmin.from("vip_ui_assets").upsert(
    { level },
    { onConflict: "level", ignoreDuplicates: true },
  );
  if (error && !/duplicate|unique/i.test(error.message)) {
    throw error;
  }
}

export async function nextVipLevel() {
  const { data, error } = await supabaseAdmin
    .from("vip_plans")
    .select("level")
    .order("level", { ascending: false })
    .limit(1)
    .maybeSingle();
  if (error) return 7;
  const current = Number(data?.level) || 0;
  return Math.min(VIP_LEVEL_MAX, Math.max(VIP_LEVEL_MIN, current + 1));
}

export async function updateVipPlan(
  id: string,
  data: Record<string, unknown>,
) {
  try {
    const payload = {
      ...planPayload(data),
      image_url: String(data.badge_url ?? data.image_url ?? "").trim() || null,
    };
    const { error } = await supabaseAdmin.from("vip_plans").update(payload).eq("id", id);
    if (error) throw error;
    revalidatePath("/settings/vip");
    revalidatePath(`/settings/vip/${id}`);
    return { success: true };
  } catch (error: unknown) {
    console.error("Error updating VIP plan:", error);
    const message = error instanceof Error ? error.message : "Update failed";
    return { success: false, error: message };
  }
}

export async function createVipPlan(data: Record<string, unknown>) {
  try {
    const level = asPositiveInt(data.level, "Level");
    if (level < VIP_LEVEL_MIN || level > VIP_LEVEL_MAX) {
      throw new Error(`Level must be between ${VIP_LEVEL_MIN} and ${VIP_LEVEL_MAX}`);
    }
    const { data: existing, error: existingErr } = await supabaseAdmin
      .from("vip_plans")
      .select("id")
      .eq("level", level)
      .maybeSingle();
    if (existingErr) throw existingErr;
    if (existing) throw new Error(`VIP ${level} already exists`);

    const payload = {
      ...planPayload(data),
      level,
      image_url: String(data.badge_url ?? data.image_url ?? "").trim() || null,
    };
    const { data: created, error } = await supabaseAdmin
      .from("vip_plans")
      .insert(payload)
      .select("id")
      .single();
    if (error) throw error;
    await ensureVipUiAssetRow(level);
    revalidatePath("/settings/vip");
    revalidatePath(`/settings/vip/${created.id}`);
    return { success: true as const, id: created.id as string };
  } catch (error: unknown) {
    console.error("Error creating VIP plan:", error);
    const message = error instanceof Error ? error.message : "Create failed";
    return { success: false as const, error: message };
  }
}
