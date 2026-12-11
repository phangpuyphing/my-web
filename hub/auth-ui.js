/* UI login + panel admin */
(function () {
  function $(id) { return document.getElementById(id); }
  function toast(t) { if (window.HUB_TOAST) window.HUB_TOAST(t); }
  function esc(t) {
    return String(t == null ? "" : t).replace(/[&<>"]/g, function (c) {
      return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c];
    });
  }
  function setMsg(t, ok) {
    var m = $("authMsg");
    if (!m) return;
    m.textContent = t || "";
    m.className = "form-msg" + (ok ? " ok" : t ? " err" : "");
  }
  function openAuth() { if ($("authModal")) $("authModal").hidden = false; }
  function closeAuth() { if ($("authModal")) $("authModal").hidden = true; }
  function openAdmin() { if ($("adminModal")) { $("adminModal").hidden = false; renderAdmin(); } }
  function closeAdmin() { if ($("adminModal")) $("adminModal").hidden = true; }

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
