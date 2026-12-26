# IPUY HUB — Web Library

Website katalog script & UGC Roblox. Semua data item ada di `scripts.json`, jadi update katalog tidak perlu menyentuh HTML.

## Struktur file

| File | Isi |
|---|---|
| `index.html` | Struktur halaman: hero, katalog, fitur, band Discord, modal detail, modal login/daftar, panel admin, viewer script |
| `style.css` | Seluruh tampilan (tema gelap pink/kuning, responsif HP–desktop) |
| `script.js` | Render katalog, filter, pencarian, urutan, modal detail, ambil script, toast |
| `auth.js` | Supabase auth: login email, daftar, OAuth, reset password, profil, entitlements |
| `auth-ui.js` | Modal login/daftar + panel admin (ringkasan, script, pengguna, akses, ekspor) |
| `config.js` | Konfigurasi publik: URL Supabase, anon key, WhatsApp admin, link Discord |
| `scripts.json` | Daftar script/UGC |
| `assets/` | Logo IPUY HUB, favicon, font, thumbnail, `maps/` berisi UGC Map tiap item |
| `scripts/` | (kosong) Script gratis disajikan dari bucket privat via `free-gate` |
| `supabase/` | SQL schema, admin guard, edge function `get-script` |

## Field `scripts.json`

```json
{
  "id": "ipuy-bfa",
  "name": "Battle For Animals - Limited UGC",
  "game": "Battle For Animals",
  "gameUrl": "https://www.roblox.com/games/...",
  "category": "Utility",
  "version": "2.7.3",
  "updated": "2026-12-14",
  "description": "...",
  "image": "https://tr.rbxcdn.com/...",
  "map": "assets/maps/ipuy-bfa.svg",
  "paid": true,
  "price": 5000,
  "type": "ugc",
  "tags": ["battle for animals", "ugc"],
  "features": ["..."],
  "notes": ["..."],
  "file": "ipuy-bfa.lua"
}
```

- `type`: `script`, `ugc`, atau `event`.
- `map`: gambar UGC Map yang tampil di kartu dan modal detail. Taruh SVG/PNG di `assets/maps/`.
- `paid: false` → tombol "Ambil", script langsung dibuka dari `scripts/<id>.lua`.
- `paid: true` → tombol "Beli" membuka WhatsApp admin (`config.js` → `WHATSAPP`, `PAYMENT_MESSAGE`). File script berbayar **tidak disimpan di repo publik**; isinya ada di Supabase Storage bucket private `paid-scripts`.
- Setelah punya akses, script berbayar diambil lewat Edge Function `get-script` (`SCRIPT_ENDPOINT`) dengan `?script=<id>&token=<access_token>`. Function mengecek admin / entitlement / masa gratis dari tabel `script_overrides` lalu mengirim file dengan cap email pembeli.

## Login & OAuth

- Email/password dan daftar akun memakai Supabase Auth.
- Tombol Discord/Google butuh provider aktif di Supabase → Authentication → Providers.
- Profil admin diatur lewat tabel `admin_emails` dan `profiles.is_admin` (lihat `supabase/admin-guard.sql`).

## Panel admin

Klik tombol **Admin** setelah login sebagai admin. Isinya:

- **Ringkasan** — jumlah item, gratis/berbayar, pengguna, total akses, update terbaru, sebaran tipe.
- **Script** — cari item, ubah harga/status berbayar (override tersimpan di browser), lalu **Unduh scripts.json** untuk menimpa file katalog.
- **Pengguna** — daftar akun dari `profiles`.
- **Akses** — beri/cabut entitlement script berbayar per pengguna.
- **Ekspor** — salin atau unduh JSON katalog final.

## Catatan deploy

1. Upload folder `hub/` ke hosting/GitHub Pages. Jangan taruh file `.lua` apa pun di `hub/scripts/`; source script hanya di bucket privat.
2. Pastikan `config.js` berisi URL + anon key Supabase yang benar.
3. Jalankan `supabase/schema.sql`, `supabase/admin-guard.sql`, `supabase/script-overrides.sql`, dan `supabase/storage-policies.sql` bila database baru.
4. Upload file `.lua` berbayar ke bucket private `paid-scripts` (`supabase/upload-paid.py` atau Dashboard Storage).
5. Deploy edge function `get-script` dari `supabase/functions/get-script/index.ts`, matikan Verify JWT (auth dicek di dalam function), lalu pastikan `SCRIPT_ENDPOINT` di `config.js` mengarah ke `https://<project>.supabase.co/functions/v1/get-script`.
6. Link Discord IPUY HUB: `https://discord.gg/9x2dPjQn`.
