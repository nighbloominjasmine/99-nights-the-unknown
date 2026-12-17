--!strict
-- Minimal same-context signal used for communication between services.

export type Connection = { Disconnect: (self: Connection) -> () }

local Signal = {}
Signal.__index = Signal

export type Signal<T...> = {
	Connect: (self: Signal<T...>, fn: (T...) -> ()) -> Connection,
	Fire: (self: Signal<T...>, T...) -> (),
}

function Signal.new<T...>(): Signal<T...>
	local handlers: { (T...) -> () } = {}
	local self = {}

	function self.Connect(_, fn: (T...) -> ()): Connection
		table.insert(handlers, fn)
		local connection = {}
		function connection.Disconnect()
			local i = table.find(handlers, fn)
			if i then
				table.remove(handlers, i)
			end
		end
		return connection :: any
	end

	function self.Fire(_, ...: T...)
		for _, fn in table.clone(handlers) do
			task.spawn(fn, ...)
		end
	end

	return self :: any
end

return Signal
