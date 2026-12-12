--!nocheck
-- A/B bench: upstream 2.0.3 (test/upstream.luau) vs the working copy, loaded side by
-- side, medians. From modules/signal: `lune run test/benches/review_bench [case filter]`.
-- BASE=<file> compares against another baseline. Handlers are trivial, so this measures
-- only the signal's own overhead; `task` is the harness stand-in on both sides.

local fs = require("@lune/fs")
local H = require("../harness")

local function load(path)
	return H.require(H.module(path, nil, fs.readFile(path)))
end
local base = load(require("@lune/process").env.BASE or "test/upstream.luau")
local now = load("init.luau")

local N = 20000
local function noop() end
local function filled(n)
	return function(Signal)
		local s = Signal.new()
		for _ = 1, n do
			s:Connect(noop)
		end
		return s
	end
end
local function connected(n)
	return function(Signal)
		local s = Signal.new()
		local conns = table.create(n)
		for i = 1, n do
			conns[i] = s:Connect(noop)
		end
		return { s = s, conns = conns }
	end
end
local function fire(_, s)
	for i = 1, N do
		s:Fire(i, i)
	end
end

local cases = {
	{ "fire 0 listeners", filled(0), fire },
	{ "fire 1 listener", filled(1), fire },
	{ "fire 10 listeners", filled(10), fire },
	{
		"fire 10 listeners deferred",
		filled(10),
		function(_, s)
			for i = 1, N / 10 do
				s:FireDeferred(i, i)
			end
			H.flush()
		end,
	},
	{
		"new",
		function() end,
		function(Signal)
			for _ = 1, N do
				Signal.new()
			end
		end,
	},
	{
		"connect",
		filled(0),
		function(_, s)
			for _ = 1, N do
				s:Connect(noop)
			end
		end,
	},
	{
		"connect+disconnect (head)",
		filled(5),
		function(_, s)
			for _ = 1, N do
				s:Connect(noop):Disconnect()
			end
		end,
	},
	{
		"disconnect oldest first, 1000",
		connected(1000),
		function(_, state)
			for _, conn in state.conns do
				conn:Disconnect()
			end
		end,
	},
	{
		"once+fire",
		filled(0),
		function(_, s)
			for i = 1, N do
				s:Once(noop)
				s:Fire(i)
			end
		end,
	},
	{
		"wait+fire",
		filled(0),
		function(_, s)
			H.task.spawn(function()
				for _ = 1, N do
					s:Wait()
				end
			end)
			for i = 1, N do
				s:Fire(i)
			end
		end,
	},
	{
		"nested fire, depth 3",
		function(Signal)
			local a, b, c = Signal.new(), Signal.new(), Signal.new()
			a:Connect(function()
				b:Fire()
			end)
			b:Connect(function()
				c:Fire()
			end)
			c:Connect(noop)
			return a
		end,
		fire,
	},
	{
		"5 yielding listeners",
		function(Signal)
			local s, parked = Signal.new(), {}
			for i = 1, 5 do
				s:Connect(function()
					parked[i] = coroutine.running()
					coroutine.yield()
				end)
			end
			return { s = s, parked = parked }
		end,
		function(_, state)
			for _ = 1, N / 5 do
				state.s:Fire()
				for _, thread in state.parked do
					H.task.spawn(thread)
				end
			end
		end,
	},
	{
		"destroy after 20000 waits",
		function(Signal)
			local s = Signal.new()
			local threads = table.create(N)
			for i = 1, N do
				threads[i] = H.task.spawn(function()
					s:Wait()
				end)
			end
			s:Fire()
			return s
		end,
		function(_, s)
			for _ = 1, 100 do
				s:DisconnectAll()
			end
		end,
	},
}

for _, size in { 0, 1, 2, 4, 10, 64 } do
	table.insert(cases, {
		"getconnections " .. size,
		filled(size),
		function(_, s)
			for _ = 1, N do
				s:GetConnections()
			end
		end,
	})
end

H.bench(base, now, cases)
