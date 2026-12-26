"use client";

import { CdnImg } from "@/components/CdnImg";
import { ShopItemPickerModal, type ShopPickerItem } from "@/components/ShopItemPickerModal";
import {
  addRoleBagItem,
  backfillRoleBagRewards,
  createAndAddRoleBagItem,
  removeRoleBagReward,
  saveRoleSvipReward,
  updateRoleRewardDuration,
} from "@/app/settings/role-rewards/actions";
import {
  ROLE_REWARD_ROLES,
  type RoleBagRewardRow,
} from "@/app/settings/role-rewards/roles";
import { uploadFile } from "@/app/shop/actions";
import { useMemo, useState } from "react";
import { useRouter } from "next/navigation";
import { toast } from "sonner";

type Category = { id: string; name: string };
type Plan = { id: string; level: number; name: string | null };

export function RoleRewardsEditor({
  rewards,
  categories,
  plans,
}: {
  rewards: RoleBagRewardRow[];
  categories: Category[];
  plans: Plan[];
}) {
  const router = useRouter();
  const [roleKey, setRoleKey] = useState<string>(ROLE_REWARD_ROLES[0].key);
  const [pickerOpen, setPickerOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [durationMode, setDurationMode] = useState<"lifetime" | "days">("lifetime");
  const [days, setDays] = useState("7");
  const [uploadName, setUploadName] = useState("");
  const [categoryId, setCategoryId] = useState(categories[0]?.id ?? "");
  const [svipLevel, setSvipLevel] = useState(String(plans[0]?.level ?? 1));

  const roleRewards = useMemo(
    () => rewards.filter((row) => row.role_key === roleKey),
    [rewards, roleKey],
  );
  const bagRewards = roleRewards.filter((row) => row.kind === "bag");
  const svipReward = roleRewards.find((row) => row.kind === "svip") ?? null;

  function durationDays(): number | null {
    if (durationMode === "lifetime") return null;
    const value = Number(days);
    if (!Number.isFinite(value) || value < 1) throw new Error("Enter days, or choose lifetime");
    return Math.floor(value);
  }

  async function run(label: string, work: () => Promise<void>) {
    setBusy(true);
    try {
      await work();
      toast.success(label);
      router.refresh();
    } catch (error: unknown) {
      toast.error(error instanceof Error ? error.message : "Save failed");
    } finally {
      setBusy(false);
    }
  }

  async function onPick(item: ShopPickerItem) {
    setPickerOpen(false);
    await run("Bag item added", async () => {
      await addRoleBagItem({
        role_key: roleKey,
        shop_item_id: item.id,
        duration_days: durationDays(),
      });
    });
  }

  async function onUpload(file: File | null, kind: "image" | "svga") {
    if (!file) return;
    await run("Uploaded item added", async () => {
      const fd = new FormData();
      fd.set("file", file);
      const uploaded = await uploadFile(fd);
      if (!uploaded?.success || !uploaded.url) throw new Error(uploaded?.error || "Upload failed");
      const name = uploadName.trim() || file.name.replace(/\.[^.]+$/, "");
      await createAndAddRoleBagItem({
        role_key: roleKey,
        name,
        category_id: categoryId,
        image_url: kind === "svga" ? "" : uploaded.url,
        svga_url: kind === "svga" ? uploaded.url : "",
        duration_days: durationDays(),
      });
      setUploadName("");
    });
  }

  return (
    <div className="space-y-6">
      <div className="flex flex-wrap gap-2">
        {ROLE_REWARD_ROLES.map((role) => (
          <button
            key={role.key}
            type="button"
            onClick={() => setRoleKey(role.key)}
            className={`rounded-full px-4 py-2 text-sm font-bold ${
              roleKey === role.key ? "bg-violet-500 text-white" : "bg-white/5 text-white/70"
            }`}
          >
            {role.label}
          </button>
        ))}
      </div>

      <section className="rounded-3xl border border-white/10 bg-white/5 p-6 space-y-4">
        <div>
          <h2 className="text-xl font-bold">Duration for the next reward</h2>
          <p className="text-sm text-white/50 mt-1">
            New grants use this length. Lifetime stays until the role is removed. A day count expires on its own.
          </p>
        </div>
        <div className="flex flex-wrap items-end gap-3">
          <label className="text-xs text-white/50">
            Length
            <select
              value={durationMode}
              onChange={(event) => setDurationMode(event.target.value as "lifetime" | "days")}
              className="mt-1 block rounded-xl bg-black/40 border border-white/10 px-3 py-2 text-sm"
            >
              <option value="lifetime">Lifetime</option>
              <option value="days">Days</option>
            </select>
          </label>
          {durationMode === "days" && (
            <label className="text-xs text-white/50">
              Days
              <input
                type="number"
                min={1}
                value={days}
                onChange={(event) => setDays(event.target.value)}
                className="mt-1 block w-28 rounded-xl bg-black/40 border border-white/10 px-3 py-2 text-sm"
              />
            </label>
          )}
        </div>
      </section>

      <section className="rounded-3xl border border-white/10 bg-white/5 p-6 space-y-4">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div>
            <h2 className="text-xl font-bold">My Bag items</h2>
            <p className="text-sm text-white/50 mt-1">
              Frames and other bag items for this role. Pick one already uploaded, or upload a new one.
            </p>
          </div>
          <button
            type="button"
            disabled={busy}
            onClick={() => setPickerOpen(true)}
            className="rounded-xl bg-violet-500 px-4 py-2 text-sm font-bold disabled:opacity-50"
          >
            Select uploaded
          </button>
        </div>

        <div className="grid gap-3 md:grid-cols-2">
          {bagRewards.length === 0 && (
            <p className="text-sm text-white/40">No bag items for this role yet.</p>
          )}
          {bagRewards.map((row) => (
            <RewardCard
              key={row.id}
              title={row.item_name || "Bag item"}
              image={row.item_image}
              durationDays={row.duration_days}
              busy={busy}
              onDuration={(value) =>
                run("Duration saved", async () => {
                  await updateRoleRewardDuration(row.id, value);
                })
              }
              onRemove={() =>
                run("Reward removed", async () => {
                  await removeRoleBagReward(row.id);
                })
              }
            />
          ))}
        </div>

        <div className="rounded-2xl bg-black/30 p-4 space-y-3">
          <p className="font-bold text-sm">Upload new</p>
          <div className="grid gap-3 md:grid-cols-2">
            <label className="text-xs text-white/50">
              Name
              <input
                value={uploadName}
                onChange={(event) => setUploadName(event.target.value)}
                className="mt-1 w-full rounded-xl bg-black/40 border border-white/10 px-3 py-2 text-sm"
              />
            </label>
            <label className="text-xs text-white/50">
              Category
              <select
                value={categoryId}
                onChange={(event) => setCategoryId(event.target.value)}
                className="mt-1 w-full rounded-xl bg-black/40 border border-white/10 px-3 py-2 text-sm"
              >
                {categories.map((category) => (
                  <option key={category.id} value={category.id}>
                    {category.name}
                  </option>
                ))}
              </select>
            </label>
          </div>
          <div className="flex flex-wrap gap-3">
            <label className="rounded-xl bg-white/10 px-4 py-2 text-sm font-bold cursor-pointer">
              Upload image
              <input
                type="file"
                accept="image/*,.svg"
                className="hidden"
                disabled={busy}
                onChange={(event) => {
                  const file = event.target.files?.[0] ?? null;
                  event.target.value = "";
                  void onUpload(file, "image");
                }}
              />
            </label>
            <label className="rounded-xl bg-white/10 px-4 py-2 text-sm font-bold cursor-pointer">
              Upload SVGA
              <input
                type="file"
                accept=".svga"
                className="hidden"
                disabled={busy}
                onChange={(event) => {
                  const file = event.target.files?.[0] ?? null;
                  event.target.value = "";
                  void onUpload(file, "svga");
                }}
              />
            </label>
          </div>
        </div>
      </section>

      <section className="rounded-3xl border border-white/10 bg-white/5 p-6 space-y-4">
        <div>
          <h2 className="text-xl font-bold">SVIP</h2>
          <p className="text-sm text-white/50 mt-1">
            Assigning this role also grants the selected SVIP. Its bag frames and SVIP items follow the same expiry.
          </p>
        </div>
        <div className="flex flex-wrap items-end gap-3">
          <label className="text-xs text-white/50">
            SVIP level
            <select
              value={svipLevel}
              onChange={(event) => setSvipLevel(event.target.value)}
              className="mt-1 block rounded-xl bg-black/40 border border-white/10 px-3 py-2 text-sm"
            >
              {plans.map((plan) => (
                <option key={plan.id} value={plan.level}>
                  {plan.name || `SVIP ${plan.level}`}
                </option>
              ))}
            </select>
          </label>
          <button
            type="button"
            disabled={busy || plans.length === 0}
            onClick={() =>
              run("SVIP reward saved", async () => {
                await saveRoleSvipReward({
                  role_key: roleKey,
                  svip_level: Number(svipLevel),
                  duration_days: durationDays(),
                });
              })
            }
            className="rounded-xl bg-amber-500 px-4 py-2 text-sm font-bold text-black disabled:opacity-50"
          >
            Save SVIP for this role
          </button>
        </div>
        {svipReward && (
          <RewardCard
            title={`SVIP ${svipReward.svip_level}`}
            image={null}
            durationDays={svipReward.duration_days}
            busy={busy}
            onDuration={(value) =>
              run("Duration saved", async () => {
                await updateRoleRewardDuration(svipReward.id, value);
              })
            }
            onRemove={() =>
              run("SVIP reward removed", async () => {
                await removeRoleBagReward(svipReward.id);
              })
            }
          />
        )}
      </section>

      <section className="flex flex-wrap gap-3">
        <button
          type="button"
          disabled={busy}
          onClick={() =>
            run("Granted to current holders", async () => {
              await backfillRoleBagRewards(roleKey);
            })
          }
          className="rounded-xl bg-white/10 px-4 py-2 text-sm font-bold disabled:opacity-50"
        >
          Give these rewards to everyone who already has this role
        </button>
      </section>

      <ShopItemPickerModal
        open={pickerOpen}
        featureKey="bag"
        title="Select a bag item"
        onClose={() => setPickerOpen(false)}
        onSelect={(item) => {
          void onPick(item);
        }}
      />
    </div>
  );
}

function RewardCard({
  title,
  image,
  durationDays,
  busy,
  onDuration,
  onRemove,
}: {
  title: string;
  image: string | null;
  durationDays: number | null;
  busy: boolean;
  onDuration: (days: number | null) => void;
  onRemove: () => void;
}) {
  const [mode, setMode] = useState<"lifetime" | "days">(durationDays == null ? "lifetime" : "days");
  const [days, setDays] = useState(String(durationDays ?? 7));

  return (
    <div className="rounded-2xl bg-black/30 p-4 flex gap-3 items-center">
      <div className="w-14 h-14 rounded-xl bg-black/40 overflow-hidden shrink-0">
        {image ? <CdnImg src={image} alt="" className="w-full h-full object-cover" /> : null}
      </div>
      <div className="min-w-0 flex-1 space-y-2">
        <p className="font-bold truncate">{title}</p>
        <div className="flex flex-wrap gap-2 items-center">
          <select
            value={mode}
            disabled={busy}
            onChange={(event) => setMode(event.target.value as "lifetime" | "days")}
            className="rounded-lg bg-black/40 border border-white/10 px-2 py-1 text-xs"
          >
            <option value="lifetime">Lifetime</option>
            <option value="days">Days</option>
          </select>
          {mode === "days" && (
            <input
              type="number"
              min={1}
              value={days}
              disabled={busy}
              onChange={(event) => setDays(event.target.value)}
              className="w-16 rounded-lg bg-black/40 border border-white/10 px-2 py-1 text-xs"
            />
          )}
          <button
            type="button"
            disabled={busy}
            onClick={() => onDuration(mode === "lifetime" ? null : Number(days))}
            className="text-xs font-bold text-violet-300"
          >
            Save
          </button>
          <button
            type="button"
            disabled={busy}
            onClick={onRemove}
            className="text-xs font-bold text-rose-300"
          >
            Remove
          </button>
        </div>
      </div>
    </div>
  );
}
