--!strict
--!optimize 2
-- REngine loopback harness for place.project.json. Each side loads its own module.
-- Expect "TypedRemote server verified" and "TypedRemote client verified".
local function remotes()
	local module = game:GetService("ReplicatedStorage").TypedRemote
	local TypedRemote = require(module)
	local RF, RE, URE = TypedRemote.parent()
	local double: TypedRemote.Function<(number), (number, string)> = RF("Double")
	local echo: TypedRemote.Event<string, number> = RE("Echo")
	local aim: TypedRemote.UnreliableEvent<number> = URE("Aim")
	assert(double.Parent == module and echo.Parent == module and aim.Parent == module, "wrong default parent")
	assert(aim:IsA("UnreliableRemoteEvent"), "wrong unreliable event class")
	return double, echo
end

return {
	Server = function()
		local double, echo = remotes()
		double.OnServerInvoke = function(player, n)
			assert(player:IsA("Player") and n == 21, "unexpected caller or argument")
			return n * 2, "ok"
		end
		echo.OnServerEvent:Connect(function(player, label, n)
			assert(player:IsA("Player") and label == "ping" and n == 42, "unexpected event")
			echo:FireClient(player, "pong", n)
			print("TypedRemote server verified")
		end)
	end,
	Client = function()
		local double, echo = remotes()
		echo.OnClientEvent:Connect(function(label, n)
			assert(label == "pong" and n == 42, "unexpected client payload")
			print("TypedRemote client verified")
		end)
		local result, status = double:InvokeServer(21)
		assert(result == 42 and status == "ok", "wrong function returns")
		echo:FireServer("ping", result)
	end,
}
