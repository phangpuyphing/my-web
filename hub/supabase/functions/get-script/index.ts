import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || Deno.env.get("SB_SECRET_KEY")!;
const BUCKET = Deno.env.get("PAID_BUCKET") || "paid-scripts";
const TICKET_DIR = "tickets";
const TICKET_TTL_MS = 10 * 60 * 1000;

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "GET, OPTIONS",
};

const encoder = new TextEncoder();

function reply(body: string, status = 200) {
  return new Response(body, {
    status,
    headers: {
      ...cors,
      "Content-Type": "text/plain; charset=utf-8",
      "Cache-Control": "no-store",
    },
  });
}

function replyJson(value: unknown, status = 200) {
  return new Response(JSON.stringify(value), {
    status,
    headers: {
      ...cors,
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "no-store",
    },
  });
}

function safeFile(name: string) {
  return /^[A-Za-z0-9][A-Za-z0-9._-]{0,80}$/.test(name) && !name.includes("..");
}

function loaderForUrl(target: string) {
  return `loadstring(game:HttpGet(${JSON.stringify(target)}))()`;
}

async function downloadSource(admin: any, scriptId: string, file: string) {
  const first = await admin.storage.from(BUCKET).download(file);
  if (!first.error && first.data) {
    const text = await first.data.text();
    if (text.trim()) return text;
  }
  // Scripts started in the free/ folder before being switched to paid.
  if (file === `${scriptId}.lua`) {
    const alt = await admin.storage.from(BUCKET).download(`free/${scriptId}.lua`);
    if (!alt.error && alt.data) {
      const text = await alt.data.text();
      if (text.trim()) return text;
    }
  }
  return null;
}

async function sha256Hex(value: string) {
  const digest = await crypto.subtle.digest("SHA-256", encoder.encode(value));
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

async function issueTicket(admin: any, record: Record<string, unknown>) {
  const raw = Array.from(crypto.getRandomValues(new Uint8Array(24)))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
  const path = `${TICKET_DIR}/${await sha256Hex(raw)}.json`;
  const up = await admin.storage.from(BUCKET).upload(
    path,
    encoder.encode(JSON.stringify(record)),
    { contentType: "application/json", upsert: false, cacheControl: "0" },
  );
  if (up.error) return null;
  return raw;
}

async function burnTicket(admin: any, raw: string) {
  if (!/^[a-f0-9]{32,128}$/i.test(raw)) return null;
  const path = `${TICKET_DIR}/${await sha256Hex(raw)}.json`;
  const { data: blob, error } = await admin.storage.from(BUCKET).download(path);
  if (error || !blob) return null;
  // Burn before releasing the source so a second fetch cannot reuse it.
  const rm = await admin.storage.from(BUCKET).remove([path]);
  if (rm.error) return null;
  let rec: any = null;
  try {
    rec = JSON.parse(await blob.text());
  } catch {
    return null;
  }
  if (!rec || typeof rec.s !== "string" || typeof rec.e !== "number") return null;
  if (rec.e < Date.now()) return null;
  return rec;
}

serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "GET") return reply("method not allowed", 405);

  const url = new URL(req.url);
  const scriptId = (url.searchParams.get("script") || "").trim();
  const token = (url.searchParams.get("token") || "").trim();
  if (!scriptId) return reply("missing params", 400);
  if (!/^[a-z0-9][a-z0-9_-]{0,63}$/i.test(scriptId)) return reply("invalid script", 400);

  const admin = createClient(SUPABASE_URL, SERVICE_KEY, { auth: { persistSession: false } });

  // One-time execution ticket: consumed on first fetch, gone on the second.
  const ticket = (url.searchParams.get("ticket") || "").trim();
  if (ticket) {
    const rec = await burnTicket(admin, ticket);
    if (!rec || rec.k !== "paid") return reply("ticket invalid or used", 403);
    if (rec.s !== scriptId) return reply("ticket mismatch", 403);
    const file = typeof rec.f === "string" ? rec.f : "";
    if (!safeFile(file)) return reply("invalid file", 400);
    const source = await downloadSource(admin, scriptId, file);
    if (!source) return reply("script not found", 404);
    const who = typeof rec.w === "string" && rec.w ? rec.w : "member";
    const stamp = `-- IPUY HUB license: ${who} - ${new Date().toISOString()}\n`;
    return reply(stamp + source);
  }

  let userId: string | null = null;
  let userEmail: string | null = null;
  if (token) {
    const { data: userData, error } = await admin.auth.getUser(token);
    if (!error && userData && userData.user) {
      userId = userData.user.id;
      userEmail = userData.user.email || null;
    }
  }

  const { data: ov } = await admin
    .from("script_overrides")
    .select("file,free_from,free_until")
    .eq("script_id", scriptId)
    .maybeSingle();

  // Promo gratis (free_from..free_until) terbuka untuk semua tanpa login.
  // Token tetap dipakai kalau ada supaya admin/VIP/entitlement ikut dihitung.
  const now = Date.now();
  let promoAllowed = false;
  if (ov) {
    const from = ov.free_from ? Date.parse(ov.free_from) : NaN;
    const until = ov.free_until ? Date.parse(ov.free_until) : NaN;
    if (!isNaN(until) && now <= until && (isNaN(from) || now >= from)) promoAllowed = true;
  }

  let allowed = promoAllowed;
  if (!allowed) {
    if (!userId) return reply(token ? "forbidden" : "unauthorized", token ? 403 : 401);
    const { data: prof } = await admin
      .from("profiles")
      .select("is_admin,is_vip")
      .eq("id", userId)
      .maybeSingle();
    if (prof && (prof.is_admin || prof.is_vip)) allowed = true;
  }

  if (!allowed) {
    if (!userId) return reply("unauthorized", 401);
    const { data: ent } = await admin
      .from("entitlements")
      .select("script_id")
      .eq("user_id", userId)
      .eq("script_id", scriptId)
      .maybeSingle();
    allowed = !!ent;
  }

  if (!allowed) {
    if ((url.searchParams.get("action") || "") === "ticket") {
      return replyJson({ error: "Akses script ini belum aktif." }, 403);
    }
    return reply("forbidden", 403);
  }

  const file = (ov && ov.file ? String(ov.file) : scriptId + ".lua").trim();
  if (!safeFile(file)) return reply("invalid file", 400);

  const who = userId
    ? `${String(userEmail || userId).replace(/[\r\n]/g, " ").slice(0, 120)} (${userId})`
    : "promo public";

  if ((url.searchParams.get("action") || "") === "ticket") {
    const raw = await issueTicket(admin, {
      s: scriptId,
      f: file,
      w: who,
      k: "paid",
      e: Date.now() + TICKET_TTL_MS,
    });
    if (!raw) return replyJson({ error: "ticket unavailable" }, 500);
    const base = `${SUPABASE_URL.replace(/\/$/, "")}/functions/v1/get-script`;
    const ticketUrl = `${base}?script=${encodeURIComponent(scriptId)}&ticket=${encodeURIComponent(raw)}`;
    return replyJson({ loader: loaderForUrl(ticketUrl), expires: Date.now() + TICKET_TTL_MS });
  }

  // Legacy direct mode for cached clients; expires with the user's JWT.
  const source = await downloadSource(admin, scriptId, file);
  if (!source) return reply("script not found", 404);
  const stamp = `-- IPUY HUB license: ${who} - ${new Date().toISOString()}\n`;
  return reply(stamp + source);
});
