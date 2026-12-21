import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || Deno.env.get("SB_SECRET_KEY")!;
const BUCKET = Deno.env.get("PAID_BUCKET") || "paid-scripts";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "GET, OPTIONS",
};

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

function safeFile(name: string) {
  return /^[A-Za-z0-9][A-Za-z0-9._-]{0,80}$/.test(name) && !name.includes("..");
}

serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "GET") return reply("method not allowed", 405);

  const url = new URL(req.url);
  const scriptId = (url.searchParams.get("script") || "").trim();
  const token = (url.searchParams.get("token") || "").trim();
  if (!scriptId || !token) return reply("missing params", 400);
  if (!/^[a-z0-9][a-z0-9_-]{0,63}$/i.test(scriptId)) return reply("invalid script", 400);

  const admin = createClient(SUPABASE_URL, SERVICE_KEY, { auth: { persistSession: false } });
  const { data: userData, error } = await admin.auth.getUser(token);
  if (error || !userData.user) return reply("unauthorized", 401);
  const userId = userData.user.id;

  const { data: ov } = await admin
    .from("script_overrides")
    .select("file,free_from,free_until")
    .eq("script_id", scriptId)
    .maybeSingle();

  let allowed = false;
  const { data: prof } = await admin
    .from("profiles")
    .select("is_admin,is_vip")
    .eq("id", userId)
    .maybeSingle();
  if (prof && (prof.is_admin || prof.is_vip)) allowed = true;

  if (!allowed) {
    const { data: ent } = await admin
      .from("entitlements")
      .select("script_id")
      .eq("user_id", userId)
      .eq("script_id", scriptId)
      .maybeSingle();
    allowed = !!ent;
  }

  if (!allowed && ov) {
    const now = Date.now();
    const from = ov.free_from ? Date.parse(ov.free_from) : NaN;
    const until = ov.free_until ? Date.parse(ov.free_until) : NaN;
    if (!isNaN(until) && now <= until && (isNaN(from) || now >= from)) allowed = true;
  }

  if (!allowed) return reply("forbidden", 403);

  const file = (ov && ov.file ? String(ov.file) : scriptId + ".lua").trim();
  if (!safeFile(file)) return reply("invalid file", 400);

  const { data: blob, error: dlError } = await admin.storage.from(BUCKET).download(file);
  if (dlError || !blob) return reply("script not found", 404);
  const source = await blob.text();

  const email = String(userData.user.email || userId).replace(/[\r\n]/g, " ").slice(0, 120);
  const stamp = `-- IPUY HUB license: ${email} (${userId}) - ${new Date().toISOString()}\n`;
  return reply(stamp + source);
});
