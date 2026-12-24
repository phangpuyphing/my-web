// IPUY HUB — free script gate.
//
// Each click of "Buka Script" calls this function (POST, body {id}). It mints a
// short-lived signed token and asks LootLabs Redirect API (Anti-Bypass) to wrap
// a fresh unlock URL in the script's LootLabs link. Completing the ad lands on
// unlock.html?id=...&t=<token>. That page fetches this same function
// (GET ?id=...&t=<token>) to get the loader line. The loader points back here
// with the same token; the function streams the Lua from the private
// paid-scripts bucket while the token is valid. Shared links die when the token
// expires (30 min) or when a new script version is uploaded to the bucket.

import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || Deno.env.get("SB_SECRET_KEY") || "";
const LOOT_API_TOKEN = Deno.env.get("LOOTLABS_API_TOKEN") || "";
const HMAC_KEY = Deno.env.get("FREE_GATE_SECRET") || "";
const SYNC_KEY = Deno.env.get("SYNC_KEY") || "";

const BUCKET = "paid-scripts";
const PREFIX = "free";
const UNLOCK_PAGE = "https://phangpuyphing.github.io/my-web/hub/unlock.html";
const TTL_MS = 30 * 60 * 1000;

const FREE_LINKS: Record<string, string> = {
  "ipuy-visual-changer": "https://lootdest.org/s?7hfTDLYA",
  "ipuy-fly-universal": "https://lootdest.org/s?FEpmQSI0",
  "ipuy-giftsplosion": "https://loot-link.com/s?FMcB6RkW",
  "ipuy-nba-event": "https://lootdest.org/s?OyUePzDm",
  "ipuy-pixelblade": "https://lootdest.org/s?Yfx49oGC",
  "ipuy-mir-free": "https://loot-link.com/s?iD2KuJha",
  "ipuy-wonder-chase": "https://loot-link.com/s?kF2UgscT",
  "ipuy-cac-free-points": "https://loot-link.com/s?kF2UgscT",
  "ipuy-masak-free": "https://loot-link.com/s?kF2UgscT",
  "ipuy-stargirl-ugc": "https://loot-link.com/s?kF2UgscT",
  "ipuy-cats-free": "https://loot-link.com/s?kF2UgscT",
};

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-sync-key",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};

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

const encoder = new TextEncoder();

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

async function loadLatestSource(id: string) {
  // GitHub Pages is the source of truth; unique query bypasses its CDN cache.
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
    // fall through to the storage copy
  }
  const admin = createClient(SUPABASE_URL, SERVICE_KEY, { auth: { persistSession: false } });
  const { data: blob, error } = await admin.storage.from(BUCKET).download(`${PREFIX}/${id}.lua`);
  if (error || !blob) return null;
  return await blob.text();
}

async function serveLoader(id: string, token: string) {
  if (!FREE_LINKS[id]) return replyText("unknown script", 404);
  if (!HMAC_KEY || !SERVICE_KEY) return replyText("server not configured", 500);
  if (!(await verifyToken(id, token))) return replyText("link expired - buka lewat halaman sponsor", 403);

  const source = await loadLatestSource(id);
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
    const gateUrl = await createGateUrl(id).catch(() => null);
    if (!gateUrl) return replyJson({ error: "gate unavailable" }, 502);
    return replyJson({ url: gateUrl, expires: Date.now() + TTL_MS });
  }

  return replyJson({ error: "method not allowed" }, 405);
});
