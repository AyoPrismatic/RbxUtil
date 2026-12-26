--!strict
--!optimize 2
-- From modules/quaternion in a full RbxUtil checkout. Never fetch code at test time.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox") :: any

local useCodegen = process.args[1] == "--codegen"
local sourcePath = process.args[if useCodegen then 2 else 1] or "init.luau"
local candidate = fs.readFile(sourcePath)

local function loadModule(source: string, codegenEnabled: boolean)
	-- Bind both versions to the same Roblox datatypes without changing the global environment.
	local bytecode = luau.compile("local Vector3, CFrame = ...\n" .. source, { optimizationLevel = 2 })
	return luau.load(bytecode, { codegenEnabled = codegenEnabled })(roblox.Vector3, roblox.CFrame)
end

-- Isolate code generation by comparing identical source in the two execution modes.
local baseline = candidate
if not useCodegen then
	local revision = "f0f299652f658f8b0b01621fefd1314fefe4f67e:modules/quaternion/init.lua"
	local result = process.exec("git", { "show", revision })
	assert(result.ok, result.stderr)
	baseline = result.stdout
end

return {
	original = loadModule(baseline, false),
	fork = loadModule(candidate, useCodegen),
	codegen = useCodegen,
}
