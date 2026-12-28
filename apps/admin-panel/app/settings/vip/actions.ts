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

export async function updateVipPlan(
  id: string,
  data: Record<string, unknown>,
) {
  try {
    const payload: Record<string, unknown> = { ...data };
    if ("name_color" in payload) {
      payload.name_color = normalizeVipNameColor(payload.name_color);
    }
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
