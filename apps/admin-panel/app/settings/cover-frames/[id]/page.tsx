import { CoverFrameForm } from "@/components/CoverFrameForm";
import { getCoverFrame } from "@/app/settings/cover-frames/actions";
import { ArrowLeft, Frame } from "lucide-react";
import Link from "next/link";
import { notFound } from "next/navigation";

export default async function EditCoverFramePage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  const res = await getCoverFrame(id);
  if (!res.success || !res.item) notFound();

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
        <h1 className="text-5xl font-black tracking-tighter">Edit cover frame</h1>
      </header>

      <CoverFrameForm item={res.item as any} />
    </div>
  );
}
