/* Supabase auth + role helper (vip-role v3, cached paid loader) */
(function () {
  var CFG = window.HUB_CONFIG || {};
  var client = null;
  var ready = false;
  var state = { user: null, token: null, isAdmin: false, isVip: false, entitlements: {} };
  var listeners = [];
  var accessSeq = 0;

  function emit() {
    listeners.forEach(function (fn) { try { fn(state); } catch (e) {} });
  }

  function hasConfig() {
    return !!(CFG.SUPABASE_URL && CFG.SUPABASE_ANON_KEY && window.supabase && window.supabase.createClient);
  }

  function syncNav() {
    var btn = document.getElementById("authBtn");
    var adminBtn = document.getElementById("adminBtn");
    var who = document.getElementById("who");
    if (!btn) return;
    if (state.user) {
      btn.textContent = "Keluar";
      if (who) {
        var email = state.user.email || "";
        who.hidden = false;
        who.title = email;
        var av = document.getElementById("whoAvatar");
        var mail = document.getElementById("whoMail");
        if (av) av.textContent = email ? email.charAt(0).toUpperCase() : "?";
        if (mail) mail.textContent = email;
      }
      if (adminBtn) adminBtn.hidden = !state.isAdmin;
    } else {
      btn.textContent = "Masuk";
      if (who) { who.hidden = true; who.title = ""; }
      if (adminBtn) adminBtn.hidden = true;
    }
  }

  function loadProfile() {
    return refreshAccess();
  }

  // Baca ulang role + entitlement langsung ke REST supaya perubahan VIP dari admin
  // (atau sesi yang baru login) langsung kebaca tanpa harus reload seluruh halaman.
  function refreshAccess() {
    if (!client || !state.user) return Promise.resolve(state);
    var uid = state.user.id;
    var seq = ++accessSeq;
    return freshToken().then(function () {
      var opts = { headers: restHeaders({ Accept: "application/json" }), cache: "no-store" };
      function read(path) {
        return fetch(apiUrl(path), opts).then(function (r) {
          if (!r.ok) throw new Error("HTTP " + r.status);
          return r.json();
        }).then(function (data) { return { ok: true, data: data }; },
                function (err) { return { ok: false, error: err }; });
      }
      return Promise.all([
        read("profiles?id=eq." + encodeURIComponent(uid) + "&select=is_admin,is_vip,email"),
        read("entitlements?user_id=eq." + encodeURIComponent(uid) + "&select=script_id")
      ]);
    }).then(function (res) {
      if (seq !== accessSeq) return state; // respons lama kalah dari refresh terbaru
      var prof = res[0];
      if (prof && prof.ok) {
        var row = Array.isArray(prof.data) ? prof.data[0] : prof.data;
        state.isAdmin = !!(row && row.is_admin);
        state.isVip = !!(row && row.is_vip);
        if (row && row.email) state.user.email = row.email;
      }
      var ent = res[1];
      if (ent && ent.ok) {
        state.entitlements = {};
        (Array.isArray(ent.data) ? ent.data : []).forEach(function (e) {
          if (e && e.script_id) state.entitlements[e.script_id] = true;
        });
      }
      ready = true;
      emit();
      syncNav();
      return state;
    }).catch(function () {
      ready = true;
      emit();
      syncNav();
      return state;
    });
  }

  // Dipakai sebelum buka loader: kalau state lokal masih bilang belum punya akses,
  // cek ulang ke server dulu (mis. VIP baru diberikan admin saat tab masih terbuka).
  function ensureAccess(script) {
    if (!script || !script.paid) return Promise.resolve(true);
    if (hasAccess(script)) return Promise.resolve(true);
    return refreshAccess().then(function () { return hasAccess(script); });
  }

  function startAccessRefresh() {
    var timer = null;
    function schedule() {
      clearTimeout(timer);
      timer = setTimeout(function () {
        if (!document.hidden && state.user) refreshAccess();
        schedule();
      }, 30000);
    }
    document.addEventListener("visibilitychange", function () {
      if (!document.hidden && state.user) refreshAccess();
    });
    window.addEventListener("focus", function () { if (state.user) refreshAccess(); });
    window.addEventListener("online", function () { if (state.user) refreshAccess(); });
    schedule();
  }

  function handleSession(session) {
    state.token = session ? session.access_token : null;
    state.user = session ? session.user : null;
    if (!state.user) {
      state.isAdmin = false;
      state.isVip = false;
      state.entitlements = {};
      ready = true;
      emit();
      syncNav();
      return;
    }
    loadProfile();
    syncNav();
  }

  function init() {
    if (!hasConfig()) {
      ready = true;
      emit();
      syncNav();
      return;
    }
    client = window.supabase.createClient(CFG.SUPABASE_URL, CFG.SUPABASE_ANON_KEY);
    client.auth.getSession().then(function (r) {
      handleSession(r && r.data ? r.data.session : null);
      client.auth.onAuthStateChange(function (_evt, session) { handleSession(session); });
    });
    startAccessRefresh();
  }

  function signIn(email, pass, captchaToken) {
    if (!client) return Promise.resolve({ error: { message: "Supabase belum dikonfigurasi" } });
    var payload = { email: email, password: pass };
    if (captchaToken) payload.options = { captchaToken: captchaToken };
    return client.auth.signInWithPassword(payload);
  }
  function signUp(email, pass, name, captchaToken) {
    if (!client) return Promise.resolve({ error: { message: "Supabase belum dikonfigurasi" } });
    var here = location.origin + location.pathname;
    var payload = {
      email: email,
      password: pass,
      options: { emailRedirectTo: here, data: { display_name: name || "" } }
    };
    if (captchaToken) payload.options.captchaToken = captchaToken;
    return client.auth.signUp(payload);
  }
  function signInWithOAuth(provider) {
    if (!client) return Promise.resolve({ error: { message: "Supabase belum dikonfigurasi" } });
    var here = location.origin + location.pathname;
    return client.auth.signInWithOAuth({
      provider: provider,
      options: { redirectTo: here }
    });
  }
  function resetPassword(email, captchaToken) {
    if (!client) return Promise.resolve({ error: { message: "Supabase belum dikonfigurasi" } });
    var here = location.origin + location.pathname;
    var opts = { redirectTo: here };
    if (captchaToken) opts.captchaToken = captchaToken;
    return client.auth.resetPasswordForEmail(email, opts);
  }
  function signOut() { if (client) return client.auth.signOut(); }

  function isFreeNow(script) {
    if (!script) return false;
    var now = Date.now();
    var from = script.freeFrom ? Date.parse(script.freeFrom) : NaN;
    var until = script.freeUntil ? Date.parse(script.freeUntil) : NaN;
    if (!isNaN(from) && now < from) return false;
    if (!isNaN(until) && now <= until) return true;
    return false;
  }

  function hasAccess(script) {
    if (!script || !script.paid) return true;
    if (isFreeNow(script)) return true;
    if (state.isAdmin || state.isVip) return true;
    return !!state.entitlements[script.id];
  }

  function scriptEndpoint(script) {
    var endpoint = String(CFG.SCRIPT_ENDPOINT || "").replace(/\/$/, "");
    if (!endpoint) return "";
    var sep = endpoint.indexOf("?") === -1 ? "?" : "&";
    var url = endpoint + sep + "script=" + encodeURIComponent(script.id);
    if (state.token) url += "&token=" + encodeURIComponent(state.token);
    return url;
  }

  function loaderFor(script) {
    if (!script || !script.paid) return "";
    var url = scriptEndpoint(script);
    if (!url) return "";
    // Paid loader: cache the fetched script in the executor workspace so a
    // copied loader keeps working after the Supabase access token expires.
    var cacheId = String(script.id || "script").replace(/[^A-Za-z0-9_-]/g, "_");
    var cache = JSON.stringify(cacheId + ".luau");
    var endpoint = JSON.stringify(url);
    // Transport berlapis: game:HttpGet, lalu request/http_request/syn.request,
    // supaya loader tetap jalan di executor PC maupun mobile yang belum punya salah satunya.
    var fetchLua = [
      "    local _e=(type(getfenv)==\"function\" and getfenv()) or _G",
      "    local _h=game.HttpGet or game.HttpGetAsync",
      "    if type(_h)==\"function\" then",
      "        local _a,_b=pcall(_h,game,_u)",
      "        if _a and type(_b)==\"string\" then return _b end",
      "    end",
      "    local _q=(type(_e.request)==\"function\" and _e.request) or (type(_e.http_request)==\"function\" and _e.http_request) or (type(_e.syn)==\"table\" and type(_e.syn.request)==\"function\" and _e.syn.request) or (type(_e.fluxus)==\"table\" and type(_e.fluxus.request)==\"function\" and _e.fluxus.request)",
      "    if _q then",
      "        local _a,_r=pcall(_q,{Url=_u,Method=\"GET\"})",
      "        if _a and type(_r)==\"table\" and type(_r.Body)==\"string\" then return _r.Body end",
      "    end",
      "    return nil",
    ];
    return [
      "local _u=" + endpoint,
      "local _c=" + cache,
      "local _s=nil",
      "if type(readfile)==\"function\" then",
      "    local _ok,_d=pcall(readfile,_c)",
      "    if _ok and type(_d)==\"string\" and #_d>100 and _d:find(\"IPUY\",1,true) then _s=_d end",
      "end",
      "local _ok,_d=pcall(function()",
    ].concat(fetchLua, [
      "end)",
      "if _ok and type(_d)==\"string\" and #_d>100 and _d:find(\"IPUY\",1,true) then",
      "    _s=_d",
      "    if type(writefile)==\"function\" then pcall(writefile,_c,_d) end",
      "end",
      "if not _s then error(\"IPUY HUB: cache kosong dan token/loader expired. Buka ulang hub untuk ambil loader baru.\") end",
      "local _e=(type(getfenv)==\"function\" and getfenv()) or _G",
      "local _l=_e.loadstring or _e.load",
      "if type(_l)~=\"function\" then error(\"IPUY HUB: executor tidak menyediakan loadstring\") end",
      "local _f,_err=_l(_s)",
      "if type(_f)~=\"function\" then error(_err) end",
      "return _f()",
    ]).join("\n");
  }

  function loaderForAsync(script) {
    if (!script || !script.paid) return Promise.reject(new Error("Script gratis dibuka lewat link sponsor."));
    if (!String(CFG.SCRIPT_ENDPOINT || "").trim()) {
      return Promise.reject(new Error("Endpoint script berbayar belum diatur."));
    }
    return whenReady().then(function () {
      if (hasAccess(script)) return true;
      return ensureAccess(script);
    }).then(function (ok) {
      if (!ok) throw new Error("Akses script ini belum aktif. Pastikan akun yang login sudah VIP atau punya akses, lalu coba lagi.");
      return freshToken();
    }).then(function (token) {
      if (!token && !isFreeNow(script)) throw new Error("Masuk dulu untuk membuka script ini.");
      return loaderFor(script);
    });
  }

  function onChange(fn) { listeners.push(fn); if (ready) { try { fn(state); } catch (e) {} } }

  function whenReady() {
    if (ready) return Promise.resolve();
    return new Promise(function (resolve) {
      listeners.push(function () { resolve(); });
    });
  }

  function apiUrl(path) {
    return String(CFG.SUPABASE_URL || "").replace(/\/$/, "") + "/rest/v1/" + path;
  }

  function restHeaders(extra) {
    var h = {
      apikey: CFG.SUPABASE_ANON_KEY,
      Authorization: "Bearer " + (state.token || CFG.SUPABASE_ANON_KEY)
    };
    Object.keys(extra || {}).forEach(function (k) { h[k] = extra[k]; });
    return h;
  }

  function freshToken() {
    if (client && client.auth && client.auth.getSession) {
      return client.auth.getSession().then(function (r) {
        var s = r && r.data ? r.data.session : null;
        if (s) {
          state.token = s.access_token;
          state.user = s.user || state.user;
        }
        return state.token;
      }).catch(function () { return state.token; });
    }
    return Promise.resolve(state.token);
  }

  function listOverrides() {
    return whenReady().then(function () {
      if (!CFG.SUPABASE_URL || !CFG.SUPABASE_ANON_KEY) return { data: [] };
      var opts = { headers: restHeaders({ Accept: "application/json" }), cache: "no-store" };
      function read(url) {
        return fetch(url, opts).then(function (r) {
          if (!r.ok) return null;
          return r.json();
        });
      }
      return read(apiUrl("script_overrides?select=script_id,price,paid,hidden,file,free_from,free_until"))
        .then(function (data) {
          if (data) return { data: data, fallback: false };
          return read(apiUrl("script_overrides?select=script_id,price,hidden,file,free_from,free_until"))
            .then(function (d2) {
              if (d2) return { data: d2, fallback: true };
              return read(apiUrl("script_overrides?select=script_id,price,hidden"))
                .then(function (d3) { return { data: d3 || [], fallback: true }; });
            });
        })
        .catch(function () { return { data: [], fallback: true }; });
    });
  }

  function saveOverride(scriptId, patch) {
    if (!CFG.SUPABASE_URL || !CFG.SUPABASE_ANON_KEY) {
      return Promise.resolve({ error: { message: "Supabase belum dikonfigurasi" } });
    }
    return whenReady().then(freshToken).then(function (token) {
      if (!token) return { error: { message: "Sesi login tidak ditemukan. Masuk ulang sebagai admin." } };
      // Merge with the current row so partial saves (e.g. only hidden) do not wipe price/file/free windows.
      return fetch(apiUrl("script_overrides?select=price,paid,hidden,file,free_from,free_until&script_id=eq." + encodeURIComponent(scriptId)), {
        headers: restHeaders({ Accept: "application/json" }),
        cache: "no-store"
      }).then(function (r) { return r.ok ? r.json() : []; }).catch(function () { return []; })
        .then(function (rows) {
          var cur = Array.isArray(rows) && rows[0] ? rows[0] : {};
          var row = { script_id: scriptId, updated_at: new Date().toISOString() };
          row.price = patch && patch.price !== undefined ? patch.price : (cur.price == null ? null : cur.price);
          row.paid = patch && typeof patch.paid === "boolean" ? patch.paid : (typeof cur.paid === "boolean" ? cur.paid : null);
          row.hidden = patch && patch.hidden !== undefined ? !!patch.hidden : !!cur.hidden;
          row.file = patch && patch.file !== undefined ? (patch.file || null) : (cur.file || null);
          row.free_from = patch && patch.free_from !== undefined ? (patch.free_from || null) : (cur.free_from || null);
          row.free_until = patch && patch.free_until !== undefined ? (patch.free_until || null) : (cur.free_until || null);
      function directSave() {
        return fetch(apiUrl("script_overrides?on_conflict=script_id"), {
          method: "POST",
          headers: restHeaders({
            "Content-Type": "application/json",
            Prefer: "resolution=merge-duplicates,return=representation"
          }),
          body: JSON.stringify(row)
        }).then(function (r) {
          return r.text().then(function (txt) {
            var data = null;
            try { data = txt ? JSON.parse(txt) : null; } catch (e) {}
            if (!r.ok) {
              var msg = (data && (data.message || (Array.isArray(data) && data[0] && data[0].message))) || ("HTTP " + r.status);
              return { error: { message: msg } };
            }
            if (!Array.isArray(data) || !data.length) {
              return { error: { message: "Tidak tersimpan. Akun ini bukan admin atau sesi sudah habis." } };
            }
            return { data: data[0] };
          });
        });
      }

      return fetch(apiUrl("rpc/admin_save_override"), {
        method: "POST",
        headers: restHeaders({ "Content-Type": "application/json" }),
        body: JSON.stringify({
          p_script_id: row.script_id,
          p_price: row.price === undefined ? null : row.price,
          p_hidden: row.hidden === undefined ? false : row.hidden,
          p_file: row.file === undefined ? null : row.file,
          p_free_from: row.free_from === undefined ? null : row.free_from,
          p_free_until: row.free_until === undefined ? null : row.free_until,
          p_paid: row.paid
        })
      }).then(function (r) {
        return r.text().then(function (txt) {
          var data = null;
          try { data = txt ? JSON.parse(txt) : null; } catch (e) {}
          if (r.ok) return { data: data };
          if (r.status === 404) return { fallback: true };
          return { error: { message: (data && data.message) || ("HTTP " + r.status) } };
        });
      }).then(function (res) {
        if (res.fallback) return directSave();
        return res;
      });
        });
    }).catch(function (e) {
      return { error: { message: (e && e.message) ? e.message : String(e) } };
    });
  }

  function listUsers() {
    if (!client) return Promise.resolve({ data: [] });
    var PAGE = 1000;
    var CAP = 10000;
    var rows = [];
    function next(offset) {
      return Promise.resolve(client.from("profiles")
        .select("id,email,is_admin,is_vip,created_at")
        .order("created_at", { ascending: false })
        .range(offset, offset + PAGE - 1)).then(function (r) {
          if (r && r.error) return { data: rows, error: r.error };
          var batch = Array.isArray(r && r.data) ? r.data : [];
          rows = rows.concat(batch);
          if (batch.length < PAGE || rows.length >= CAP) return { data: rows };
          return next(rows.length);
        });
    }
    return next(0);
  }
  function setVip(userId, enabled) {
    if (!client) return Promise.resolve({ error: { message: "Supabase belum dikonfigurasi" } });
    var rpc = client.rpc("admin_set_vip", { p_user_id: userId, p_is_vip: !!enabled });
    return Promise.resolve(rpc).then(function (r) {
      var msg = String((r && r.error && r.error.message) || "");
      // Fallback for projects that haven't run the RPC migration yet:
      // admins may update profiles directly under the existing RLS policy.
      if (r && r.error && /(function|schema cache|does not exist|PGRST202)/i.test(msg)) {
        return client.from("profiles").update({ is_vip: !!enabled })
          .eq("id", userId).select("id,is_vip").maybeSingle();
      }
      return r;
    }).then(function (r) {
      if (r && r.error) return { error: r.error };
      var row = Array.isArray(r && r.data) ? r.data[0] : (r && r.data);
      return { data: { id: userId, is_vip: !!(row ? row.is_vip : enabled) } };
    }).catch(function (e) {
      return { error: { message: (e && e.message) ? e.message : String(e) } };
    });
  }
  function listAllEntitlements() {
    if (!client) return Promise.resolve({ data: [] });
    return client.from("entitlements").select("user_id,script_id");
  }
  function listEntitlements(userId) {
    if (!client) return Promise.resolve({ data: [] });
    return client.from("entitlements").select("script_id").eq("user_id", userId);
  }
  function grant(userId, scriptId) {
    if (!client) return Promise.resolve({ error: { message: "Supabase belum dikonfigurasi" } });
    return client.from("entitlements").upsert({
      user_id: userId,
      script_id: scriptId,
      granted_by: state.user ? state.user.id : null
    });
  }
  function revoke(userId, scriptId) {
    if (!client) return Promise.resolve({ error: { message: "Supabase belum dikonfigurasi" } });
    return client.from("entitlements").delete().match({ user_id: userId, script_id: scriptId });
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", init);
  } else {
    init();
  }

  window.HUB_AUTH = {
    init: init,
    onChange: onChange,
    hasAccess: hasAccess,
    ensureAccess: ensureAccess,
    refreshAccess: refreshAccess,
    isFreeNow: isFreeNow,
    loaderFor: loaderFor,
    loaderForAsync: loaderForAsync,
    getUser: function () { return state.user; },
    isAdmin: function () { return state.isAdmin; },
    isVip: function () { return state.isVip; },
    signIn: signIn,
    signUp: signUp,
    signInWithOAuth: signInWithOAuth,
    resetPassword: resetPassword,
    signOut: signOut,
    listUsers: listUsers,
    setVip: setVip,
    listOverrides: listOverrides,
    saveOverride: saveOverride,
    listAllEntitlements: listAllEntitlements,
    listEntitlements: listEntitlements,
    grant: grant,
    revoke: revoke,
    token: function () { return state.token; },
    version: "8",
    configOk: hasConfig
  };
})();
