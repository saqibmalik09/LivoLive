import { supabaseAdmin } from "@/lib/supabase";
import { nextVipLevel } from "@/app/settings/vip/actions";
import { emptyVipPackageAssets } from "@/app/settings/vip/package-types";
import { VipEditForm } from "@/components/VipEditForm";
import { ArrowLeft, Crown } from "lucide-react";
import Link from "next/link";

export default async function NewVipPage() {
  const [{ data: template }, level] = await Promise.all([
    supabaseAdmin
      .from("vip_plans")
      .select("*")
      .order("level", { ascending: false })
      .limit(1)
      .maybeSingle(),
    nextVipLevel(),
  ]);

  return (
    <div className="space-y-10 pb-32">
      <Link
        href="/settings/vip"
        className="inline-flex items-center gap-2 text-white/40 hover:text-white transition-colors group"
      >
        <ArrowLeft size={18} className="group-hover:-translate-x-1 transition-transform" />
        <span className="text-xs font-bold uppercase tracking-widest">Back to VIP Tiers</span>
      </Link>

      <header className="flex items-center gap-6">
        <div className="w-20 h-20 rounded-3xl bg-amber-500/20 border border-amber-500/20 flex items-center justify-center text-amber-500 shadow-2xl shadow-amber-500/10">
          <Crown size={40} />
        </div>
        <div>
          <span className="text-[10px] font-black uppercase tracking-[0.4em] text-amber-500/60 mb-1 block">
            New VIP plan
          </span>
          <h1 className="text-5xl font-black tracking-tighter">Create VIP {level}</h1>
        </div>
      </header>

      <VipEditForm
        mode="create"
        nextLevel={level}
        packageAssets={emptyVipPackageAssets()}
        plan={
          template
            ? {
                ...template,
                id: undefined,
                name: `VIP ${level}`,
                price_coins: template.price_coins,
                duration_days: template.duration_days ?? 30,
              }
            : { duration_days: 30, price_coins: 0 }
        }
      />
    </div>
  );
}
