/*
  Konfigurasi hub. Isi SUPABASE_URL dan SUPABASE_ANON_KEY dari
  Supabase -> Project Settings -> API.
  Anon key AMAN ditaruh di sini (public). JANGAN taruh service_role key.
*/
window.HUB_CONFIG = {
  SUPABASE_URL: "https://abmwxstlvuccuzamsfqp.supabase.co",
  SUPABASE_ANON_KEY: "sb_publishable_9hwDhTJ2O9PePxI-k2zpgQ_3iiDT3-M",

  WHATSAPP: "6285640935762",
  PAYMENT_MESSAGE: "Halo admin, saya mau beli script: ",
  DISCORD_INVITE: "https://discord.gg/2RW7rxWuJq",

  // Endpoint Supabase Edge Function untuk script berbayar (bucket private).
  SCRIPT_ENDPOINT: "https://abmwxstlvuccuzamsfqp.supabase.co/functions/v1/get-script",

  // Direct Link Monetag untuk gate script gratis (fallback jika Linkvertise belum diisi).
  AD_DIRECT_LINK: "https://uplcm.com/4/12531823",
  AD_GATE_SECONDS: 6,

  // Gate script gratis (LootLabs / Linkvertise). Isi URL hasil "Create link" dari dashboard.
  // Tujuan link WAJIB halaman unlock ini, contoh:
  // https://phangpuyphing.github.io/my-web/hub/unlock.html?id=ipuy-visual-changer
  AD_LINKS: {
    "ipuy-run-for-ugc": "https://loot-link.com/s?kF2UgscT",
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
    "ipuy-telur-mega-free": "https://loot-link.com/s?kF2UgscT",
    "ipuy-pfa-sharks-free": "https://loot-link.com/s?kF2UgscT",
    "ipuy-masak": "https://loot-link.com/s?kF2UgscT",
    "ipuy-cats": "https://loot-link.com/s?kF2UgscT",
    "ipuy-telur-mega": "https://loot-link.com/s?kF2UgscT",
    "ipuy-bfa": "https://loot-link.com/s?kF2UgscT",
    "ipuy-fapr": "https://loot-link.com/s?kF2UgscT",
    "ipuy-ko": "https://loot-link.com/s?kF2UgscT",
    "ipuy-pfa": "https://loot-link.com/s?kF2UgscT",
    "ipuy-pfa-sharks": "https://loot-link.com/s?kF2UgscT",
    "ipuy-gd": "https://loot-link.com/s?kF2UgscT",
    "ipuy-avatar-ugc": "https://loot-link.com/s?kF2UgscT",
    "ipuy-xmas": "https://loot-link.com/s?kF2UgscT",
    "ipuy-cutafruit": "https://loot-link.com/s?kF2UgscT",
    "ipuy-fz": "https://loot-link.com/s?kF2UgscT",
    "ipuy-mir": "https://loot-link.com/s?kF2UgscT",
    "ipuy-morgue": "https://loot-link.com/s?kF2UgscT"
  },

  // Edge Function yang bikin link LootLabs baru (anti-bypass) tiap klik + loader tervalidasi.
  FREE_GATE_ENDPOINT: "https://abmwxstlvuccuzamsfqp.supabase.co/functions/v1/free-gate",

  // Opsional: URL worker publik untuk cek stok UGC Roblox.
  // Kalau kosong, situs memakai proxy publik baca-saja.
  STOCK_ENDPOINT: "",

  // Bucket private di Supabase Storage tempat script berbayar disimpan
  PAID_BUCKET: "paid-scripts",

  // CAPTCHA (Supabase -> Authentication -> Attack Protection).
  // Provider: "turnstile" atau "hcaptcha". Site key diisi dari dashboard provider;
  // secret key HANYA diisi di Supabase, jangan di file ini.
  CAPTCHA_PROVIDER: "turnstile",
  CAPTCHA_SITE_KEY: "0x4AAAAAAG8SI3-mIEk7ezZH"
};