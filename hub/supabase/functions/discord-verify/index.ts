import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || Deno.env.get("SB_SECRET_KEY")!;

const ROBLOX_CLIENT_ID = Deno.env.get("ROBLOX_CLIENT_ID") || "";
const ROBLOX_CLIENT_SECRET = Deno.env.get("ROBLOX_CLIENT_SECRET") || "";
const ROBLOX_REDIRECT_URI = Deno.env.get("ROBLOX_REDIRECT_URI") ||
  `${SUPABASE_URL}/functions/v1/discord-verify`;

const DISCORD_BOT_TOKEN = Deno.env.get("DISCORD_BOT_TOKEN") || "";
const DISCORD_GUILD_ID = Deno.env.get("DISCORD_GUILD_ID") || "1583463050143342614";
const DISCORD_VERIFY_ROLE_ID = Deno.env.get("DISCORD_VERIFY_ROLE_ID") || "1583475635915849788";
const DISCORD_VERIFY_CHANNEL_ID = Deno.env.get("DISCORD_VERIFY_CHANNEL_ID") || "1583525189071806524";

const VERIFY_BOT_SECRET = Deno.env.get("VERIFY_BOT_SECRET") || "";
const STATE_TTL_MS = 10 * 60 * 1000;

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "content-type, x-bot-secret",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...cors,
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "no-store",
    },
  });
}

function safeEqual(a: string, b: string) {
  if (!a || !b || a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

function randomState() {
  const bytes = crypto.getRandomValues(new Uint8Array(24));
  return Array.from(bytes).map((b) => b.toString(16).padStart(2, "0")).join("");
}

function esc(value: unknown) {
  return String(value ?? "").replace(/[&<>"']/g, (ch) => {
    switch (ch) {
      case "&": return "&amp;";
      case "<": return "&lt;";
      case ">": return "&gt;";
      case "\"": return "&quot;";
      default: return "&#39;";
    }
  });
}

function page(opts: { ok: boolean; title: string; heading: string; body: string; showBack?: boolean }) {
  const accent = opts.ok ? "#4ade80" : "#ff3d9a";
  const badge = opts.ok ? "✅" : "⚠️";
  const channelUrl = `https://discord.com/channels/${DISCORD_GUILD_ID}/${DISCORD_VERIFY_CHANNEL_ID}`;
  const html = `<!doctype html>
<html lang="id">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<meta name="robots" content="noindex" />
<title>${esc(opts.title)} · IPUY HUB</title>
<style>
  :root { color-scheme: dark; }
  * { box-sizing: border-box; }
  body { margin: 0; min-height: 100vh; display: grid; place-items: center; padding: 24px;
    font-family: Inter, ui-sans-serif, system-ui, -apple-system, "Segoe UI", sans-serif;
    background: radial-gradient(60% 50% at 20% 0%, rgba(255,61,154,.22), transparent 70%),
                radial-gradient(50% 45% at 90% 10%, rgba(139,107,255,.20), transparent 70%),
                #0b0714; color: #f5f1ff; }
  .card { width: min(560px, 100%); background: rgba(20,13,32,.92); border: 1px solid rgba(255,255,255,.10);
    border-radius: 22px; padding: 30px 28px; box-shadow: 0 24px 80px rgba(0,0,0,.45); }
  .badge { font-size: 38px; line-height: 1; margin-bottom: 14px; }
  h1 { margin: 0 0 10px; font-size: 24px; letter-spacing: -.02em; }
  p { margin: 0 0 12px; color: #c9bfd9; line-height: 1.6; font-size: 14.5px; }
  .accent { color: ${accent}; }
  .panel { margin: 16px 0; padding: 14px 16px; border-radius: 14px;
    background: rgba(255,255,255,.04); border: 1px solid rgba(255,255,255,.08); }
  .row { display: flex; justify-content: space-between; gap: 14px; padding: 6px 0; font-size: 13.5px; }
  .row span:first-child { color: #9a8fb0; }
  .row span:last-child { font-weight: 600; word-break: break-all; text-align: right; }
  a.btn { display: inline-flex; align-items: center; justify-content: center; margin-top: 10px;
    width: 100%; padding: 13px 16px; border-radius: 14px; font-weight: 700; font-size: 14.5px;
    color: #1a0620; text-decoration: none; background: linear-gradient(90deg, #ff4fa8, #ff7ac8); }
  .foot { margin-top: 16px; font-size: 12px; color: #8b7fa3; }
</style>
</head>
<body>
  <main class="card">
    <div class="badge">${badge}</div>
    <h1>${esc(opts.heading)}</h1>
    ${opts.body}
    ${opts.showBack ? `<a class="btn" href="${channelUrl}">Kembali ke Discord</a>` : ""}
    <div class="foot">IPUY HUB · Verifikasi Roblox</div>
  </main>
</body>
</html>`;
  return new Response(html, {
    status: 200,
    headers: {
      "Content-Type": "text/html; charset=utf-8",
      "Cache-Control": "no-store",
      "Referrer-Policy": "no-referrer",
      "X-Content-Type-Options": "nosniff",
    },
  });
}

function failPage(title: string, heading: string, body: string, showBack = true) {
  return page({ ok: false, title, heading, body: `<p class="accent">${esc(body)}</p>`, showBack });
}

async function readJson(req: Request) {
  try {
    const data = await req.json();
    if (!data || typeof data !== "object") return null;
    return data as Record<string, unknown>;
  } catch {
    return null;
  }
}

async function startVerification(req: Request) {
  if (!VERIFY_BOT_SECRET) return json({ error: "server_not_configured" }, 500);

  const provided = req.headers.get("x-bot-secret") || "";
  if (!safeEqual(provided, VERIFY_BOT_SECRET)) return json({ error: "forbidden" }, 403);
  if (!ROBLOX_CLIENT_ID || !ROBLOX_CLIENT_SECRET) return json({ error: "roblox_not_configured" }, 500);

  const body = await readJson(req);
  if (!body) return json({ error: "bad_json" }, 400);

  const discordId = String(body.discord_id || "").trim();
  const guildId = String(body.guild_id || "").trim();
  if (!/^\d{15,25}$/.test(discordId) || !/^\d{15,25}$/.test(guildId)) {
    return json({ error: "invalid_ids" }, 400);
  }
  if (guildId !== DISCORD_GUILD_ID) return json({ error: "wrong_guild" }, 403);

  const admin = createClient(SUPABASE_URL, SERVICE_KEY, { auth: { persistSession: false } });
  await admin.from("discord_verifications").delete().lt("expires_at", new Date(Date.now() - 3600_000).toISOString());

  const state = randomState();
  const expiresAt = new Date(Date.now() + STATE_TTL_MS).toISOString();
  const { error } = await admin.from("discord_verifications").insert({
    state,
    discord_id: discordId,
    guild_id: guildId,
    expires_at: expiresAt,
  });
  if (error) {
    console.error("discord-verify: insert state failed", error.message);
    return json({ error: "state_store_failed" }, 500);
  }

  const params = new URLSearchParams({
    client_id: ROBLOX_CLIENT_ID,
    redirect_uri: ROBLOX_REDIRECT_URI,
    response_type: "code",
    scope: "openid profile",
    state,
    prompt: "select_account consent",
  });
  return json({
    url: `https://apis.roblox.com/oauth/v1/authorize?${params.toString()}`,
    expires_in: Math.floor(STATE_TTL_MS / 1000),
  });
}

async function callback(req: Request) {
  const url = new URL(req.url);
  const oauthError = (url.searchParams.get("error") || "").trim();
  const code = (url.searchParams.get("code") || "").trim();
  const state = (url.searchParams.get("state") || "").trim();

  if (oauthError) {
    const denied = oauthError === "access_denied";
    return failPage(
      "Verifikasi dibatalkan",
      "Verifikasi dibatalkan",
      denied
        ? "Kamu menolak akses Roblox. Klik tombol Verifikasi lagi di Discord kalau mau mencoba ulang."
        : `Roblox mengembalikan error: ${oauthError}. Coba lagi dari tombol di Discord.`,
    );
  }
  if (!code || !state || code.length > 4096 || !/^[a-f0-9]{16,128}$/i.test(state)) {
    return failPage("Link tidak valid", "Link verifikasi tidak valid", "Buka lagi panel verifikasi di Discord dan klik tombol Verifikasi.", false);
  }
  if (!ROBLOX_CLIENT_ID || !ROBLOX_CLIENT_SECRET || !DISCORD_BOT_TOKEN) {
    return failPage("Server belum siap", "Verifikasi belum bisa diproses", "Konfigurasi server verifikasi belum lengkap. Hubungi admin.", false);
  }

  const admin = createClient(SUPABASE_URL, SERVICE_KEY, { auth: { persistSession: false } });

  const { data: challenge, error: updErr } = await admin
    .from("discord_verifications")
    .update({ used_at: new Date().toISOString() })
    .eq("state", state)
    .is("used_at", null)
    .gt("expires_at", new Date().toISOString())
    .select("discord_id, guild_id")
    .maybeSingle();

  if (updErr) {
    console.error("discord-verify: state update failed", updErr.message);
    return failPage("Gagal", "Verifikasi gagal diproses", "Terjadi gangguan server. Coba lagi dari tombol di Discord.");
  }
  if (!challenge) {
    return failPage("Link kedaluwarsa", "Link sudah kedaluwarsa", "Link verifikasi cuma berlaku 10 menit dan sekali pakai. Klik tombol Verifikasi lagi di Discord.");
  }

  const discordId = String(challenge.discord_id);
  const guildId = String(challenge.guild_id);

  let tokenRes: Response;
  try {
    tokenRes = await fetch("https://apis.roblox.com/oauth/v1/token", {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({
        grant_type: "authorization_code",
        code,
        redirect_uri: ROBLOX_REDIRECT_URI,
        client_id: ROBLOX_CLIENT_ID,
        client_secret: ROBLOX_CLIENT_SECRET,
      }),
      signal: AbortSignal.timeout(12000),
    });
  } catch (err) {
    console.error("discord-verify: token request failed", String(err));
    return failPage("Gagal", "Tidak bisa menghubungi Roblox", "Server Roblox tidak merespons. Coba lagi sebentar lagi.");
  }
  if (!tokenRes.ok) {
    let desc = "";
    try {
      const e = await tokenRes.json();
      desc = String(e.error_description || e.error || "");
    } catch { /* ignore */ }
    console.error("discord-verify: token exchange failed", tokenRes.status, desc);
    return failPage("Gagal", "Gagal memverifikasi akun Roblox", `Roblox menolak kode login (HTTP ${tokenRes.status}). Coba lagi dari tombol di Discord.`);
  }
  const tokenData = await tokenRes.json();
  const accessToken = String(tokenData.access_token || "");
  if (!accessToken) {
    return failPage("Gagal", "Gagal memverifikasi akun Roblox", "Roblox tidak mengirim access token. Coba lagi.");
  }

  let info: Record<string, unknown>;
  try {
    const infoRes = await fetch("https://apis.roblox.com/oauth/v1/userinfo", {
      headers: { Authorization: `Bearer ${accessToken}` },
      signal: AbortSignal.timeout(12000),
    });
    if (!infoRes.ok) throw new Error(`HTTP ${infoRes.status}`);
    info = await infoRes.json();
  } catch (err) {
    console.error("discord-verify: userinfo failed", String(err));
    return failPage("Gagal", "Gagal mengambil profil Roblox", "Profil Roblox tidak bisa dibaca. Coba lagi dari tombol di Discord.");
  }

  const robloxId = String(info.sub || "").trim();
  const robloxUsername = String(info.preferred_username || info.nickname || info.name || "").trim();
  const robloxDisplay = String(info.name || info.nickname || robloxUsername).trim();
  const avatarUrl = String(info.picture || "").trim().slice(0, 500);
  if (!/^\d{1,20}$/.test(robloxId) || !robloxUsername) {
    return failPage("Gagal", "Data akun Roblox tidak lengkap", "Roblox tidak mengirim ID/username akun. Coba lagi.");
  }

  const { data: conflict } = await admin
    .from("discord_links")
    .select("discord_id")
    .eq("roblox_id", robloxId)
    .neq("discord_id", discordId)
    .maybeSingle();
  if (conflict) {
    return failPage(
      "Sudah tertaut",
      "Akun Roblox sudah tertaut ke Discord lain",
      `Akun Roblox @${robloxUsername} (ID ${robloxId}) sudah terhubung ke akun Discord lain. Lepas dulu tautannya atau pakai akun Roblox lain.`,
    );
  }

  const now = new Date().toISOString();
  const { error: linkErr } = await admin.from("discord_links").upsert({
    discord_id: discordId,
    guild_id: guildId,
    roblox_id: robloxId,
    roblox_username: robloxUsername,
    roblox_display_name: robloxDisplay,
    avatar_url: avatarUrl || null,
    linked_at: now,
  }, { onConflict: "discord_id" });
  if (linkErr) {
    if ((linkErr as { code?: string }).code === "23505") {
      return failPage("Sudah tertaut", "Akun Roblox sudah tertaut ke Discord lain", `Akun Roblox @${robloxUsername} sudah dipakai akun Discord lain.`);
    }
    console.error("discord-verify: upsert link failed", linkErr.message);
    return failPage("Gagal", "Gagal menyimpan tautan akun", "Terjadi gangguan database. Coba lagi dari tombol di Discord.");
  }

  let roleOk = false;
  let roleStatus = 0;
  try {
    const roleRes = await fetch(
      `https://discord.com/api/v10/guilds/${guildId}/members/${discordId}/roles/${DISCORD_VERIFY_ROLE_ID}`,
      {
        method: "PUT",
        headers: {
          Authorization: `Bot ${DISCORD_BOT_TOKEN}`,
          "X-Audit-Log-Reason": "Roblox verification",
        },
        signal: AbortSignal.timeout(12000),
      },
    );
    roleStatus = roleRes.status;
    roleOk = roleRes.ok;
    if (!roleOk) console.error("discord-verify: role grant failed", roleRes.status, (await roleRes.text()).slice(0, 300));
  } catch (err) {
    console.error("discord-verify: role grant request failed", String(err));
  }

  if (!roleOk) {
    return failPage(
      "Role gagal diberikan",
      "Akun Roblox tertaut, tapi role gagal diberikan",
      `Tautan akun tersimpan, tetapi bot gagal memberi role verifikasi (Discord HTTP ${roleStatus || "network"}). Minta admin cek posisi role bot atau izin Manage Roles.`,
    );
  }

  const rows = `
    <div class="panel">
      <div class="row"><span>Akun Roblox</span><span>@${esc(robloxUsername)}</span></div>
      <div class="row"><span>Nama tampilan</span><span>${esc(robloxDisplay)}</span></div>
      <div class="row"><span>Roblox ID</span><span>${esc(robloxId)}</span></div>
      <div class="row"><span>Discord ID</span><span>${esc(discordId)}</span></div>
    </div>
    <p>Role <strong>✅ Verified</strong> sudah diberikan. Akses channel publik, info hub, support, dan voice sekarang terbuka.</p>`;
  return page({ ok: true, title: "Verifikasi berhasil", heading: "Verifikasi berhasil!", body: rows, showBack: true });
}

async function listLinked(req: Request) {
  if (!VERIFY_BOT_SECRET) return json({ error: "server_not_configured" }, 500);
  const provided = req.headers.get("x-bot-secret") || "";
  if (!safeEqual(provided, VERIFY_BOT_SECRET)) return json({ error: "forbidden" }, 403);

  const body = await readJson(req);
  const guildId = String(body?.guild_id || "").trim();
  if (guildId !== DISCORD_GUILD_ID) return json({ error: "wrong_guild" }, 403);

  const admin = createClient(SUPABASE_URL, SERVICE_KEY, { auth: { persistSession: false } });
  const ids: string[] = [];
  for (let page = 0; page < 20; page++) {
    const { data, error } = await admin
      .from("discord_links")
      .select("discord_id")
      .eq("guild_id", guildId)
      .range(page * 1000, page * 1000 + 999);
    if (error) {
      console.error("discord-verify: list links failed", error.message);
      return json({ error: "list_failed" }, 500);
    }
    const rows = (data || []) as Array<{ discord_id: string }>;
    for (const row of rows) ids.push(String(row.discord_id));
    if (rows.length < 1000) break;
  }
  return json({ discord_ids: ids });
}

serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method === "POST") {
    const ct = req.headers.get("content-type") || "";
    if (!ct.includes("application/json")) return json({ error: "content_type" }, 415);
    const action = new URL(req.url).searchParams.get("action") || "";
    if (action === "links") return listLinked(req);
    return startVerification(req);
  }
  if (req.method === "GET") return callback(req);
  return json({ error: "method_not_allowed" }, 405);
});
