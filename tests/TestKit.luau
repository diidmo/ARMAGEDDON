--!strict
-- Minimal test framework for Lune. Each spec file returns function(t: TestKit).

local TestKit = {}
TestKit.__index = TestKit

export type TestKit = typeof(setmetatable(
	{} :: { passed: number, failed: number, failures: { string }, suite: string },
	TestKit
))

function TestKit.new(): TestKit
	return setmetatable({ passed = 0, failed = 0, failures = {}, suite = "" }, TestKit)
end

function TestKit.test(self: TestKit, name: string, fn: () -> ())
	local ok, err = pcall(fn)
	local fullName = self.suite .. " > " .. name
	if ok then
		self.passed += 1
		print("  PASS " .. fullName)
	else
		self.failed += 1
		table.insert(self.failures, fullName .. "\n      " .. tostring(err))
		print("  FAIL " .. fullName)
	end
end

function TestKit.expectEqual(actual: any, expected: any, message: string?)
	if actual ~= expected then
		error(
			string.format(
				"%sexpected %s, got %s",
				message and (message .. ": ") or "",
				tostring(expected),
				tostring(actual)
			),
			2
		)
	end
end

function TestKit.expectTrue(value: any, message: string?)
	if not value then
		error(message or "expected value to be truthy", 2)
	end
end

function TestKit.expectError(fn: () -> (), containing: string?)
	local ok, err = pcall(fn)
	if ok then
		error("expected an error, but none was raised", 2)
	end
	if containing and not string.find(tostring(err), containing, 1, true) then
		error(string.format("error %q does not contain %q", tostring(err), containing), 2)
	end
end

return TestKit
