# Script Hub

Struktur:

- `index.html` — tampilan
- `style.css` — desain
- `script.js` — memuat `scripts.json`, pencarian, filter, tombol salin
- `scripts.json` — daftar script (satu-satunya file yang perlu diubah untuk menambah script)
- `scripts/` — isi script (.lua)

## Menambah script

1. Taruh file di `scripts/nama-script.lua`.
2. Tambahkan entri di `scripts.json`:

    {
      "id": "nama-script",
      "name": "Nama Script",
      "game": "Nama Game",
      "gameUrl": "https://www.roblox.com/games/ID",
      "type": "script",
      "category": "Utility",
      "version": "1.0.0",
      "updated": "2026-12-10",
      "description": "Deskripsi singkat.",
      "image": "assets/thumbs/nama.png",
      "raw": "scripts/nama-script.lua",
      "tags": ["tag1", "tag2"]
    }

3. Commit. Situs otomatis menampilkan entri baru (halaman memuat ulang daftar tiap 45 detik).

## Link script dari luar repo

`raw` boleh berupa URL penuh, misal `https://pastebin.com/raw/xxxx` atau
`https://raw.githubusercontent.com/user/repo/main/file.lua`.
Ganti link di `scripts.json` → situs ikut berubah, tanpa edit HTML.

## Foto game

Isi field `image` dengan path lokal (`assets/thumbs/x.png`) atau URL penuh.
Kalau gambar gagal dimuat, kartu otomatis menyembunyikan area foto.

## Tipe: script vs UGC

Field `type` menentukan tab tempat entri muncul:

- `"type": "script"` — tab Script
- `"type": "ugc"` — tab UGC

Kalau field ini tidak diisi, dianggap `script`. Tab juga bisa dibuka langsung lewat URL:
`?type=script` atau `?type=ugc`.
