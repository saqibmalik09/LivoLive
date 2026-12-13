"use client";
import { useRef, useState } from "react";
import {
  setLuckyComboStripUrl,
  uploadLuckyComboStripMedia,
} from "@/app/settings/lucky-gifts/actions";
import { Loader2, ImageIcon } from "lucide-react";

function Slot({
  title,
  hint,
  url,
  variant,
  onSaved,
}: {
  title: string;
  hint: string;
  url: string;
  variant: "lucky" | "lucky_pro";
  onSaved: (next: string) => void;
}) {
  const inputRef = useRef<HTMLInputElement | null>(null);
  const [busy, setBusy] = useState(false);
  const [local, setLocal] = useState(url);
  const preview = local.trim();
  const isSvga = preview.toLowerCase().includes(".svga");

  async function persist(next: string) {
    setBusy(true);
    const res = await setLuckyComboStripUrl(variant, next);
    if (!res.success) alert(res.error);
    else {
      setLocal(next);
      onSaved(next);
    }
    setBusy(false);
  }

  async function onFile(file: File | undefined) {
    if (!file) return;
    const form = new FormData();
    form.set("file", file);
    setBusy(true);
    const res = await uploadLuckyComboStripMedia(form);
    setBusy(false);
    if (!res.success) {
      alert(res.error);
      return;
    }
    await persist(res.url);
  }

  return (
    <div className="space-y-3 p-5 rounded-2xl border border-white/10 bg-black/20">
      <div>
        <h3 className="text-sm font-bold text-amber-300">{title}</h3>
        <p className="text-xs text-white/40 mt-1">{hint}</p>
      </div>
      <div className="h-20 rounded-xl border border-white/10 bg-black/40 overflow-hidden flex items-center justify-center">
        {preview && !isSvga ? (
          // eslint-disable-next-line @next/next/no-img-element
          <img src={preview} alt="" className="h-full w-full object-contain" />
        ) : preview && isSvga ? (
          <span className="text-[10px] font-mono text-white/40">SVGA uploaded</span>
        ) : (
          <span className="text-[10px] text-white/30">Bundled bar (bonuspatti.webp)</span>
        )}
      </div>
      <div className="flex flex-wrap gap-2">
        <input
          ref={inputRef}
          type="file"
          accept=".png,.jpg,.jpeg,.webp,.gif,.svg,.svga,image/*"
          className="hidden"
          onChange={(e) => {
            const f = e.target.files?.[0];
            e.target.value = "";
            void onFile(f);
          }}
        />
        <button
          type="button"
          disabled={busy}
          onClick={() => inputRef.current?.click()}
          className="px-3 py-2 rounded-lg bg-amber-500/20 text-amber-200 text-xs font-bold disabled:opacity-50"
        >
          {busy ? <Loader2 size={14} className="animate-spin" /> : "Upload strip"}
        </button>
        {preview ? (
          <button
            type="button"
            disabled={busy}
            onClick={() => void persist("")}
            className="px-3 py-2 rounded-lg bg-white/10 text-white/70 text-xs font-bold disabled:opacity-50"
          >
            Use bundled
          </button>
        ) : null}
      </div>
    </div>
  );
}

export function LuckyComboStripPanel({
  luckyUrl,
  luckyProUrl,
}: {
  luckyUrl: string;
  luckyProUrl: string;
}) {
  const [, setLucky] = useState(luckyUrl);
  const [, setPro] = useState(luckyProUrl);
  return (
    <section className="space-y-4">
      <header className="flex items-start gap-3">
        <div className="w-10 h-10 rounded-xl bg-amber-500/15 border border-amber-500/20 flex items-center justify-center text-amber-400">
          <ImageIcon size={18} />
        </div>
        <div>
          <h2 className="text-lg font-black tracking-tight">Lucky combo strip</h2>
          <p className="text-xs text-white/45 mt-1 max-w-2xl">
            Center bar in the live room — <span className="text-white/70">only when a Lucky / Lucky Pro
            bonus is paid back</span>. The right side shows <span className="text-white/70">+amount</span>{" "}
            (whatever the server returned). While they keep tapping with no win, this bar stays
            hidden; x1 x2 x3 stays on the send button. Count-reached SVGAs (x5, x10…) stay
            separate and still play full-screen. Upload a wide PNG/WebP/GIF or SVGA.
          </p>
        </div>
      </header>
      <div className="grid md:grid-cols-2 gap-4">
        <Slot
          title="Lucky"
          hint="Used for Lucky gifts. Lucky Pro falls back here if its slot is empty."
          url={luckyUrl}
          variant="lucky"
          onSaved={setLucky}
        />
        <Slot
          title="Lucky Pro"
          hint="Optional. Empty uses the Lucky strip."
          url={luckyProUrl}
          variant="lucky_pro"
          onSaved={setPro}
        />
      </div>
    </section>
  );
}
