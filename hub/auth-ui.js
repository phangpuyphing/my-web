/* UI login + panel admin */
(function () {
  function $(id) { return document.getElementById(id); }
  function toast(t) { if (window.HUB_TOAST) window.HUB_TOAST(t); }
  function esc(t) {
    return String(t == null ? "" : t).replace(/[&<>"]/g, function (c) {
      return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c];
    });
  }
  function toLocalInput(iso) {
    if (!iso) return "";
    var d = new Date(iso);
    if (isNaN(d.getTime())) return "";
    function p(n) { return String(n).padStart(2, "0"); }
    return d.getFullYear() + "-" + p(d.getMonth() + 1) + "-" + p(d.getDate())
      + "T" + p(d.getHours()) + ":" + p(d.getMinutes());
  }
  function setMsg(t, ok) {
    var m = $("authMsg");
    if (!m) return;
    m.textContent = t || "";
    m.className = "form-msg" + (ok ? " ok" : t ? " err" : "");
  }
  function renderWho() {
    var el = $("adminWho");
    if (!el) return;
    var user = (HUB_AUTH.getUser && HUB_AUTH.getUser()) || null;
    var isAdmin = !!(HUB_AUTH.isAdmin && HUB_AUTH.isAdmin());
    el.innerHTML = "Login: <b>" + esc(user ? (user.email || user.id) : "-") + "</b> · Admin: <b>" + (isAdmin ? "ya" : "TIDAK") + "</b> · UI v18 · Auth v" + (HUB_AUTH.version || "?");
  }

  function filterAdminScripts() {
    var box = $("adminScripts");
    if (!box) return;
    var q = (($("adminScriptSearch") && $("adminScriptSearch").value) || "").toLowerCase().trim();
    box.querySelectorAll(".admin-script-row").forEach(function (row) {
      var hay = (row.getAttribute("data-search") || "").toLowerCase();
      row.style.display = (!q || hay.indexOf(q) !== -1) ? "" : "none";
    });
  }

  function setSaveState(text, isErr) {
    var el = $("adminSaveState");
    if (!el) return;
    el.textContent = text || "";
    el.className = "form-msg" + (isErr ? " err" : text ? " ok" : "");
  }

  function openAuth() { if ($("authModal")) $("authModal").hidden = false; }
  function closeAuth() { if ($("authModal")) $("authModal").hidden = true; }
  function openAdmin() { if ($("adminModal")) { $("adminModal").hidden = false; renderWho(); renderScriptEditor(); renderAdmin(); } }
  function closeAdmin() { if ($("adminModal")) $("adminModal").hidden = true; }

  function renderScriptEditor() {
    var box = $("adminScripts");
    if (!box) return;
    var all = (window.HUB_SCRIPTS ? window.HUB_SCRIPTS() : []);
    if (!all.length) {
      box.innerHTML = '<p class="admin-empty">Belum ada script.</p>';
      return;
    }
    box.innerHTML = '<p class="admin-empty">Memuat pengaturan...</p>';
    HUB_AUTH.listOverrides().then(function (r) {
      var map = {};
      ((r && r.data) || []).forEach(function (o) { map[o.script_id] = o; });
      var user = (HUB_AUTH.getUser && HUB_AUTH.getUser()) || null;
      var isAdmin = !!(HUB_AUTH.isAdmin && HUB_AUTH.isAdmin());
      var status = '<p class="admin-empty">Login: <b>' + esc(user ? (user.email || user.id) : '-') + '</b> · Admin: <b>' + (isAdmin ? 'ya' : 'TIDAK') + '</b> · UI <b>v11</b></p>';
      var warn = (r && r.fallback)
        ? '<p class="admin-empty" style="color:#ffb020">Kolom free_from / free_until belum ada di Supabase. Jalankan <code>hub/supabase/script-overrides.sql</code> di SQL Editor, lalu muat ulang halaman.</p>'
        : "";
      warn += '<p class="admin-empty">Kalau simpan gagal terus, kamu juga bisa set <code>"hidden": true</code> atau <code>"freeFrom"</code>/<code>"freeUntil"</code> langsung di <code>scripts.json</code>.</p>';
      var html = "";
      all.forEach(function (s) {
        var o = map[s.id] || {};
        var price = (o.price != null) ? o.price : (s.price != null ? s.price : "");
        var hidden = !!o.hidden;
        var freeFrom = toLocalInput(o.free_from);
        var freeUntil = toLocalInput(o.free_until);
        var hay = ((s.name || '') + ' ' + (s.game || '') + ' ' + s.id).toLowerCase();
        html += '<div class="admin-script-row" data-sid="' + esc(s.id) + '" data-search="' + esc(hay) + '">';
        html += '<div class="admin-script-name"><b>' + esc(s.name) + '</b><span>' + esc(s.id) + (s.paid ? ' · PAID' : '') + '</span></div>';
        html += '<label class="field-inline">Harga <input type="number" class="admin-price-input" min="0" step="500" value="' + esc(price) + '" placeholder="-" /></label>';
        html += '<label class="field-inline">Gratis dari <input type="datetime-local" class="admin-free-from" value="' + esc(freeFrom) + '" /></label>';
        html += '<label class="field-inline">Gratis sampai <input type="datetime-local" class="admin-free-until" value="' + esc(freeUntil) + '" /></label>';
        html += '<label class="chk"><input type="checkbox" class="admin-hide"' + (hidden ? ' checked' : '') + '> Sembunyikan</label>';
        html += '<button type="button" class="btn primary admin-save">Simpan</button> ';
        html += '<button type="button" class="btn ghost admin-free-reset">Hapus gratis</button>';
        html += '</div>';
      });
      box.innerHTML = warn + html;
      filterAdminScripts();
      box.querySelectorAll('.admin-script-row').forEach(function (row) {
        var sid = row.getAttribute('data-sid');
        var script = null;
        for (var si = 0; si < all.length; si++) {
          if (all[si].id === sid) { script = all[si]; break; }
        }
        var priceEl = row.querySelector('.admin-price-input');
        var hideEl = row.querySelector('.admin-hide');
        var fromEl = row.querySelector('.admin-free-from');
        var untilEl = row.querySelector('.admin-free-until');
        var saveBtn = row.querySelector('.admin-save');
        function save() {
          try {
            var val = (priceEl.value || '').trim();
            var priceVal = val === '' ? null : Number(val);
            if (priceVal != null && (isNaN(priceVal) || priceVal < 0)) { toast('Harga tidak valid'); setSaveState('Gagal: harga tidak valid', true); return; }
            var fromVal = fromEl.value ? new Date(fromEl.value).toISOString() : null;
            var untilVal = untilEl.value ? new Date(untilEl.value).toISOString() : null;
            if (fromVal && untilVal && new Date(untilVal) <= new Date(fromVal)) { toast('Waktu gratis tidak valid'); setSaveState('Gagal: waktu gratis tidak valid', true); return; }
            setSaveState('Menyimpan ' + sid + '...', false);
            HUB_AUTH.saveOverride(sid, { price: priceVal, hidden: hideEl.checked, file: script ? script.file : null, free_from: fromVal, free_until: untilVal }).then(function (res) {
              if (res && res.error) {
                var em = 'Gagal simpan: ' + res.error.message;
                toast(em);
                setSaveState(em, true);
                try { alert(em); } catch (e) {}
                if (typeof renderScriptEditor === 'function') renderScriptEditor();
                return;
              }
              var d = (res && res.data) || {};
              setSaveState('Tersimpan: hidden=' + d.hidden + ', free_until=' + (d.free_until || '-') + ', updated=' + (d.updated_at || '-'), false);
              toast('Pengaturan disimpan');
              if (window.HUB_RELOAD) HUB_RELOAD();
              row.classList.add('saved');
              setTimeout(function () { row.classList.remove('saved'); }, 1200);
            }).catch(function (e) {
              var em = 'Gagal simpan: ' + ((e && e.message) ? e.message : e);
              toast(em); setSaveState(em, true);
            });
          } catch (e) {
            var em = 'Gagal simpan: ' + ((e && e.message) ? e.message : e);
            toast(em); setSaveState(em, true);
          }
        }
        priceEl.addEventListener('change', save);
        hideEl.addEventListener('change', save);
        fromEl.addEventListener('change', save);
        untilEl.addEventListener('change', save);
        if (saveBtn) saveBtn.addEventListener('click', save);
        var resetBtn = row.querySelector('.admin-free-reset');
        if (resetBtn) resetBtn.addEventListener('click', function () {
          fromEl.value = '';
          untilEl.value = '';
          save();
        });
      });
    }).catch(function (e) {
      box.innerHTML = '<p class="admin-empty">Gagal memuat: ' + esc(e && e.message ? e.message : e) + '</p>';
    });
  }

  function renderAdmin() {
    var list = $("adminList");
    if (!list) return;
    var all = (window.HUB_SCRIPTS ? window.HUB_SCRIPTS() : []);
    var paid = all.filter(function (s) { return s.paid; });
    if (!paid.length) {
      list.innerHTML = '<p class="admin-empty">Belum ada script berbayar. Tambahkan <code>"paid": true</code> pada entri di scripts.json.</p>';
      return;
    }
    list.innerHTML = '<p class="admin-empty">Memuat user...</p>';
    Promise.all([HUB_AUTH.listUsers(), HUB_AUTH.listAllEntitlements()]).then(function (res) {
      var users = (res[0] && res[0].data) || [];
      var ents = (res[1] && res[1].data) || [];
      var map = {};
      ents.forEach(function (e) { map[e.user_id + "|" + e.script_id] = true; });
      var q = ($("adminSearch").value || "").toLowerCase();
      var html = "";
      users.filter(function (u) {
        if (!q) return true;
        return String(u.email || "").toLowerCase().indexOf(q) !== -1;
      }).forEach(function (u) {
        html += '<div class="admin-row">';
        html += '<div class="admin-user"><b>' + esc(u.email || u.id) + '</b>';
        html += '<span>' + (u.created_at ? new Date(u.created_at).toLocaleDateString("id-ID") : "") + '</span></div>';
        html += '<div class="admin-scripts">';
        paid.forEach(function (s) {
          var on = !!map[u.id + "|" + s.id];
          html += '<label class="chk"><input type="checkbox" data-uid="' + esc(u.id) + '" data-sid="' + esc(s.id) + '"'
            + (on ? " checked" : "") + '> <span>' + esc(s.name) + (s.price != null && s.price !== "" ? ' <b class="admin-price">Rp ' + Number(s.price).toLocaleString("id-ID") + '</b>' : '') + '</span></label>';
        });
        html += '</div></div>';
      });
      list.innerHTML = html || '<p class="admin-empty">User tidak ditemukan.</p>';
      list.querySelectorAll('input[type=checkbox]').forEach(function (cb) {
        cb.addEventListener('change', function () {
          var uid = cb.getAttribute('data-uid');
          var sid = cb.getAttribute('data-sid');
          var p = cb.checked ? HUB_AUTH.grant(uid, sid) : HUB_AUTH.revoke(uid, sid);
          p.then(function (r) {
            if (r && r.error) {
              cb.checked = !cb.checked;
              toast("Gagal: " + r.error.message);
            } else {
              toast(cb.checked ? "Akses diberikan" : "Akses dicabut");
            }
          });
        });
      });
    });
  }

  document.addEventListener("DOMContentLoaded", function () {
    var authBtn = $("authBtn");
    if (authBtn) {
      authBtn.addEventListener("click", function () {
        if (HUB_AUTH.getUser()) {
          HUB_AUTH.signOut().then(function () { toast("Kamu keluar"); });
        } else {
          openAuth();
        }
      });
    }
    if ($("authClose")) $("authClose").addEventListener("click", closeAuth);
    if ($("adminClose")) $("adminClose").addEventListener("click", closeAdmin);
    if ($("adminBtn")) $("adminBtn").addEventListener("click", openAdmin);
    if ($("adminSearch")) $("adminSearch").addEventListener("input", renderAdmin);
    if ($("adminScriptSearch")) $("adminScriptSearch").addEventListener("input", filterAdminScripts);

    if ($("btnLogin")) $("btnLogin").addEventListener("click", function () {
      var email = ($("authEmail").value || "").trim();
      var pass = $("authPass").value || "";
      if (!email || !pass) { setMsg("Email dan password wajib diisi.", false); return; }
      setMsg("Memproses...", true);
      HUB_AUTH.signIn(email, pass).then(function (r) {
        if (r && r.error) { setMsg(r.error.message, false); return; }
        setMsg("Berhasil masuk.", true);
        setTimeout(function () { closeAuth(); toast("Selamat datang"); }, 400);
      });
    });

    if ($("btnRegister")) $("btnRegister").addEventListener("click", function () {
      var email = ($("authEmail").value || "").trim();
      var pass = $("authPass").value || "";
      if (!email || !pass) { setMsg("Email dan password wajib diisi.", false); return; }
      if (pass.length < 6) { setMsg("Password minimal 6 karakter.", false); return; }
      setMsg("Mendaftar...", true);
      HUB_AUTH.signUp(email, pass).then(function (r) {
        if (r && r.error) { setMsg(r.error.message, false); return; }
        if (r && r.data && r.data.session) {
          setMsg("Akun dibuat dan langsung masuk.", true);
          setTimeout(closeAuth, 500);
        } else {
          setMsg("Akun dibuat. Cek email untuk konfirmasi, lalu masuk.", true);
        }
      });
    });

    document.addEventListener("keydown", function (e) {
      if (e.key === "Escape") { closeAuth(); closeAdmin(); }
    });
    ["authModal", "adminModal"].forEach(function (id) {
      var m = $(id);
      if (m) m.addEventListener("click", function (e) { if (e.target === m) m.hidden = true; });
    });
  });
})();
