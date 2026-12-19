import { getGlobalFlyingMessageConfig } from "@/app/settings/global-flying-message/actions";
import { GlobalFlyingMessageForm } from "@/components/GlobalFlyingMessageForm";
import { ArrowLeft, Megaphone } from "lucide-react";
import Link from "next/link";

export default async function GlobalFlyingMessagePage() {
  const config = await getGlobalFlyingMessageConfig();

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
          <Megaphone size={40} />
        </div>
        <div>
          <h1 className="text-5xl font-black tracking-tighter">Global Flying Message</h1>
          <p className="text-white/60 mt-2 font-medium max-w-xl">
            Hosts write the text. Upload the flying banner as an image or SVGA. It plays across
            rooms the same way other top banners do.
          </p>
        </div>
      </header>

      <GlobalFlyingMessageForm initial={config} />
    </div>
  );
}
