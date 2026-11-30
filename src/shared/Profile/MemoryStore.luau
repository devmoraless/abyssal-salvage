--!strict
-- In-memory stand-in for a DataStore, behind the same interface the code uses (only UpdateAsync). It is the Fake of the
-- Lune tests and the fallback of DataService in Studio when API access is off (nothing is persisted then).
-- Like the real thing, it copies values in and out (no aliasing) and can fail on demand:
--   store.failures = 2  -- the next 2 UpdateAsync calls throw
--   store.calls         -- how many UpdateAsync calls were made
--   store.onCall = fn   -- optional: fn(key) runs when a call arrives, after it is counted and before anything is read.
--                          A test yields in it to hold a request "in flight", or changes the record under it.
local MemoryStore = {}
MemoryStore.__index = MemoryStore

export type Store = typeof(setmetatable(
	{} :: { data: { [string]: any }, calls: number, failures: number, onCall: ((key: string) -> ())? },
	MemoryStore
))

local function copy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local out = {}
	for k, v in value do
		out[k] = copy(v)
	end
	return out
end

function MemoryStore.new(): Store
	return setmetatable({ data = {}, calls = 0, failures = 0, onCall = nil :: ((key: string) -> ())? }, MemoryStore)
end

-- Same contract as DataStore:UpdateAsync: transform(old) returns the new value, or nil to cancel the write.
function MemoryStore.UpdateAsync(self: Store, key: string, transform: (old: any) -> any): any
	self.calls += 1
	local onCall = self.onCall
	if onCall ~= nil then
		onCall(key)
	end
	if self.failures > 0 then
		self.failures -= 1
		error("DataStore request failed (simulated)")
	end
	local old = copy(self.data[key])
	local new = transform(old)
	if new == nil then
		return old
	end
	self.data[key] = copy(new)
	return copy(new)
end

return MemoryStore
