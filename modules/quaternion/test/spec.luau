--!strict
--!optimize 2
-- From modules/quaternion: lune run test/spec [--codegen] [candidate source]
local modules = require("./load")
local roblox = require("@lune/roblox") :: any
local V, CF = roblox.Vector3, roblox.CFrame
local Q, original = modules.fork, modules.original

local checks = 0
local function check(ok: boolean, label: string)
	assert(ok, label)
	checks += 1
end

local function near(a: number, b: number, eps: number?)
	return math.abs(a - b) <= (eps or 1e-12)
end

local function same(a: any, b: any, label: string)
	check(near(a.X, b.X) and near(a.Y, b.Y) and near(a.Z, b.Z) and near(a.W, b.W), label)
end

local function sameVector(a: any, b: any, label: string)
	check((a - b).Magnitude <= 2e-6, label)
end

-- Independent rotation checks. The differential tests below also check signs.
local identity = Q.identity
local turn = Q.axisAngle(V.yAxis, math.pi / 2)
local offset = V.new(-3, 5, 9)
check(table.isfrozen(identity) and table.isfrozen(turn), "frozen values")
check(not pcall(function()
	turn.X = 4
end), "immutable components")
check(not pcall(function()
	return turn * {}
end), "reject foreign values")
check(turn == Q.euler(0, math.pi / 2, 0), "exact equality")
check(turn ~= -turn and turn:Angle(-turn) == 0, "double cover")
sameVector(turn * V.xAxis, -V.zAxis, "right-handed rotation")
sameVector(turn:mul(V.xAxis), -V.zAxis, "mul alias")
same(turn * turn:Inverse(), identity, "inverse product")
same(turn:mul(identity), turn, "mul alias for quaternion")
same(Q.new(0, 0, 0, 0):Normalize(), identity, "normalize zero")
same(Q.new(0, 0, 0, 2):Normalize(), identity, "normalize non-unit")
same(Q.new(0, 0, 0, 2):Inverse(), Q.new(0, 0, 0, 0.5), "inverse uses squared magnitude")
same(Q.new(1e-6, 0, 0, 0):Normalize(), identity, "normalize below threshold")
same(Q.new(1e-5, 0, 0, 0):Normalize(), Q.new(1, 0, 0, 0), "normalize at threshold")
for _, value in { identity, -identity, Q.new(0.1, 0, 0, 1.1), Q.new(0, 0.1, 0, -1.1) } do
	local axis, angle = value:ToAxisAngle()
	check(axis == V.yAxis and angle == 0, "undefined axis fallback")
end
for _, sign in { -1, 1 } do
	local pole = Q.axisAngle(V.zAxis, sign * math.pi / 2)
	sameVector(pole:ToEulerAngles(), V.new(0, 0, sign * math.pi / 2), "Euler pole")
end
sameVector(turn:ToCFrame().Position, V.zero, "default position")
sameVector(turn:ToCFrame(offset).Position, offset, "explicit position")
same(identity:Slerp(-turn, 0.5), Q.euler(0, math.pi / 4, 0), "shortest arc")
same(identity:Slerp(-turn, 1), turn, "preserve flipped endpoint sign")
same(identity:RotateTowards(turn, math.pi / 4), Q.euler(0, math.pi / 4, 0), "rotate by step")
check(rawequal(identity:Slerp(turn, 0), identity), "reuse start")
check(rawequal(identity:Slerp(turn, 1), turn), "reuse aligned end")
check(rawequal(turn:Slerp(turn, 0.3), turn), "reuse repeated input")
check(rawequal(identity:Normalize(), identity), "reuse exact unit")
check(rawequal(turn:RotateTowards(identity, 0), turn), "reuse zero step")

for _, axis in { V.xAxis, V.yAxis, V.zAxis } do
	for _, angle in { 0, math.pi / 3, math.pi, -math.pi } do
		local cf = CF.fromAxisAngle(axis, angle)
		local r = Q.cframe(cf)
		check(near(math.abs(r:Dot(Q.axisAngle(axis, angle))), 1, 1e-6), "CFrame extraction")
		sameVector(r:ToCFrame().LookVector, cf.LookVector, "CFrame round trip")
	end
end

for _, cosine in { -1, -0.999999, -0.99999, -0.99998, 0, 0.99998, 0.99999, 0.999999, 1 } do
	local x = math.sqrt(1 - cosine * cosine)
	local a, b = Q.new(x, 0, 0, cosine), original.new(x, 0, 0, cosine)
	for _, t in { -0.2, 0, 1e-10, 0.25, 0.5, 0.99, 1, 1.25 } do
		same(identity:Slerp(a, t), original.identity:Slerp(b, t), "slerp threshold")
		same(identity:RotateTowards(a, t), original.identity:RotateTowards(b, t), "step threshold")
	end
end

math.randomseed(16384)
local function angle()
	return (2 * math.random() - 1) * math.pi
end
for _ = 1, 2000 do
	local x, y, z, theta = angle(), angle(), angle(), angle()
	local axis = V.new(angle(), angle(), angle()).Unit
	local a, oldA = Q.euler(x, y, z), original.euler(x, y, z)
	local b, oldB = Q.axisAngle(axis, theta), original.axisAngle(axis, theta)
	local t = 2 * math.random() - 0.5
	same(a, oldA, "euler")
	same(b, oldB, "axis angle")
	same(a * b, oldA * oldB, "Hamilton product")
	sameVector(a * axis, oldA * axis, "vector")
	same(a:Slerp(b, t), oldA:Slerp(oldB, t), "slerp")
	same(a:RotateTowards(b, theta), oldA:RotateTowards(oldB, theta), "step")
	same(a:Normalize(), oldA:Normalize(), "normalize")
	same(a:Inverse(), oldA:Inverse(), "inverse")
	same(a:Conjugate(), oldA:Conjugate(), "conjugate")
	same(-a, -oldA, "negation")
	check(near(a:Angle(b), oldA:Angle(oldB)), "angle")
	check(near(a:Dot(b), oldA:Dot(oldB)), "dot")
	check(a:Magnitude() == oldA:Magnitude() and a:SqrMagnitude() == oldA:SqrMagnitude(), "magnitude")
	sameVector(a:ToEulerAngles(), oldA:ToEulerAngles(), "Euler extraction")
	local dir, w = a:ToAxisAngle()
	local oldDir, oldW = oldA:ToAxisAngle()
	sameVector(dir, oldDir, "axis")
	check(near(w, oldW), "axis angle extraction")
	same(Q.cframe(a:ToCFrame(offset)), original.cframe(oldA:ToCFrame(offset)), "CFrame conversion")
	same(Q.lookRotation(axis), original.lookRotation(axis), "look rotation compatibility")
	check(table.isfrozen(a:Slerp(b, t)) and table.isfrozen(a * b), "immutable results")
end
local baseline = if modules.codegen then "codegen vs VM" else "fork vs 0.2.3"
print(string.format("%d checks passed (2000 seeded pairs, %s)", checks, baseline))
