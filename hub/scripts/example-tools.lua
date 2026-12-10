-- Player Tools (contoh, untuk game milik sendiri)
local Players = game:GetService("Players")
local player = Players.LocalPlayer
local RunService = game:GetService("RunService")

local function respawn()
  if player.Character then
    player.Character:BreakJoints()
  end
end

local function showPosition()
  RunService.RenderStepped:Connect(function()
    if player.Character and player.Character:FindFirstChild("HumanoidRootPart") then
      local p = player.Character.HumanoidRootPart.Position
      print(string.format("pos: %.1f, %.1f, %.1f", p.X, p.Y, p.Z))
    end
  end)
end

return {
  respawn = respawn,
  showPosition = showPosition,
}
