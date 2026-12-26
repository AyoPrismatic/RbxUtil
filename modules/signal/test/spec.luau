--!strict
--!optimize 2

-- Signal spec. Run from modules/signal: `lune run test/spec` (optional arg: id filter).
-- Section 1 runs the upstream suite (../init.test.luau) through the repo's own
-- ci/Test.luau; the rest covers the public API, ordering, re-entrancy, errors and a
-- seeded fuzz against a plain-table model. Results by id go to test/tests.json.

local fs = require("@lune/fs")
local H = require("./harness")
local test, eq, deepEq, throws = H.test, H.eq, H.deepEq, H.throws
local task = H.task

local runner = H.instance("Folder", "TestRunner", H.services.ServerScriptService)
local testLib = H.module("Test", runner, fs.readFile("../../ci/Test.luau"))
local modules = H.instance("Folder", "Modules", H.services.ReplicatedStorage)
local node = H.module("signal", modules, fs.readFile("init.luau"))
H.module("init.test", node, fs.readFile("init.test.luau"))

H.options.codegenEnabled = require("@lune/process").env.SIGNAL_CODEGEN == "1"
-- The dynamic view is for invalid accesses and the harness's mock engine signal.
local rawSignal = H.require(node)
type Interface = typeof(require("../../signal"))
local Signal: Interface = rawSignal
type Handle = typeof(Signal.new():GetConnections()[1])

-- Upstream suite --------------------------------------------------------------

do
	local output: string?
	test("upstream/suite-runs", function()
		output = H.require(testLib).run({ modules }).Output
	end)
	type Result = { name: string, ok: boolean }
	local lines: { Result }, group: string? = {}, nil
	for _, line in string.split(output or "", "\n") do
		local mark, name = string.match(line, "^        %[(.-)%] (.+)$")
		if name then
			table.insert(lines, { name = `{group}/{name}`, ok = mark ~= "x" })
		else
			group = string.match(line, "^    %[.-%] (.+)$") or group
		end
	end
	table.sort(lines, function(a: Result, b: Result)
		return a.name < b.name
	end)
	for _, line in lines do
		test("upstream/" .. line.name, function()
			eq(line.ok, true, output)
		end)
	end
	test("upstream/count", function()
		eq(#lines, 12)
	end)
end

-- Helpers ---------------------------------------------------------------------

type Log = { { any } }
local function recorder()
	local log: Log = {}
	return log, function(tag: string)
		return function(...)
			table.insert(log, { tag, ... })
		end
	end
end

local function tags(log: Log)
	local out: { string } = {}
	for _, entry in log do
		table.insert(out, entry[1])
	end
	return table.concat(out)
end

-- Module and strictness -------------------------------------------------------

test("module/exports", function()
	eq(table.isfrozen(Signal), true)
	local keys = {}
	for key in rawSignal do
		table.insert(keys, key)
	end
	table.sort(keys)
	deepEq(keys, { "Is", "Wrap", "new" })
end)

test("module/is", function()
	eq(Signal.Is(Signal.new()), true)
	for _, value in { {}, 1, "x", true, setmetatable({}, {}) } do
		eq(Signal.Is(value), false)
	end
	eq(Signal.Is(nil), false)
end)

test("strict/signal-get", function()
	throws(function()
		return rawSignal.new().Nope
	end, "Attempt to get Signal::Nope %(not a valid member%)")
end)

test("strict/connection-get", function()
	throws(function()
		return rawSignal.new():Connect(function() end).Nope
	end, "Attempt to get Connection::Nope %(not a valid member%)")
end)

test("strict/class-set", function()
	throws(function()
		getmetatable(rawSignal.new()).Nope = 1
	end, "Attempt to set Signal::Nope %(not a valid member%)")
	throws(function()
		getmetatable(rawSignal.new():Connect(function() end)).Nope = 1
	end, "Attempt to set Connection::Nope %(not a valid member%)")
end)

-- Connect / Fire --------------------------------------------------------------

test("fire/no-listeners", function()
	Signal.new():Fire(1, 2)
end)

test("fire/newest-first", function()
	local s = Signal.new()
	local log, rec = recorder()
	s:Connect(rec("a"))
	s:Connect(rec("b"))
	s:Connect(rec("c"))
	s:Fire()
	eq(tags(log), "cba")
end)

test("fire/args-with-nils", function()
	local s, n, got: { any } = Signal.new(), nil, {}
	s:Connect(function(...)
		n, got = select("#", ...), { ... }
	end)
	s:Fire(nil, 2, nil, nil)
	eq(n, 4)
	eq(got[2], 2)
end)

test("fire/returns-nothing", function()
	eq(select("#", Signal.new():Fire(1)), 0)
end)

test("fire/same-function-twice", function()
	local s, n = Signal.new(), 0
	local function fn()
		n += 1
	end
	local a = s:Connect(fn)
	s:Connect(fn)
	s:Fire()
	eq(n, 2)
	a:Disconnect()
	s:Fire()
	eq(n, 3)
end)

test("fire/connect-during-fire-not-called", function()
	local s, n = Signal.new(), 0
	s:Connect(function()
		s:Connect(function()
			n += 1
		end)
	end)
	s:Fire()
	eq(n, 0)
	s:Fire()
	eq(n, 1)
end)

test("fire/disconnect-other-during-fire", function()
	local s = Signal.new()
	local log, rec = recorder()
	local a = s:Connect(rec("a"))
	s:Connect(function()
		a:Disconnect()
	end)
	s:Fire()
	eq(#log, 0)
end)

test("fire/disconnect-self-and-next-during-fire", function()
	local s = Signal.new()
	local log, rec = recorder()
	s:Connect(rec("a"))
	local b = s:Connect(rec("b"))
	local c: Handle
	c = s:Connect(function()
		c:Disconnect()
		b:Disconnect()
	end)
	s:Fire()
	eq(tags(log), "a")
	eq(#s:GetConnections(), 1)
end)

test("fire/nested", function()
	local s = Signal.new()
	local log, rec = recorder()
	local depth = 0
	s:Connect(rec("a"))
	s:Connect(function(x: number)
		depth += 1
		if depth < 3 then
			s:Fire(x + 1)
		end
	end)
	s:Fire(1)
	deepEq(log, { { "a", 3 }, { "a", 2 }, { "a", 1 } })
end)

test("fire/yielding-handler", function()
	local s = Signal.new()
	local log, rec = recorder()
	s:Connect(function(x)
		task.wait(1)
		rec("slow")(x)
	end)
	s:Connect(rec("fast"))
	s:Fire(1)
	s:Fire(2)
	deepEq(log, { { "fast", 1 }, { "fast", 2 } })
	task.wait(2)
	deepEq(log, { { "fast", 1 }, { "fast", 2 }, { "slow", 1 }, { "slow", 2 } })
	-- The runner threads freed after the yield must still be usable.
	s:Fire(3)
	eq(#log, 5)
end)

test("fire/erroring-handler-is-isolated", function()
	local s = Signal.new()
	local log, rec = recorder()
	s:Connect(rec("a"))
	s:Connect(function()
		error("boom")
	end)
	s:Connect(rec("c"))
	s:Fire()
	s:Fire()
	eq(tags(log), "caca")
	local errors = H.takeErrors()
	eq(#errors, 2)
	eq(string.find(errors[1], "boom") ~= nil, true)
end)

test("fire/handler-thread-cancelled", function()
	local s, n = Signal.new(), 0
	s:Connect(function()
		local thread = coroutine.running()
		task.defer(function()
			task.cancel(thread)
		end)
		coroutine.yield()
	end)
	s:Connect(function()
		n += 1
	end)
	s:Fire()
	task.wait()
	s:Fire()
	task.wait()
	eq(n, 2)
end)

test("fire/reuses-runner-thread", function()
	local s, threads = Signal.new(), {}
	s:Connect(function()
		threads[coroutine.running()] = true
	end)
	for _ = 1, 10 do
		s:Fire()
	end
	local n = 0
	for _ in threads do
		n += 1
	end
	eq(n, 1)
end)

test("fire/handler-runs-off-the-firing-thread", function()
	local s, same = Signal.new(), nil
	local firing = coroutine.running()
	s:Connect(function()
		same = coroutine.running() == firing
	end)
	s:Fire()
	eq(same, false)
end)

test("fire/mixed-yield-error-return-each-called-once", function()
	-- Every position of a yielding and an erroring handler among five.
	for y = 1, 5 do
		for e = 1, 5 do
			local s, log = Signal.new(), {}
			local parked: thread
			for i = 5, 1, -1 do
				s:Connect(function(v)
					table.insert(log, `{i}{v}`)
					if i == y then
						parked = coroutine.running()
						coroutine.yield()
						table.insert(log, "y")
					end
					if i == e then
						error("boom")
					end
				end)
			end
			s:Fire("a")
			eq(table.concat(log), "1a2a3a4a5a")
			task.spawn(parked)
			eq(table.concat(log), "1a2a3a4a5ay")
			s:Fire("b")
			eq(table.concat(log), "1a2a3a4a5ay1b2b3b4b5b")
			task.spawn(parked)
			eq(#H.takeErrors(), 2)
		end
	end
end)

test("fire/parked-handler-does-not-steal-a-later-fire", function()
	local s, log, parked: { thread } = Signal.new(), {}, {}
	s:Connect(function(v: number)
		table.insert(log, "last" .. v)
	end)
	s:Connect(function(v: number)
		table.insert(parked, coroutine.running())
		coroutine.yield()
		table.insert(log, "done" .. v)
	end)
	s:Fire(1)
	s:Fire(2)
	task.spawn(parked[2])
	task.spawn(parked[1])
	s:Fire(3)
	deepEq(log, { "last1", "last2", "done2", "done1", "last3" })
end)

-- Disconnect ------------------------------------------------------------------

test("disconnect/idempotent", function()
	local s = Signal.new()
	local a, b = s:Connect(function() end), s:Connect(function() end)
	a:Disconnect()
	a:Disconnect()
	a:Destroy()
	eq(a.Connected, false)
	eq(b.Connected, true)
	eq(#s:GetConnections(), 1)
end)

test("disconnect/head-middle-tail", function()
	for drop = 1, 3 do
		local s = Signal.new()
		local log, rec = recorder()
		local conns = { s:Connect(rec("1")), s:Connect(rec("2")), s:Connect(rec("3")) }
		conns[drop]:Disconnect()
		s:Fire()
		eq(tags(log), (string.gsub("321", tostring(drop), "")))
	end
end)

test("disconnect/all-marks-and-empties", function()
	local s, n = Signal.new(), 0
	local function count()
		n += 1
	end
	local a, b = s:Connect(count), s:Once(count)
	s:DisconnectAll()
	s:Fire()
	eq(n, 0)
	eq(a.Connected, false)
	eq(b.Connected, false)
	a:Disconnect()
	eq(#s:GetConnections(), 0)
	s:Connect(count)
	s:Fire()
	eq(n, 1)
end)

test("disconnect/all-during-fire", function()
	local s = Signal.new()
	local log, rec = recorder()
	s:Connect(rec("a"))
	s:Connect(function()
		s:DisconnectAll()
	end)
	s:Fire()
	eq(#log, 0)
end)

test("disconnect/old-connection-after-all-leaves-new-ones", function()
	local s, n = Signal.new(), 0
	local old = s:Connect(function() end)
	s:DisconnectAll()
	s:Connect(function()
		n += 1
	end)
	old:Disconnect()
	s:Fire()
	eq(n, 1)
end)

test("getconnections/order-and-copy", function()
	local s = Signal.new()
	deepEq(s:GetConnections(), {})
	local a, b = s:Connect(function() end), s:Connect(function() end)
	local list = s:GetConnections()
	eq(#list, 2)
	eq(list[1], b)
	eq(list[2], a)
	table.clear(list)
	eq(#s:GetConnections(), 2)
end)

test("getconnections/snapshots-survive-list-changes", function()
	local s = Signal.new()
	local connections = {}
	for i = 1, 17 do
		connections[i] = s:Connect(function() end)
	end
	local before = s:GetConnections()
	for i = 2, 17, 2 do
		connections[i]:Disconnect()
	end
	local after = s:GetConnections()
	s:DisconnectAll()
	eq(#before, 17)
	eq(#after, 9)
	for i = 1, 17 do
		eq(before[i], connections[18 - i])
	end
	for i = 1, 9 do
		eq(after[i], connections[19 - 2 * i])
	end
	eq(#s:GetConnections(), 0)
end)

-- Once ------------------------------------------------------------------------

test("once/fires-once-with-args", function()
	local s = Signal.new()
	local log, rec = recorder()
	local c = s:Once(rec("a"))
	eq(c.Connected, true)
	s:Fire(1, 2)
	s:Fire(3)
	deepEq(log, { { "a", 1, 2 } })
	eq(c.Connected, false)
end)

test("once/already-disconnected-inside-handler", function()
	local s, connected = Signal.new(), nil
	local c: Handle
	c = s:Once(function()
		connected = c.Connected
	end)
	s:Fire()
	eq(connected, false)
end)

test("once/nested-fire-does-not-repeat", function()
	local s, n = Signal.new(), 0
	s:Once(function()
		n += 1
		s:Fire()
	end)
	s:Fire()
	eq(n, 1)
end)

test("once/disconnect-before-fire", function()
	local s, n = Signal.new(), 0
	s:Once(function()
		n += 1
	end):Disconnect()
	s:Fire()
	eq(n, 0)
end)

test("once/two-deferred-fires", function()
	local s, n = Signal.new(), 0
	s:Once(function()
		n += 1
	end)
	s:FireDeferred()
	s:FireDeferred()
	task.wait()
	eq(n, 1)
end)

-- FireDeferred ----------------------------------------------------------------

test("deferred/runs-later-in-order", function()
	local s = Signal.new()
	local log, rec = recorder()
	s:Connect(rec("a"))
	s:Connect(rec("b"))
	s:FireDeferred(1, nil, 3)
	eq(#log, 0)
	task.wait()
	eq(tags(log), "ba")
	eq(log[1][4], 3)
end)

test("deferred/disconnected-before-run", function()
	local s = Signal.new()
	local log, rec = recorder()
	local a = s:Connect(rec("a"))
	s:FireDeferred()
	a:Disconnect()
	task.wait()
	eq(#log, 0)
end)

test("deferred/connected-after-fire-not-called", function()
	local s = Signal.new()
	local log, rec = recorder()
	s:FireDeferred()
	s:Connect(rec("a"))
	task.wait()
	eq(#log, 0)
end)

test("deferred/error-is-isolated", function()
	local s, n = Signal.new(), 0
	s:Connect(function()
		n += 1
	end)
	s:Connect(function()
		error("boom")
	end)
	s:FireDeferred()
	task.wait()
	eq(n, 1)
	eq(#H.takeErrors(), 1)
end)

test("deferred/batch-keeps-each-fires-payload-and-listeners", function()
	local s = Signal.new()
	local log, rec = recorder()
	s:Connect(rec("a"))
	s:FireDeferred(1)
	s:Connect(rec("b"))
	s:FireDeferred(2)
	s:Fire(3)
	deepEq(log, { { "b", 3 }, { "a", 3 } })
	table.clear(log)
	task.wait()
	deepEq(log, { { "a", 1 }, { "b", 2 }, { "a", 2 } })
end)

test("deferred/disconnect-during-batch-cancels-queued-calls", function()
	for _, all in { false, true } do
		local s = Signal.new()
		local log, rec = recorder()
		local a = s:Connect(rec("a"))
		s:Connect(function(v)
			rec("b")(v)
			if all then
				s:DisconnectAll()
			else
				a:Disconnect()
			end
		end)
		s:FireDeferred(1)
		s:FireDeferred(2)
		task.wait()
		deepEq(log, if all then { { "b", 1 } } else { { "b", 1 }, { "b", 2 } }, `all={all}`)
	end
end)

test("deferred/destroy-drops-queued-calls-after-reconnect", function()
	local s = Signal.new()
	local log, rec = recorder()
	s:Connect(rec("a"))
	s:FireDeferred()
	s:Destroy()
	s:Connect(rec("b"))
	task.wait()
	eq(#log, 0)
end)

test("deferred/refire-from-handler-runs-after-current-batch", function()
	local s = Signal.new()
	local log, rec = recorder()
	s:Connect(rec("a"))
	s:Connect(function(v)
		rec("b")(v)
		if v == 1 then
			s:Connect(rec("c"))
			s:FireDeferred(2)
			rec("end")(v)
		end
	end)
	s:FireDeferred(1)
	task.wait()
	deepEq(log, { { "b", 1 }, { "end", 1 }, { "a", 1 }, { "c", 2 }, { "b", 2 }, { "a", 2 } })
end)

test("deferred/exact-variadic-payload-per-listener", function()
	local s, got = Signal.new(), {}
	local function grab(...)
		table.insert(got, table.pack(...))
	end
	s:Connect(grab)
	s:Connect(grab)
	local object = {}
	local payloads: { { n: number, [number]: any } } =
		{ { n = 0 }, table.pack(nil), table.pack(nil, false, nil, object, nil, nil) }
	for _, payload in payloads do
		s:FireDeferred(table.unpack(payload, 1, payload.n))
	end
	task.wait()
	eq(#got, 6)
	for i, packed in got do
		local want = payloads[(i + 1) // 2]
		eq(packed.n, want.n, `count of call {i}`)
		for j = 1, want.n do
			eq(packed[j], want[j], `arg {j} of call {i}`)
		end
	end
end)

-- Wait ------------------------------------------------------------------------

test("wait/returns-args-with-nils", function()
	local s = Signal.new()
	task.delay(0.1, function()
		s:Fire(nil, 2, nil)
	end)
	local packed = table.pack(s:Wait())
	eq(packed.n, 3)
	eq(packed[2], 2)
	eq(#s:GetConnections(), 0)
end)

test("wait/several-waiters-newest-first", function()
	local s, order = Signal.new(), {}
	for i = 1, 3 do
		task.spawn(function()
			s:Wait()
			table.insert(order, i)
		end)
	end
	s:Fire()
	deepEq(order, { 3, 2, 1 })
end)

test("wait/rewait-inside-fire-waits-for-next-fire", function()
	local s, got = Signal.new(), {}
	task.spawn(function()
		while true do
			table.insert(got, (s:Wait()))
		end
	end)
	s:Fire(1)
	s:Fire(2)
	deepEq(got, { 1, 2 })
end)

test("wait/disconnect-all-cancels-and-warns", function()
	local s, resumed = Signal.new(), false
	local thread = task.spawn(function()
		s:Wait()
		resumed = true
	end)
	s:DisconnectAll()
	eq(coroutine.status(thread), "dead")
	eq(resumed, false)
	eq(#H.scheduler.warnings, 1)
	eq(string.find(H.scheduler.warnings[1], "signal disconnected; yielded thread cancelled", 1, true) ~= nil, true)
	s:Fire()
end)

test("wait/disconnect-all-cancels-every-waiter", function()
	local s, threads = Signal.new(), {}
	for i = 1, 5 do
		threads[i] = task.spawn(function()
			s:Wait()
		end)
	end
	s:Destroy()
	for _, thread in threads do
		eq(coroutine.status(thread), "dead")
	end
	eq(#H.scheduler.warnings, 5)
end)

test("wait/reuse-after-disconnect-all-with-pending-deferred-fire", function()
	local s = Signal.new()
	local cancelled = task.spawn(function()
		s:Wait()
		error("cancelled waiter resumed")
	end)
	s:FireDeferred("stale")
	s:DisconnectAll()
	eq(coroutine.status(cancelled), "dead")
	eq(#H.scheduler.warnings, 1)

	local got
	local current = task.spawn(function()
		got = s:Wait()
	end)
	H.flush()
	eq(coroutine.status(current), "suspended")
	eq(#s:GetConnections(), 1)
	s:Fire("current")
	eq(got, "current")
	eq(coroutine.status(current), "dead")
	eq(#s:GetConnections(), 0)
	s:Destroy()
	eq(#H.scheduler.warnings, 1)
end)

test("wait/normal-return-does-not-warn-on-destroy", function()
	local s = Signal.new()
	task.defer(function()
		s:Fire()
	end)
	s:Wait()
	s:Destroy()
	eq(#H.scheduler.warnings, 0)
end)

test("wait/waiter-cancelled-elsewhere", function()
	local s = Signal.new()
	local thread = task.spawn(function()
		s:Wait()
	end)
	task.cancel(thread)
	s:Fire()
	s:DisconnectAll()
	eq(#H.scheduler.warnings, 0)
end)

test("wait/deferred", function()
	local s, got = Signal.new(), nil
	task.spawn(function()
		got = s:Wait()
	end)
	s:FireDeferred(5)
	eq(got, nil)
	task.wait()
	eq(got, 5)
end)

-- Wrap / Destroy --------------------------------------------------------------

test("wrap/forwards-and-destroy-disconnects", function()
	local engine, n = H.signal(), nil
	local s = rawSignal.Wrap(engine)
	s:Connect(function(...)
		n = select("#", ...)
	end)
	H.fire(engine, 1, nil, nil)
	eq(n, 3)
	n = nil
	s:Destroy()
	H.fire(engine, 1)
	eq(n, nil)
	eq(#engine.list, 0)
	s:Destroy()
end)

test("wrap/rejects-non-signals", function()
	throws(function()
		rawSignal.Wrap({})
	end, "Argument #1 to Signal.Wrap must be a RBXScriptSignal; got table")
	throws(function()
		rawSignal.Wrap(Signal.new())
	end, "must be a RBXScriptSignal")
end)

test("destroy/usable-afterwards", function()
	local s, n = Signal.new(), 0
	s:Destroy()
	s:Connect(function()
		n += 1
	end)
	s:Fire()
	eq(n, 1)
end)

-- Fuzz ------------------------------------------------------------------------

-- Random connect/once/disconnect/fire/disconnectAll checked against a plain array
-- model of the documented order (newest handler first) after every operation.
for seed = 1, 20 do
	test(`fuzz/{seed}`, function()
		local x = seed * 7919
		local function rand(n: number): number
			x = (x * 1103515245 + 12345) % 2147483648
			return (x // 65536) % n + 1
		end
		local s = Signal.new()
		local model: { { id: number, once: boolean, conn: Handle } } = {}
		local log: { string }, want: { string } = {}, {}
		local id = 0
		local function connect(once: boolean)
			id += 1
			local entry = { id = id, once = once }
			local function fn(v)
				table.insert(log, `{entry.id}:{v}`)
			end
			entry.conn = if once then s:Once(fn) else s:Connect(fn)
			table.insert(model, 1, entry)
		end
		for op = 1, 600 do
			local r = rand(10)
			if r <= 3 then
				connect(false)
			elseif r == 4 then
				connect(true)
			elseif r <= 6 and #model > 0 then
				local removed = table.remove(model, rand(#model))
				assert(removed, "Selected connection must exist in the model")
				removed.conn:Disconnect()
			elseif r == 7 and rand(20) == 1 then
				s:DisconnectAll()
				for _, entry in model do
					eq(entry.conn.Connected, false)
				end
				table.clear(model)
			else
				for _, entry in model do
					table.insert(want, `{entry.id}:{op}`)
				end
				for i = #model, 1, -1 do
					if model[i].once then
						table.remove(model, i)
					end
				end
				s:Fire(op)
			end
			local conns = s:GetConnections()
			eq(#conns, #model)
			for i, entry in model do
				eq(conns[i], entry.conn)
				eq(conns[i].Connected, true)
			end
		end
		deepEq(log, want)
	end)
end

-- Runner and Wait bugs found in upstream 2.0.3 -----------------------------------

local source, upstreamSource = fs.readFile("init.luau"), fs.readFile("test/upstream.luau")
local function fresh(text: string?)
	return H.require(H.module("signal", nil, text or source))
end

test("bug/cancelled-idle-runner-keeps-fire-working", function()
	local Fresh = fresh()
	local s = Fresh.new()
	local thread: thread
	s:Connect(function()
		thread = coroutine.running()
	end)
	s:Fire()
	task.cancel(thread)
	local other, n = Fresh.new(), 0
	other:Connect(function()
		n += 1
	end)
	other:Fire()
	other:Fire()
	eq(n, 2)
end)

test("bug/wait-resumed-elsewhere-does-not-kill-the-runner", function()
	local Fresh = fresh()
	local waited, s = Fresh.new(), Fresh.new()
	local thread: thread
	s:Connect(function()
		thread = coroutine.running()
		waited:Wait()
	end)
	s:Fire()
	task.spawn(thread) -- e.g. a timeout resumes the waiter; the handler then finishes
	waited:DisconnectAll()
	eq(#H.scheduler.warnings, 0)
	local n = 0
	local other = Fresh.new()
	other:Connect(function()
		n += 1
	end)
	other:Fire()
	eq(n, 1)
end)

test("bug/wait-resumed-elsewhere-is-not-resumed-again", function()
	local a, b, got: { string } = Signal.new(), Signal.new(), {}
	local thread = task.spawn(function()
		table.insert(got, a:Wait() :: string)
		table.insert(got, b:Wait() :: string)
	end)
	task.spawn(thread, "timeout")
	a:Fire("stale")
	deepEq(got, { "timeout" })
	eq(#a:GetConnections(), 0)
	b:Fire("real")
	deepEq(got, { "timeout", "real" })
end)

test("bug/failed-wait-leaves-no-connection", function()
	local s = Signal.new()
	throws(function()
		table.sort({ 2, 1 }, function()
			s:Wait()
			return false
		end)
	end, "attempt to yield across metamethod/C%-call boundary")
	eq(#s:GetConnections(), 0)
	s:Destroy()
	eq(#H.scheduler.warnings, 0)
end)

-- A held, disconnected handle must not keep the handler or the signal alive.
test("bug/dead-connection-does-not-pin-handler-or-signal", function()
	for _, how in { "Disconnect", "DisconnectAll" } do
		local weak = setmetatable({}, { __mode = "k" })
		local held
		do
			local s, captured = Signal.new(), {}
			weak[captured], weak[s] = "captured", "signal"
			held = s:Connect(function()
				captured.called = true
			end)
			if how == "Disconnect" then
				held:Disconnect()
			else
				s:DisconnectAll()
			end
		end
		H.collect()
		H.collect()
		eq(select(2, next(weak)), nil, how)
		eq(held.Connected, false)
	end
end)

test("bug/runner-does-not-pin-its-first-call", function()
	local Fresh = fresh()
	local weak = setmetatable({}, { __mode = "k" })
	do
		local s, payload = Fresh.new(), {}
		weak[payload] = true
		s:Connect(function() end)
		s:Fire(payload)
		s:Destroy()
	end
	local other = Fresh.new()
	other:Connect(function() end)
	other:Fire()
	H.collect()
	H.collect()
	eq(next(weak), nil)
end)

-- Differential fuzz against upstream 2.0.3 (test/upstream.luau), with operations from
-- inside handlers: nested fires, yields, errors, Wait, DisconnectAll and deferred fires.
do
	local function run(Impl: Interface, seed: number)
		H.reset()
		local S = H.scheduler
		local x = seed * 7919 + 13
		local function rand(n: number): number
			x = (x * 1103515245 + 12345) % 2147483648
			return (x // 65536) % n + 1
		end
		local log, conns: { Handle }, yielded: { thread } = {}, {}, {}
		local id, depth = 0, 0
		local function add(...)
			table.insert(log, table.concat({ ... }, ":"))
		end
		local signals = { Impl.new(), Impl.new(), Impl.new() }
		local op
		local function handler()
			id += 1
			local me = id
			return function(...)
				add("call", me, select("#", ...), tostring((...)))
				depth += 1
				if depth < 6 and #log < 2000 then
					for _ = 1, rand(3) - 1 do
						op()
					end
				end
				depth -= 1
				local r = rand(12)
				if r == 1 then
					error("E" .. me, 0)
				elseif r <= 3 then
					table.insert(yielded, coroutine.running())
					add("resumed", me, tostring((coroutine.yield())), tostring((...)))
				end
			end
		end
		function op()
			local s, r = signals[rand(3)], rand(40)
			if r <= 10 then
				table.insert(conns, s:Connect(handler()))
			elseif r <= 13 then
				table.insert(conns, s:Once(handler()))
			elseif r <= 20 then
				if #conns > 0 then
					conns[rand(#conns)]:Disconnect()
				end
			elseif r <= 28 then
				s:Fire(rand(100), nil)
			elseif r <= 30 then
				s:FireDeferred(rand(100))
			elseif r == 31 then
				s:DisconnectAll()
				add("all", #S.warnings)
			elseif r <= 34 then
				id += 1
				local me = id
				task.spawn(function()
					add("waited", me, tostring((s:Wait())))
				end)
			elseif r <= 38 then
				if #yielded > 0 then
					local thread = table.remove(yielded, rand(#yielded)) :: thread
					if coroutine.status(thread) == "suspended" then
						task.spawn(thread, rand(100))
					end
				end
			else
				H.flush()
			end
			add("n", #s:GetConnections())
		end
		for _ = 1, 300 do
			op()
			if #log > 3000 then
				break
			end
		end
		H.flush()
		for _, conn in conns do
			add(tostring(conn.Connected))
		end
		for _, err in H.takeErrors() do
			add(string.split(err, "\n")[1]) -- message only: traceback line numbers may differ
		end
		return table.concat(log, "\n")
	end
	local upstream = fresh(upstreamSource)
	for block = 0, 9 do
		test(`differential/{block * 50 + 1}-{block * 50 + 50}`, function()
			for seed = block * 50 + 1, block * 50 + 50 do
				if run(Signal, seed) ~= run(upstream, seed) then
					error(`seed {seed} differs from upstream 2.0.3`)
				end
			end
		end)
	end
end

H.finish("test/tests.json")
