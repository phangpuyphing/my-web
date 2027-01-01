import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || Deno.env.get("SB_SECRET_KEY")!;
const BUCKET = Deno.env.get("PAID_BUCKET") || "paid-scripts";
const TICKET_DIR = "tickets";
const TICKET_LOCK_DIR = "ticket-locks";
const AUDIT_DIR = "audit-logs";
const TICKET_TTL_MS = 180 * 1000;
const BUILD_TAG = "2027-01-01-obfvariants";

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
      "X-Hub-Build": BUILD_TAG,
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
      "X-Hub-Build": BUILD_TAG,
    },
  });
}

function safeFile(name: string) {
  return /^[A-Za-z0-9][A-Za-z0-9._-]{0,80}$/.test(name) && !name.includes("..");
}

function loaderForUrl(target: string) {
  return `loadstring(game:HttpGet(${JSON.stringify(target)}))()`;
}

// Matches hub/auth.js notExpired: null means lifetime / no expiry set.
function notExpired(iso: string | null | undefined) {
  if (!iso) return true;
  const t = Date.parse(iso);
  return Number.isNaN(t) ? true : t > Date.now();
}

async function downloadSource(admin: any, file: string) {
  // Paid builds never fall back to the free/ prefix; free-gate owns that path.
  if (!safeFile(file) || file.startsWith("free/") || file.startsWith("tickets/")) return null;
  const first = await admin.storage.from(BUCKET).download(file);
  if (!first.error && first.data) {
    const text = await first.data.text();
    if (text.trim()) return text;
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

// Atomic single-use ticket: the create-if-absent lock (upsert:false) is won by
// exactly one request even when two fetches race in parallel.
async function burnTicket(admin: any, raw: string) {
  if (!/^[a-f0-9]{32,128}$/i.test(raw)) return null;
  const hash = await sha256Hex(raw);
  const lockPath = `${TICKET_LOCK_DIR}/${hash}.lock`;
  const lock = await admin.storage.from(BUCKET).upload(
    lockPath,
    encoder.encode(String(Date.now())),
    { contentType: "text/plain", upsert: false, cacheControl: "0" },
  );
  if (lock.error) return null;

  const path = `${TICKET_DIR}/${hash}.json`;
  const { data: blob, error } = await admin.storage.from(BUCKET).download(path);
  if (error || !blob) return null;
  await admin.storage.from(BUCKET).remove([path]);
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

// Best-effort cleanup of stale ticket locks (>15 min, past ticket TTL).
async function cleanupTicketLocks(admin: any) {
  try {
    const { data, error } = await admin.storage.from(BUCKET).list(TICKET_LOCK_DIR, {
      limit: 100,
      sortBy: { column: "created_at", order: "asc" },
    });
    if (error || !Array.isArray(data) || !data.length) return;
    const cutoff = Date.now() - 15 * 60 * 1000;
    const stale = data
      .filter((o: any) => o && o.name && Date.parse(o.created_at || "") < cutoff)
      .map((o: any) => `${TICKET_LOCK_DIR}/${o.name}`);
    if (stale.length) await admin.storage.from(BUCKET).remove(stale);
  } catch {
    // never block ticket issuing on housekeeping
  }
}

async function writeAudit(admin: any, entry: Record<string, unknown>) {
  try {
    const stamp = new Date().toISOString().replace(/[:.]/g, "-");
    const who = String(entry.uid || "unknown").replace(/[^A-Za-z0-9_-]/g, "").slice(0, 40);
    const sid = String(entry.script || "unknown").replace(/[^A-Za-z0-9_-]/g, "").slice(0, 40);
    const rnd = crypto.getRandomValues(new Uint8Array(4)).reduce((a, b) => a + b.toString(16).padStart(2, "0"), "");
    const path = `${AUDIT_DIR}/${stamp}_${who}_${sid}_${rnd}.json`;
    await admin.storage.from(BUCKET).upload(path, encoder.encode(JSON.stringify(entry)), {
      contentType: "application/json",
      upsert: false,
      cacheControl: "0",
    });
  } catch {
    // audit failure must never leak or block source delivery path logic
  }
}

// Mirrors hub/auth.js loadProfile + isVipActive/hasAccess so UI and server agree.
async function checkTierAccess(admin: any, userId: string) {
  const [profRes, subRes] = await Promise.all([
    admin
      .from("profiles")
      .select("is_admin,is_vip,is_vvip,vvip_expires_at,vvip_plan")
      .eq("id", userId)
      .maybeSingle(),
    admin
      .from("subscriptions")
      .select("tier,plan,expires_at")
      .eq("user_id", userId)
      .order("created_at", { ascending: false })
      .limit(50),
  ]);
  const prof = profRes && profRes.data;
  if (!prof) return { admin: false, tier: false };

  const plan = String(prof.vvip_plan || "");
  const vipPrefix = /^VIP:/i.test(plan);
  let vipExpiresAt = vipPrefix ? (prof.vvip_expires_at || null) : null;
  let vvipExpiresAt = !vipPrefix && prof.vvip_expires_at ? prof.vvip_expires_at : null;

  const subs = subRes && subRes.data;
  if (Array.isArray(subs)) {
    const latest: Record<string, any> = {};
    for (const s of subs) {
      if (s && s.tier && !latest[s.tier]) latest[s.tier] = s;
    }
    if (latest.vip) vipExpiresAt = latest.vip.expires_at || vipExpiresAt;
    if (latest.vvip) vvipExpiresAt = latest.vvip.expires_at || vvipExpiresAt;
  }

  const isAdmin = !!prof.is_admin;
  const isVvipActive = !!prof.is_vvip && notExpired(vvipExpiresAt);
  const isVipActive = (!!prof.is_vip && notExpired(vipExpiresAt)) || isVvipActive;
  return { admin: isAdmin, tier: isAdmin || isVipActive };
}

serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: { ...cors, "X-Hub-Build": BUILD_TAG } });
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
    const variant = typeof rec.v === "number" ? rec.v : 0;
    if (!safeFile(file) || !file.startsWith("pv-") || !variant) return reply("invalid file", 400);

    // Kill-switch: only variants still marked active may be delivered.
    const { data: sv } = await admin
      .from("script_variants")
      .select("file_name,active")
      .eq("script_id", scriptId)
      .eq("variant_no", variant)
      .maybeSingle();
    if (!sv || !sv.active || sv.file_name !== file) return reply("variant revoked", 410);

    const source = await downloadSource(admin, file);
    if (!source) return reply("script not found", 404);
    const fwd = (req.headers.get("x-forwarded-for") || "").split(",")[0].trim();
    const ipHash = fwd ? (await sha256Hex(fwd)).slice(0, 16) : "";
    await writeAudit(admin, {
      kind: "paid_ticket_used",
      script: scriptId,
      variant,
      file,
      uid: typeof rec.u === "string" ? rec.u : null,
      ipHash,
      ua: String(req.headers.get("user-agent") || "").slice(0, 160),
      at: new Date().toISOString(),
    });
    return reply(source);
  }

  let userId: string | null = null;
  if (token) {
    const { data: userData, error } = await admin.auth.getUser(token);
    if (!error && userData && userData.user) {
      userId = userData.user.id;
    }
  }

  const { data: ov } = await admin
    .from("script_overrides")
    .select("file,free_from,free_until")
    .eq("script_id", scriptId)
    .maybeSingle();

  // Promo window only applies to a verified account; anonymous calls never get source.
  if (!userId) return reply(token ? "forbidden" : "unauthorized", token ? 403 : 401);

  const now = Date.now();
  let promoAllowed = false;
  if (ov) {
    const from = ov.free_from ? Date.parse(ov.free_from) : NaN;
    const until = ov.free_until ? Date.parse(ov.free_until) : NaN;
    if (!isNaN(until) && now <= until && (isNaN(from) || now >= from)) promoAllowed = true;
  }

  let allowed = promoAllowed;
  if (!allowed) {
    const tierAccess = await checkTierAccess(admin, userId);
    if (tierAccess.tier) allowed = true;
  }

  if (!allowed) {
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

  if ((url.searchParams.get("action") || "") !== "ticket") {
    return reply("one-time ticket required", 410);
  }

  const { data: allowedRate } = await admin.rpc("check_paid_ticket_rate", {
    p_uid: userId,
    p_script: scriptId,
  });
  if (allowedRate !== true) {
    return replyJson({ error: "Terlalu banyak permintaan tiket. Tunggu beberapa detik." }, 429);
  }

  // Fail closed: no active obfuscated variant means no source at all.
  const { data: variants, error: vErr } = await admin.rpc("pick_paid_variant", {
    p_uid: userId,
    p_script: scriptId,
  });
  const pick = Array.isArray(variants) ? variants[0] : null;
  if (vErr || !pick || !pick.variant_no || !safeFile(String(pick.file_name || ""))) {
    return replyJson({ error: "script variant unavailable" }, 503);
  }

  const raw = await issueTicket(admin, {
    s: scriptId,
    f: String(pick.file_name),
    v: Number(pick.variant_no),
    u: userId,
    k: "paid",
    e: Date.now() + TICKET_TTL_MS,
  });
  if (!raw) return replyJson({ error: "ticket unavailable" }, 500);
  if (Math.random() < 0.05) await cleanupTicketLocks(admin);
  const base = `${SUPABASE_URL.replace(/\/$/, "")}/functions/v1/get-script`;
  const ticketUrl = `${base}?script=${encodeURIComponent(scriptId)}&ticket=${encodeURIComponent(raw)}`;
  return replyJson({ loader: loaderForUrl(ticketUrl), expires: Date.now() + TICKET_TTL_MS });
});
