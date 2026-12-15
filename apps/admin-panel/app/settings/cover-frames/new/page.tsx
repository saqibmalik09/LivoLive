import { CoverFrameForm } from "@/components/CoverFrameForm";
import { ArrowLeft, Frame } from "lucide-react";
import Link from "next/link";

export default function NewCoverFramePage() {
  return (
    <div className="space-y-10 pb-32">
      <Link
        href="/settings/cover-frames"
        className="inline-flex items-center gap-2 text-white/40 hover:text-white transition-colors group"
      >
        <ArrowLeft size={18} className="group-hover:-translate-x-1 transition-transform" />
        <span className="text-xs font-bold uppercase tracking-widest">Back</span>
      </Link>

      <header className="flex items-center gap-6">
        <div className="w-20 h-20 rounded-3xl bg-teal-500/20 flex items-center justify-center text-teal-300">
          <Frame size={40} />
        </div>
        <h1 className="text-5xl font-black tracking-tighter">New cover frame</h1>
      </header>

      <CoverFrameForm />
    </div>
  );
}
