import { listRoleTagAssets } from "@/app/settings/role-tags/actions";
import { RoleTagAssetsForm } from "@/components/RoleTagAssetsForm";
import { ArrowLeft, Tags } from "lucide-react";
import Link from "next/link";

export default async function RoleTagsPage() {
  const result = await listRoleTagAssets();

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
        <div className="w-20 h-20 rounded-3xl bg-violet-500/20 border border-violet-500/20 flex items-center justify-center text-violet-300">
          <Tags size={40} />
        </div>
        <div>
          <h1 className="text-5xl font-black tracking-tighter">Role Tags</h1>
          <p className="text-white/60 mt-2 font-medium max-w-2xl">
            Upload one image, SVG, or SVGA for each app role. Anyone who holds that role
            shows this tag instead of the text pill, including the small profile board.
            Leave both files empty to keep the current pill.
          </p>
        </div>
      </header>

      {!result.success ? (
        <div className="glass-card p-8 text-sm text-rose-300">
          {result.error}. Apply migration 20261224110000_role_tag_assets.sql, then reload.
        </div>
      ) : (
        <RoleTagAssetsForm initial={result.roles} />
      )}
    </div>
  );
}
