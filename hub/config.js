/*
  Konfigurasi hub. Isi SUPABASE_URL dan SUPABASE_ANON_KEY dari
  Supabase -> Project Settings -> API.
  Anon key AMAN ditaruh di sini (public). JANGAN taruh service_role key.
*/
window.HUB_CONFIG = {
  SUPABASE_URL: "https://abmwxstlvuccuzamsfqp.supabase.co",
  SUPABASE_ANON_KEY: "",

  WHATSAPP: "6285640935762",
  PAYMENT_MESSAGE: "Halo admin, saya mau beli script: ",

  // Opsional: URL Supabase Edge Function untuk script berbayar.
  // Kalau diisi, script berbayar TIDAK memakai raw URL publik.
  SCRIPT_ENDPOINT: ""
};
