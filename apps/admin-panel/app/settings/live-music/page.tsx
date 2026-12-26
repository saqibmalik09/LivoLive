import { listLiveMusicTracks } from "@/app/settings/live-music/actions";
import { LiveMusicAdmin } from "@/components/LiveMusicAdmin";
import { ArrowLeft, Music } from "lucide-react";
import Link from "next/link";

export default async function LiveMusicPage() {
  const result = await listLiveMusicTracks();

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
        <div className="w-20 h-20 rounded-3xl bg-teal-500/20 border border-teal-500/20 flex items-center justify-center text-teal-300">
          <Music size={40} />
        </div>
        <div>
          <h1 className="text-5xl font-black tracking-tighter">Live Music</h1>
          <p className="text-white/60 mt-2 font-medium max-w-2xl">
            Upload songs for the room Music library. Hosts and room admins play them from the Library tab.
          </p>
        </div>
      </header>

      {!result.success ? (
        <div className="glass-card p-8 text-sm text-rose-300">
          {result.error}. Apply migration 20261226090000_live_music_tracks.sql, then reload.
        </div>
      ) : (
        <LiveMusicAdmin tracks={result.tracks} />
      )}
    </div>
  );
}
