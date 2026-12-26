--!strict
--!optimize 2
-- Luau LSP regression for the public type. The Lune suite loads compiled modules dynamically.
local Q = require("../")

local function transform(a: Q.Quaternion, b: Q.Quaternion, direction: Vector3): Vector3
	local negated: Q.Quaternion = -b
	local product: Q.Quaternion = a * negated
	local rotated: Vector3 = product * direction
	local composed: Q.Quaternion = a:mul(negated)
	local viaAlias: Vector3 = composed:mul(direction)
	assert(rotated == viaAlias, "operator and mul alias disagree")
	return rotated
end

return transform
