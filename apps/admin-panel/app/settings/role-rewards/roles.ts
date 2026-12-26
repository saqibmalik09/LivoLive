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
