/* Auth modal + admin panel (vip-role v2) */
(function () {
  var $ = function (id) { return document.getElementById(id); };
  var authMode = "login";
  var users = [];
  var allEnts = [];
  var subs = [];
  var selectedUserId = "";
  var accessUserCombo = null;
  var grantScriptCombo = null;
  var combosReady = false;
  var adminLoaded = false;
  var adminTab = "overview";
  var userPage = 1;
  var USER_PAGE_SIZE = 25;
  var VIP_PLANS = ["Lifetime"].concat([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12].map(function (n) { return n + " Bulan"; }));

  function toast(msg, kind) { if (window.HUB_TOAST) window.HUB_TOAST(msg, kind); }
  function esc(t) {
    return String(t == null ? "" : t).replace(/[&<>"]/g, function (c) {
      return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c];
    });
  }
  function fmtDate(v) {
    if (!v) return "—";
    var d = new Date(v);
    if (isNaN(d.getTime())) return "—";
    return d.toLocaleDateString("id-ID", { day: "numeric", month: "short", year: "numeric" });
  }
  function rupiah(n) {
    var num = Number(n) || 0;
    return "Rp " + num.toLocaleString("id-ID");
  }
  function scripts() { return (window.HUB_SCRIPTS && window.HUB_SCRIPTS()) || []; }
  function scriptName(id) {
    var list = scripts();
    for (var i = 0; i < list.length; i++) if (list[i].id === id) return list[i].name;
    return id;
  }
  function userName(id) {
    for (var i = 0; i < users.length; i++) if (users[i].id === id) return users[i].email || users[i].id;
    return id;
  }
  function authApi() { return window.HUB_AUTH || null; }

  /* ================= CAPTCHA (Turnstile / hCaptcha) ================= */
  var captchaState = { provider: "", widgetId: null, token: "", scriptPromise: null, loadTimer: null };

  function captchaStatus(text, bad) {
    var el = $("captchaStatus");
    if (!el) return;
    el.textContent = text || "";
    el.className = "captcha-status" + (bad ? " bad" : "");
  }
  function clearCaptchaTimer() {
    if (captchaState.loadTimer) { clearTimeout(captchaState.loadTimer); captchaState.loadTimer = null; }
  }
  function armCaptchaTimer() {
    clearCaptchaTimer();
    captchaState.loadTimer = setTimeout(function () {
      if (!captchaState.token) {
        captchaStatus("Verifikasi Cloudflare belum selesai dimuat. Cek koneksi / matikan adblock, lalu muat ulang halaman.", true);
      }
    }, 12000);
  }

  function captchaCfg() {
    var CFG = window.HUB_CONFIG || {};
    var provider = String(CFG.CAPTCHA_PROVIDER || "").toLowerCase();
    var siteKey = String(CFG.CAPTCHA_SITE_KEY || "");
    if ((provider !== "turnstile" && provider !== "hcaptcha") || !siteKey) return null;
    return { provider: provider, siteKey: siteKey };
  }
  function captchaLib(provider) {
    return window[provider === "turnstile" ? "turnstile" : "hcaptcha"] || null;
  }
  function loadCaptchaScript(cfg) {
    if (captchaState.scriptPromise) return captchaState.scriptPromise;
    captchaState.scriptPromise = new Promise(function (resolve, reject) {
      var src = cfg.provider === "turnstile"
        ? "https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit"
        : "https://js.hcaptcha.com/1/api.js?render=explicit";
      var s = document.createElement("script");
      s.src = src;
      s.async = true;
      s.defer = true;
      s.onload = function () {
        var lib = captchaLib(cfg.provider);
        if (lib && lib.render) resolve(lib);
        else { captchaState.scriptPromise = null; reject(new Error("captcha lib missing")); }
      };
      s.onerror = function () { captchaState.scriptPromise = null; reject(new Error("captcha script failed")); };
      document.head.appendChild(s);
    });
    return captchaState.scriptPromise;
  }
  function onCaptchaToken(t) { captchaState.token = t || ""; if (captchaState.token) { clearCaptchaTimer(); captchaStatus(""); } }
  function renderCaptcha() {
    var box = $("captchaBox"), host = $("captchaWidget");
    var cfg = captchaCfg();
    if (!box || !host) return;
    if (!cfg) { box.hidden = true; host.innerHTML = ""; captchaStatus(""); return; }
    box.hidden = false;
    captchaStatus("Memuat verifikasi Cloudflare...");
    if (captchaState.widgetId !== null && captchaState.provider === cfg.provider) {
      captchaState.token = "";
      armCaptchaTimer();
      var lib0 = captchaLib(cfg.provider);
      try { if (lib0 && lib0.reset) lib0.reset(captchaState.widgetId); } catch (e) {}
      return;
    }
    host.innerHTML = "";
    captchaState.provider = cfg.provider;
    captchaState.token = "";
    armCaptchaTimer();
    loadCaptchaScript(cfg).then(function (lib) {
      try {
        captchaState.widgetId = lib.render(host, {
          sitekey: cfg.siteKey,
          theme: "dark",
          callback: onCaptchaToken,
          "expired-callback": function () { captchaState.token = ""; captchaStatus("Verifikasi kedaluwarsa, centang ulang.", true); },
          "error-callback": function () { captchaState.token = ""; clearCaptchaTimer(); captchaStatus("Verifikasi Cloudflare gagal dimuat. Matikan adblock / cek koneksi lalu muat ulang.", true); }
        });
        setTimeout(function () {
          if (captchaState.widgetId !== null && !captchaState.token) captchaStatus("");
        }, 1800);
      } catch (e) { captchaState.token = ""; clearCaptchaTimer(); captchaStatus("Verifikasi Cloudflare gagal dimuat. Muat ulang halaman.", true); }
    }).catch(function () { captchaState.token = ""; clearCaptchaTimer(); captchaStatus("Script verifikasi Cloudflare gagal dimuat. Cek koneksi lalu muat ulang.", true); });
  }
  function resetCaptcha() {
    var cfg = captchaCfg();
    captchaState.token = "";
    if (!cfg) return;
    armCaptchaTimer();
    if (captchaState.widgetId === null) return;
    var lib = captchaLib(cfg.provider);
    try { if (lib && lib.reset) lib.reset(captchaState.widgetId); } catch (e) {}
  }
  function currentCaptchaToken() {
    var cfg = captchaCfg();
    if (!cfg) return "";
    if (captchaState.token) return captchaState.token;
    var lib = captchaLib(cfg.provider);
    try {
      if (lib && lib.getResponse && captchaState.widgetId !== null) {
        captchaState.token = lib.getResponse(captchaState.widgetId) || "";
      }
    } catch (e) {}
    return captchaState.token;
  }

  /* Password policy untuk pendaftaran baru. */
  var COMMON_PASSWORDS = {
    "password": 1, "password1": 1, "password123": 1, "12345678": 1, "123456789": 1,
    "1234567890": 1, "qwerty123": 1, "qwertyui": 1, "iloveyou": 1, "admin123": 1,
    "welcome1": 1, "abc12345": 1, "letmein1": 1, "ipuyhub1": 1, "rahasia123": 1
  };
  function passwordProblem(pass) {
    if (pass.length < 8) return "Password minimal 8 karakter.";
    if (!/[A-Za-z]/.test(pass) || !/\d/.test(pass)) return "Password harus kombinasi huruf dan angka.";
    if (COMMON_PASSWORDS[String(pass).toLowerCase()]) return "Password terlalu mudah ditebak.";
    return "";
  }

  function setMsg(t, ok) {
    var m = $("authMsg");
    if (!m) return;
    m.textContent = t || "";
    m.className = "form-msg" + (ok ? " ok" : t ? " err" : "");
  }

  /* ================= AUTH MODAL ================= */

  function openAuth(mode) {
    setMode(mode || "login");
    setMsg("");
    var m = $("authModal");
    if (!m) return;
    m.hidden = false;
    document.body.style.overflow = "hidden";
    renderCaptcha();
    setTimeout(function () { if ($("authEmail")) $("authEmail").focus(); }, 60);
  }

  function closeAuth() {
    var m = $("authModal");
    if (m) m.hidden = true;
    if (!document.querySelector(".modal:not([hidden])")) document.body.style.overflow = "";
    resetCaptcha();
    setMsg("");
  }

  function setMode(mode) {
    authMode = mode === "register" ? "register" : "login";
    var reg = authMode === "register";
    document.querySelectorAll("#authTabs button").forEach(function (b) {
      b.classList.toggle("active", b.getAttribute("data-auth-tab") === authMode);
    });
    if ($("authTitle")) $("authTitle").textContent = reg ? "Bikin akun IPUY HUB" : "Selamat datang lagi";
    if ($("authSub")) $("authSub").textContent = reg
      ? "Daftar sekali untuk akses semua script berbayar yang kamu beli."
      : "Masuk pakai email atau akun Discord kamu.";
    if ($("nameField")) $("nameField").hidden = !reg;
    if ($("pass2Field")) $("pass2Field").hidden = !reg;
    if ($("passMeter")) $("passMeter").hidden = !reg;
    if ($("authSubmit")) $("authSubmit").textContent = reg ? "Buat akun" : "Masuk ke akun";
    if ($("authFoot")) $("authFoot").innerHTML = reg
      ? 'Sudah punya akun? <button type="button" class="link-btn" data-auth-switch="login">Masuk di sini</button>'
      : 'Belum punya akun? <button type="button" class="link-btn" data-auth-switch="register">Daftar gratis</button>';
    if ($("authPass")) $("authPass").setAttribute("autocomplete", reg ? "new-password" : "current-password");
    if ($("regPass2")) $("regPass2").value = "";
    setMsg("");
    updateMeter();
  }

  function passScore(v) {
    if (!v) return 0;
    var s = 0;
    if (v.length >= 8) s++;
    if (v.length >= 12) s++;
    if (/[A-Z]/.test(v) && /[a-z]/.test(v)) s++;
    if (/\d/.test(v) && /[^A-Za-z0-9]/.test(v)) s++;
    return Math.min(s, 4);
  }

  function updateMeter() {
    var meter = $("passMeter");
    var pass = $("authPass");
    if (!meter || !pass) return;
    var score = passScore(pass.value);
    meter.className = "meter" + (score ? " s" + score : "");
  }

  function translateAuthError(msg) {
    var m = String(msg || "").toLowerCase();
    if (m.indexOf("invalid login") !== -1) return "Email atau password salah.";
    if (m.indexOf("email not confirmed") !== -1) return "Email belum dikonfirmasi. Cek inbox dulu.";
    if (m.indexOf("already registered") !== -1 || m.indexOf("already been registered") !== -1) return "Email ini sudah terdaftar. Coba masuk.";
    if (m.indexOf("password") !== -1 && m.indexOf("6") !== -1) return "Password minimal 6 karakter.";
    if (m.indexOf("rate") !== -1 || m.indexOf("too many") !== -1) return "Terlalu banyak percobaan. Tunggu sebentar.";
    if (m.indexOf("captcha") !== -1) return "Verifikasi keamanan gagal. Muat ulang halaman lalu coba lagi.";
    if (m.indexOf("provider") !== -1 && m.indexOf("not enabled") !== -1) return "Login provider ini belum diaktifkan di Supabase.";
    if (m.indexOf("confirmation email") !== -1 || m.indexOf("sending") !== -1) return "Gagal kirim email konfirmasi (SMTP belum diatur). Hubungi admin.";
    if (m.indexOf("redirect") !== -1 && m.indexOf("not allowed") !== -1) return "URL hub belum masuk daftar redirect Supabase.";
    if (m.indexOf("signups not allowed") !== -1 || m.indexOf("signup is disabled") !== -1) return "Pendaftaran akun baru sedang ditutup di Supabase.";
    if (m.indexOf("supabase belum") !== -1) return "Login belum dikonfigurasi.";
    return msg || "Terjadi kesalahan. Coba lagi.";
  }

  /* Tombol OAuth yang provider-nya belum diaktifkan di Supabase dimatikan
     biar nggak nge-redirect ke halaman error. */
  function refreshProviders() {
    var CFG = window.HUB_CONFIG || {};
    if (!CFG.SUPABASE_URL) return;
    fetch(CFG.SUPABASE_URL.replace(/\/$/, "") + "/auth/v1/settings", {
      headers: { apikey: CFG.SUPABASE_ANON_KEY || "" }
    }).then(function (r) { return r.json(); }).then(function (j) {
      var ext = (j && j.external) || {};
      [["oauthDiscord", "discord"], ["oauthGoogle", "google"]].forEach(function (pair) {
        var btn = $(pair[0]);
        if (!btn) return;
        var ok = ext[pair[1]] === true;
        btn.disabled = !ok;
        btn.classList.toggle("is-off", !ok);
        btn.title = ok ? "" : "Provider ini belum diaktifkan di Supabase.";
      });
    }).catch(function () {});
  }

  function handleSubmit(e) {
    e.preventDefault();
    var api = authApi();
    var email = ($("authEmail") ? $("authEmail").value : "").trim();
    var pass = $("authPass") ? $("authPass").value : "";
    var pass2 = $("regPass2") ? $("regPass2").value : "";
    var name = $("regName") ? $("regName").value.trim() : "";
    var submit = $("authSubmit");

    if (!api || !api.configOk || !api.configOk()) { setMsg("Login belum dikonfigurasi."); return; }
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) { setMsg("Format email belum benar."); return; }
    if (authMode === "register") {
      var problem = passwordProblem(pass);
      if (problem) { setMsg(problem); return; }
      if (pass !== pass2) { setMsg("Ulangi password belum sama."); return; }
    } else if (pass.length < 6) {
      setMsg("Password minimal 6 karakter.");
      return;
    }
    var needCaptcha = !!captchaCfg();
    var captchaToken = needCaptcha ? currentCaptchaToken() : "";
    if (needCaptcha && !captchaToken) { setMsg("Selesaikan verifikasi keamanan dulu."); return; }

    function busy(on) {
      if (!submit) return;
      submit.disabled = on;
      submit.textContent = on ? "Memproses…" : authMode === "register" ? "Buat akun" : "Masuk ke akun";
    }
    busy(true);
    setMsg("");

    if (authMode === "register") {
      api.signUp(email, pass, name, captchaToken).then(function (r) {
        busy(false);
        resetCaptcha();
        if (r && r.error) { setMsg(translateAuthError(r.error.message)); return; }
        if (r && r.data && r.data.session) {
          setMsg("Akun dibuat. Selamat datang!", true);
          setTimeout(closeAuth, 500);
        } else {
          setMsg("Akun dibuat. Cek email untuk konfirmasi, lalu masuk.", true);
          setMode("login");
          if ($("authEmail")) $("authEmail").value = email;
          setMsg("Akun dibuat. Cek email untuk konfirmasi, lalu masuk.", true);
        }
      }).catch(function (err) { busy(false); resetCaptcha(); setMsg(translateAuthError(err && err.message)); });
    } else {
      api.signIn(email, pass, captchaToken).then(function (r) {
        busy(false);
        resetCaptcha();
        if (r && r.error) { setMsg(translateAuthError(r.error.message)); return; }
        setMsg("Berhasil masuk. Mengalihkan…", true);
        setTimeout(closeAuth, 450);
      }).catch(function (err) { busy(false); resetCaptcha(); setMsg(translateAuthError(err && err.message)); });
    }
  }

  function oauth(provider, label) {
    var api = authApi();
    if (!api || !api.signInWithOAuth) return;
    if (!api.configOk || !api.configOk()) { setMsg("Login belum dikonfigurasi."); return; }
    var needCaptcha = !!captchaCfg();
    var captchaToken = needCaptcha ? currentCaptchaToken() : "";
    if (needCaptcha && !captchaToken) { setMsg("Selesaikan verifikasi keamanan dulu."); return; }
    setMsg("Mengalihkan ke " + label + "…", true);
    api.signInWithOAuth(provider).then(function (r) {
      if (r && r.error) setMsg(translateAuthError(r.error.message));
    }).catch(function (err) { setMsg(translateAuthError(err && err.message)); });
  }

  function forgotPassword() {
    var api = authApi();
    var email = ($("authEmail") ? $("authEmail").value : "").trim();
    if (!api || !api.resetPassword) return;
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) { setMsg("Isi email dulu, lalu tekan Lupa password."); return; }
    var needCaptcha = !!captchaCfg();
    var captchaToken = needCaptcha ? currentCaptchaToken() : "";
    if (needCaptcha && !captchaToken) { setMsg("Selesaikan verifikasi keamanan dulu."); return; }
    api.resetPassword(email, captchaToken).then(function (r) {
      resetCaptcha();
      if (r && r.error) { setMsg(translateAuthError(r.error.message)); return; }
      setMsg("Link reset password sudah dikirim ke email kamu.", true);
    }).catch(function (err) { resetCaptcha(); setMsg(translateAuthError(err && err.message)); });
  }

  /* ================= ADMIN PANEL ================= */

  var ADMIN_META = {
    overview: { title: "Ringkasan", sub: "Pantau katalog, pengguna, dan akses." },
    scripts: { title: "Script", sub: "Atur harga, status gratis/berbayar, promo gratis, dan unduh katalog." },
    users: { title: "Pengguna", sub: "Daftar akun yang terdaftar di hub." },
    access: { title: "Akses", sub: "Beri atau cabut akses script berbayar." },
    code: { title: "Ekspor", sub: "Ambil JSON katalog terbaru untuk scripts.json." }
  };

  function isAdmin() { var a = authApi(); return !!(a && a.isAdmin && a.isAdmin()); }

  function openAdmin() {
    var api = authApi();
    if (!api || !api.getUser || !api.getUser()) { toast("Masuk dulu sebagai admin.", "err"); openAuth("login"); return; }
    if (!isAdmin()) { toast("Akun ini bukan admin.", "err"); return; }
    var m = $("adminModal");
    if (!m) return;
    m.hidden = false;
    document.body.style.overflow = "hidden";
    var u = api.getUser();
    if ($("adminWho")) $("adminWho").textContent = (u && u.email) || "Admin";
    setAdminTab(adminTab || "overview");
    if (!adminLoaded) refreshAdmin();
    else { renderScriptsTab(); renderUsersTab(); renderAccessTab(); renderOverview(); renderCode(); }
  }

  function closeAdmin() {
    var m = $("adminModal");
    if (m) m.hidden = true;
    if (!document.querySelector(".modal:not([hidden])")) document.body.style.overflow = "";
  }

  function setAdminTab(tab) {
    if (!ADMIN_META[tab]) tab = "overview";
    adminTab = tab;
    document.querySelectorAll("#adminNav button").forEach(function (b) {
      b.classList.toggle("active", b.getAttribute("data-admin-tab") === tab);
    });
    document.querySelectorAll(".admin-panel").forEach(function (p) {
      p.classList.toggle("active", p.id === "panel-" + tab);
    });
    var meta = ADMIN_META[tab];
    if ($("adminTitle")) $("adminTitle").textContent = meta.title;
    if ($("adminSub")) $("adminSub").textContent = meta.sub;
  }

  function refreshAdmin() {
    var api = authApi();
    if (!api) return;
    Promise.all([
      api.listUsers ? api.listUsers() : Promise.resolve({ data: [] }),
      api.listAllEntitlements ? api.listAllEntitlements() : Promise.resolve({ data: [] }),
      api.listSubscriptions ? api.listSubscriptions() : Promise.resolve({ data: [] })
    ]).then(function (res) {
      var ures = res[0] || {};
      var eres = res[1] || {};
      var sres = res[2] || {};
      users = Array.isArray(ures.data) ? ures.data : [];
      allEnts = Array.isArray(eres.data) ? eres.data : [];
      subs = Array.isArray(sres.data) ? sres.data : [];
      adminLoaded = true;
      if (ures.error) toast("Gagal memuat pengguna: " + (ures.error.message || "akses ditolak"), "err");
      renderAllAdmin();
    }).catch(function (err) {
      adminLoaded = true;
      toast("Gagal memuat data admin: " + (err && err.message ? err.message : "kesalahan"), "err");
      renderAllAdmin();
    });
  }

  function renderAllAdmin() {
    renderOverview();
    renderScriptsTab();
    renderUsersTab();
    renderAccessTab();
    renderCode();
  }

  function renderOverview() {
    var list = scripts();
    var free = list.filter(function (s) { return !s.paid; }).length;
    var paid = list.length - free;
    var types = {};
    list.forEach(function (s) { types[s.type || "script"] = (types[s.type || "script"] || 0) + 1; });
    if ($("ovScripts")) $("ovScripts").textContent = list.length;
    if ($("ovTypes")) $("ovTypes").textContent = Object.keys(types).map(function (k) { return (types[k]) + " " + k; }).join(" · ") || "—";
    if ($("ovFree")) $("ovFree").textContent = free;
    if ($("ovPaid")) $("ovPaid").textContent = paid;
    if ($("ovUsers")) $("ovUsers").textContent = users.length;
    if ($("ovAdmins")) $("ovAdmins").textContent = users.length + " akun terdaftar";
    if ($("ovAccess")) $("ovAccess").textContent = allEnts.length;
    if ($("ovGenerated")) $("ovGenerated").textContent = "Katalog " + fmtDate((window.HUB_SCRIPTS && window.HUB_SCRIPTS.generated) || "");

    var vipUsers = users.filter(function (u) { return !u.is_admin && tierState(u, "vip").active; });
    var vvipUsers = users.filter(function (u) { return !u.is_admin && tierState(u, "vvip").active; });
    if ($("ovVip")) $("ovVip").textContent = vipUsers.length;
    if ($("ovVvip")) $("ovVvip").textContent = vvipUsers.length;
    if ($("ovVipNote")) $("ovVipNote").textContent = vvipUsers.length + " di antaranya VVIP";
    if ($("ovVvipNote")) $("ovVvipNote").textContent = "Semua script berbayar";
    if ($("ovSubCount")) $("ovSubCount").textContent = (vipUsers.length + vvipUsers.length) + " aktif";

    var activeList = vvipUsers.map(function (u) { return { u: u, tier: "vvip" }; })
      .concat(vipUsers.filter(function (u) { return !tierState(u, "vvip").active; }).map(function (u) { return { u: u, tier: "vip" }; }))
      .sort(function (a, b) {
        var ea = tierState(a.u, a.tier).expires, eb = tierState(b.u, b.tier).expires;
        if (!ea) return -1;
        if (!eb) return 1;
        return Date.parse(ea) - Date.parse(eb);
      });
    if ($("ovSubs")) {
      $("ovSubs").innerHTML = activeList.length ? activeList.map(function (it) {
        var st = tierState(it.u, it.tier);
        return '<div class="ov-item">' +
          '<span class="pill ' + (it.tier === "vvip" ? "vvip" : "vip") + '">' + (it.tier === "vvip" ? "VVIP" : "VIP") + "</span>" +
          '<div><b>' + esc(it.u.email || it.u.id) + '</b><span>' + esc(st.plan || (it.tier === "vvip" ? "VVIP" : "VIP")) + " · " + esc(st.timeText) + "</span></div>" +
          '<span class="tier-time ' + (it.tier === "vvip" ? "vvip" : "") + '">' + (st.rem ? "<b>" + esc(st.rem) + "</b>" : "<b>∞</b>") + "</span>" +
        "</div>";
      }).join("") : '<p class="muted">Belum ada VIP / VVIP aktif.</p>';
    }
    if ($("ovSubHistory")) {
      $("ovSubHistory").innerHTML = subs.length ? subs.slice(0, 6).map(function (s) {
        var u = users.find(function (x) { return x.id === s.user_id; });
        return '<div class="ov-item">' +
          '<span class="pill ' + (s.tier === "vvip" ? "vvip" : "vip") + '">' + String(s.tier || "").toUpperCase() + "</span>" +
          '<div><b>' + esc((u && u.email) || s.user_id) + '</b><span>' + esc(s.plan || "-") + " · " + fmtDateTime(s.created_at) + "</span></div>" +
          '<span class="tier-time ' + (s.tier === "vvip" ? "vvip" : "") + '">' + esc(s.expires_at ? ("s/d " + fmtDate(s.expires_at)) : "Lifetime") + "</span>" +
        "</div>";
      }).join("") : '<p class="muted">Belum ada riwayat pembelian.</p>';
    }

    var recent = list.slice().sort(function (a, b) {
      return String(b.updated || "").localeCompare(String(a.updated || ""));
    }).slice(0, 5);
    if ($("ovRecent")) {
      $("ovRecent").innerHTML = recent.length ? recent.map(function (s) {
        return '<div class="ov-item">' +
          '<img src="' + esc(s.image) + '" alt="" />' +
          '<div><b>' + esc(s.name) + '</b><span>' + esc(s.game || s.category || "") + " · " + fmtDate(s.updated) + " · " + (s.paid ? rupiah(s.price || 0) : "Gratis") + "</span></div>" +
          '<span class="pill ' + (s.paid ? "" : "admin") + '">' + (s.paid ? "Paid" : "Free") + "</span>" +
        "</div>";
      }).join("") : '<p class="muted">Belum ada script.</p>';
    }
    if ($("ovBars")) {
      var total = list.length || 1;
      var names = { script: "Script", ugc: "UGC", event: "Event" };
      var keys = Object.keys(types).sort();
      $("ovBars").innerHTML = keys.length ? keys.map(function (k) {
        var count = types[k];
        return '<div class="ov-bar"><span><b>' + esc(names[k] || k) + "</b><em>" + count + " item</em></span>" +
          '<i><b style="width:' + Math.round(count / total * 100) + '%"></b></i></div>';
      }).join("") : '<p class="muted">Belum ada data tipe.</p>';
      if (keys.length) {
        var freePct = Math.round(free / total * 100);
        $("ovBars").innerHTML += '<div class="ov-bar"><span><b>Gratis vs Berbayar</b><em>' + free + " / " + paid + "</em></span>" +
          '<i><b style="width:' + freePct + '%"></b></i></div>';
      }
    }
  }

  function toLocalInput(iso) {
    if (!iso) return "";
    var d = new Date(iso);
    if (isNaN(d.getTime())) return "";
    var pad = function (n) { return String(n).padStart(2, "0"); };
    return d.getFullYear() + "-" + pad(d.getMonth() + 1) + "-" + pad(d.getDate()) +
      "T" + pad(d.getHours()) + ":" + pad(d.getMinutes());
  }

  function fromLocalInput(value) {
    if (!value) return null;
    var d = new Date(value);
    return isNaN(d.getTime()) ? null : d.toISOString();
  }

  function fmtDateTime(iso) {
    if (!iso) return "-";
    var d = new Date(iso);
    if (isNaN(d.getTime())) return "-";
    return d.toLocaleString("id-ID", {
      day: "numeric", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit"
    });
  }
  function latestSub(userId, tier) {
    for (var i = 0; i < subs.length; i++) {
      if (subs[i].user_id === userId && subs[i].tier === tier) return subs[i];
    }
    return null;
  }
  function remainingParts(iso) {
    if (!iso) return null;
    var diff = Date.parse(iso) - Date.now();
    if (isNaN(diff)) return null;
    if (diff <= 0) return { days: 0, hours: 0, mins: 0, totalHours: 0, expired: true };
    var totalHours = Math.floor(diff / 3600000);
    var days = Math.floor(diff / 86400000);
    var hours = Math.floor((diff % 86400000) / 3600000);
    var mins = Math.floor((diff % 3600000) / 60000);
    return { days: days, hours: hours, mins: mins, totalHours: totalHours, expired: false };
  }
  function remainingText(iso) {
    var p = remainingParts(iso);
    if (!p) return "";
    if (p.expired) return "0 hari 0 jam (kedaluwarsa)";
    if (p.days > 0) return p.days + " hari " + p.hours + " jam";
    return p.hours + " jam " + p.mins + " menit";
  }
  function daysUntil(iso) {
    var p = remainingParts(iso);
    return p ? p.days : null;
  }
  function planMonths(plan) {
    var m = String(plan || "").match(/^(\d{1,2})\s*Bulan/i);
    return m ? parseInt(m[1], 10) : 0;
  }
  function addMonths(date, months) {
    var d = new Date(date.getTime());
    var day = d.getDate();
    d.setMonth(d.getMonth() + months);
    if (d.getDate() < day) d.setDate(0);
    return d;
  }
  function computeExpiry(plan, fromIso) {
    if (!plan || plan === "Lifetime") return null;
    var months = planMonths(plan);
    if (!months) return null;
    var base = fromIso ? new Date(fromIso) : new Date();
    if (isNaN(base.getTime())) base = new Date();
    return addMonths(base, months).toISOString();
  }
  function tierState(u, tier) {
    var flag = tier === "vvip" ? !!u.is_vvip : !!u.is_vip;
    var sub = latestSub(u.id, tier);
    var expires = sub ? (sub.expires_at || null) : (tier === "vvip" ? (u.vvip_expires_at || null) : null);
    var plan = sub ? (sub.plan || "") : (tier === "vvip" ? String(u.vvip_plan || "").replace(/^VIP:/i, "") : String(u.vvip_plan || "").replace(/^VIP:/i, ""));
    if (tier === "vip" && !sub && /^VIP:/i.test(String(u.vvip_plan || ""))) {
      expires = u.vvip_expires_at || null;
      plan = String(u.vvip_plan).slice(4);
    }
    if (tier === "vvip" && /^VIP:/i.test(String(u.vvip_plan || "")) && !sub) {
      expires = null;
      plan = "";
    }
    var expired = !!(expires && Date.parse(expires) <= Date.now());
    var active = flag && !expired;
    var left = daysUntil(expires);
    var rem = remainingText(expires);
    var timeText = !active ? (expired ? "Kedaluwarsa " + fmtDateTime(expires) : "-")
      : (expires ? "s/d " + fmtDateTime(expires) + (rem ? " (" + rem + " lagi)" : "") : "Lifetime");
    return { flag: flag, active: active, expired: expired, expires: expires, plan: plan, timeText: timeText, left: left, rem: rem, sub: sub };
  }
  function pillFor(u, me) {
    var admin = !!(u.is_admin || (me && u.id === me.id && isAdmin()));
    if (admin) return '<span class="pill admin">Admin</span>';
    var vvip = tierState(u, "vvip");
    if (vvip.active) return '<span class="pill vvip">VVIP</span>';
    var vip = tierState(u, "vip");
    if (vip.active) return '<span class="pill vip">VIP</span>';
    if (vvip.flag && vvip.expired) return '<span class="pill expired">VVIP Expired</span>';
    if (vip.flag && vip.expired) return '<span class="pill expired">VIP Expired</span>';
    return '<span class="pill user">Pengguna</span>';
  }

  function promoInfo(fromRaw, untilRaw) {
    var from = fromLocalInput(fromRaw);
    var until = fromLocalInput(untilRaw);
    if (!until) return { cls: "off", text: "Pilih waktu selesai promo" };
    var now = Date.now();
    if (from && Date.parse(until) <= Date.parse(from)) return { cls: "err", text: "Waktu selesai harus setelah mulai" };
    if (Date.parse(until) <= now) return { cls: "expired", text: "Kedaluwarsa " + fmtDateTime(until) };
    if (from && Date.parse(from) > now) return { cls: "scheduled", text: "Terjadwal mulai " + fmtDateTime(from) };
    return { cls: "live", text: "Aktif sekarang s/d " + fmtDateTime(until) };
  }

  function updatePromoPreview(row) {
    if (!row) return;
    var state = row.querySelector(".sr-promo-state");
    if (!state) return;
    var on = row.querySelector(".sr-promo") && row.querySelector(".sr-promo").checked;
    if (!on) { state.className = "sr-promo-state off"; state.textContent = "Promo nonaktif"; return; }
    var info = promoInfo(
      row.querySelector(".sr-free-from") ? row.querySelector(".sr-free-from").value : "",
      row.querySelector(".sr-free-until") ? row.querySelector(".sr-free-until").value : ""
    );
    state.className = "sr-promo-state " + info.cls;
    state.textContent = info.text;
  }

  function syncRowControls(row) {
    if (!row) return;
    var paid = row.querySelector(".sr-paid") && row.querySelector(".sr-paid").checked;
    var promo = row.querySelector(".sr-promo");
    if (promo) promo.disabled = !paid;
    var on = !!(paid && promo && promo.checked);
    var fromEl = row.querySelector(".sr-free-from");
    var untilEl = row.querySelector(".sr-free-until");
    if (fromEl) fromEl.disabled = !on;
    if (untilEl) untilEl.disabled = !on;
    updatePromoPreview(row);
  }

  function renderScriptsTab() {
    var box = $("scriptList");
    if (!box) return;
    var q = ($("scriptSearch") ? $("scriptSearch").value : "").trim().toLowerCase();
    var list = scripts().filter(function (s) {
      if (!q) return true;
      return (s.name + " " + s.id + " " + (s.game || "")).toLowerCase().indexOf(q) !== -1;
    });
    if (!list.length) { box.innerHTML = '<p class="muted" style="padding:18px">Tidak ada script yang cocok.</p>'; return; }
    box.innerHTML = list.map(function (s) {
      var promoOn = s.paid && !!(s.freeFrom || s.freeUntil);
      var fromVal = toLocalInput(s.freeFrom);
      var untilVal = toLocalInput(s.freeUntil);
      var info = promoOn ? promoInfo(fromVal, untilVal) : { cls: "off", text: "Promo nonaktif" };
      if (promoOn && !untilVal) info = { cls: "off", text: "Pilih waktu selesai promo" };
      return '<div class="script-row" data-id="' + esc(s.id) + '">' +
        '<img src="' + esc(s.image) + '" alt="" />' +
        '<div class="sr-info"><b>' + esc(s.name) + '</b><span>' + esc(s.id) + " · v" + esc(s.version || "1.0.0") + " · " + fmtDate(s.updated) + "</span></div>" +
        '<div class="sr-controls">' +
          '<input class="sr-price" type="number" min="0" step="500" value="' + Number(s.price || 0) + '"' + (s.paid ? "" : " disabled") + ' aria-label="Harga ' + esc(s.name) + '" />' +
          '<label class="toggle"><input type="checkbox" class="sr-paid"' + (s.paid ? " checked" : "") + ' /><span>Berbayar</span></label>' +
          '<label class="toggle"><input type="checkbox" class="sr-hidden"' + (s.hidden ? " checked" : "") + ' /><span>Sembunyi</span></label>' +
          '<button class="btn btn-primary btn-sm sr-save" type="button">Simpan</button>' +
        "</div>" +
        '<div class="sr-promo-row">' +
          '<label class="toggle sr-promo-toggle" title="Buka akses script berbayar ini untuk semua user selama rentang waktu"><input type="checkbox" class="sr-promo"' + (promoOn ? " checked" : "") + (s.paid ? "" : " disabled") + ' /><span>Promo gratis</span></label>' +
          '<label class="sr-date"><span>Mulai</span><input class="sr-free-from" type="datetime-local" value="' + esc(fromVal) + '"' + (promoOn ? "" : " disabled") + ' /></label>' +
          '<label class="sr-date"><span>Sampai</span><input class="sr-free-until" type="datetime-local" value="' + esc(untilVal) + '"' + (promoOn ? "" : " disabled") + ' /></label>' +
          '<span class="sr-promo-state ' + info.cls + '">' + esc(info.text) + "</span>" +
        "</div>" +
      "</div>";
    }).join("");
  }

  function renderUsersTab() {
    var body = $("userList");
    if (!body) return;
    var q = ($("userSearch") ? $("userSearch").value : "").trim().toLowerCase();
    var list = users.filter(function (u) {
      if (!q) return true;
      return ((u.email || "") + " " + (u.id || "")).toLowerCase().indexOf(q) !== -1;
    });
    var totalPages = Math.max(1, Math.ceil(list.length / USER_PAGE_SIZE));
    if (userPage > totalPages) userPage = totalPages;
    if (userPage < 1) userPage = 1;
    var start = (userPage - 1) * USER_PAGE_SIZE;
    var pageList = list.slice(start, start + USER_PAGE_SIZE);
    if ($("userCount")) $("userCount").textContent = (list.length ? (start + 1) + "–" + (start + pageList.length) + " dari " : "0 dari ") + users.length + " pengguna";
    var pager = $("userPager");
    if (pager) {
      pager.hidden = list.length <= USER_PAGE_SIZE;
      if ($("userPageInfo")) $("userPageInfo").textContent = "Halaman " + userPage + " / " + totalPages;
      if ($("userPrev")) $("userPrev").disabled = userPage <= 1;
      if ($("userNext")) $("userNext").disabled = userPage >= totalPages;
    }
    if (!list.length) { body.innerHTML = '<tr><td colspan="5" class="muted">Tidak ada pengguna yang cocok.</td></tr>'; return; }
    var me = (authApi() && authApi().getUser && authApi().getUser()) || null;
    body.innerHTML = pageList.map(function (u) {
      var email = u.email || "(tanpa email)";
      var initial = email.charAt(0).toUpperCase();
      var count = allEnts.filter(function (e) { return e.user_id === u.id; }).length;
      var admin = !!(u.is_admin || (me && u.id === me.id && isAdmin()));
      var stVip = tierState(u, "vip");
      var stVvip = tierState(u, "vvip");
      var main = stVvip.active ? stVvip : stVip;
      var timeCls = main.expired ? "expired" : (stVvip.active ? "vvip" : "");
      var planLabel = main.plan ? esc(main.plan) + " · " : "";
      var targetDefault = stVvip.flag ? "vvip" : "vip";
      var editState = stVip;
      if (targetDefault === "vvip") editState = stVvip;
      var planOptions = VIP_PLANS.map(function (p) {
        return '<option value="' + esc(p) + '"' + (editState.plan === p ? " selected" : "") + ">" + esc(p) + "</option>";
      }).join("");
      var vipLine = stVip.flag ? ('<div class="tier-time ' + (stVip.expired ? "expired" : "") + '"><span class="pill vip">VIP</span> ' + esc(stVip.plan ? stVip.plan + " · " : "") + "<b>" + esc(stVip.timeText) + "</b></div>") : "";
      var vvipLine = stVvip.flag ? ('<div class="tier-time ' + (stVvip.expired ? "expired" : "vvip") + '"><span class="pill vvip">VVIP</span> ' + esc(stVvip.plan ? stVvip.plan + " · " : "") + "<b>" + esc(stVvip.timeText) + "</b></div>") : "";
      return '<tr data-user="' + esc(u.id) + '">' +
        '<td><div class="u-cell"><span class="u-av">' + esc(initial) + '</span><div><b>' + esc(email) + '</b><span>' + esc(u.id) + "</span></div></div></td>" +
        "<td>" + pillFor(u, me) + "</td>" +
        '<td><div class="tier-cell">' +
          '<div class="tier-toggles">' +
            '<label class="toggle vip-toggle" title="Akses semua script berbayar"><input type="checkbox" class="user-vip"' + (stVip.flag ? " checked" : "") + (admin ? " disabled" : "") + ' /><span>VIP</span></label>' +
            '<label class="toggle vvip-toggle" title="VVIP: semua script berbayar + prioritas"><input type="checkbox" class="user-vvip"' + (stVvip.flag ? " checked" : "") + (admin ? " disabled" : "") + ' /><span>VVIP</span></label>' +
          "</div>" +
          (vipLine || vvipLine ? (vipLine + vvipLine) : '<div class="tier-time">—</div>') +
          (admin ? "" : '<div class="vvip-edit" data-user="' + esc(u.id) + '">' +
            '<select class="vvip-target" aria-label="Terapkan ke">' +
              '<option value="vip"' + (targetDefault === "vip" ? " selected" : "") + '>VIP</option>' +
              '<option value="vvip"' + (targetDefault === "vvip" ? " selected" : "") + '>VVIP</option>' +
            '</select>' +
            '<select class="vvip-plan" aria-label="Paket">' + planOptions + "</select>" +
            '<input class="vvip-until" type="datetime-local" value="' + esc(toLocalInput(editState.expires || computeExpiry(editState.plan || "1 Bulan", null))) + '"' + ((editState.plan || "1 Bulan") === "Lifetime" ? " disabled" : "") + ' aria-label="Berlaku sampai" />' +
            '<button class="btn btn-primary btn-sm vvip-save" type="button">Set waktu</button>' +
          "</div>") +
        "</div></td>" +
        "<td>" + esc(fmtDate(u.created_at)) + "</td>" +
        "<td>" + count + " script</td>" +
      "</tr>";
    }).join("");
  }

  function escRe(s) { return String(s).replace(/[.*+?^${}()|[\]\\]/g, "\\$&"); }

  function highlight(text, q) {
    var s = String(text == null ? "" : text);
    if (!q) return esc(s);
    var rx;
    try { rx = new RegExp(escRe(q), "ig"); } catch (e) { return esc(s); }
    var out = "", last = 0, m, guard = 0;
    while ((m = rx.exec(s)) && guard++ < 500) {
      out += esc(s.slice(last, m.index)) + "<mark>" + esc(m[0]) + "</mark>";
      last = m.index + m[0].length;
      if (!m[0].length) rx.lastIndex++;
    }
    return out + esc(s.slice(last));
  }

  function makeCombo(opt) {
    var root = $(opt.rootId), input = $(opt.inputId), hidden = $(opt.hiddenId),
        toggle = $(opt.toggleId), menu = $(opt.menuId), clear = opt.clearId ? $(opt.clearId) : null;
    if (!root || !input || !hidden || !toggle || !menu) return null;
    var items = [], value = "", label = "", activeIndex = -1, suppressOpen = false;
    var emptyText = opt.emptyText || "Tidak ada hasil.";

    function q() {
      var v = input.value.trim().toLowerCase();
      if (value && v === label.toLowerCase()) return "";
      return v;
    }
    function filtered() {
      var query = q();
      if (!query) return items;
      return items.filter(function (it) { return it.search.indexOf(query) !== -1; });
    }
    function syncClear() { if (clear) clear.hidden = !input.value; }
    function renderMenu() {
      var list = filtered(), query = q();
      if (!list.length) {
        menu.innerHTML = '<div class="combo-empty">' + esc(emptyText) + "</div>";
        activeIndex = -1;
        return list;
      }
      if (activeIndex >= list.length) activeIndex = list.length - 1;
      menu.innerHTML = list.map(function (it, i) {
        return '<button type="button" class="combo-option' + (i === activeIndex ? " active" : "") + (value && it.value === value ? " selected" : "") +
          '" role="option" data-index="' + i + '" aria-selected="' + (value && it.value === value ? "true" : "false") + '">' +
          "<b>" + highlight(it.label, query) + "</b>" +
          (it.sub ? "<span>" + highlight(it.sub, query) + "</span>" : "") +
          "</button>";
      }).join("");
      return list;
    }
    function openMenu() {
      root.classList.add("open");
      menu.hidden = false;
      input.setAttribute("aria-expanded", "true");
      renderMenu();
    }
    function closeMenu() {
      root.classList.remove("open");
      menu.hidden = true;
      input.setAttribute("aria-expanded", "false");
      activeIndex = -1;
    }
    function setValue(v) {
      value = v || "";
      label = "";
      for (var i = 0; i < items.length; i++) if (items[i].value === value) { label = items[i].label; break; }
      hidden.value = value;
      input.value = value ? (label || value) : "";
      syncClear();
    }
    function focusInput() {
      suppressOpen = true;
      try { input.focus({ preventScroll: true }); } catch (e) {}
      suppressOpen = false;
    }
    function choose(it) {
      if (!it) return;
      value = it.value;
      label = it.label || it.value;
      hidden.value = value;
      input.value = label;
      syncClear();
      closeMenu();
      if (opt.focusAfterPick !== false) {
        focusInput();
        try { input.setSelectionRange(label.length, label.length); } catch (e) {}
      }
      if (opt.onChange) opt.onChange(it);
    }
    function clearValue() {
      value = ""; label = ""; hidden.value = ""; input.value = "";
      syncClear(); closeMenu();
      if (opt.onChange) opt.onChange(null);
      if (opt.focusAfterPick !== false) focusInput();
    }

    input.addEventListener("focus", function () {
      if (!suppressOpen) openMenu();
      if (value && input.value === label) { try { input.select(); } catch (e) {} }
    });
    input.addEventListener("click", function () { if (menu.hidden && !suppressOpen) openMenu(); });
    input.addEventListener("input", function () {
      if (value && input.value !== label) { value = ""; label = ""; hidden.value = ""; }
      activeIndex = 0;
      openMenu();
      syncClear();
    });
    input.addEventListener("keydown", function (e) {
      var key = e.key;
      if (key === "ArrowDown" || key === "ArrowUp") {
        e.preventDefault();
        if (menu.hidden) { openMenu(); activeIndex = 0; renderMenu(); return; }
        var list = filtered();
        if (!list.length) return;
        activeIndex = activeIndex < 0 ? 0 : (activeIndex + (key === "ArrowDown" ? 1 : -1) + list.length) % list.length;
        renderMenu();
        var cur = menu.querySelector(".combo-option.active");
        if (cur && cur.scrollIntoView) cur.scrollIntoView({ block: "nearest" });
      } else if (key === "Enter") {
        if (!menu.hidden) {
          e.preventDefault();
          var fl = filtered();
          if (activeIndex < 0) activeIndex = 0;
          if (fl[activeIndex]) choose(fl[activeIndex]);
        }
      } else if (key === "Escape") {
        if (!menu.hidden) {
          e.preventDefault(); e.stopPropagation();
          value = hidden.value || "";
          label = "";
          for (var i = 0; i < items.length; i++) if (items[i].value === value) { label = items[i].label; break; }
          input.value = value ? (label || value) : "";
          syncClear(); closeMenu();
        }
      } else if (key === "Tab") {
        closeMenu();
      }
    });
    menu.addEventListener("mousedown", function (e) { e.preventDefault(); });
    menu.addEventListener("click", function (e) {
      var b = e.target.closest(".combo-option");
      if (!b) return;
      var list = filtered();
      var it = list[Number(b.getAttribute("data-index"))];
      if (it) choose(it);
    });
    if (toggle) toggle.addEventListener("click", function () {
      if (menu.hidden) { input.focus(); if (menu.hidden) openMenu(); }
      else closeMenu();
    });
    if (clear) clear.addEventListener("click", function () { clearValue(); });
    document.addEventListener("mousedown", function (e) {
      if (!root.contains(e.target) && !menu.hidden) closeMenu();
    });

    return {
      setItems: function (next) {
        items = next || [];
        if (value) {
          var found = false, newLabel = value;
          for (var i = 0; i < items.length; i++) if (items[i].value === value) { found = true; newLabel = items[i].label; break; }
          if (!found) { value = ""; hidden.value = ""; input.value = ""; label = ""; }
          else { label = newLabel; if (document.activeElement !== input) input.value = newLabel; }
          syncClear();
        }
        if (!menu.hidden) renderMenu();
      },
      setValue: setValue,
      getValue: function () { return hidden.value; },
      open: openMenu,
      close: closeMenu,
      items: function () { return items; }
    };
  }

  function ensureAccessCombos() {
    if (combosReady) return;
    combosReady = true;
    accessUserCombo = makeCombo({
      rootId: "accessUserCombo", inputId: "accessUserSearch", hiddenId: "accessUser",
      toggleId: "accessUserToggle", clearId: "accessUserClear", menuId: "accessUserMenu",
      emptyText: "Pengguna tidak ditemukan.",
      onChange: function (it) { selectedUserId = it ? it.value : ""; renderAccessTab(); }
    });
    grantScriptCombo = makeCombo({
      rootId: "grantScriptCombo", inputId: "grantScriptSearch", hiddenId: "grantScript",
      toggleId: "grantScriptToggle", clearId: "grantScriptClear", menuId: "grantScriptMenu",
      emptyText: "Script berbayar tidak ditemukan."
    });
  }

  function renderAccessTab() {
    ensureAccessCombos();
    var paidScripts = scripts().filter(function (s) { return !!s.paid; });
    if (accessUserCombo) {
      accessUserCombo.setItems(users.map(function (u) {
        return {
          value: u.id,
          label: u.email || u.id,
          sub: "ID: " + u.id,
          search: String((u.email || "") + " " + u.id).toLowerCase()
        };
      }));
      var current = selectedUserId || accessUserCombo.getValue();
      accessUserCombo.setValue(current);
    }
    if (grantScriptCombo) {
      grantScriptCombo.setItems(paidScripts.map(function (s) {
        return {
          value: s.id,
          label: s.name,
          sub: s.id + " · " + rupiah(s.price || 0),
          search: String((s.name || "") + " " + s.id).toLowerCase()
        };
      }));
    }
    var list = allEnts.filter(function (e) { return !selectedUserId || e.user_id === selectedUserId; });
    var tbody = $("accessList");
    if ($("accessCount")) $("accessCount").textContent = list.length + " akses";
    if (!tbody) return;
    if (!list.length) {
      tbody.innerHTML = '<tr><td colspan="4" class="muted">' + (selectedUserId ? "Pengguna ini belum punya akses berbayar." : "Pilih pengguna atau beri akses baru.") + "</td></tr>";
      return;
    }
    tbody.innerHTML = list.map(function (e) {
      return '<tr data-user="' + esc(e.user_id) + '" data-script="' + esc(e.script_id) + '">' +
        "<td>" + esc(userName(e.user_id)) + "</td>" +
        "<td>" + esc(scriptName(e.script_id)) + "</td>" +
        '<td class="muted">' + esc(e.script_id) + "</td>" +
        '<td><button class="btn btn-danger btn-sm access-revoke" type="button">Cabut</button></td>' +
      "</tr>";
    }).join("");
  }

  function renderCode() {
    var out = $("codeOut");
    if (!out) return;
    if (window.HUB_OVERRIDES && window.HUB_OVERRIDES.exportJson) out.textContent = window.HUB_OVERRIDES.exportJson();
    else out.textContent = "// katalog belum siap";
  }

  function downloadText(filename, text, type) {
    var blob = new Blob([text], { type: type || "application/json;charset=utf-8" });
    var url = URL.createObjectURL(blob);
    var a = document.createElement("a");
    a.href = url;
    a.download = filename;
    document.body.appendChild(a);
    a.click();
    document.body.removeChild(a);
    setTimeout(function () { URL.revokeObjectURL(url); }, 1500);
  }

  function bindAdmin() {
    var nav = $("adminNav");
    if (nav) nav.addEventListener("click", function (e) {
      var b = e.target.closest("button[data-admin-tab]");
      if (b) setAdminTab(b.getAttribute("data-admin-tab"));
    });
    if ($("adminClose")) $("adminClose").addEventListener("click", closeAdmin);
    if ($("adminSignOut")) $("adminSignOut").addEventListener("click", function () {
      closeAdmin();
      if (authApi() && authApi().signOut) authApi().signOut();
    });
    var backdrop = document.querySelector('#adminModal .modal-backdrop');
    if (backdrop) backdrop.addEventListener("click", closeAdmin);

    if ($("scriptSearch")) $("scriptSearch").addEventListener("input", renderScriptsTab);
    var list = $("scriptList");
    if (list) list.addEventListener("change", function (e) {
      var row = e.target.closest(".script-row");
      if (!row) return;
      if (e.target.matches(".sr-promo")) {
        var untilEl = row.querySelector(".sr-free-until");
        var fromEl = row.querySelector(".sr-free-from");
        if (e.target.checked) {
          if (fromEl && !fromEl.value) {
            var start = new Date();
            start.setSeconds(0, 0);
            fromEl.value = toLocalInput(start.toISOString());
          }
          if (untilEl && !untilEl.value) {
            var end = new Date(Date.now() + 7 * 24 * 60 * 60 * 1000);
            end.setSeconds(0, 0);
            untilEl.value = toLocalInput(end.toISOString());
          }
        }
        syncRowControls(row);
      } else if (e.target.matches(".sr-paid")) {
        var priceEl = row.querySelector(".sr-price");
        if (priceEl) priceEl.disabled = !e.target.checked;
        if (!e.target.checked) {
          var promoEl = row.querySelector(".sr-promo");
          if (promoEl) promoEl.checked = false;
        }
        syncRowControls(row);
      } else if (e.target.matches(".sr-free-from, .sr-free-until")) {
        updatePromoPreview(row);
      }
    });
    if (list) list.addEventListener("click", function (e) {
      var btn = e.target.closest(".sr-save");
      if (!btn) return;
      var row = btn.closest(".script-row");
      if (!row) return;
      var id = row.getAttribute("data-id");
      var price = Number(row.querySelector(".sr-price").value) || 0;
      var paid = !!row.querySelector(".sr-paid").checked;
      var hidden = !!row.querySelector(".sr-hidden").checked;
      var promo = !!(paid && row.querySelector(".sr-promo") && row.querySelector(".sr-promo").checked);
      var fromRaw = promo && row.querySelector(".sr-free-from") ? row.querySelector(".sr-free-from").value : "";
      var untilRaw = promo && row.querySelector(".sr-free-until") ? row.querySelector(".sr-free-until").value : "";
      var freeFrom = fromRaw ? fromLocalInput(fromRaw) : null;
      var freeUntil = untilRaw ? fromLocalInput(untilRaw) : null;
      if (promo) {
        if (!freeUntil) { toast("Isi waktu 'Sampai' untuk promo gratis.", "err"); return; }
        if (freeFrom && Date.parse(freeUntil) <= Date.parse(freeFrom)) {
          toast("Waktu selesai promo harus setelah waktu mulai.", "err"); return;
        }
        if (Date.parse(freeUntil) <= Date.now()) {
          toast("Waktu selesai promo harus di masa depan.", "err"); return;
        }
      }
      var promoPatch = promo
        ? { freeFrom: freeFrom, freeUntil: freeUntil }
        : { freeFrom: null, freeUntil: null };
      if (window.HUB_OVERRIDES) window.HUB_OVERRIDES.set(id, Object.assign({ paid: paid, price: price, hidden: hidden }, promoPatch));
      var api = authApi();
      if (api && api.saveOverride) {
        btn.disabled = true;
        api.saveOverride(id, {
          hidden: hidden,
          paid: paid,
          price: paid ? price : 0,
          free_from: promo ? freeFrom : null,
          free_until: promo ? freeUntil : null
        }).then(function (res) {
          btn.disabled = false;
          if (res && res.error) {
            toast("Tersimpan lokal, tapi gagal ke server: " + (res.error.message || "akses ditolak"), "err");
            return;
          }
          toast("Script " + id + (hidden ? " disembunyikan dari katalog." : " disimpan.") +
            (promo ? " · Promo gratis s/d " + fmtDateTime(freeUntil) + "." : ""), "ok");
          if (window.HUB_RELOAD) window.HUB_RELOAD();
        });
      } else {
        toast("Override " + id + " disimpan di browser ini.", "ok");
      }
      renderOverview();
      renderAccessTab();
      renderCode();
    });
    if ($("resetOverrides")) $("resetOverrides").addEventListener("click", function () {
      if (!window.HUB_OVERRIDES) return;
      Promise.resolve(window.HUB_OVERRIDES.clear()).then(function () {
        renderAllAdmin();
        toast("Override direset ke scripts.json.", "ok");
      });
    });
    function doDownload() {
      var txt = window.HUB_OVERRIDES ? window.HUB_OVERRIDES.exportJson() : "{}";
      downloadText("scripts.json", txt);
      toast("scripts.json diunduh.", "ok");
    }
    if ($("downloadJson")) $("downloadJson").addEventListener("click", doDownload);
    if ($("downloadJson2")) $("downloadJson2").addEventListener("click", doDownload);
    if ($("copyCode")) $("copyCode").addEventListener("click", function () {
      var txt = $("codeOut") ? $("codeOut").textContent : "";
      if (navigator.clipboard) navigator.clipboard.writeText(txt).then(function () { toast("JSON disalin.", "ok"); });
      else toast("Clipboard tidak tersedia.", "err");
    });

    if ($("userSearch")) $("userSearch").addEventListener("input", function () { userPage = 1; renderUsersTab(); });
    if ($("userPrev")) $("userPrev").addEventListener("click", function () { if (userPage > 1) { userPage -= 1; renderUsersTab(); } });
    if ($("userNext")) $("userNext").addEventListener("click", function () { userPage += 1; renderUsersTab(); });
    if ($("userList")) $("userList").addEventListener("change", function (e) {
      var cb = e.target.closest(".user-vip");
      if (!cb) return;
      var tr = cb.closest("tr");
      var userId = tr && tr.getAttribute("data-user");
      var api = authApi();
      if (!userId || !api || !api.setVip) { cb.checked = !cb.checked; return; }
      var enabled = cb.checked;
      cb.disabled = true;
      api.setVip(userId, enabled).then(function (r) {
        cb.disabled = false;
        if (r && r.error) {
          cb.checked = !enabled;
          toast("Gagal menyimpan role VIP: " + (r.error.message || "ditolak"), "err");
          return;
        }
        var u = users.find(function (x) { return x.id === userId; });
        if (u) u.is_vip = enabled;
        toast(enabled ? "Email ditandai VIP: semua script berbayar bisa diakses." : "Role VIP dicabut.", "ok");
        renderUsersTab();
        renderOverview();
      }).catch(function (err) {
        cb.disabled = false;
        cb.checked = !enabled;
        toast("Gagal menyimpan role VIP: " + (err && err.message ? err.message : "kesalahan"), "err");
      });
    });
    if ($("userList")) $("userList").addEventListener("change", function (e) {
      var row = e.target.closest("tr");
      if (!row) return;
      var userId = row.getAttribute("data-user");
      var api = authApi();
      if (!userId || !api) return;
      if (e.target.matches(".user-vvip")) {
        var cb = e.target;
        var enabled = cb.checked;
        cb.disabled = true;
        api.setVvip(userId, enabled, null, enabled ? "Lifetime" : null).then(function (r) {
          cb.disabled = false;
          if (r && r.error) {
            cb.checked = !enabled;
            toast("Gagal menyimpan role VVIP: " + (r.error.message || "ditolak"), "err");
            return;
          }
          var u = users.find(function (x) { return x.id === userId; });
          if (u) {
            u.is_vvip = enabled;
            if (!enabled) { u.vvip_expires_at = null; u.vvip_plan = (/^VIP:/i.test(String(u.vvip_plan || ""))) ? u.vvip_plan : null; }
            else { u.vvip_expires_at = null; u.vvip_plan = "Lifetime"; }
          }
          toast(enabled ? "VVIP aktif (lifetime). Atur waktu lewat 'Set waktu'." : "Role VVIP dicabut.", "ok");
          refreshAdmin();
        }).catch(function (err) {
          cb.disabled = false;
          cb.checked = !enabled;
          toast("Gagal menyimpan role VVIP: " + (err && err.message ? err.message : "kesalahan"), "err");
        });
      } else if (e.target.matches(".vvip-target")) {
        var target = e.target.value;
        var u = users.find(function (x) { return x.id === userId; });
        if (!u) return;
        var st = tierState(u, target);
        var planEl = row.querySelector(".vvip-plan");
        var until = row.querySelector(".vvip-until");
        var planVal = st.plan || "1 Bulan";
        if (planEl) planEl.value = VIP_PLANS.indexOf(planVal) >= 0 ? planVal : "1 Bulan";
        if (until) {
          var p = planEl ? planEl.value : planVal;
          until.disabled = p === "Lifetime";
          until.value = p === "Lifetime" ? "" : toLocalInput(st.expires || computeExpiry(p, null));
        }
      } else if (e.target.matches(".vvip-plan")) {
        var until = row.querySelector(".vvip-until");
        if (until) {
          until.disabled = e.target.value === "Lifetime";
          if (e.target.value === "Lifetime") {
            until.value = "";
          } else {
            until.value = toLocalInput(computeExpiry(e.target.value, null));
          }
        }
      }
    });
    if ($("userList")) $("userList").addEventListener("click", function (e) {
      var btn = e.target.closest(".vvip-save");
      if (!btn) return;
      var row = btn.closest("tr");
      if (!row) return;
      var userId = row.getAttribute("data-user");
      var target = row.querySelector(".vvip-target") ? row.querySelector(".vvip-target").value : "vip";
      var plan = row.querySelector(".vvip-plan") ? row.querySelector(".vvip-plan").value : "Lifetime";
      var untilEl = row.querySelector(".vvip-until");
      var expiresAt = plan === "Lifetime" ? null : (untilEl ? fromLocalInput(untilEl.value) : null);
      if (plan !== "Lifetime" && !expiresAt) {
        expiresAt = computeExpiry(plan, null);
      }
      if (plan !== "Lifetime" && (!expiresAt || Date.parse(expiresAt) <= Date.now())) {
        toast("Pilih waktu berlaku " + target.toUpperCase() + " di masa depan.", "err");
        return;
      }
      var api = authApi();
      if (!api) return;
      btn.disabled = true;
      var p;
      if (target === "vvip") {
        if (!api.setVvip) { btn.disabled = false; return; }
        p = api.setVvip(userId, true, expiresAt, plan);
      } else {
        var fn = api.setVipTimed || api.setVip;
        if (!fn) { btn.disabled = false; return; }
        p = api.setVipTimed ? api.setVipTimed(userId, true, expiresAt, plan) : api.setVip(userId, true);
      }
      Promise.resolve(p).then(function (r) {
        btn.disabled = false;
        if (r && r.error) { toast("Gagal menyimpan waktu " + target.toUpperCase() + ": " + (r.error.message || "ditolak"), "err"); return; }
        toast(target.toUpperCase() + " " + plan + " tersimpan" + (expiresAt ? (" s/d " + fmtDateTime(expiresAt)) : " (lifetime)") + ".", "ok");
        refreshAdmin();
      }).catch(function (err) {
        btn.disabled = false;
        toast("Gagal menyimpan waktu " + target.toUpperCase() + ": " + (err && err.message ? err.message : "kesalahan"), "err");
      });
    });

    if ($("grantBtn")) $("grantBtn").addEventListener("click", function () {
      var api = authApi();
      var userId = $("accessUser") ? $("accessUser").value : "";
      var scriptId = $("grantScript") ? $("grantScript").value : "";
      if (!api || !api.grant) return;
      if (!userId) { toast("Pilih pengguna dulu.", "err"); return; }
      if (!scriptId) { toast("Pilih script dulu.", "err"); return; }
      api.grant(userId, scriptId).then(function (r) {
        if (r && r.error) { toast("Gagal memberi akses: " + (r.error.message || "ditolak"), "err"); return; }
        allEnts.push({ user_id: userId, script_id: scriptId });
        selectedUserId = userId;
        toast("Akses diberikan.", "ok");
        renderUsersTab();
        renderAccessTab();
        renderOverview();
      }).catch(function (err) { toast("Gagal memberi akses: " + (err && err.message ? err.message : "kesalahan"), "err"); });
    });
    var accessList = $("accessList");
    if (accessList) accessList.addEventListener("click", function (e) {
      var btn = e.target.closest(".access-revoke");
      if (!btn) return;
      var tr = btn.closest("tr");
      if (!tr) return;
      var userId = tr.getAttribute("data-user");
      var scriptId = tr.getAttribute("data-script");
      var api = authApi();
      if (!api || !api.revoke) return;
      api.revoke(userId, scriptId).then(function (r) {
        if (r && r.error) { toast("Gagal mencabut akses: " + (r.error.message || "ditolak"), "err"); return; }
        allEnts = allEnts.filter(function (x) { return !(x.user_id === userId && x.script_id === scriptId); });
        toast("Akses dicabut.", "ok");
        renderUsersTab();
        renderAccessTab();
        renderOverview();
      }).catch(function (err) { toast("Gagal mencabut akses: " + (err && err.message ? err.message : "kesalahan"), "err"); });
    });
  }

  /* ================= BIND ================= */

  var profPicture = null;

  function openProfile() {
    var api = authApi();
    var user = api && api.getUser && api.getUser();
    if (!user) { openAuth("login"); return; }
    var modal = $("profileModal");
    if (!modal) return;
    profPicture = null;
    var name = (api.getDisplayName && api.getDisplayName()) || (user.email ? user.email.split("@")[0] : "Member");
    var pic = (api.getAvatarUrl && api.getAvatarUrl()) || "";
    var provider = (user.app_metadata && (user.app_metadata.provider || (Array.isArray(user.app_metadata.providers) && user.app_metadata.providers[0]))) || "email";
    var providerLabel = ({ google: "Google", discord: "Discord", email: "Email", github: "GitHub" })[String(provider).toLowerCase()] || String(provider);
    if ($("profProvider")) $("profProvider").textContent = "Masuk dengan: " + providerLabel;
    if ($("profEmail")) $("profEmail").textContent = "Email akun: " + (user.email || "-");

    var accessBox = $("profAccess");
    var info = api && api.accessInfo ? api.accessInfo() : null;
    if (accessBox) {
      accessBox.hidden = false;
      accessBox.className = "prof-access " + (info ? ("is-" + info.tier) : "is-free");
      var tierEl = $("profAccessTier");
      var planEl = $("profAccessPlan");
      var timeEl = $("profAccessTime");
      var expEl = $("profAccessExp");
      if (!info) {
        if (tierEl) tierEl.textContent = "FREE";
        if (planEl) planEl.textContent = "Belum ada akses VIP/VVIP";
        if (timeEl) timeEl.textContent = "Upgrade untuk buka script premium";
        if (expEl) expEl.textContent = "";
      } else {
        var tierLabel = info.tier === "vvip" ? "VVIP" : (info.tier === "admin" ? "ADMIN" : "VIP");
        if (tierEl) tierEl.textContent = tierLabel;
        if (planEl) planEl.textContent = info.plan || (info.tier === "admin" ? "Akses penuh" : "Aktif");
        if (info.tier === "admin") {
          if (timeEl) timeEl.textContent = "Akses penuh tanpa batas waktu";
          if (expEl) expEl.textContent = "";
        } else if (info.lifetime) {
          if (timeEl) timeEl.textContent = "♾️ Lifetime — akses selamanya";
          if (expEl) expEl.textContent = "Tidak ada masa kedaluwarsa";
        } else {
          if (timeEl) timeEl.textContent = "⏳ " + (info.timeText || "Waktu aktif tidak tersedia");
          if (expEl) expEl.textContent = info.expiresAt ? ("Berakhir: " + fmtDate(info.expiresAt)) : "";
        }
      }
    }
    if ($("profName")) $("profName").value = name;
    if ($("profFile")) $("profFile").value = "";
    renderProfAvatar(pic || name.charAt(0).toUpperCase());
    modal.hidden = false;
  }
  function closeProfile() {
    var m = $("profileModal");
    if (m) m.hidden = true;
    profPicture = null;
  }
  function renderProfAvatar(val) {
    var box = $("profAvatarPreview");
    if (!box) return;
    if (val && /^(data:image\/|https?:\/\/)/i.test(val)) {
      box.innerHTML = '<img src="' + val.replace(/"/g, "&quot;") + '" alt="Foto profil" />';
    } else {
      box.textContent = String(val || "?").charAt(0).toUpperCase();
    }
  }
  function compressImage(file) {
    return new Promise(function (resolve, reject) {
      if (!file || !/^image\/(png|jpeg|webp)$/i.test(file.type)) { reject(new Error("Format harus PNG, JPG, atau WebP.")); return; }
      if (file.size > 5 * 1024 * 1024) { reject(new Error("Ukuran file maks 5 MB.")); return; }
      var reader = new FileReader();
      reader.onerror = function () { reject(new Error("Gagal membaca file.")); };
      reader.onload = function () {
        var img = new Image();
        img.onerror = function () { reject(new Error("Gambar tidak bisa dibuka.")); };
        img.onload = function () {
          var size = 256;
          var canvas = document.createElement("canvas");
          canvas.width = size; canvas.height = size;
          var ctx = canvas.getContext("2d");
          var scale = Math.max(size / img.width, size / img.height);
          var w = img.width * scale, h = img.height * scale;
          ctx.drawImage(img, (size - w) / 2, (size - h) / 2, w, h);
          var out = canvas.toDataURL("image/webp", 0.82);
          if (!/^data:image\/webp/i.test(out)) out = canvas.toDataURL("image/jpeg", 0.82);
          if (out.length > 400000) out = canvas.toDataURL("image/jpeg", 0.7);
          resolve(out);
        };
        img.src = String(reader.result);
      };
      reader.readAsDataURL(file);
    });
  }
  function bindProfile() {
    var who = $("who");
    if (who) who.addEventListener("click", openProfile);
    if ($("profClose")) $("profClose").addEventListener("click", closeProfile);
    if ($("profCancel")) $("profCancel").addEventListener("click", closeProfile);
    var backdrop = document.querySelector('#profileModal .modal-backdrop');
    if (backdrop) backdrop.addEventListener("click", closeProfile);
    if ($("profFile")) $("profFile").addEventListener("change", function (e) {
      var file = e.target.files && e.target.files[0];
      if (!file) return;
      compressImage(file).then(function (url) {
        profPicture = url;
        renderProfAvatar(url);
      }).catch(function (err) {
        toast(err && err.message ? err.message : "Gagal memproses foto", "err");
        e.target.value = "";
      });
    });
    if ($("profRemove")) $("profRemove").addEventListener("click", function () {
      profPicture = "";
      var api = authApi();
      var name = ($("profName") && $("profName").value) || (api && api.getDisplayName && api.getDisplayName()) || "?";
      renderProfAvatar(name.charAt(0).toUpperCase());
      if ($("profFile")) $("profFile").value = "";
    });
    if ($("profSave")) $("profSave").addEventListener("click", function () {
      var api = authApi();
      if (!api || !api.updateProfile) return;
      var name = ($("profName") && $("profName").value || "").trim();
      if (!name) { toast("Nama tampilan tidak boleh kosong.", "err"); return; }
      var btn = $("profSave");
      btn.disabled = true;
      var arg = profPicture === null ? undefined : profPicture;
      Promise.resolve(api.updateProfile(name, arg)).then(function (r) {
        btn.disabled = false;
        if (r && r.error) {
          toast("Profil tersimpan di perangkat ini (server: " + (r.error.message || "ditolak") + ").", "ok");
        } else {
          toast("Profil berhasil disimpan.", "ok");
        }
        closeProfile();
      }).catch(function (err) {
        btn.disabled = false;
        toast("Gagal menyimpan profil: " + (err && err.message ? err.message : "kesalahan"), "err");
      });
    });
  }

  function bindAuth() {
    var m = $("authModal");
    if (m) {
      var backdrop = m.querySelector(".modal-backdrop");
      if (backdrop) backdrop.addEventListener("click", closeAuth);
    }
    if ($("authClose")) $("authClose").addEventListener("click", closeAuth);
    if ($("authForm")) $("authForm").addEventListener("submit", handleSubmit);
    if ($("authTabs")) $("authTabs").addEventListener("click", function (e) {
      var b = e.target.closest("button[data-auth-tab]");
      if (b) setMode(b.getAttribute("data-auth-tab"));
    });
    document.querySelectorAll("[data-auth-switch]").forEach(function (b) {
      b.addEventListener("click", function () { setMode(b.getAttribute("data-auth-switch")); });
    });
    if ($("passToggle")) $("passToggle").addEventListener("click", function () {
      var input = $("authPass");
      if (!input) return;
      var show = input.type === "password";
      input.type = show ? "text" : "password";
      $("passToggle").textContent = show ? "Tutup" : "Lihat";
    });
    if ($("authPass")) $("authPass").addEventListener("input", updateMeter);
    if ($("forgotPass")) $("forgotPass").addEventListener("click", forgotPassword);
    if ($("oauthDiscord")) $("oauthDiscord").addEventListener("click", function () { oauth("discord", "Discord"); });
    if ($("oauthGoogle")) $("oauthGoogle").addEventListener("click", function () { oauth("google", "Google"); });

    var authBtn = $("authBtn");
    if (authBtn) authBtn.addEventListener("click", function () {
      var api = authApi();
      if (api && api.getUser && api.getUser()) {
        api.signOut().then(function () { toast("Kamu sudah keluar.", "ok"); });
      } else openAuth("login");
    });
    if ($("adminBtn")) $("adminBtn").addEventListener("click", openAdmin);
  }

  function init() {
    bindAuth();
    bindAdmin();
    bindProfile();
    refreshProviders();
    document.addEventListener("keydown", function (e) {
      if (e.key !== "Escape") return;
      var a = $("authModal"), d = $("adminModal"), p = $("profileModal");
      if (p && !p.hidden) closeProfile();
      else if (a && !a.hidden) closeAuth();
      else if (d && !d.hidden) closeAdmin();
    });
    if (window.HUB_AUTH && HUB_AUTH.onChange) {
      HUB_AUTH.onChange(function () {
        adminLoaded = false;
        var a = $("authModal");
        var user = authApi() && authApi().getUser && authApi().getUser();
        if (user && a && !a.hidden) closeAuth();
        if (user && isAdmin() && $("adminModal") && !$("adminModal").hidden) refreshAdmin();
      });
    }
  }

  window.HUB_OPEN_AUTH = openAuth;
  window.HUB_OPEN_ADMIN = openAdmin;

  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", init);
  else init();
})();
