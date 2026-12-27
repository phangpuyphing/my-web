local urls = { "https://cdn.jsdelivr.net/gh/phangpuyphing/my-web@9a1df138cc46b065da750cfd9f43a496ca34ed94/hub/scripts/ipuy-pfa-sharks-free.lua", "https://raw.githubusercontent.com/phangpuyphing/my-web/9a1df138cc46b065da750cfd9f43a496ca34ed94/hub/scripts/ipuy-pfa-sharks-free.lua" }
local lastErr
for _, u in ipairs(urls) do
  local ok, res = pcall(function() return game:HttpGet(u) end)
  if ok and type(res) == "string" and #res > 0 then
    local fn, err = loadstring(res)
    if not fn then error(err) end
    return fn()
  end
  lastErr = res
end
error(tostring(lastErr))
