--!strict
--!optimize 2

-- A/B bench: upstream 2.0.3 (test/upstream.luau) vs the working copy, loaded side by
-- side, medians. From modules/signal: `lune run test/benches/review_bench [case filter]`.
-- BASE=<file> compares against another baseline. Handlers are trivial, so this measures
-- only the signal's own overhead; `task` is the harness stand-in on both sides.

local fs = require("@lune/fs")
local process = require("@lune/process")
local H = require("../harness")

type Interface = typeof(require("../../../signal"))
local function load(path: string): Interface
	return H.require(H.module(path, nil, fs.readFile(path)))
end
local base = load(process.env.BASE or "test/upstream.luau")
-- Use BASE=init.luau and SIGNAL_CODEGEN=1 to compare the same code with and without native compilation.
H.options.codegenEnabled = process.env.SIGNAL_CODEGEN == "1"
local now = load("init.luau")

local N = 20000
local function noop() end
local function filled(n: number)
	return function(Signal: Interface)
		local s = Signal.new()
		for _ = 1, n do
			s:Connect(noop)
		end
		return s
	end
end
local function connected(n: number)
	return function(Signal: Interface)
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

local cases: { H.BenchCase<Interface> } = {
	{ name = "fire 0 listeners", setup = filled(0), run = fire },
	{ name = "fire 1 listener", setup = filled(1), run = fire },
	{ name = "fire 10 listeners", setup = filled(10), run = fire },
	{
		name = "fire 10 listeners deferred",
		setup = filled(10),
		run = function(_, s)
			for i = 1, N / 10 do
				s:FireDeferred(i, i)
			end
			H.flush()
		end,
	},
	{
		name = "new",
		setup = function()
			return nil
		end,
		run = function(Signal)
			for _ = 1, N do
				Signal.new()
			end
		end,
	},
	{
		name = "connect",
		setup = filled(0),
		run = function(_, s)
			for _ = 1, N do
				s:Connect(noop)
			end
		end,
	},
	{
		name = "connect+disconnect (head)",
		setup = filled(5),
		run = function(_, s)
			for _ = 1, N do
				s:Connect(noop):Disconnect()
			end
		end,
	},
	{
		name = "disconnect oldest first, 1000",
		setup = connected(1000),
		run = function(_, state)
			for _, conn in state.conns do
				conn:Disconnect()
			end
		end,
	},
	{
		name = "disconnect all, 10000",
		setup = filled(10000),
		run = function(_, s)
			s:DisconnectAll()
		end,
	},
	{
		name = "once+fire",
		setup = filled(0),
		run = function(_, s)
			for i = 1, N do
				s:Once(noop)
				s:Fire(i)
			end
		end,
	},
	{
		name = "wait+fire",
		setup = filled(0),
		run = function(_, s)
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
		name = "nested fire, depth 3",
		setup = function(Signal)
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
		run = fire,
	},
	{
		name = "5 yielding listeners",
		setup = function(Signal)
			local s, parked = Signal.new(), {}
			for i = 1, 5 do
				s:Connect(function()
					parked[i] = coroutine.running()
					coroutine.yield()
				end)
			end
			return { s = s, parked = parked }
		end,
		run = function(_, state)
			for _ = 1, N / 5 do
				state.s:Fire()
				for _, thread in state.parked do
					H.task.spawn(thread)
				end
			end
		end,
	},
	{
		name = "destroy after 20000 waits",
		setup = function(Signal)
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
		run = function(_, s)
			for _ = 1, 100 do
				s:DisconnectAll()
			end
		end,
	},
}

for _, size in { 0, 1, 2, 4, 10, 64 } do
	table.insert(cases, {
		name = "getconnections " .. size,
		setup = filled(size),
		run = function(_, s)
			for _ = 1, N do
				s:GetConnections()
			end
		end,
	})
end

H.bench(base, now, cases)
