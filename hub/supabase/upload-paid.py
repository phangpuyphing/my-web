"""Upload semua file .lua di folder ini ke Supabase Storage bucket private.

Jalankan di PowerShell:
  $env:SUPABASE_SERVICE_ROLE_KEY = "service_role_key_dari_Supabase"
  python upload_supabase.py

Atau lewat Dashboard: Storage -> bucket paid-scripts (private) -> Upload file.
"""
import json
import os
import sys
import urllib.error
import urllib.request
from pathlib import Path

SUPABASE_URL = os.environ.get("SUPABASE_URL", "https://abmwxstlvuccuzamsfqp.supabase.co").rstrip("/")
BUCKET = "paid-scripts"
KEY = (
    os.environ.get("SUPABASE_SERVICE_ROLE_KEY")
    or os.environ.get("SUPABASE_SERVICE_KEY")
    or os.environ.get("SB_SECRET_KEY")
    or ""
).strip()


def request(method, path, data=None, headers=None, raw=False):
    hdrs = {"Authorization": "Bearer " + KEY, "apikey": KEY}
    if headers:
        hdrs.update(headers)
    if isinstance(data, (dict, list)):
        data = json.dumps(data).encode("utf-8")
        hdrs.setdefault("Content-Type", "application/json")
    req = urllib.request.Request(SUPABASE_URL + path, data=data, method=method, headers=hdrs)
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            body = r.read()
            return r.status, (body if raw else body.decode("utf-8", "replace"))
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")


def main():
    if not KEY:
        print("SUPABASE_SERVICE_ROLE_KEY belum diset.")
        print('PowerShell: $env:SUPABASE_SERVICE_ROLE_KEY = "..." lalu jalankan lagi.')
        return 1

    folder = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else Path(__file__).resolve().parent
    if not list(folder.glob("*.lua")):
        alt = Path.cwd() / "LUA-PAID"
        if list(alt.glob("*.lua")):
            folder = alt
    files = sorted(folder.glob("*.lua"))
    if not files:
        print("Tidak ada file .lua di", folder)
        return 1

    status, body = request("GET", "/storage/v1/bucket")
    buckets = []
    try:
        buckets = [b.get("id") for b in json.loads(body)] if status == 200 else []
    except Exception:
        pass

    if BUCKET not in buckets:
        payload = {
            "id": BUCKET,
            "name": BUCKET,
            "public": False,
            "file_size_limit": 5242880,
            "allowed_mime_types": ["text/plain", "application/octet-stream"],
        }
        st, out = request("POST", "/storage/v1/bucket", payload)
        print("buat bucket", BUCKET, st, out[:160])
        if st not in (200, 201):
            return 1
    else:
        st, out = request("PUT", "/storage/v1/bucket/" + BUCKET, {
            "id": BUCKET,
            "name": BUCKET,
            "public": False,
            "file_size_limit": 5242880,
            "allowed_mime_types": ["text/plain", "application/octet-stream"],
        })
        print("pastikan bucket private", st)

    ok = 0
    for f in files:
        data = f.read_bytes()
        st, out = request(
            "POST",
            "/storage/v1/object/" + BUCKET + "/" + f.name,
            data,
            headers={
                "Content-Type": "text/plain; charset=utf-8",
                "x-upsert": "true",
                "cache-control": "no-store",
            },
        )
        if st in (200, 201):
            ok += 1
            print("ok  ", f.name, len(data), "bytes")
        else:
            print("fail", f.name, st, out[:200])

    print(f"selesai: {ok}/{len(files)} file ter-upload ke bucket private {BUCKET}")
    return 0 if ok == len(files) else 1


if __name__ == "__main__":
    sys.exit(main())
