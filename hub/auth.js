/* Supabase auth + role helper */
(function () {
  var CFG = window.HUB_CONFIG || {};
  var client = null;
  var ready = false;
  var state = { user: null, token: null, isAdmin: false, entitlements: {} };
  var listeners = [];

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
    if (!client || !state.user) return Promise.resolve();
    return client.from("profiles").select("is_admin,email").eq("id", state.user.id).maybeSingle()
      .then(function (r) {
        state.isAdmin = !!(r && r.data && r.data.is_admin);
        return client.from("entitlements").select("script_id").eq("user_id", state.user.id);
      })
      .then(function (r) {
        state.entitlements = {};
        ((r && r.data) || []).forEach(function (row) { state.entitlements[row.script_id] = true; });
      })
      .catch(function () {})
      .then(function () { ready = true; emit(); syncNav(); });
  }

  function handleSession(session) {
    state.token = session ? session.access_token : null;
    state.user = session ? session.user : null;
    if (!state.user) {
      state.isAdmin = false;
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
  }

  function signIn(email, pass) {
    if (!client) return Promise.resolve({ error: { message: "Supabase belum dikonfigurasi" } });
    return client.auth.signInWithPassword({ email: email, password: pass });
  }
  function signUp(email, pass) {
    if (!client) return Promise.resolve({ error: { message: "Supabase belum dikonfigurasi" } });
    var here = location.origin + location.pathname;
    return client.auth.signUp({
      email: email,
      password: pass,
      options: { emailRedirectTo: here }
    });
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
    if (state.isAdmin) return true;
    return !!state.entitlements[script.id];
  }

  function loaderFor(script) {
    var endpoint = CFG.SCRIPT_ENDPOINT;
    if (script.paid && endpoint) {
      var sep = endpoint.indexOf("?") === -1 ? "?" : "&";
      return 'loadstring(game:HttpGet("' + endpoint + sep
        + "script=" + encodeURIComponent(script.id)
        + "&token=" + encodeURIComponent(state.token || "") + '"))()';
    }
    return 'loadstring(game:HttpGet("' + new URL(script.raw, location.href).href + '"))()';
  }

  // Script berbayar: minta signed URL sementara dari Supabase Storage (bucket private).
  // Pakai REST langsung supaya tetap jalan walau CDN supabase-js diblokir.
  function loaderForAsync(script) {
    if (!script || !script.paid) return Promise.resolve(loaderFor(script));
    if (!hasAccess(script)) return Promise.reject(new Error("Akses sudah berakhir"));
    if (!CFG.SUPABASE_URL || !CFG.SUPABASE_ANON_KEY) {
      return Promise.reject(new Error("Supabase belum dikonfigurasi"));
    }
    var bucket = CFG.PAID_BUCKET || "paid-scripts";
    var file = script.file || (script.id + ".lua");
    var seconds = 600;
    if (isFreeNow(script) && script.freeUntil) {
      var remaining = Math.floor((Date.parse(script.freeUntil) - Date.now()) / 1000);
      if (remaining <= 0) return Promise.reject(new Error("Masa gratis sudah habis"));
      seconds = Math.min(seconds, remaining);
    }
    var root = String(CFG.SUPABASE_URL).replace(/\/$/, "");
    return whenReady().then(freshToken).then(function (token) {
      var headers = {
        apikey: CFG.SUPABASE_ANON_KEY,
        "Content-Type": "application/json"
      };
      if (token) headers.Authorization = "Bearer " + token;
      return fetch(root + "/storage/v1/object/sign/" + bucket + "/" + encodeURIComponent(file), {
        method: "POST",
        headers: headers,
        body: JSON.stringify({ expiresIn: seconds })
      }).then(function (r) {
        return r.text().then(function (txt) {
          var data = null;
          try { data = txt ? JSON.parse(txt) : null; } catch (e) {}
          if (!r.ok) {
            throw new Error((data && data.message) || ("HTTP " + r.status));
          }
          var signed = data && (data.signedURL || data.signedUrl);
          if (!signed) throw new Error("Signed URL gagal dibuat");
          if (signed.charAt(0) === "/") signed = root + "/storage/v1" + signed;
          return 'loadstring(game:HttpGet("' + signed + '"))()';
        });
      });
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
      return read(apiUrl("script_overrides?select=script_id,price,hidden,file,free_from,free_until"))
        .then(function (data) {
          if (data) return { data: data, fallback: false };
          return read(apiUrl("script_overrides?select=script_id,price,hidden"))
            .then(function (d2) { return { data: d2 || [], fallback: true }; });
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
      var row = { script_id: scriptId, updated_at: new Date().toISOString() };
      if (patch && patch.price !== undefined) row.price = patch.price;
      if (patch && patch.hidden !== undefined) row.hidden = !!patch.hidden;
      if (patch && patch.file !== undefined) row.file = patch.file || null;
      if (patch && patch.free_from !== undefined) row.free_from = patch.free_from || null;
      if (patch && patch.free_until !== undefined) row.free_until = patch.free_until || null;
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
          p_free_until: row.free_until === undefined ? null : row.free_until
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
    }).catch(function (e) {
      return { error: { message: (e && e.message) ? e.message : String(e) } };
    });
  }

  function listUsers() {
    if (!client) return Promise.resolve({ data: [] });
    return client.from("profiles").select("id,email,created_at").order("created_at", { ascending: false }).limit(500);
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
    isFreeNow: isFreeNow,
    loaderFor: loaderFor,
    loaderForAsync: loaderForAsync,
    getUser: function () { return state.user; },
    isAdmin: function () { return state.isAdmin; },
    signIn: signIn,
    signUp: signUp,
    signOut: signOut,
    listUsers: listUsers,
    listOverrides: listOverrides,
    saveOverride: saveOverride,
    listAllEntitlements: listAllEntitlements,
    listEntitlements: listEntitlements,
    grant: grant,
    revoke: revoke,
    token: function () { return state.token; },
    version: "7",
    configOk: hasConfig
  };
})();
