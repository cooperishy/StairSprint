-- Tunable values for the Staircase Generator. No logic here.
--
-- Course shape: a classic Roblox staircase - straight flights of separated
-- floating steps with a uniform rise/advance (so every step clearly leads
-- to the next), joined by larger landing platforms wherever the path turns.
-- All parts are Plastic with studded tops for the classic Roblox look.

return {
	-- Phase 2 resize: ~20% fewer steps than the original 330-390 (a ~550-stud
	-- tower, ~2-3 minutes for an average racer) - shorter rounds, same climb.
	STEP_COUNT_MIN = 265,
	STEP_COUNT_MAX = 310,

	-- Difficulty progression: step width, forward gap, and landing size are
	-- linearly interpolated from START (bottom of the course) to END (top),
	-- so the climb gets gradually more precise. END values stay well inside
	-- default jump range (~8 studs flat) - harder, never impossible.
	-- Widths are ~40% up from the original 8->5 so packs of racers aren't
	-- shoulder-to-shoulder; the slightly longer top gaps + denser obstacles
	-- (below) keep the precision challenge the width would otherwise soften.
	STEP_WIDTH_START = 11,
	STEP_WIDTH_END = 7,
	STEP_DEPTH = 3, -- depth along the path (constant)
	STEP_THICKNESS = 1,
	STEP_ADVANCE_START = 4, -- studs between step centers: 1-stud gap at the bottom...
	STEP_ADVANCE_END = 5.4, -- ...growing to a 2.4-stud gap at the top
	STEP_RISE = 2, -- vertical studs between consecutive steps - small hop / auto-step height

	FIRST_STEP_OFFSET = 16, -- studs from RaceStart's center to the first step's center; sized so the first step sits just past the edge of the 26x26 start pad (a normal step-hop away), not on top of it

	FLIGHT_LENGTH_MIN = 8, -- steps per straight flight before a landing + turn
	FLIGHT_LENGTH_MAX = 14,

	TURN_DEGREES = { 45, 90 }, -- turn magnitude options at each landing (sign is random)

	-- If a candidate turn would let the next flight end further than this
	-- from the course origin (horizontally), the generator turns the other
	-- way instead. Keeps the whole course above the 500x500 RaceFloor so
	-- falling players land on it rather than the void.
	MAX_DISTANCE_FROM_START = 180,

	LANDING_SIDE_START = 16, -- landings are square; they narrow with height too (scaled up with the wider steps)
	LANDING_SIDE_END = 12,

	OBSTACLE_CHANCE = 0.14, -- chance per step (after the 3rd) to spawn a static obstacle
	OBSTACLE_SIZE = Vector3.new(3.5, 3, 1.5), -- partial-width: has to be walked around, not through (scaled with the wider steps so it still costs a sidestep)
	OBSTACLE_MAX_PROGRESS = 0.5, -- no obstacles past halfway: the top half's challenge is precision, not clutter

	-- Milestone platforms at these fractions of the climb: a wide flag-flanked
	-- step (still named Step*, so progress/events treat it normally) with a
	-- one-time celebration sting per player. NOT checkpoints - death still
	-- restarts from the bottom.
	MILESTONE_FRACTIONS = { 0.25, 0.5, 0.75 },
	MILESTONE_SIZE = Vector3.new(16, 1, 6), -- scaled with the wider steps

	-- Decorative cloud clusters beside the path; the spawn chance scales with
	-- height (t * CLOUD_MAX_CHANCE), so the sky visibly thickens as you climb.
	CLOUD_MAX_CHANCE = 0.14,
	CLOUD_MIN_OFFSET = 16, -- horizontal studs from the step to the cluster
	CLOUD_MAX_OFFSET = 30,

	FINISH_SIZE = Vector3.new(16, 1, 16),
	FINISH_COLOR = Color3.fromRGB(245, 205, 48), -- Bright yellow

	-- Visual-only extras (named so RNGEventService's "^Step" matching
	-- ignores them all)
	CHECKPOINT_STEP_INTERVAL = 50, -- a flag every N steps marks progress
	CHECKPOINT_POLE_HEIGHT = 7,
	CHECKPOINT_POLE_COLOR = Color3.fromRGB(242, 243, 243), -- White
	CHECKPOINT_FLAG_COLOR = Color3.fromRGB(196, 40, 28), -- Bright red
	SUPPORT_BEAM_DROP = 18, -- decorative post hanging below each landing
	SUPPORT_COLOR = Color3.fromRGB(99, 95, 98), -- Dark stone grey

	-- Classic Roblox palettes (BrickColor-style values). Material is always
	-- Plastic; steps alternate between StepColors flight-by-flight so each
	-- flight reads as one unit.
	-- Three StepColors per theme: flights cycle through them, so sections of
	-- the climb read as visually distinct stretches.
	THEMES = {
		{
			Name = "Classic",
			StepColors = { Color3.fromRGB(163, 162, 165), Color3.fromRGB(99, 95, 98), Color3.fromRGB(242, 243, 243) }, -- Medium/Dark stone grey, White
			LandingColor = Color3.fromRGB(245, 205, 48), -- Bright yellow
			ObstacleColor = Color3.fromRGB(196, 40, 28), -- Bright red
		},
		{
			Name = "Bright",
			StepColors = { Color3.fromRGB(196, 40, 28), Color3.fromRGB(13, 105, 172), Color3.fromRGB(75, 151, 75) }, -- Bright red / blue / green
			LandingColor = Color3.fromRGB(245, 205, 48), -- Bright yellow
			ObstacleColor = Color3.fromRGB(27, 42, 53), -- Really black-ish
		},
		{
			Name = "Forest",
			StepColors = { Color3.fromRGB(75, 151, 75), Color3.fromRGB(164, 189, 71), Color3.fromRGB(245, 205, 48) }, -- Greens + Bright yellow
			LandingColor = Color3.fromRGB(105, 64, 40), -- Reddish brown
			ObstacleColor = Color3.fromRGB(245, 205, 48), -- Bright yellow
		},
		{
			Name = "Sky",
			StepColors = { Color3.fromRGB(128, 187, 219), Color3.fromRGB(110, 153, 202), Color3.fromRGB(242, 243, 243) }, -- Blues + White
			LandingColor = Color3.fromRGB(242, 243, 243), -- White
			ObstacleColor = Color3.fromRGB(13, 105, 172), -- Bright blue
		},
	},
}
