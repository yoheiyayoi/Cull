--!optimize 2
--!strict
local RunService = game:GetService("RunService")

-- Cull
-- yoheiyayoi
-- December 29, 2026 (v1.4)

--[=[
	@class Cull
	Tracks objects (instances, connections, functions, threads, tables)
	and cleans them all up at once.

	```lua
	local cull = Cull.new()

	cull:Add(Instance.new("Part")) -- destroyed on clean
	cull:Add(workspace.ChildAdded:Connect(print)) -- disconnected on clean
	cull:Connect(workspace.ChildAdded, print) -- disconnected on clean (short version of above)
	cull:Add(function() print("bye") end) -- called on clean
	cull:Add(task.spawn(longLoop)) -- cancelled on cleans

	cull:Clean() -- cleans everything, Cull can be reused after
	cull:Destroy() -- cleans everything, Cull can NOT be reused
	
	For optimal performance: 
    - Only use keys whenever necessary
    - Don't specify a cleanup method if already supported (function, thread, instance, RBXScriptConnection, object/signal [:destroy :Destroy :disconnect :Disconnect])
	
	```
]=]

local FN_MARKER = newproxy()
local THREAD_MARKER = newproxy()
local INSTANCE_MARKER = newproxy()
local CONNECTION_MARKER = newproxy()

local freeThread: thread? = nil

local Cull = {}
Cull.ClassName = "Cull"
Cull.__index = Cull

--: Types
type CullObject = {
	_n: number,
	_i: number,
	_dead: number,
	_objects: { [any]: any },
	_keys: { [any]: number },
	_cleaning: boolean,
	_linkConn: RBXScriptConnection?,
	_requestDestroy: boolean?,
}

export type Cull = typeof(setmetatable({} :: CullObject, Cull))

--[=[
	@return Cull
	Constructs a new Cull.
]=]
function Cull.new(): Cull
	local self = setmetatable({}, Cull)
	self._n = 0
	self._dead = 0
	self._objects = {}
	self._keys = {}
	self._cleaning = false
	self._requestDestroy = false

	return (self :: any)
end

-- Functions

--// helper

local function onError(err: any)
	warn(`Cull Cleanup failed: {debug.traceback(tostring(err), 2)}`)
end

local function getObjectCleanupMethod(object: any): (any?, string?)
	local objType = typeof(object)

	if objType == "Instance" then
		return INSTANCE_MARKER
	elseif objType == "RBXScriptConnection" then
		return CONNECTION_MARKER
	elseif objType == "function" then
		return FN_MARKER
	elseif objType == "thread" then
		return THREAD_MARKER
	elseif objType == "table" then
		if type(object.Disconnect) == "function" then
			return "Disconnect"
		elseif type(object.Destroy) == "function" then
			return "Destroy"
		elseif type(object.destroy) == "function" then
			return "destroy"
		end
		
		return nil, `Unable to cleanup {object}: missing cleanup method`
	end

	return nil, `Failed to get cleanup function for object {objType}: {tostring(object)}`
end

local function call(fn: () -> ())
	local thread = freeThread
	freeThread = nil -- this worker is busy
	fn()
	freeThread = thread -- done, ready for the next job
end

local function worker()
	while true do
		call(coroutine.yield()) -- sleep until given a function
	end
end

local function runFunction(fn: () -> ())
	if not freeThread then
		freeThread = coroutine.create(worker)
		coroutine.resume(freeThread :: any)
	end
	task.spawn(freeThread :: thread, fn)
end

local function cleanObject(object: any, method: any)
	if method == INSTANCE_MARKER then
		object:Destroy()
	elseif method == CONNECTION_MARKER then
		object:Disconnect()
	elseif method == FN_MARKER then
		runFunction(object)
	elseif method == THREAD_MARKER then
		local status = coroutine.status(object)
		if coroutine.running() == object or status == "dead" then
			return
		end

		if status == "suspended" then
			local ok = pcall(task.cancel, object)
			if not ok then
				task.defer(task.cancel, object)
			end
		else
			task.defer(task.cancel, object)
		end

	elseif method then
		if const cleanFn = object[method] then
			(cleanFn :: any)(object)
		end
	end
end

--// main

-- slides live entries to the front, keeping their order
local function compact(self: Cull)
	local objects, keys, n = self._objects, self._keys, self._n

	local keyAt = {} -- index -> key
	for key, index in keys do
		keyAt[index] = key
	end

	local j = 1
	for i = 1, n, 2 do
		local method = objects[i + 1]
		if method then
			objects[j], objects[j + 1] = objects[i], method
			local key = keyAt[i]
			if key then
				keys[key] = j
			end
			j += 2
		end
	end

	for i = j, n do
		objects[i] = nil
	end

	self._n = j - 1
	self._dead = 0
end

local function detach(self: Cull, key: any, index: number)
	const objects = self._objects
	self._keys[key] = nil

	objects[index] = nil
	objects[index + 1] = false -- tombstone

	local n = self._n
	local dead = self._dead + 1

	-- trim trailing tombstones
	while n > 0 and objects[n] == false do
		objects[n] = nil
		objects[n - 1] = nil
		n -= 2
		dead -= 1
	end

	self._n = n
	self._dead = dead

	-- compact once over half the entries are dead (n / 2 = entry count)
	if dead > 32 and dead > n / 4 then
		compact(self)
	end
end

--[=[
	@param object any -- Object to track
	@param cleanupMethod string? -- Optional cleanup method name override
	@param key any? -- Optional key to find the object later
	@return object: any
	Adds an object to the Cull and returns it.
	If the object can't be added, a warning is logged and the object is
	returned without being tracked.

	| Type | Cleanup |
	| ---- | ------- |
	| `Instance` | `object:Destroy()` |
	| `RBXScriptConnection` | `object:Disconnect()` |
	| `function` | `object()` (run in its own thread) |
	| `thread` | `task.cancel(object)` |
	| `table` | `:Disconnect()`, `:Destroy()` or `:destroy()` |
	| any `cleanupMethod` | `object:<cleanupMethod>()` |

	If `key` is already in use, it will not be added and a warning is logged.

	```lua
	local part = cull:Add(Instance.new("Part"))
	cull:Add(someTable, "DoSomething")      -- calls someTable:DoSomething()
	cull:Add(Instance.new("Sound"), nil, "Music") -- store under a key
	```
]=]
function Cull.Add<T>(self: Cull, object: T, cleanupMethod: string?, key: string?): T
    if self._cleaning then
        warn("Cannot call Cull:Add() while cleaning", debug.traceback("", 2))
        return object
    end

    if object == nil then
        warn("Cull:Add() failed because object is nil", debug.traceback("", 2))
        return object :: T
    end

    if key ~= nil then
        if typeof(key) ~= "string" then
            warn(`Cull:Add() failed because key {tostring(key)} is not a string`, debug.traceback("", 2))
            return object :: T
        elseif key == "" then
            warn("Cull:Add() failed because key is an empty string", debug.traceback("", 2))
            return object :: T
        elseif self._keys[key] then
            warn(`Cull:Add() failed because key {key} is already in use`, debug.traceback("", 2))
            return object :: T
        end
    end

    local method, reason
    if cleanupMethod then
        method = cleanupMethod
    else
        method, reason = getObjectCleanupMethod(object)
        if not method then
            warn(reason, debug.traceback("", 2))
            return object :: T
        end
    end

    const objects, n = self._objects, self._n
    objects[n + 1] = object
    objects[n + 2] = method
    self._n = n + 2

    if key ~= nil then
        self._keys[key] = n + 1
    end

    return object :: T
end

--[=[
	@param ... any -- Objects to track
	Adds multiple objects to the Cull.

	Each object is passed to `Cull:Add()` individually, so the same
	cleanup detection and validation rules apply.

	Objects that cannot be added will generate a warning and will be skipped.
	Returns nothing.

	```lua
	cull:AddBulk(
		Instance.new("Part"),
		Instance.new("Sound"),
		someConnection,
		function()
			print("Cleaned up")
		end
	)
	```
]=]
function Cull.AddBulk<T...>(self: Cull, ...: T...)
	const n = select("#", ...)

	for i = 1, n do
		const object = select(i, ...)
		self:Add(object)
	end
end

--[=[
	@param object any -- Object to track
	@param cleanupMethod string? -- Optional cleanup method name override
	@param key string -- Key used to identify the object
	@return object: any

	Adds an object to the Cull or replaces an existing object under the given key.

	If the key already exists, the previous object is cleaned up before the new
	object is registered.

	```lua
	cull:Set(Instance.new("Sound"), nil, "Music")
	cull:Set(someTable, "Destroy", "Controller")
	```
]=]
function Cull.Set<T>(self: Cull, object: T, cleanupMethod: string?, key: string): T
	if self._cleaning then
		warn("Cannot call Cull:Set() while cleaning", debug.traceback("", 2))
		return object
	end

	if object == nil or typeof(key) ~= "string" or key == "" then
		warn("Cull:Set() needs an object and a non-empty string key", debug.traceback("", 2))
		return object
	end

	const index = self._keys[key]
	if not index then
		return self:Add(object, cleanupMethod, key)
	end

	local method: any, reason = cleanupMethod, nil
	if not method then
		method, reason = getObjectCleanupMethod(object)
		if not method then
			warn(reason, debug.traceback("", 2))
			return (object :: any)
		end
	end

	const objects = self._objects
	const oldObject: any, oldMethod = objects[index], objects[index + 1]
	objects[index], objects[index + 1] = object, method

	if oldObject ~= object :: any then
		local ok, err = pcall(cleanObject, oldObject, oldMethod)
		if not ok then
			onError(err)
		end
	end

	return object :: any
end

--[=[
	@param key any
	@return any?
	Returns the object stored under `key`, or `nil`.

	```lua
	cull:Add(sound, nil, "Music")
	cull:Get("Music"):Play()
	```
]=]
function Cull.Get(self: Cull, key: any): any?
	const index = self._keys[key]
	return index and self._objects[index]
end

--[=[
	Clones the instance and adds the clone. Shorthand for
	`cull:Add(instance:Clone())`.
]=]
function Cull.Clone<T>(self: Cull, object: T): T
	if self._cleaning then
		warn("Cannot call Cull:Clone() while cleaning", debug.traceback("", 2))
		return nil :: any
	end

	return self:Add((object :: Instance):Clone())
end

--[=[
	@param key string? -- Optional key to identify the child Cull
	@return Cull
	Creates a new Cull, adds it to this one, and returns it.
	Cleaning or destroying the parent also cleans up the child.
	Does NOT copy any objects.

	If a key is provided, the child can be accessed or removed using that key.

	```lua
	local sub = cull:Extend()
	local keyedSub = cull:Extend("SubCull")

	cull:Remove("SubCull") -- Destroys the child Cull
	cull:Clean() -- Also cleans `sub`
	```
]=]
function Cull.Extend(self: Cull, key: string?): Cull
	if self._cleaning then
		warn("Cannot call Cull:Extend() while cleaning", debug.traceback("", 2))
		return nil :: any
	end

	if key and typeof(key) ~= "string" or key == "" then
		warn("Cull:Set() failed because key must be a non-empty string", debug.traceback("", 2))
		return nil :: any
	end

	return self:Add(Cull.new(), "Destroy", key)
end

local function runCleanup(self: Cull, objects: { [any]: any }, n: number)
	for i = self._i, n, 2 do
		local object, method = objects[i], objects[i + 1]
		self._i = i + 2 -- saved first, so an error skips only this item

		if type(method) == "string" then -- table with a cleanup method
			if local cleanFn = object[method] then
				(cleanFn :: any)(object)
			end
		elseif method == CONNECTION_MARKER then
			object:Disconnect()
		elseif method == INSTANCE_MARKER then
			object:Destroy()
		elseif method == FN_MARKER then
			runFunction(object)
		elseif method then
			cleanObject(object, method) -- threads
		end
	end
end

--[=[
	Cleans up everything in the Cull, in the order it was added.
	Errors in one cleanup are warned, and the rest still run.
	The Cull can be used again afterwards.
]=]

function Cull.Clean(self: Cull)
    local n = self._n
	if self._cleaning or n == 0 then
		return -- empty cull
	end

    self._cleaning = true
	local objects = self._objects

	self._objects = {}
	self._keys = {}
	self._n = 0
	self._i = 1

	while self._i <= n do
		xpcall(runCleanup, onError, self, objects, n)
	end

	self._cleaning = false

	if self._requestDestroy then
		self:Destroy()
	end
end

--[=[
	@return boolean
	Returns true if the Cull is currently cleaning.
]=]
function Cull.IsCleaning(self: Cull): boolean
	return self._cleaning == true
end

--[=[
	@param signal RBXScriptSignal
	@param fn (...any) -> ()
	@return RBXScriptConnection
	Connects `fn` to `signal` and adds the connection.
	Shorthand for `cull:Add(signal:Connect(fn))`.

	```lua
	cull:Connect(workspace.ChildAdded, function(child)
		print(child.Name)
	end)
	```
]=]
function Cull.Connect(self: Cull, signal: any, fn: (...any) -> ())
	if self._cleaning then
		warn("Cannot call Cull:Connect() while cleaning", debug.traceback("", 2))
		return nil
	end

	return self:Add(signal:Connect(fn))
end

--[=[
	@param name string
	@param priority number
	@param fn (dt: number) -> ()
	Binds `fn` to the render step and adds the connection.
	Shorthand for `cull:Add(RunService:BindToRenderStep(name, priority, fn))`.
	cull will call `RunService:UnbindFromRenderStep` on cleanup.

	```lua
	cull:BindToRenderStep("MyRenderStep", Enum.RenderPriority.Camera.Value, function(dt)
		print("Rendering", dt)
	end)
	```
]=]
function Cull.BindToRenderStep(self: Cull, name: string, priority: number, fn: (dt: number) -> ())
	if self._cleaning then
		warn("Cannot call Cull:BindToRenderStep() while cleaning", debug.traceback("", 2))
		return nil
	end

	RunService:BindToRenderStep(name, priority, fn)

	self:Add(function()
		RunService:UnbindFromRenderStep(name)
	end)
	return nil
end

--[=[
	@param ins Instance
    
	Destroys the Cull automatically when `ins` is destroyed.
	Warns and does nothing if `ins` is not a descendant of `game`.
	
	Cleans whenever re-attached or on :Destroy.

	```lua
	cull:AttachToInstance(script.Parent)
	```
]=]
function Cull.AttachToInstance(self: Cull, ins: Instance)
	if self._cleaning then
		warn("Cannot call Cull:AttachToInstance() while cleaning", debug.traceback("", 2))
		return nil
	elseif not ins:IsDescendantOf(game) then
		warn("Instance is not a descendant of the game hierarchy", debug.traceback("", 2))
		return nil
	end
	
	if self._linkConn then
		self._linkConn:Disconnect()
	end
	
	self._linkConn = ins.AncestryChanged:Connect(function(_, parent)
		if not parent or not parent:IsDescendantOf(workspace) then
			self:Destroy()
		end
	end)
	
	return nil
end

--[=[
	Detaches the Cull from the instance it was attached to.
	Does not clean or destroy the Cull.
]=]
function Cull.UnAttach(self: Cull)
	if self._linkConn then
		self._linkConn:Disconnect()
		self._linkConn = nil
	end
end

--[=[
	@param key any
	@return boolean
	Removes the object stored under `key` AND cleans it up.
	Returns `false` if the key doesn't exist.

	```lua
	cull:Add(sound, nil, "Music")
	cull:Remove("Music") -- sound is destroyed
	```
]=]
function Cull.Remove(self: Cull, key: any): boolean
	if self._cleaning then
		warn("Cannot call Cull:Remove() while cleaning", debug.traceback("", 2))
		return false
	end

	const index = self._keys[key]
	if not index then
		return false
	end

	const objects = self._objects
	const object, method = objects[index], objects[index + 1]
	detach(self, key, index)

	const ok, err = pcall(cleanObject, object, method)
	if not ok then
		onError(err)
	end

	return true
end

--[=[
	@param key any
	@return any?
	Removes the object stored under `key` WITHOUT cleaning it up, and
	returns it. Use this when you want to take ownership back.

	```lua
	cull:Add(part, nil, "Part")
	local part = cull:Pop("Part") -- part is still alive
	```
]=]
function Cull.Pop(self: Cull, key: any): any?
	if self._cleaning then
		warn("Cannot call Cull:Pop() while cleaning", debug.traceback("", 2))
		return nil
	end

	const index = self._keys[key]
	if not index then
		return nil
	end

	const object = self._objects[index]
	detach(self, key, index)

	return object
end

--[=[
	Cleans everything, then makes the Cull unusable.
	Use `Clean` instead if you want to reuse it.
]=]
function Cull.Destroy(self: Cull)
	if self._cleaning then
		self._requestDestroy = true
		-- warn("Cull:Destroy() called while cleaning. This will not destroy the Cull.")
		return
	end

	self:Clean()
	
	if self._linkConn then
		self._linkConn:Disconnect()
		self._linkConn = nil
	end
	
	table.clear(self)
	setmetatable(self, nil)
end

return Cull :: Cull
