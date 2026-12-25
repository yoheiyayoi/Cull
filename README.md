<p align="center" style="display: flex; align-items: center; justify-content: center; gap: 12px; font-size: 32px; font-weight: bold;">
  <img src="https://m1r.ai/oYHYi.png" alt="Cull" width="50">
</p>

# Cull
🧹 Roblox cleanup library.⚡ Ultra fast and safer Janitor/Trove/Maid alternative.

Cull isn't designed to be the fastest cleanup library at all costs.

Instead, it focuses on making cleanup operations predictable and reliable, ensuring that one failure doesn't unnecessarily affect the rest of the cleanup process.

Performance still matters, but reliability comes first.

Inspired by Broom and Trove.

[Broom](https://github.com/breadboardengineer1234/Broom) offers great performance, but I found some limitations in its reliability and lifecycle management. After encountering several issues while using existing cleanup libraries, I decided to create Cull to address them.

- **GitHub:** https://github.com/yoheiyayoi/Cull
- **Devforum:** [devforum link](https://devforum.roblox.com/t/cull-roblox-cleanup-library-ultra-fast-and-safer-janitortrovemaid-alternative/5042101)
- **Roblox Creator Store:** [Get it here](https://create.roblox.com/store/asset/133217707761038)

# Install
Roblox Creator Store : [Get it here!](https://create.roblox.com/store/asset/133217707761038)

Put `Cull.rbxm` in `ReplicatedStorage/Packages/Cull`, then require it.

```luau
local Cull = require(game.ReplicatedStorage.Packages.Cull)
```

For Wally:

```toml
[dependencies]
Cull = "yoheiyayoi/cull@^1.1.0"
```

For Ember:
```toml
[dependencies]
Cull = { name = "yoheiyayoi/cull", version = "^1.1.0", index = "wally" }

[indices]
wally = "https://github.com/UpliftGames/wally-index"
```

# Quick Start
```luau
local cull = Cull.new()

local part = Instance.new("Part")
cull:Add(part)

cull:Clean() -- Cleans up all registered objects
cull:Destroy() -- Cleans up and destroys the Cull instance

-- Each function in the module also includes comments explaining how to use it
```

# API Reference

A quick overview of all available Cull methods.

| Method | Description |
|---|---|
| `Cull.new()` | Creates a new Cull instance. |
| `Cull:Add(object, cleanupMethod?, key?)` | Adds an object to Cull and optionally assigns a custom cleanup method and key. |
| `Cull:Set(object, cleanupMethod?, key)` | Adds an object or replaces the existing object associated with the specified key, cleaning up the previous object. |
| `Cull:Get(key)` | Returns the object stored under the specified key. |
| `Cull:Clone(instance)` | Clones an Instance and adds the clone to Cull. |
| `Cull:Extend(key?)` | Creates a child Cull instance that gets cleaned up when the parent is cleaned. Optionally assigns a key to the child. |
| `Cull:Connect(signal, fn)` | Connects a function to an RBXScriptSignal and automatically tracks the connection. |
| `Cull:BindToRenderStep(name, priority, fn)` | Shorthand for `cull:Add(RunService:BindToRenderStep(name, priority, fn))`. |
| `Cull:AttachToInstance(instance)` | Automatically destroys Cull when the specified Instance is destroyed. |
| `Cull:UnAttach()` | Detaches the Cull from the instance it was attached to. Does not clean or destroy the Cull. |
| `Cull:Remove(key)` | Removes and cleans up the object stored under the specified key. |
| `Cull:Pop(key)` | Removes and returns an object without cleaning it up. |
| `Cull:Clean()` | Cleans up all tracked objects. The Cull instance can be reused afterward. |
| `Cull:Destroy()` | Cleans up all tracked objects and permanently destroys the Cull instance. |

# Why use Cull?

While using Broom and Trove, I encountered some issues that led me to create Cull.

### 1. Error Isolation

**With Broom:**

```luau
local broom = Broom.new()
broom:add(function()
    error("something went wrong!")
end)

broom:cleanup()
print("hello world") -- This never prints because the cleanup process throws an error.
```

**With Trove:**

Trove has the same issue.

```luau
local trove = Trove.new()
trove:Add(function()
    error("something went wrong!")
end)

trove:Clean()
print("hello world") -- This never prints because the cleanup process throws an error.
```

**But with Cull:**

```luau
local cull = Cull.new()
cull:Add(function()
    error("something went wrong!")
end)

cull:Clean()
print("hello world") -- This still prints! Cull catches cleanup errors and warns with "Cull Cleanup failed" instead of stopping the entire process.
```

### 2. Proper Lifecycle Management

**With Trove:**
```luau
local trove = Trove.new()

trove:Add(function()
    print("hi")
end)

trove:Destroy()

trove:Add(function()
    print("i'm here") -- Still works! You can still add objects.
end)

trove:Destroy() -- Still works because Trove doesn't destroy itself.
```

**But with Cull:**
```luau
local cull = Cull.new()

cull:Add(function()
    print("hi")
end)

cull:Destroy() -- Destroys the Cull instance too!

cull:Add(function()
    print("i'm here") -- Attempt to call a missing method 'Add' on a table.
end)

cull:Destroy()
```

### 3. Independent Instance Creation

**With Broom:**
```luau
local first = Broom.new()
first:destroy()

local second = Broom.new()
print(first == second) -- true, BUT it should be false!
```

**With Cull:**
```luau
local first = Cull.new()
first:Destroy()

local second = Cull.new()
print(first == second) -- false :)
```

### And More...

By the way, I'm not claiming that my Cull library is completely bug-free.

If you find any bugs, feel free to open an issue and let me know!

# Benchmark
Benchmark code : [Here](https://github.com/yoheiyayoi/Cull/blob/master/benchmarks/test.luau)

tested on low-end laptop (ASUS TUF FX505DT with Ryzen 7 3750H)

### Add Test
| Cleanup Tool | Time Taken (ms) 
|--------------|--------------
| Broom | 10.32
| **Cull** | 27.06
| Maid | 29.54
| Janitor | 54.69
| Trove | 59.69
| Scythe | 65.77

### Cleanup Test

| Cleanup Tool | Time Taken (ms) 
|--------------|--------------
| **Cull** | 8.15
| Broom | 9.17
| Scythe | 17.27
| Trove | 21.65
| Maid | 3,604.50
| Janitor | 7,902.75

### Total Time (Add + Cleanup)

| Rank | Cleanup Tool | Time (ms)
|----|---------|------
| 1 | Broom | 19.49
| 2 | **Cull** | 35.21
| 3 | Trove | 81.34
| 4 | Scythe | 83.04
| 5 | Maid | 3,634.04
| 6 | Janitor | 7,957.44

### GC (Gabage Collector) Test

| Cleanup Tool | Average FPS
|--------------|--------------
| Broom | 58.85
| **Cull** | 35.73
| Trove | 19.75
| Scythe | 15.53
| Maid | 2.35
| Janitor | 1.19

# About AI

I wrote the code myself, with some help from AI to improve performance and refine the implementation.

And yes, I also use AI to fix my broken English grammar. 😂
