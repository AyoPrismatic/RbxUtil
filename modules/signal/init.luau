--!strict
--!optimize 2

-- -----------------------------------------------------------------------------
--               Batched Yield-Safe Signal Implementation                     --
-- This is a Signal class which has effectively identical behavior to a       --
-- normal RBXScriptSignal, with the only difference being a couple extra      --
-- stack frames at the bottom of the stack trace when an error is thrown.     --
-- This implementation caches runner coroutines, so the ability to yield in   --
-- the signal handlers comes at minimal extra cost over a naive signal        --
-- implementation that either always or never spawns a thread.                --
--                                                                            --
-- License:                                                                   --
--   Licensed under the MIT license.                                          --
--                                                                            --
-- Authors:                                                                   --
--   stravant - July 31st, 2021 - Created the file.                           --
--   sleitnick - August 3rd, 2021 - Modified for Knit.                        --
-- -----------------------------------------------------------------------------

-- Signal types
export type Connection = {
	Disconnect: (self: Connection) -> (),
	Destroy: (self: Connection) -> (),
	Connected: boolean,
}

export type Signal<T...> = {
	Fire: (self: Signal<T...>, T...) -> (),
	FireDeferred: (self: Signal<T...>, T...) -> (),
	Connect: (self: Signal<T...>, fn: (T...) -> ()) -> Connection,
	Once: (self: Signal<T...>, fn: (T...) -> ()) -> Connection,
	DisconnectAll: (self: Signal<T...>) -> (),
	GetConnections: (self: Signal<T...>) -> { Connection },
	Destroy: (self: Signal<T...>) -> (),
	Wait: (self: Signal<T...>) -> T...,
}

-- The signal anchors the same list as its connections. False keeps empty fields
-- present so the strict metatables never see a lookup for a missing member.
type Handler = (...any) -> ()
type Link = { _next: Node | false }
type Node = Connection & {
	_next: Node | false,
	_prev: Link | false,
	_fn: Handler | false,
}
type Waiters = { [thread]: boolean? }
type SignalState = Signal<...any> & Link & {
	_yieldedThreads: Waiters?,
	_proxyHandler: RBXScriptConnection?,
}

-- A runner is a reusable thread that calls handlers. `resumeAt` is the connection
-- Fire must continue from if the handler being called yields or errors.
type Runner = { thread: thread, resumeAt: Node | false }

-- The currently idle runner.
local freeRunner: Runner? = nil

-- Idle runners beyond the one above (nested fires and yielding handlers need several).
local spareRunners: { Runner } = {}

-- Calls the handlers from `item` on, all on this runner's thread. A handler that yields
-- or errors leaves `resumeAt` set, and Fire carries on from there with another runner;
-- when the yielded handler finishes later, this runner must not walk on.
local function callHandlers(runner: Runner, item: Node, ...: any)
	while true do
		local next = item._next
		if item.Connected then
			if next then
				runner.resumeAt = next;
				(item._fn :: Handler)(...)
				if not runner.resumeAt then
					break
				end
				runner.resumeAt = false
			else
				(item._fn :: Handler)(...)
			end
		end
		if not next then
			break
		end
		item = next
	end
	if not freeRunner then
		freeRunner = runner
	elseif #spareRunners < 16 then
		table.insert(spareRunners, runner)
	end
end

-- Only the runner itself is passed in here: other varargs would stay on the stack and
-- keep the first handler and its arguments alive for as long as the runner.
local function runnerLoop(runner: Runner)
	while true do
		callHandlers(runner, coroutine.yield())
	end
end

--[=[
	@within Signal
	@interface SignalConnection
	.Connected boolean
	.Disconnect (SignalConnection) -> ()

	Represents a connection to a signal.
	```lua
	local connection = signal:Connect(function() end)
	print(connection.Connected) --> true
	connection:Disconnect()
	print(connection.Connected) --> false
	```
]=]

-- Connection class
local Connection = {}
Connection.__index = Connection

@native
function Connection.Disconnect(self: Node)
	if not self.Connected then
		return
	end
	self.Connected = false

	-- Unhook the node, but DON'T clear `_next`. That way any fire calls that are
	-- currently sitting on this node will be able to iterate forwards off of
	-- it, but any subsequent fire calls will not hit it, and it will be GCed
	-- when no more fire calls are sitting on it. The handler is let go of, since
	-- nothing reads `_fn` without checking `Connected` first.
	-- `_prev` is the newer connection, or the signal itself for the head.
	local prev, next = self._prev :: Link, self._next
	prev._next = next
	if next then
		next._prev = prev
	end
	self._prev = false
	self._fn = false
end

Connection.Destroy = Connection.Disconnect

-- Make Connection strict
setmetatable(Connection, {
	__index = function(_tb, key)
		error(("Attempt to get Connection::%s (not a valid member)"):format(tostring(key)), 2)
	end,
	__newindex = function(_tb, key, _value)
		error(("Attempt to set Connection::%s (not a valid member)"):format(tostring(key)), 2)
	end,
})

--[=[
	@within Signal
	@type ConnectionFn (...any) -> ()

	A function connected to a signal.
]=]

--[=[
	@class Signal

	A Signal is a data structure that allows events to be dispatched
	and observed.

	This implementation is a direct copy of the de facto standard, [GoodSignal](https://devforum.roblox.com/t/lua-signal-class-comparison-optimal-goodsignal-class/1387063),
	with some added methods and typings.

	For example:
	```lua
	local signal = Signal.new()

	-- Subscribe to a signal:
	signal:Connect(function(msg)
		print("Got message:", msg)
	end)

	-- Dispatch an event:
	signal:Fire("Hello world!")
	```
]=]
local Signal = {}
Signal.__index = Signal

--[=[
	Constructs a new Signal

	@return Signal
]=]
@native
function Signal.new<T...>(): Signal<T...>
	-- `_next` is the head of the handler list, so the signal can act as the node
	-- before the first connection.
	local self = setmetatable({
		_next = false,
	}, Signal)

	return self :: Signal<T...>
end

--[=[
	Constructs a new Signal that wraps around an RBXScriptSignal.

	@param rbxScriptSignal RBXScriptSignal -- Existing RBXScriptSignal to wrap
	@return Signal

	For example:
	```lua
	local signal = Signal.Wrap(workspace.ChildAdded)
	signal:Connect(function(part) print(part.Name .. " added") end)
	Instance.new("Part").Parent = workspace
	```
]=]
function Signal.Wrap<T...>(rbxScriptSignal: RBXScriptSignal): Signal<T...>
	assert(
		typeof(rbxScriptSignal) == "RBXScriptSignal",
		"Argument #1 to Signal.Wrap must be a RBXScriptSignal; got " .. typeof(rbxScriptSignal)
	)

	local signal = Signal.new() :: Signal<T...> & { _proxyHandler: RBXScriptConnection? }
	signal._proxyHandler = rbxScriptSignal:Connect(function(...)
		signal:Fire(...)
	end)

	return signal
end

--[=[
	Checks if the given object is a Signal.

	@param obj any -- Object to check
	@return boolean -- `true` if the object is a Signal.
]=]
function Signal.Is(obj: any): boolean
	return type(obj) == "table" and getmetatable(obj) == Signal
end

--[=[
	@param fn ConnectionFn
	@return SignalConnection

	Connects a function to the signal, which will be called anytime the signal is fired.
	```lua
	signal:Connect(function(msg, num)
		print(msg, num)
	end)

	signal:Fire("Hello", 25)
	```
]=]
@native
function Signal.Connect(self: SignalState, fn: Handler): Connection
	local head = self._next
	local connection = setmetatable({
		Connected = true,
		_fn = fn,
		_next = head,
		_prev = self,
	}, Connection) :: Node

	if head then
		head._prev = connection
	end
	self._next = connection

	return connection
end

--[=[
	@deprecated v1.3.0 -- Use `Signal:Once` instead.
	@param fn ConnectionFn
	@return SignalConnection
]=]
function Signal.ConnectOnce(self: SignalState, fn: Handler): Connection
	return self:Once(fn)
end

--[=[
	@param fn ConnectionFn
	@return SignalConnection

	Connects a function to the signal, which will be called the next time the signal fires. Once
	the connection is triggered, it will disconnect itself.
	```lua
	signal:Once(function(msg, num)
		print(msg, num)
	end)

	signal:Fire("Hello", 25)
	signal:Fire("This message will not go through", 10)
	```
]=]
function Signal.Once(self: SignalState, fn: Handler): Connection
	local connection: Connection

	-- Fire and FireDeferred check `Connected` right before the call, so this runs once.
	connection = self:Connect(function(...)
		connection:Disconnect()
		fn(...)
	end)

	return connection
end

@native
function Signal.GetConnections(self: SignalState): { Connection }
	local head = self._next
	if not head then
		return {}
	end
	local second = head._next
	if not second then
		return { head }
	end

	local items: { Connection } = { head, second }
	local item = second._next
	while item do
		table.insert(items, item)
		item = item._next
	end
	return items
end

-- Disconnect all handlers. Since we use a linked list it suffices to clear the
-- reference to the head handler.
--[=[
	Disconnects all connections from the signal.
	```lua
	signal:DisconnectAll()
	```
]=]
@native
function Signal.DisconnectAll(self: SignalState)
	local item = self._next
	while item do
		item.Connected = false
		item._prev = false
		item._fn = false
		item = item._next
	end
	self._next = false

	local yieldedThreads = rawget(self :: { [string]: Waiters }, "_yieldedThreads")
	if yieldedThreads then
		-- Dropped, not cleared: a cleared table keeps its peak size and is walked every time.
		self._yieldedThreads = nil
		for thread in yieldedThreads do
			if coroutine.status(thread) == "suspended" then
				warn(debug.traceback(thread, "signal disconnected; yielded thread cancelled", 2))
				task.cancel(thread)
			end
		end
	end
end

-- Signal:Fire(...) implemented by running the handler functions on the
-- coRunnerThread, and any time the resulting thread yielded without returning
-- to us, that means that it yielded to the Roblox scheduler and has been taken
-- over by Roblox scheduling, meaning we have to make a new coroutine runner.
--[=[
	@param ... any

	Fire the signal, which will call all of the connected functions with the given arguments.
	```lua
	signal:Fire("Hello")

	-- Any number of arguments can be fired:
	signal:Fire("Hello", 32, {Test = "Test"}, true)
	```
]=]
function Signal.Fire(self: SignalState, ...: any)
	local item = self._next
	while item do
		local runner: Runner? = freeRunner or table.remove(spareRunners)
		freeRunner = nil
		-- The idle runner may have been cancelled by a handler that kept
		-- `coroutine.running()`, so check that it can still be resumed.
		if not runner or coroutine.status(runner.thread) ~= "suspended" then
			runner = { thread = coroutine.create(runnerLoop), resumeAt = false }
			coroutine.resume(runner.thread, runner)
		end
		-- Luau retains the optional type after the combined missing-or-cancelled check.
		runner = runner :: Runner
		task.spawn(runner.thread, item, ...)
		item = runner.resumeAt
		runner.resumeAt = false
	end
end

--[=[
	@param ... any

	Same as `Fire`, but uses `task.defer` internally & doesn't take advantage of thread reuse.
	```lua
	signal:FireDeferred("Hello")
	```
]=]
function Signal.FireDeferred(self: SignalState, ...: any)
	local item = self._next
	while item do
		local conn = item
		task.defer(function(...)
			if conn.Connected then
				(conn._fn :: Handler)(...)
			end
		end, ...)
		item = item._next
	end
end

-- Runs when a waiting thread continues. If something other than the signal resumed it
-- (a timeout, for example), the leftover registration would later resume or cancel
-- whatever the thread is doing by then.
local function finishWait(connection: Connection, yieldedThreads: Waiters, thread: thread, ...: any)
	connection:Disconnect()
	yieldedThreads[thread] = nil
	return ...
end

--[=[
	@return ... any
	@yields

	Yields the current thread until the signal is fired, and returns the arguments fired from the signal.
	Yielding the current thread is not always desirable. If the desire is to only capture the next event
	fired, using `Once` might be a better solution.
	```lua
	task.spawn(function()
		local msg, num = signal:Wait()
		print(msg, num) --> "Hello", 32
	end)
	signal:Fire("Hello", 32)
	```
]=]
function Signal.Wait(self: SignalState)
	local registered = rawget(self :: { [string]: Waiters }, "_yieldedThreads")
	local yieldedThreads: Waiters = registered or {}
	if not registered then
		self._yieldedThreads = yieldedThreads
	end

	-- Raises Luau's own "attempt to yield" error before anything is registered.
	if not coroutine.isyieldable() then
		coroutine.yield()
	end

	local thread = coroutine.running()
	yieldedThreads[thread] = true

	local connection: Connection
	connection = self:Connect(function(...)
		connection:Disconnect()
		yieldedThreads[thread] = nil

		if coroutine.status(thread) == "suspended" then
			task.spawn(thread, ...)
		end
	end)

	return finishWait(connection, yieldedThreads, thread, coroutine.yield())
end

--[=[
	Cleans up the signal.

	Technically, this is only necessary if the signal is created using
	`Signal.Wrap`. Connections should be properly GC'd once the signal
	is no longer referenced anywhere. However, it is still good practice
	to include ways to strictly clean up resources. Calling `Destroy`
	on a signal will also disconnect all connections immediately.
	```lua
	signal:Destroy()
	```
]=]
function Signal.Destroy(self: SignalState)
	self:DisconnectAll()

	local proxyHandler = rawget(self :: { [string]: RBXScriptConnection }, "_proxyHandler")
	if proxyHandler then
		proxyHandler:Disconnect()
		self._proxyHandler = nil
	end
end

-- Make signal strict
setmetatable(Signal, {
	__index = function(_tb, key)
		error(("Attempt to get Signal::%s (not a valid member)"):format(tostring(key)), 2)
	end,
	__newindex = function(_tb, key, _value)
		error(("Attempt to set Signal::%s (not a valid member)"):format(tostring(key)), 2)
	end,
})

return table.freeze({
	new = Signal.new,
	Wrap = Signal.Wrap,
	Is = Signal.Is,
})
