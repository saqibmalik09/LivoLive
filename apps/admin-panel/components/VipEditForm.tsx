"use client";
import { useState } from "react";
import { useRouter } from "next/navigation";
import { createVipPlan, updateVipPlan } from "@/app/settings/vip/actions";
import { saveVipPackageAssets, uploadVipPackageFile } from "@/app/settings/vip/package-actions";
import {
  emptyVipPackageAssets,
  type VipPackageAssets,
  type VipPackageUploadKind,
} from "@/app/settings/vip/package-types";
import { CdnImg } from "@/components/CdnImg";
import { SvgaPreview } from "@/components/SvgaPreview";
import { Save, Loader2, CheckCircle2, Upload } from "lucide-react";

interface VipEditFormProps {
  plan?: Record<string, unknown> | null;
  mode?: "edit" | "create";
  nextLevel?: number;
  packageAssets?: VipPackageAssets;
}

const FEATURE_LABELS: Record<string, string> = {
  has_vip_title: "VIP Title Display",
  has_exclusive_frame: "Exclusive Avatar Frame",
  has_chat_bubble: "Custom Chat Bubble",
  has_entrance_show: "Entrance Animation",
  has_distinguished_card: "Distinguished Profile Card",
  has_room_priority: "Room Entry Priority",
  has_free_family: "Free Family Creation",
  has_anti_blocking: "Anti-Blocking Shield",
  has_kicking_defence: "Kick Defence",
  has_refuse_strangers: "Refuse Stranger Messages",
};

const PACKAGE_FIELDS: Array<{
  key: keyof VipPackageAssets;
  label: string;
  hint: string;
  accept: string;
  preview: "image" | "svga";
  uploadKind: VipPackageUploadKind;
}> = [
  {
    key: "badge_url",
    label: "Badge",
    hint: "Shown next to the VIP name in rooms and profile.",
    accept: "image/png,image/jpeg,image/webp,image/gif,image/svg+xml,.svga",
    preview: "image",
    uploadKind: "shop",
  },
  {
    key: "frame_image_url",
    label: "Frame image",
    hint: "Avatar frame preview.",
    accept: "image/png,image/jpeg,image/webp,image/gif,image/svg+xml",
    preview: "image",
    uploadKind: "shop",
  },
  {
    key: "frame_svga_url",
    label: "Frame animation",
    hint: "SVGA / GIF worn on the avatar.",
    accept: "image/gif,image/webp,.svga,.json,video/mp4,video/webm",
    preview: "svga",
    uploadKind: "shop",
  },
  {
    key: "medal_image_url",
    label: "Medal",
    hint: "VIP medal on the profile.",
    accept: "image/png,image/jpeg,image/webp,image/gif,image/svg+xml,.svga",
    preview: "image",
    uploadKind: "shop",
  },
  {
    key: "title_image_url",
    label: "VIP title",
    hint: "Title badge for this level.",
    accept: "image/png,image/jpeg,image/webp,image/gif,image/svg+xml,.svga",
    preview: "image",
    uploadKind: "shop",
  },
  {
    key: "bubble_image_url",
    label: "Chat bubble image",
    hint: "Live comment bubble.",
    accept: "image/png,image/jpeg,image/webp,image/gif,image/svg+xml",
    preview: "image",
    uploadKind: "shop",
  },
  {
    key: "bubble_svga_url",
    label: "Chat bubble animation",
    hint: "Optional SVGA bubble.",
    accept: "image/gif,image/webp,.svga",
    preview: "svga",
    uploadKind: "shop",
  },
  {
    key: "entrance_image_url",
    label: "Entrance image",
    hint: "Entry banner still.",
    accept: "image/png,image/jpeg,image/webp,image/gif,image/svg+xml",
    preview: "image",
    uploadKind: "shop",
  },
  {
    key: "entrance_svga_url",
    label: "Entrance animation",
    hint: "SVGA played when this VIP enters a room.",
    accept: "image/gif,image/webp,.svga,.json,video/mp4,video/webm",
    preview: "svga",
    uploadKind: "shop",
  },
  {
    key: "card_image_url",
    label: "Profile card image",
    hint: "Profile card background.",
    accept: "image/png,image/jpeg,image/webp,image/gif,image/svg+xml",
    preview: "image",
    uploadKind: "shop",
  },
  {
    key: "card_svga_url",
    label: "Profile card animation",
    hint: "Optional SVGA profile card.",
    accept: "image/gif,image/webp,.svga",
    preview: "svga",
    uploadKind: "shop",
  },
  {
    key: "listing_bg_url",
    label: "Listing banner",
    hint: "VIP Center card art for this level.",
    accept: "image/png,image/jpeg,image/webp,image/gif",
    preview: "image",
    uploadKind: "ui",
  },
  {
    key: "title_url",
    label: "VIP Center title art",
    hint: "Title image on the VIP Center page.",
    accept: "image/png,image/jpeg,image/webp,image/gif",
    preview: "image",
    uploadKind: "ui",
  },
  {
    key: "divider_url",
    label: "Privilege divider",
    hint: "Divider art on the VIP Center page.",
    accept: "image/png,image/jpeg,image/webp,image/gif",
    preview: "image",
    uploadKind: "ui",
  },
  {
    key: "mic_wave_url",
    label: "Mic speaking wave",
    hint: "SVGA, SVG, or GIF behind the normal speaking waves.",
    accept: "image/png,image/jpeg,image/webp,image/gif,image/svg+xml,.svga",
    preview: "svga",
    uploadKind: "mic_wave",
  },
];

function isSvgaUrl(url: string) {
  return /\.(svga|json|mp4|webm)(\?|$)/i.test(url);
}

export function VipEditForm({
  plan = null,
  mode = "edit",
  nextLevel = 7,
  packageAssets,
}: VipEditFormProps) {
  const router = useRouter();
  const creating = mode === "create";
  const [loading, setLoading] = useState(false);
  const [success, setSuccess] = useState(false);
  const [uploading, setUploading] = useState("");
  const [error, setError] = useState("");
  const [assets, setAssets] = useState<VipPackageAssets>({
    ...emptyVipPackageAssets(),
    ...(packageAssets ?? {}),
    badge_url: creating
      ? packageAssets?.badge_url || ""
      : packageAssets?.badge_url ||
        (typeof plan?.image_url === "string" ? plan.image_url : ""),
  });
  const [nameColor, setNameColor] = useState(
    typeof plan?.name_color === "string" ? plan.name_color : "",
  );
  const pickerValue = /^#[0-9a-fA-F]{6}$/.test(nameColor.trim())
    ? nameColor.trim()
    : "#FFFFFF";

  async function uploadAsset(
    key: keyof VipPackageAssets,
    file: File | undefined,
    kind: VipPackageUploadKind,
  ) {
    if (!file) return;
    setUploading(key);
    setError("");
    const fd = new FormData();
    fd.append("file", file);
    const uploaded = await uploadVipPackageFile(fd, kind);
    setUploading("");
    if (!uploaded.success || !uploaded.url) {
      setError(uploaded.error || "Upload failed");
      return;
    }
    setAssets((prev) => ({ ...prev, [key]: uploaded.url }));
  }

  async function handleSubmit(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    setLoading(true);
    setSuccess(false);
    setError("");
    const formData = new FormData(e.currentTarget);
    const data: Record<string, string | number | boolean | null> = {
      name: formData.get("name") as string,
      price_coins: parseInt(formData.get("price_coins") as string, 10),
      duration_days: parseInt(formData.get("duration_days") as string, 10),
      name_color: nameColor,
      badge_url: assets.badge_url,
    };
    Object.keys(FEATURE_LABELS).forEach((key) => {
      data[key] = formData.get(key) === "on";
    });
    if (assets.frame_image_url || assets.frame_svga_url) data.has_exclusive_frame = true;
    if (assets.bubble_image_url || assets.bubble_svga_url) data.has_chat_bubble = true;
    if (assets.entrance_image_url || assets.entrance_svga_url) data.has_entrance_show = true;
    if (assets.title_image_url) data.has_vip_title = true;
    if (assets.card_image_url || assets.card_svga_url) data.has_distinguished_card = true;

    const level = creating
      ? parseInt(formData.get("level") as string, 10)
      : Number(plan?.level) || 0;

    if (creating) {
      data.level = level;
      const res = await createVipPlan(data);
      if (!res.success) {
        setLoading(false);
        alert("Error: " + res.error);
        return;
      }
      const saved = await saveVipPackageAssets(level, assets);
      setLoading(false);
      if (!saved.success) {
        alert("VIP created, but assets failed: " + saved.error);
      }
      router.push(`/settings/vip/${res.id}`);
      router.refresh();
      return;
    }

    const res = await updateVipPlan(String(plan?.id ?? ""), data);
    if (!res.success) {
      setLoading(false);
      alert("Error: " + res.error);
      return;
    }
    const saved = await saveVipPackageAssets(level, assets);
    setLoading(false);
    if (!saved.success) {
      alert("Plan saved, but assets failed: " + saved.error);
      return;
    }
    setSuccess(true);
    setTimeout(() => setSuccess(false), 3000);
    router.refresh();
  }

  return (
    <form onSubmit={handleSubmit} className="space-y-12">
      <div className="grid grid-cols-1 lg:grid-cols-3 gap-8">
        <div className="lg:col-span-1 space-y-8">
          <div className="glass-card space-y-6">
            <h3 className="text-sm font-black uppercase tracking-widest text-amber-500">
              Core Configuration
            </h3>

            <div className="space-y-4">
              {creating ? (
                <div className="space-y-2">
                  <label className="text-[10px] font-bold uppercase text-white/30 tracking-widest px-1">
                    Level
                  </label>
                  <input
                    required
                    type="number"
                    name="level"
                    min={1}
                    max={20}
                    defaultValue={nextLevel}
                    className="w-full bg-black/40 border border-white/10 rounded-2xl px-5 py-4 focus:outline-none focus:border-amber-500/50 transition-all"
                  />
                </div>
              ) : null}

              <div className="space-y-2">
                <label className="text-[10px] font-bold uppercase text-white/30 tracking-widest px-1">
                  Tier Name
                </label>
                <input
                  required
                  name="name"
                  defaultValue={typeof plan?.name === "string" ? plan.name : ""}
                  className="w-full bg-black/40 border border-white/10 rounded-2xl px-5 py-4 focus:outline-none focus:border-amber-500/50 transition-all"
                />
              </div>

              <div className="space-y-2">
                <label className="text-[10px] font-bold uppercase text-white/30 tracking-widest px-1">
                  Price (Coins)
                </label>
                <input
                  required
                  type="number"
                  name="price_coins"
                  min={0}
                  defaultValue={
                    typeof plan?.price_coins === "number" ? plan.price_coins : 0
                  }
                  className="w-full bg-black/40 border border-white/10 rounded-2xl px-5 py-4 focus:outline-none focus:border-amber-500/50 transition-all"
                />
              </div>

              <div className="space-y-2">
                <label className="text-[10px] font-bold uppercase text-white/30 tracking-widest px-1">
                  Duration (Days)
                </label>
                <input
                  required
                  type="number"
                  name="duration_days"
                  min={1}
                  defaultValue={
                    typeof plan?.duration_days === "number"
                      ? plan.duration_days
                      : 30
                  }
                  className="w-full bg-black/40 border border-white/10 rounded-2xl px-5 py-4 focus:outline-none focus:border-amber-500/50 transition-all"
                />
              </div>

              <div className="space-y-2">
                <label className="text-[10px] font-bold uppercase text-white/30 tracking-widest px-1">
                  Name color
                </label>
                <p className="text-[11px] text-white/40 px-1 leading-relaxed">
                  Leave empty to keep the current name color. Use # or rgb, for
                  example #FFD700 or rgb(255, 215, 0). Users with this VIP show
                  their full name in this color across the app.
                </p>
                <div className="flex items-center gap-3">
                  <input
                    type="color"
                    value={pickerValue}
                    onChange={(event) => setNameColor(event.target.value.toUpperCase())}
                    className="h-14 w-14 rounded-2xl border border-white/10 bg-black/40 p-1"
                    aria-label="Pick name color"
                  />
                  <input
                    name="name_color"
                    value={nameColor}
                    onChange={(event) => setNameColor(event.target.value)}
                    placeholder="#FFD700"
                    className="w-full bg-black/40 border border-white/10 rounded-2xl px-5 py-4 focus:outline-none focus:border-amber-500/50 transition-all"
                  />
                </div>
                <p
                  className="px-1 text-sm font-bold"
                  style={{ color: nameColor.trim() || undefined }}
                >
                  {(typeof plan?.name === "string" && plan.name) || "Preview name"}
                </p>
              </div>
            </div>
          </div>

          <button
            disabled={loading || Boolean(uploading)}
            className="w-full py-5 bg-amber-500 hover:bg-amber-400 text-black font-black rounded-2xl transition-all flex items-center justify-center gap-3 disabled:opacity-50"
          >
            {loading ? (
              <Loader2 size={24} className="animate-spin" />
            ) : success ? (
              <CheckCircle2 size={24} />
            ) : (
              <Save size={24} />
            )}
            {success ? "Changes Saved!" : creating ? "Create VIP" : "Update Plan"}
          </button>
        </div>

        <div className="lg:col-span-2 space-y-8">
          <div className="glass-card space-y-6">
            <div>
              <h3 className="text-sm font-black uppercase tracking-widest text-amber-500">
                VIP package assets
              </h3>
              <p className="text-white/50 mt-2 text-sm">
                Upload this VIP’s badge, frame, medal, title, bubble, entrance,
                profile card, VIP Center art, and mic wave here. These files stay
                with this package.
              </p>
            </div>
            {error ? (
              <div className="rounded-2xl border border-rose-500/30 bg-rose-500/10 px-4 py-3 text-sm text-rose-200">
                {error}
              </div>
            ) : null}
            <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
              {PACKAGE_FIELDS.map((field) => {
                const value = assets[field.key];
                return (
                  <div key={field.key} className="space-y-2 rounded-2xl bg-white/5 border border-white/5 p-4">
                    <label className="text-[10px] font-bold uppercase tracking-widest text-white/30">
                      {field.label}
                    </label>
                    <p className="text-[11px] text-white/40">{field.hint}</p>
                    <div className="flex gap-2">
                      <input
                        value={value}
                        onChange={(e) =>
                          setAssets((prev) => ({ ...prev, [field.key]: e.target.value }))
                        }
                        placeholder="https://..."
                        className="flex-1 bg-black/40 border border-white/10 rounded-xl px-3 py-2 text-sm focus:outline-none focus:border-amber-500/50"
                      />
                      <label className="inline-flex cursor-pointer items-center gap-2 rounded-xl border border-white/10 px-3 py-2 text-xs font-bold text-white/70 hover:border-amber-500/40">
                        {uploading === field.key ? (
                          <Loader2 size={14} className="animate-spin" />
                        ) : (
                          <Upload size={14} />
                        )}
                        Upload
                        <input
                          type="file"
                          accept={field.accept}
                          className="hidden"
                          onChange={(e) => {
                            void uploadAsset(
                              field.key,
                              e.target.files?.[0],
                              field.uploadKind,
                            );
                            e.target.value = "";
                          }}
                        />
                      </label>
                    </div>
                    {value ? (
                      field.preview === "svga" && isSvgaUrl(value) ? (
                        <SvgaPreview
                          src={value}
                          className="h-24 w-24 rounded-xl bg-black/40"
                        />
                      ) : (
                        <CdnImg
                          src={value}
                          alt=""
                          className="h-20 w-full rounded-xl object-contain bg-black/40"
                        />
                      )
                    ) : null}
                  </div>
                );
              })}
            </div>
          </div>

          <div className="glass-card">
            <h3 className="text-sm font-black uppercase tracking-widest text-blue-400 mb-8">
              Feature Entitlements
            </h3>
            <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
              {Object.entries(FEATURE_LABELS).map(([key, label]) => (
                <div
                  key={key}
                  className="flex items-center justify-between p-4 rounded-2xl bg-white/5 border border-white/5 hover:border-white/10 transition-colors"
                >
                  <span className="text-xs font-bold text-white/80">{label}</span>
                  <label className="relative inline-flex items-center cursor-pointer">
                    <input
                      type="checkbox"
                      name={key}
                      defaultChecked={plan?.[key] === true}
                      className="sr-only peer"
                    />
                    <div className="w-11 h-6 bg-white/10 peer-focus:outline-none rounded-full peer peer-checked:after:translate-x-full peer-checked:after:border-white after:content-[''] after:absolute after:top-[2px] after:left-[2px] after:bg-white/40 after:border-white/10 after:border after:rounded-full after:h-5 after:w-5 after:transition-all peer-checked:bg-blue-600 peer-checked:after:bg-white peer-checked:after:border-transparent"></div>
                  </label>
                </div>
              ))}
            </div>
          </div>

          <div className="glass-card bg-red-500/5 border-red-500/20">
            <p className="text-[10px] font-black uppercase text-red-400 tracking-widest mb-2">
              Notice
            </p>
            <p className="text-xs text-red-400/60 leading-relaxed">
              Certain features defined in the database (Rare Vehicle, Mic Emojis, etc.) have been
              hidden because they are currently disabled in the Flutter application.
            </p>
          </div>
        </div>
      </div>
    </form>
  );
}
