--!strict
--!optimize 2
-- Setup cost of a network module: the raw engine calls vs TypedRemote's direct creators
-- (`event(name, parent)`) vs its bound ones (`parent(folder)` once, then `RE(name)`), on the server
-- (creates) and on a ready client (every remote already there, so WaitForChild never yields).
-- From modules/typed-remote: `lune run test/bench [case filter]`. Remotes are the harness's fakes,
-- so only the gap between variants means anything, not the absolute times. Firing and invoking are
-- not measured: every variant hands back the same engine instance.

local H = require("./harness")

-- Compiled by H.require like init.luau, so the raw side gets the same compile options.
local DRIVERS = [[
--!strict
--!optimize 2
local TR = require("./TypedRemote")
local M = {}
local function rawCreate(class, names, parent, out)
	for _, name in names do
		local remote = Instance.new(class)
		remote.Name = name
		remote.Parent = parent
		out[name] = remote
	end
end
function M.rawServer(parent, rf, re, ure)
	local out = {}
	rawCreate("RemoteFunction", rf, parent, out)
	rawCreate("RemoteEvent", re, parent, out)
	rawCreate("UnreliableRemoteEvent", ure, parent, out)
	return out
end
function M.rawClient(parent, rf, re, ure)
	local out = {}
	for _, name in rf do
		local remote = parent:WaitForChild(name)
		assert(remote:IsA("RemoteFunction"), "expected remote function")
		out[name] = remote
	end
	for _, name in re do
		local remote = parent:WaitForChild(name)
		assert(remote:IsA("RemoteEvent"), "expected remote event")
		out[name] = remote
	end
	for _, name in ure do
		local remote = parent:WaitForChild(name)
		assert(remote:IsA("UnreliableRemoteEvent"), "expected unreliable remote event")
		out[name] = remote
	end
	return out
end
function M.direct(parent, rf, re, ure)
	local out = {}
	for _, name in rf do
		out[name] = TR.func(name, parent)
	end
	for _, name in re do
		out[name] = TR.event(name, parent)
	end
	for _, name in ure do
		out[name] = TR.unreliableEvent(name, parent)
	end
	return out
end
function M.bound(parent, rf, re, ure)
	local RF, RE, URE = TR.parent(parent)
	local out = {}
	for _, name in rf do
		out[name] = RF(name)
	end
	for _, name in re do
		out[name] = RE(name)
	end
	for _, name in ure do
		out[name] = URE(name)
	end
	return out
end
return M
]]

local source = H.load("init.luau")
local function realm(name: string, server: boolean)
	local folder = H.instance("Folder", name, H.services.ReplicatedStorage)
	H.build(source, "TypedRemote", folder)
	H.env.server, H.env.client = server, not server -- init.luau reads IsServer once, at require
	return H.require(H.module("Drivers", folder, DRIVERS))
end
local S, C = realm("Server", true), realm("Client", false)
local RAW, DIRECT, BOUND = { S.rawServer, C.rawClient }, { S.direct, C.direct }, { S.bound, C.bound }

-- Every variant does the same work: makes the right classes in the parent, finds the same remotes.
for _, variant in { RAW, DIRECT, BOUND } do
	local parent = H.instance("Folder", "Check")
	local made = variant[1](parent, { "F" }, { "E" }, { "U" })
	assert(made.F.ClassName == "RemoteFunction" and made.E.ClassName == "RemoteEvent", "wrong function or event")
	assert(made.U.ClassName == "UnreliableRemoteEvent", "wrong unreliable event")
	assert(#parent:GetChildren() == 3, "expected three remotes")
	local found = variant[2](parent, { "F" }, { "E" }, { "U" })
	assert(found.F == made.F and found.E == made.E and found.U == made.U, "client lookup mismatch")
end

local REMOTES = 3000 -- per timed run, whatever the module size
local function names(prefix: string, n: number): { string }
	local list = table.create(n) :: { string }
	for i = 1, n do
		list[i] = prefix .. i
	end
	return list
end
local function case(side: number, each: number): H.BenchCase
	local rf, re, ure = names("Func", each), names("Event", each), names("Unreliable", each)
	local modules = REMOTES // (3 * each)
	return {
		`{if side == 1 then "server" else "client"}: {modules} modules x {3 * each} remotes`,
		function()
			local folders = table.create(modules)
			for i = 1, modules do
				-- detached so each run's remotes are collectable; an ancestor chain costs every variant the same
				folders[i] = H.instance("Folder", "Remotes")
				if side == 2 then
					S.rawServer(folders[i], rf, re, ure)
				end
			end
			return folders
		end,
		function(variant: { (H.MockInstance, { string }, { string }, { string }) -> () }, folders: { H.MockInstance })
			local setup = variant[side]
			for _, folder in folders do
				setup(folder, rf, re, ure)
			end
		end,
	}
end
local cases = { case(1, 1), case(1, 10), case(2, 1), case(2, 10) }

print("base = raw engine calls, now = direct creators")
H.bench(RAW, DIRECT, cases, 31)
print("base = direct creators, now = bound creators")
H.bench(DIRECT, BOUND, cases, 31)
