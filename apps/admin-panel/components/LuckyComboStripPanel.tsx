"use client";
import { useRef, useState } from "react";
import {
  setLuckyComboStripUrl,
  uploadLuckyComboStripMedia,
} from "@/app/settings/lucky-gifts/actions";
import { publicMediaUrl } from "@/lib/media-url";
import { Loader2, ImageIcon } from "lucide-react";

type StripKind = "lucky" | "lucky_pro" | "lucky_tap" | "lucky_pro_tap";

function Slot({
  title,
  hint,
  url,
  variant,
  emptyLabel,
  clearLabel,
  onSaved,
}: {
  title: string;
  hint: string;
  url: string;
  variant: StripKind;
  emptyLabel: string;
  clearLabel: string;
  onSaved: (next: string) => void;
}) {
  const inputRef = useRef<HTMLInputElement | null>(null);
  const [busy, setBusy] = useState(false);
  const [local, setLocal] = useState(url);
  const preview = publicMediaUrl(local.trim());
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
          <a href={preview} target="_blank" rel="noreferrer" className="block h-full w-full">
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img src={preview} alt="" className="h-full w-full object-contain" />
          </a>
        ) : preview && isSvga ? (
          <span className="text-[10px] font-mono text-white/40">SVGA uploaded</span>
        ) : (
          <span className="text-[10px] text-white/30">{emptyLabel}</span>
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
            {clearLabel}
          </button>
        ) : null}
      </div>
    </div>
  );
}

export function LuckyComboStripPanel({
  luckyUrl,
  luckyProUrl,
  tapLuckyUrl,
  tapLuckyProUrl,
}: {
  luckyUrl: string;
  luckyProUrl: string;
  tapLuckyUrl: string;
  tapLuckyProUrl: string;
}) {
  const [, setLucky] = useState(luckyUrl);
  const [, setPro] = useState(luckyProUrl);
  const [, setTapLucky] = useState(tapLuckyUrl);
  const [, setTapPro] = useState(tapLuckyProUrl);
  return (
    <section className="space-y-8">
      <header className="flex items-start gap-3">
        <div className="w-10 h-10 rounded-xl bg-amber-500/15 border border-amber-500/20 flex items-center justify-center text-amber-400">
          <ImageIcon size={18} />
        </div>
        <div>
          <h2 className="text-lg font-black tracking-tight">Lucky center strips</h2>
          <p className="text-xs text-white/45 mt-1 max-w-2xl">
            Two different bars. Upload each separately. Count-reached SVGAs (x5, x10…) stay
            full-screen and are not these strips.
          </p>
        </div>
      </header>

      <div className="space-y-3">
        <h3 className="text-sm font-black text-white/80">Tap combo (no win)</h3>
        <p className="text-xs text-white/40 max-w-2xl">
          Center bar while they keep tapping with no bonus yet. Shows x1 x2 x3 — no +amount.
          The send button still shows x1 x2 as well. Empty = this bar stays hidden.
        </p>
        <div className="grid md:grid-cols-2 gap-4">
          <Slot
            title="Lucky — tap"
            hint="Shown on Lucky taps until a bonus pays."
            url={tapLuckyUrl}
            variant="lucky_tap"
            emptyLabel="Hidden until you upload"
            clearLabel="Clear (hide)"
            onSaved={setTapLucky}
          />
          <Slot
            title="Lucky Pro — tap"
            hint="Optional. Empty uses the Lucky tap strip."
            url={tapLuckyProUrl}
            variant="lucky_pro_tap"
            emptyLabel="Uses Lucky tap strip"
            clearLabel="Clear"
            onSaved={setTapPro}
          />
        </div>
      </div>

      <div className="space-y-3">
        <h3 className="text-sm font-black text-white/80">Bonus win (already uploaded)</h3>
        <p className="text-xs text-white/40 max-w-2xl">
          Center bar only when a Lucky / Lucky Pro bonus is paid back. Right side shows
          +amount (whatever the server returned). Empty = bundled bar.
        </p>
        <div className="grid md:grid-cols-2 gap-4">
          <Slot
            title="Lucky — win"
            hint="Used for Lucky bonus wins. Lucky Pro falls back here if empty."
            url={luckyUrl}
            variant="lucky"
            emptyLabel="Bundled bar (bonuspatti.webp)"
            clearLabel="Use bundled"
            onSaved={setLucky}
          />
          <Slot
            title="Lucky Pro — win"
            hint="Optional. Empty uses the Lucky win strip."
            url={luckyProUrl}
            variant="lucky_pro"
            emptyLabel="Uses Lucky win strip"
            clearLabel="Clear"
            onSaved={setPro}
          />
        </div>
      </div>
    </section>
  );
}
