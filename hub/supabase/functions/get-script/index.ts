// Supabase Edge Function: get-script
// Deploy: supabase functions deploy get-script
// Env: SCRIPT_GITHUB_BASE (opsional, default repo hub)
import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const BASE = Deno.env.get("SCRIPT_GITHUB_BASE") ||
  "https://raw.githubusercontent.com/phangpuyphing/my-web/main/hub/";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const url = new URL(req.url);
  const scriptId = url.searchParams.get("script");
  const token = url.searchParams.get("token");
  if (!scriptId || !token) return new Response("missing params", { status: 400, headers: cors });

  const admin = createClient(SUPABASE_URL, SERVICE_KEY);
  const { data: userData, error } = await admin.auth.getUser(token);
  if (error || !userData.user) return new Response("unauthorized", { status: 401, headers: cors });
  const userId = userData.user.id;

  const { data: prof } = await admin.from("profiles").select("is_admin").eq("id", userId).maybeSingle();
  let allowed = !!(prof && prof.is_admin);
  if (!allowed) {
    const { data: ent } = await admin.from("entitlements")
      .select("script_id").eq("user_id", userId).eq("script_id", scriptId).maybeSingle();
    allowed = !!ent;
  }
  if (!allowed) return new Response("forbidden", { status: 403, headers: cors });

  const res = await fetch(BASE + "scripts/" + encodeURIComponent(scriptId) + ".lua");
  if (!res.ok) return new Response("script not found", { status: 404, headers: cors });
  const body = await res.text();
  return new Response(body, {
    headers: { ...cors, "Content-Type": "text/plain; charset=utf-8", "Cache-Control": "no-store" },
  });
});
