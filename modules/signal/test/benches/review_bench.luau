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

H.bench(base, now, {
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
		"getconnections 10",
		filled(10),
		function(_, s)
			for _ = 1, N do
				s:GetConnections()
			end
		end,
	},
})
