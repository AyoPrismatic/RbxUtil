--!strict
--!optimize 2
-- From modules/quaternion in a full RbxUtil checkout. Never fetch code at test time.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox") :: any

local revision = "f0f299652f658f8b0b01621fefd1314fefe4f67e:modules/quaternion/init.lua"
local baseline = process.exec("git", { "show", revision })
assert(baseline.ok, baseline.stderr)

local function loadModule(source: string)
	-- Bind both versions to the same Roblox datatypes without changing the global environment.
	local bytecode = luau.compile("local Vector3, CFrame = ...\n" .. source, { optimizationLevel = 2 })
	return luau.load(bytecode)(roblox.Vector3, roblox.CFrame)
end

return {
	original = loadModule(baseline.stdout),
	fork = loadModule(fs.readFile(process.args[1] or "init.luau")),
}
