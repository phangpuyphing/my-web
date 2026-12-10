-- Script Template
-- Ganti bagian config sesuai kebutuhan, lalu simpan.

local CONFIG = {
  name = "Template",
  debug = true,
}

local function log(...)
  if CONFIG.debug then
    print("[" .. CONFIG.name .. "]", ...)
  end
end

local function init()
  log("started")
end

init()
