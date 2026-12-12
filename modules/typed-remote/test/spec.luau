--!nocheck
-- TypedRemote spec. Run from modules/typed-remote: `lune run test/spec` (optional arg: id filter). There is no
-- upstream suite. A server copy and a client copy share fake remotes. Results: test/tests.json.

local H = require("./harness")
local test, eq, throws = H.test, H.eq, H.throws
local task = H.task

H.localPlayer = H.player("Me")
local loaded = H.load("init.luau")
local node = H.build({ source = loaded.source, children = {} }, "TypedRemote", H.services.ReplicatedStorage)
local twin = H.build({ source = loaded.source, children = {} }, "TypedRemoteClient", H.services.ReplicatedStorage)
H.env.server, H.env.client = true, false
local server = H.require(node)
H.env.server, H.env.client = false, true
local client = H.require(twin)

local n = 0
local function folder()
	n += 1
	return H.instance("Folder", `Remotes{n}`, H.services.ReplicatedStorage)
end

test("surface", function()
	for _, name in { "parent", "func", "event", "unreliableEvent" } do
		eq(type(server[name]), "function", name)
	end
	eq(table.isfrozen(server), true)
end)

test("parent/creates-the-three-kinds", function()
	local parent = folder()
	local RF, RE, URE = server.parent(parent)
	for class, create in { RemoteFunction = RF, RemoteEvent = RE, UnreliableRemoteEvent = URE } do
		local remote = create(class .. "1")
		eq(remote.ClassName, class)
		eq(remote.Name, class .. "1")
		eq(remote.Parent, parent)
	end
	local cRF, cRE, cURE = client.parent(parent)
	eq(cRF("RemoteFunction1"), parent.RemoteFunction1)
	eq(cRE("RemoteEvent1"), parent.RemoteEvent1)
	eq(cURE("UnreliableRemoteEvent1"), parent.UnreliableRemoteEvent1)
end)

test("default-parent-is-the-module", function()
	eq(server.event("E").Parent, node)
	eq(server.func("F").Parent, node)
	eq(server.unreliableEvent("U").Parent, node)
	local RF = server.parent()
	eq(RF("G").Parent, node)
end)

test("client/waits-and-checks-the-class", function()
	local parent = folder()
	local found
	task.spawn(function()
		found = client.event("Late", parent)
	end)
	eq(found, nil)
	local remote = server.event("Late", parent)
	task.wait(0.1)
	eq(found, remote)
	throws(function()
		client.func("Late", parent)
	end, "expected remote function")
	throws(function()
		client.unreliableEvent("Late", parent)
	end, "expected unreliable remote event")
	server.func("Function", parent)
	throws(function()
		client.event("Function", parent)
	end, "expected remote event")
end)

test("events-and-functions-work", function()
	local parent = folder()
	local event, func = server.event("Event", parent), server.func("Func", parent)
	local seen
	event.OnServerEvent:Connect(function(player, a, b)
		seen = { player, a, b }
	end)
	client.event("Event", parent):FireServer(1, "x")
	H.deepEq({ seen[1] == H.localPlayer, seen[2], seen[3] }, { true, 1, "x" })
	func.OnServerInvoke = function(_, a)
		return a * 2
	end
	eq(client.func("Func", parent):InvokeServer(21), 42)
end)

test("bound/duplicate-names-and-replacement", function()
	local parent = folder()
	local creators, lookups = { server.parent(parent) }, { client.parent(parent) }
	eq(#creators, 3)
	for i, create in creators do
		local name = `Same{i}`
		local first = create(name)
		eq(lookups[i](name), first)
		local second = create(name)
		eq(second ~= first, true, "second call makes a new remote")
		eq(first.Parent, parent)
		eq(second.Parent, parent)
		-- which duplicate a client finds is not promised, so look again only once one is left
		first:Destroy()
		eq(lookups[i](name), second)
	end
end)

H.finish("test/tests.json")
