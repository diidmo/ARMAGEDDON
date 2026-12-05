--!strict
-- Player movement settings [Preliminary]. Documented in docs/BALANCE.md.

return table.freeze({
	WalkSpeed = 20, -- studs/second (Roblox default is 16)
	JumpEnabled = false, -- Space is reserved for dodge (M7)

	-- Screen-relative movement keys. Each direction accepts any of the listed keys.
	Keys = table.freeze({
		Up = { Enum.KeyCode.W, Enum.KeyCode.Up },
		Down = { Enum.KeyCode.S, Enum.KeyCode.Down },
		Left = { Enum.KeyCode.A, Enum.KeyCode.Left },
		Right = { Enum.KeyCode.D, Enum.KeyCode.Right },
	}),
})
