"use client";
import { useState } from "react";
import { useRouter } from "next/navigation";
import { createVipPlan, updateVipPlan } from "@/app/settings/vip/actions";
import { Save, Loader2, CheckCircle2 } from "lucide-react";

interface VipEditFormProps {
  plan?: Record<string, unknown> | null;
  mode?: "edit" | "create";
  nextLevel?: number;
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

export function VipEditForm({
  plan = null,
  mode = "edit",
  nextLevel = 7,
}: VipEditFormProps) {
  const router = useRouter();
  const creating = mode === "create";
  const [loading, setLoading] = useState(false);
  const [success, setSuccess] = useState(false);
  const [nameColor, setNameColor] = useState(
    typeof plan?.name_color === "string" ? plan.name_color : "",
  );
  const pickerValue = /^#[0-9a-fA-F]{6}$/.test(nameColor.trim())
    ? nameColor.trim()
    : "#FFFFFF";

  async function handleSubmit(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    setLoading(true);
    setSuccess(false);
    const formData = new FormData(e.currentTarget);
    const data: Record<string, string | number | boolean | null> = {
      name: formData.get("name") as string,
      price_coins: parseInt(formData.get("price_coins") as string, 10),
      duration_days: parseInt(formData.get("duration_days") as string, 10),
      name_color: nameColor,
    };
    Object.keys(FEATURE_LABELS).forEach((key) => {
      data[key] = formData.get(key) === "on";
    });

    if (creating) {
      data.level = parseInt(formData.get("level") as string, 10);
      const res = await createVipPlan(data);
      setLoading(false);
      if (res.success) {
        router.push(`/settings/vip/${res.id}`);
        router.refresh();
        return;
      }
      alert("Error: " + res.error);
      return;
    }

    const res = await updateVipPlan(String(plan?.id ?? ""), data);
    setLoading(false);
    if (res.success) {
      setSuccess(true);
      setTimeout(() => setSuccess(false), 3000);
      router.refresh();
    } else {
      alert("Error: " + res.error);
    }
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
            disabled={loading}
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
