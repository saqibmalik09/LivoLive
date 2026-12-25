"use server";

import { revalidatePath } from "next/cache";
import { supabaseAdmin } from "@/lib/supabase";
import { logAdminAction } from "@/lib/admin-audit";

export const ROLE_REWARD_ROLES = [
  { key: "super_admin", label: "Super Admin" },
  { key: "county_admin", label: "County Admin" },
  { key: "bd", label: "BD" },
  { key: "assistant", label: "Assistant" },
  { key: "customer_service", label: "Customer Service" },
  { key: "agency_owner", label: "Agency Owner" },
  { key: "agency_admin", label: "Agency Admin" },
  { key: "host", label: "Host" },
  { key: "merchant", label: "Merchant" },
  { key: "coin_seller", label: "Coin Seller" },
] as const;

export type RoleRewardKey = (typeof ROLE_REWARD_ROLES)[number]["key"];

export type RoleBagRewardRow = {
  id: string;
  role_key: string;
  kind: "bag" | "svip";
  shop_item_id: string | null;
  svip_level: number | null;
  duration_days: number | null;
  item_name: string | null;
  item_image: string | null;
};

const ROLE_KEYS = new Set<string>(ROLE_REWARD_ROLES.map((role) => role.key));

function assertRole(roleKey: string): RoleRewardKey {
  if (!ROLE_KEYS.has(roleKey)) throw new Error("Unknown role");
  return roleKey as RoleRewardKey;
}

function durationOrNull(raw: number | null | undefined): number | null {
  if (raw == null || raw === 0) return null;
  const days = Math.floor(Number(raw));
  if (!Number.isFinite(days) || days < 1) throw new Error("Duration must be lifetime or at least 1 day");
  return days;
}

export async function listRoleBagRewards() {
  const { data, error } = await supabaseAdmin
    .from("role_bag_rewards")
    .select("id, role_key, kind, shop_item_id, svip_level, duration_days, shop_item:shop_item_id(id, name, image_url)")
    .order("role_key", { ascending: true })
    .order("created_at", { ascending: true });
  if (error) {
    return { success: false as const, error: error.message, rewards: [] as RoleBagRewardRow[] };
  }
  const rewards = (data ?? []).map((row: any) => {
    const shop = Array.isArray(row.shop_item) ? row.shop_item[0] : row.shop_item;
    return {
      id: row.id as string,
      role_key: row.role_key as string,
      kind: row.kind as "bag" | "svip",
      shop_item_id: (row.shop_item_id as string | null) ?? null,
      svip_level: (row.svip_level as number | null) ?? null,
      duration_days: (row.duration_days as number | null) ?? null,
      item_name: (shop?.name as string | null) ?? null,
      item_image: (shop?.image_url as string | null) ?? null,
    };
  });
  return { success: true as const, rewards };
}

export async function listRoleRewardCatalog() {
  const [{ data: categories, error: catErr }, { data: plans, error: planErr }] = await Promise.all([
    supabaseAdmin.from("shop_categories").select("id, name").order("display_order", { ascending: true }),
    supabaseAdmin.from("vip_plans").select("id, level, name").order("level", { ascending: true }),
  ]);
  if (catErr) throw new Error(catErr.message);
  if (planErr) throw new Error(planErr.message);
  return {
    categories: (categories ?? []) as { id: string; name: string }[],
    plans: (plans ?? []) as { id: string; level: number; name: string | null }[],
  };
}

export async function addRoleBagItem(input: {
  role_key: string;
  shop_item_id: string;
  duration_days: number | null;
}) {
  const roleKey = assertRole(input.role_key);
  const itemId = String(input.shop_item_id || "").trim();
  if (!itemId) throw new Error("Select a bag item");
  const duration = durationOrNull(input.duration_days);
  const { error } = await supabaseAdmin.from("role_bag_rewards").upsert(
    {
      role_key: roleKey,
      kind: "bag",
      shop_item_id: itemId,
      svip_level: null,
      duration_days: duration,
      updated_at: new Date().toISOString(),
    },
    { onConflict: "role_key,shop_item_id" },
  );
  if (error) throw new Error(error.message);
  await logAdminAction({
    action: "role_reward.add_bag",
    targetType: "role",
    targetId: roleKey,
    summary: `Added bag item for ${roleKey}`,
    metadata: { shop_item_id: itemId, duration_days: duration },
  });
  revalidatePath("/settings/role-rewards");
}

export async function createAndAddRoleBagItem(input: {
  role_key: string;
  name: string;
  category_id: string;
  image_url: string;
  svga_url?: string;
  duration_days: number | null;
}) {
  const roleKey = assertRole(input.role_key);
  const name = input.name.trim();
  const categoryId = input.category_id.trim();
  const imageUrl = input.image_url.trim();
  if (!name) throw new Error("Name is required");
  if (!categoryId) throw new Error("Category is required");
  if (!imageUrl && !input.svga_url?.trim()) throw new Error("Upload an image or SVGA");
  const duration = durationOrNull(input.duration_days);

  const { data: item, error: insertErr } = await supabaseAdmin
    .from("shop_items")
    .insert({
      name,
      category_id: categoryId,
      price_coins: 0,
      duration_days: duration ?? 0,
      image_url: imageUrl,
      svga_url: input.svga_url?.trim() || "",
      description: "",
      sound_url: "",
      is_active: true,
      is_for_sale: false,
      is_gift: false,
      is_full_screen: false,
      required_vip_level: 0,
      required_wealth_value: 0,
      source_type: "shop",
    })
    .select("id")
    .single();
  if (insertErr) throw new Error(insertErr.message);

  await addRoleBagItem({
    role_key: roleKey,
    shop_item_id: item.id,
    duration_days: duration,
  });
}

export async function saveRoleSvipReward(input: {
  role_key: string;
  svip_level: number;
  duration_days: number | null;
}) {
  const roleKey = assertRole(input.role_key);
  const level = Math.floor(Number(input.svip_level));
  if (!Number.isFinite(level) || level < 1) throw new Error("Select an SVIP level");
  const duration = durationOrNull(input.duration_days);

  const { data: existing, error: findErr } = await supabaseAdmin
    .from("role_bag_rewards")
    .select("id")
    .eq("role_key", roleKey)
    .eq("kind", "svip")
    .maybeSingle();
  if (findErr) throw new Error(findErr.message);

  const row = {
    role_key: roleKey,
    kind: "svip",
    shop_item_id: null,
    svip_level: level,
    duration_days: duration,
    updated_at: new Date().toISOString(),
  };
  const { error } = existing?.id
    ? await supabaseAdmin.from("role_bag_rewards").update(row).eq("id", existing.id)
    : await supabaseAdmin.from("role_bag_rewards").insert(row);
  if (error) throw new Error(error.message);

  await logAdminAction({
    action: "role_reward.set_svip",
    targetType: "role",
    targetId: roleKey,
    summary: `Set SVIP ${level} for ${roleKey}`,
    metadata: { svip_level: level, duration_days: duration },
  });
  revalidatePath("/settings/role-rewards");
}

export async function updateRoleRewardDuration(id: string, durationDays: number | null) {
  const duration = durationOrNull(durationDays);
  const { error } = await supabaseAdmin
    .from("role_bag_rewards")
    .update({ duration_days: duration, updated_at: new Date().toISOString() })
    .eq("id", id);
  if (error) throw new Error(error.message);
  revalidatePath("/settings/role-rewards");
}

export async function removeRoleBagReward(id: string) {
  const { error } = await supabaseAdmin.from("role_bag_rewards").delete().eq("id", id);
  if (error) throw new Error(error.message);
  revalidatePath("/settings/role-rewards");
}

export async function backfillRoleBagRewards(roleKey: string | null) {
  const role = roleKey ? assertRole(roleKey) : null;
  const { data, error } = await supabaseAdmin.rpc("backfill_role_bag_rewards", {
    p_role: role,
  });
  if (error) throw new Error(error.message);
  await logAdminAction({
    action: "role_reward.backfill",
    targetType: "role",
    targetId: role,
    summary: role ? `Granted ${role} rewards to current holders` : "Granted role rewards to current holders",
    metadata: { result: data },
  });
  revalidatePath("/settings/role-rewards");
  return data;
}
