-- Tunable values for the Daily Reward System. No logic here.
--
-- Day N of a streak pays BASE_COINS + (N-1) * COINS_PER_STREAK_DAY, so the
-- 7-day cards in the UI read 50, 75, 100, ... 200.

return {
	CLAIM_COOLDOWN_SECONDS = 24 * 60 * 60, -- one reward per 24h
	STREAK_GRACE_SECONDS = 48 * 60 * 60, -- claim within 48h of the last claim to keep the streak
	MAX_STREAK_DAYS = 7, -- streak (and reward) caps here; staying on day 7 keeps paying the max

	BASE_COINS = 50,
	COINS_PER_STREAK_DAY = 25,
}
