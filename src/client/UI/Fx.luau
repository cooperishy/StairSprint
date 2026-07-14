--[[
	Fx

	Presentation-only, client-side world-space particle helpers (the UI
	sibling of WinnerFx, for small one-shot moments). Everything cleans
	itself up via Debris - callers fire and forget.
]]

local Debris = game:GetService("Debris")

local Fx = {}

-- Quick glowing burst on a character - teleport arrivals, respawns.
function Fx.BurstAt(character: Model?, color: Color3?)
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return
	end

	local attachment = Instance.new("Attachment")
	attachment.Name = "FxBurst"
	attachment.Parent = root

	local emitter = Instance.new("ParticleEmitter")
	emitter.Color = ColorSequence.new(color or Color3.fromRGB(160, 220, 255))
	emitter.LightEmission = 1
	emitter.Size = NumberSequence.new(1, 0)
	emitter.Lifetime = NumberRange.new(0.3, 0.6)
	emitter.Speed = NumberRange.new(12, 20)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Enabled = false
	emitter.Parent = attachment

	emitter:Emit(30)
	Debris:AddItem(attachment, 1.5)
end

return Fx
