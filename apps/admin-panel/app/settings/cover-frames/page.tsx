import { CdnImg } from "@/components/CdnImg";
import {
  getNewUserCoverFramePromo,
  listCoverFrames,
} from "@/app/settings/cover-frames/actions";
import { NewUserCoverFramePromoForm } from "@/components/NewUserCoverFramePromoForm";
import { ArrowLeft, Frame, Plus } from "lucide-react";
import Link from "next/link";

export default async function CoverFramesPage() {
  const [{ items }, promo] = await Promise.all([
    listCoverFrames(),
    getNewUserCoverFramePromo(),
  ]);

  return (
    <div className="space-y-10 pb-32">
      <Link
        href="/settings"
        className="inline-flex items-center gap-2 text-white/40 hover:text-white transition-colors group"
      >
        <ArrowLeft size={18} className="group-hover:-translate-x-1 transition-transform" />
        <span className="text-xs font-bold uppercase tracking-widest">Back to Settings</span>
      </Link>

      <header className="flex flex-col md:flex-row md:items-end justify-between gap-6">
        <div className="flex items-center gap-6">
          <div className="w-20 h-20 rounded-3xl bg-teal-500/20 border border-teal-500/20 flex items-center justify-center text-teal-300">
            <Frame size={40} />
          </div>
          <div>
            <h1 className="text-5xl font-black tracking-tighter">Cover Frames</h1>
            <p className="text-white/60 mt-2 font-medium max-w-xl">
              Ornate frames for Hot / Room listing cards. Image + optional SVGA, free or paid,
              daily / weekly / monthly / permanent. Also appears in the in-app Store under Cover
              Frame.
            </p>
          </div>
        </div>
        <Link
          href="/settings/cover-frames/new"
          className="flex items-center gap-3 bg-teal-500 px-8 py-4 rounded-2xl text-black font-black uppercase tracking-widest hover:scale-105 transition-all"
        >
          <Plus size={20} /> Add cover frame
        </Link>
      </header>

      <NewUserCoverFramePromoForm initial={promo} catalog={items as any[]} />

      <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 xl:grid-cols-4 gap-6">
        {items.map((item: any) => (
          <Link
            key={item.id}
            href={`/settings/cover-frames/${item.id}`}
            className="glass-card overflow-hidden group hover:border-teal-500/30 transition-all"
          >
            <div className="aspect-square bg-black/40 relative">
              {item.image_url ? (
                <CdnImg
                  src={item.image_url}
                  alt={item.name}
                  className="w-full h-full object-contain opacity-90 group-hover:opacity-100"
                />
              ) : (
                <div className="w-full h-full flex items-center justify-center text-white/30 text-xs font-bold uppercase">
                  {item.svga_url ? "SVGA" : "No media"}
                </div>
              )}
              {item.badge_tag ? (
                <span className="absolute top-3 left-3 rounded-full bg-amber-500 text-black text-[10px] font-black px-2 py-1 uppercase">
                  {item.badge_tag}
                </span>
              ) : null}
            </div>
            <div className="p-4 space-y-1">
              <h3 className="font-black truncate">{item.display_label || item.name}</h3>
              <p className="text-xs text-white/50">
                {(item.price_coins ?? 0) <= 0 ? "Free" : `${item.price_coins} coins`}
                {" · "}
                {item.duration_days === 0
                  ? "Permanent"
                  : item.duration_days === 1
                    ? "Daily"
                    : item.duration_days === 7
                      ? "Weekly"
                      : item.duration_days === 30
                        ? "Monthly"
                        : `${item.duration_days}d`}
                {!item.is_active ? " · Off" : ""}
              </p>
            </div>
          </Link>
        ))}
        {items.length === 0 && (
          <div className="col-span-full glass-card p-10 text-center text-white/50">
            No cover frames yet. Add one to list it in the store and room tools.
          </div>
        )}
      </div>
    </div>
  );
}
