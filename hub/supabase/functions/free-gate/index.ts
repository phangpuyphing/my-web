// IPUY HUB - free script gate.
//
// POST {id} -> mint short-lived signed gate token, wrap unlock.html in the
// script's LootLabs link. unlock.html GET ?id&t&peek=1 verifies the gate token,
// claims its nonce once and returns a one-time loader ticket. The loader fetches
// ?id&x=<ticket>, which burns the ticket and streams Lua from the private bucket.

import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || Deno.env.get("SB_SECRET_KEY") || "";
const LOOT_API_TOKEN = Deno.env.get("LOOTLABS_API_TOKEN") || "";
const HMAC_KEY = Deno.env.get("FREE_GATE_SECRET") || "";
const SYNC_KEY = Deno.env.get("SYNC_KEY") || "";

const BUCKET = "paid-scripts";
const PREFIX = "free";
const TICKET_DIR = "tickets";
const GATE_LOCK_DIR = "gate-locks";
const UNLOCK_PAGE = "https://phangpuyphing.github.io/my-web/hub/unlock.html";
const TTL_MS = 30 * 60 * 1000;
const TICKET_TTL_MS = 10 * 60 * 1000;

const DEFAULT_FREE_LINK = "https://loot-link.com/s?kF2UgscT";

// Every catalog card can be switched to free from the admin panel; missing
// entries fall back to the default LootLabs campaign link.
const FREE_LINKS: Record<string, string> = {
  "ipuy-run-for-ugc": "https://loot-link.com/s?kF2UgscT",
  "ipuy-visual-changer": "https://lootdest.org/s?7hfTDLYA",
  "ipuy-fly-universal": "https://lootdest.org/s?FEpmQSI0",
  "ipuy-giftsplosion": "https://loot-link.com/s?FMcB6RkW",
  "ipuy-nba-event": "https://lootdest.org/s?OyUePzDm",
  "ipuy-pixelblade": "https://lootdest.org/s?Yfx49oGC",
  "ipuy-mir-free": "https://loot-link.com/s?iD2KuJha",
  "ipuy-cac-free-points": "https://loot-link.com/s?kF2UgscT",
  "ipuy-masak-free": "https://loot-link.com/s?kF2UgscT",
  "ipuy-stargirl-ugc": "https://loot-link.com/s?kF2UgscT",
  "ipuy-cats-free": "https://loot-link.com/s?kF2UgscT",
  "ipuy-telur-mega-free": "https://loot-link.com/s?kF2UgscT",
  "ipuy-pfa-sharks-free": "https://loot-link.com/s?kF2UgscT",
  "ipuy-wonder-chase": "https://loot-link.com/s?kF2UgscT",
  "ipuy-masak": DEFAULT_FREE_LINK,
  "ipuy-cats": DEFAULT_FREE_LINK,
  "ipuy-telur-mega": DEFAULT_FREE_LINK,
  "ipuy-bfa": DEFAULT_FREE_LINK,
  "ipuy-fapr": DEFAULT_FREE_LINK,
  "ipuy-ko": DEFAULT_FREE_LINK,
  "ipuy-pfa": DEFAULT_FREE_LINK,
  "ipuy-pfa-sharks": DEFAULT_FREE_LINK,
  "ipuy-gd": DEFAULT_FREE_LINK,
  "ipuy-avatar-ugc": DEFAULT_FREE_LINK,
  "ipuy-xmas": DEFAULT_FREE_LINK,
  "ipuy-cutafruit": DEFAULT_FREE_LINK,
  "ipuy-fz": DEFAULT_FREE_LINK,
  "ipuy-mir": DEFAULT_FREE_LINK,
  "ipuy-morgue": DEFAULT_FREE_LINK,
};

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-sync-key",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};

const encoder = new TextEncoder();

function replyText(body: string, status = 200) {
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

function loaderForUrl(target: string) {
  return `loadstring(game:HttpGet(${JSON.stringify(target)}))()`;
}

async function hmacHex(message: string) {
  const key = await crypto.subtle.importKey(
    "raw",
    encoder.encode(HMAC_KEY),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sig = await crypto.subtle.sign("HMAC", key, encoder.encode(message));
  return Array.from(new Uint8Array(sig)).map((b) => b.toString(16).padStart(2, "0")).join("");
}

function safeEqual(a: string, b: string) {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

async function makeToken(id: string) {
  const exp = Date.now() + TTL_MS;
  const nonce = crypto.randomUUID().replace(/-/g, "");
  const sig = await hmacHex(`${id}.${exp}.${nonce}`);
  return `${exp}.${nonce}.${sig}`;
}

async function verifyToken(id: string, token: string) {
  const parts = token.split(".");
  if (parts.length !== 3) return false;
  const [expRaw, nonce, sig] = parts;
  const exp = Number(expRaw);
  if (!Number.isFinite(exp) || exp < Date.now() || exp > Date.now() + TTL_MS + 60_000) return false;
  if (!/^[a-z0-9]{16,64}$/i.test(nonce)) return false;
  if (!/^[a-f0-9]{64}$/i.test(sig)) return false;
  const expected = await hmacHex(`${id}.${expRaw}.${nonce}`);
  return safeEqual(expected, sig);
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

// upsert:false acts as the create-if-absent lock for a gate token nonce.
async function claimGate(admin: any, nonce: string) {
  const path = `${GATE_LOCK_DIR}/${await sha256Hex(nonce)}.json`;
  const up = await admin.storage.from(BUCKET).upload(
    path,
    encoder.encode(JSON.stringify({ e: Date.now() + TTL_MS })),
    { contentType: "application/json", upsert: false, cacheControl: "0" },
  );
  return !up.error;
}

function cleanId(value: unknown) {
  return String(value == null ? "" : value).trim().toLowerCase();
}

async function createGateUrl(id: string) {
  const token = await makeToken(id);
  const destination = `${UNLOCK_PAGE}?id=${encodeURIComponent(id)}&t=${encodeURIComponent(token)}`;
  const upstream = await fetch("https://creators.lootlabs.gg/api/public/url_encryptor", {
    method: "POST",
    headers: {
      "Authorization": `Bearer ${LOOT_API_TOKEN}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({ destination_url: destination }),
  });
  if (!upstream.ok) return null;
  const payload = await upstream.json().catch(() => null);
  const data = payload && typeof payload.message === "string" ? payload.message : "";
  if (!data) return null;
  return `${FREE_LINKS[id]}&data=${data}`;
}

function safeFile(name: unknown) {
  return typeof name === "string" && /^[A-Za-z0-9][A-Za-z0-9._-]{0,80}$/.test(name);
}

async function loadLatestSource(id: string, admin: any) {
  // Free scripts live under free/<id>.lua; a paid script switched to free stays
  // in the bucket root (or its custom override file).
  const { data: row } = await admin
    .from("script_overrides")
    .select("file")
    .eq("script_id", id)
    .maybeSingle();
  const names = [`${PREFIX}/${id}.lua`, `${id}.lua`];
  if (row && safeFile(row.file)) names.unshift(row.file);
  for (const name of names) {
    const { data: blob, error } = await admin.storage.from(BUCKET).download(name);
    if (!error && blob) {
      const text = await blob.text();
      if (text.trim()) return text;
    }
  }
  try {
    const res = await fetch(
      `https://phangpuyphing.github.io/my-web/hub/scripts/${id}.lua?v=${Date.now()}`,
      { headers: { "Cache-Control": "no-cache" } },
    );
    if (res.ok) {
      const text = await res.text();
      if (text.trim()) return text;
    }
  } catch {
    // no fallback available
  }
  return null;
}

// Catalog default: paid scripts stay gated until an override sets paid=false.
const DEFAULT_PAID = new Set([
  "ipuy-masak",
  "ipuy-cats",
  "ipuy-telur-mega",
  "ipuy-bfa",
  "ipuy-fapr",
  "ipuy-ko",
  "ipuy-pfa",
  "ipuy-pfa-sharks",
  "ipuy-gd",
  "ipuy-avatar-ugc",
  "ipuy-xmas",
  "ipuy-cutafruit",
  "ipuy-fz",
  "ipuy-mir",
  "ipuy-morgue",
]);

// Admin toggle paid=true/false in script_overrides controls whether a card is gated.
async function freeBlocked(id: string) {
  const admin = createClient(SUPABASE_URL, SERVICE_KEY, { auth: { persistSession: false } });
  const { data, error } = await admin
    .from("script_overrides")
    .select("paid,price")
    .eq("script_id", id)
    .maybeSingle();
  if (error || !data) return DEFAULT_PAID.has(id);
  if (typeof data.paid === "boolean") return data.paid === true;
  if (data.price != null && data.price !== "") return Number(data.price) > 0;
  return DEFAULT_PAID.has(id);
}

async function serveLoader(id: string, token: string) {
  if (!FREE_LINKS[id]) return replyText("unknown script", 404);
  if (!HMAC_KEY || !SERVICE_KEY) return replyText("server not configured", 500);
  if (await freeBlocked(id)) return replyText("script berbayar - buka lewat hub", 403);
  if (!(await verifyToken(id, token))) return replyText("link expired - buka lewat halaman sponsor", 403);

  const admin = createClient(SUPABASE_URL, SERVICE_KEY, { auth: { persistSession: false } });
  const source = await loadLatestSource(id, admin);
  if (!source || !source.trim()) return replyText("script not found", 404);
  return replyText(`-- IPUY HUB free script: ${id} - ${new Date().toISOString()}\n${source}`);
}

async function servePeek(id: string, token: string) {
  if (!FREE_LINKS[id]) return replyJson({ error: "unknown script" }, 404);
  if (!HMAC_KEY || !SERVICE_KEY) return replyJson({ error: "server not configured" }, 500);
  if (await freeBlocked(id)) return replyJson({ error: "script berbayar - buka lewat hub" }, 403);
  if (!(await verifyToken(id, token))) {
    return replyJson({ error: "link expired - buka lewat halaman sponsor" }, 403);
  }
  const nonce = token.split(".")[1] || "";
  const admin = createClient(SUPABASE_URL, SERVICE_KEY, { auth: { persistSession: false } });
  if (!(await claimGate(admin, nonce))) {
    return replyJson({ error: "link sudah dipakai - buka ulang dari halaman sponsor" }, 403);
  }
  const ticket = await issueTicket(admin, {
    s: id,
    k: "free",
    e: Date.now() + TICKET_TTL_MS,
  });
  if (!ticket) return replyJson({ error: "ticket unavailable" }, 500);
  const base = `${SUPABASE_URL.replace(/\/$/, "")}/functions/v1/free-gate`;
  const target = `${base}?id=${encodeURIComponent(id)}&x=${encodeURIComponent(ticket)}`;
  return replyJson({ loader: loaderForUrl(target), expires: Date.now() + TICKET_TTL_MS });
}

async function serveTicket(id: string, raw: string) {
  if (!FREE_LINKS[id]) return replyText("unknown script", 404);
  if (!SERVICE_KEY) return replyText("server not configured", 500);
  if (await freeBlocked(id)) return replyText("script berbayar - buka lewat hub", 403);
  const admin = createClient(SUPABASE_URL, SERVICE_KEY, { auth: { persistSession: false } });
  const rec = await burnTicket(admin, raw);
  if (!rec || rec.k !== "free" || rec.s !== id) {
    return replyText("link expired - buka lewat halaman sponsor", 403);
  }
  const source = await loadLatestSource(id, admin);
  if (!source || !source.trim()) return replyText("script not found", 404);
  return replyText(`-- IPUY HUB free script: ${id} - ${new Date().toISOString()}\n${source}`);
}

async function syncFromPublic(ids: string[]) {
  const admin = createClient(SUPABASE_URL, SERVICE_KEY, { auth: { persistSession: false } });
  const result: Record<string, unknown> = {};
  for (const id of ids) {
    if (!FREE_LINKS[id]) {
      result[id] = "skip: not a free script";
      continue;
    }
    try {
      if (await freeBlocked(id)) {
        result[id] = "skip: paid";
        continue;
      }
      const res = await fetch(
        `https://phangpuyphing.github.io/my-web/hub/scripts/${id}.lua?v=${Date.now()}`,
        { headers: { "Cache-Control": "no-cache" } },
      );
      if (!res.ok) {
        result[id] = `fetch ${res.status}`;
        continue;
      }
      const bytes = new Uint8Array(await res.arrayBuffer());
      if (!bytes.length) {
        result[id] = "empty";
        continue;
      }
      const up = await admin.storage.from(BUCKET).upload(`${PREFIX}/${id}.lua`, bytes, {
        contentType: "application/octet-stream",
        upsert: true,
        cacheControl: "0",
      });
      result[id] = up.error ? `upload: ${up.error.message}` : `ok ${bytes.length}`;
    } catch (err) {
      result[id] = `error: ${String(err)}`;
    }
  }
  return result;
}

serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const url = new URL(req.url);

  if (req.method === "GET") {
    const id = cleanId(url.searchParams.get("id"));
    const token = (url.searchParams.get("t") || "").trim();
    const x = (url.searchParams.get("x") || url.searchParams.get("ticket") || "").trim();
    if (x) return await serveTicket(id, x);
    if ((url.searchParams.get("peek") || "") === "1") return await servePeek(id, token);
    return await serveLoader(id, token);
  }

  if (req.method === "POST") {
    if (url.pathname.endsWith("/sync")) {
      const supplied = (req.headers.get("x-sync-key") || "").trim();
      if (!SYNC_KEY || !safeEqual(supplied, SYNC_KEY)) return replyJson({ error: "forbidden" }, 403);
      if (!SERVICE_KEY) return replyJson({ error: "server not configured" }, 500);
      const body = await req.json().catch(() => ({}));
      const requested = Array.isArray(body && body.ids) ? body.ids.map(cleanId) : [];
      const ids = requested.length ? requested : Object.keys(FREE_LINKS);
      return replyJson({ synced: await syncFromPublic(ids) });
    }

    if (!LOOT_API_TOKEN || !HMAC_KEY) return replyJson({ error: "server not configured" }, 500);
    const body = await req.json().catch(() => null);
    const id = cleanId(body && body.id);
    if (!FREE_LINKS[id]) return replyJson({ error: "unknown script" }, 404);
    if (await freeBlocked(id)) return replyJson({ error: "script berbayar - buka lewat hub" }, 403);
    const gateUrl = await createGateUrl(id).catch(() => null);
    if (!gateUrl) return replyJson({ error: "gate unavailable" }, 502);
    return replyJson({ url: gateUrl, expires: Date.now() + TTL_MS });
  }

  return replyJson({ error: "method not allowed" }, 405);
});
