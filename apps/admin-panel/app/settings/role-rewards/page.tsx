import { listRoleBagRewards, listRoleRewardCatalog } from "@/app/settings/role-rewards/actions";
import { RoleRewardsEditor } from "@/components/RoleRewardsEditor";
import { ArrowLeft, Gift } from "lucide-react";
import Link from "next/link";

export default async function RoleRewardsPage() {
  const result = await listRoleBagRewards();
  let catalog: Awaited<ReturnType<typeof listRoleRewardCatalog>> = { categories: [], plans: [] };
  let catalogError = "";
  try {
    catalog = await listRoleRewardCatalog();
  } catch (error: unknown) {
    catalogError = error instanceof Error ? error.message : String(error);
  }

  return (
    <div className="space-y-10 pb-32">
      <Link
        href="/settings"
        className="inline-flex items-center gap-2 text-white/40 hover:text-white transition-colors group"
      >
        <ArrowLeft size={18} className="group-hover:-translate-x-1 transition-transform" />
        <span className="text-xs font-bold uppercase tracking-widest">Back to Settings</span>
      </Link>

      <header className="flex items-center gap-6">
        <div className="w-20 h-20 rounded-3xl bg-amber-500/20 border border-amber-500/20 flex items-center justify-center text-amber-300">
          <Gift size={40} />
        </div>
        <div>
          <h1 className="text-5xl font-black tracking-tighter">Role Rewards</h1>
          <p className="text-white/60 mt-2 font-medium max-w-2xl">
            Choose My Bag frames and SVIP for each role. When that role is created or assigned,
            the user receives them automatically. Set days or lifetime. Timed rewards expire on their own.
          </p>
        </div>
      </header>

      {!result.success ? (
        <div className="glass-card p-8 text-sm text-rose-300">
          {result.error}. Apply migration 20261225223000_role_bag_svip_rewards.sql, then reload.
        </div>
      ) : catalogError ? (
        <div className="glass-card p-8 text-sm text-rose-300">{catalogError}</div>
      ) : (
        <RoleRewardsEditor rewards={result.rewards} categories={catalog.categories} plans={catalog.plans} />
      )}
    </div>
  );
}
