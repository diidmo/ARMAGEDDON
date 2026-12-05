--!strict
--[[
	WaveMath – pure wave formulas (unit-tested with Lune). Values come from Config/Arena.Waves.
]]

local WaveMath = {}

export type WaveSettings = {
	BaseEnemies: number,
	EnemiesPerWave: number,
}

-- Enemies in wave n (1-based): BaseEnemies + (n - 1) * EnemiesPerWave. Wave 1 = 5, wave 10 = 50.
function WaveMath.enemiesForWave(settings: WaveSettings, wave: number): number
	if wave < 1 then
		return 0
	end
	return settings.BaseEnemies + (math.floor(wave) - 1) * settings.EnemiesPerWave
end

-- How many queued enemies may spawn now without exceeding the active cap and batch size.
function WaveMath.spawnAllowance(queued: number, active: number, maxActive: number, batch: number): number
	return math.max(0, math.min(queued, batch, maxActive - active))
end

return WaveMath
