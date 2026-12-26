--!strict
--!optimize 2
-- lune run test/bench [--codegen] [candidate source]. Numbers are for Lune, including its datatype bindings.
local modules = require("./load")
local roblox = require("@lune/roblox") :: any
local offset = roblox.Vector3.new(1, 2, 3)
local frames = table.create(128)
local function inputs(q: any)
	local values: { any } = table.create(128)
	for i = 1, 128 do
		values[i] = q.euler(i * 0.23, i * 0.37, i * 0.51)
		frames[i] = values[i]:ToCFrame(offset)
	end
	return { q = q, values = values, a = values[2], b = values[9] }
end

local original, fork = inputs(modules.original), inputs(modules.fork)
local runs = 9
local function bench(name: string, work: (any, number) -> number, iterations: number?)
	local n = iterations or 30000
	local function time(data: any, count: number)
		local start = os.clock()
		local checksum = work(data, count)
		return (os.clock() - start) * 1e9 / count, checksum
	end
	local _, x = time(original, 2048)
	local _, y = time(fork, 2048)
	assert(math.abs(x - y) < 1e-5, name .. " checksum mismatch")
	local old, new = {}, {}
	for i = 1, runs do
		if i % 2 == 0 then
			old[i] = time(original, n)
			new[i] = time(fork, n)
		else
			new[i] = time(fork, n)
			old[i] = time(original, n)
		end
	end
	table.sort(old)
	table.sort(new)
	local mid = (runs + 1) / 2
	print(string.format("%-21s %8.1f %8.1f %7.1f%%", name, old[mid], new[mid], (new[mid] / old[mid] - 1) * 100))
end

local columns = if modules.codegen then "   VM  codegen" else "0.2.3     fork"
print("Median ns/op             " .. columns .. "   change")
bench("Euler", function(d, n)
	local sum, q = 0, d.q
	for i = 1, n do
		sum += q.euler(i * 0.01, 0.35, 0.43).W
	end
	return sum
end)
bench("Axis angle", function(d, n)
	local sum, q, axis = 0, d.q, roblox.Vector3.yAxis
	for i = 1, n do
		sum += q.axisAngle(axis, i * 0.01).Y
	end
	return sum
end)
bench("Multiply", function(d, n)
	local a, values, sum = d.a, d.values, 0
	for i = 1, n do
		sum += (a * values[i % 128 + 1]).X
	end
	return sum
end)
bench("Rotate vector", function(d, n)
	local values, sum = d.values, 0
	for i = 1, n do
		sum += (values[i % 128 + 1] * offset).Y
	end
	return sum
end, 8000)
bench("Dot", function(d, n)
	local a, values, sum = d.a, d.values, 0
	for i = 1, n do
		sum += a:Dot(values[i % 128 + 1])
	end
	return sum
end)
bench("Slerp changing", function(d, n)
	local a, values, sum = d.a, d.values, 0
	for i = 1, n do
		sum += a:Slerp(values[i % 128 + 1], 0.37).Y
	end
	return sum
end)
bench("Slerp same pair", function(d, n)
	local a, b, sum = d.a, d.b, 0
	for i = 1, n do
		sum += a:Slerp(b, i / n).W
	end
	return sum
end)
bench("Slerp endpoints", function(d, n)
	local a, b, sum = d.a, d.b, 0
	for i = 1, n do
		sum += a:Slerp(b, i % 2).X
	end
	return sum
end)
bench("RotateTowards", function(d, n)
	local a, values, sum = d.a, d.values, 0
	for i = 1, n do
		sum += a:RotateTowards(values[i % 128 + 1], 0.02).Z
	end
	return sum
end)
bench("RotateTowards zero", function(d, n)
	local a, values, sum = d.a, d.values, 0
	for i = 1, n do
		sum += a:RotateTowards(values[i % 128 + 1], 0).Z
	end
	return sum
end)
bench("ToEulerAngles", function(d, n)
	local values, sum = d.values, 0
	for i = 1, n do
		sum += values[i % 128 + 1]:ToEulerAngles().X
	end
	return sum
end, 8000)
bench("Normalize", function(d, n)
	local values, sum = d.values, 0
	for i = 1, n do
		sum += values[i % 128 + 1]:Normalize().W
	end
	return sum
end)
bench("Inverse", function(d, n)
	local values, sum = d.values, 0
	for i = 1, n do
		sum += values[i % 128 + 1]:Inverse().W
	end
	return sum
end)
bench("From CFrame", function(d, n)
	local sum, q = 0, d.q
	for i = 1, n do
		sum += q.cframe(frames[i % 128 + 1]).W
	end
	return sum
end, 6000)
bench("Keyframes (8/pair)", function(d, n)
	local values, sum = d.values, 0
	for i = 1, n, 8 do
		local a, b = values[i % 128 + 1], values[(i + 7) % 128 + 1]
		for j = 0, 7 do
			sum += a:Slerp(b, j / 7):ToCFrame(offset).LookVector.X
		end
	end
	return sum
end, 8000)
