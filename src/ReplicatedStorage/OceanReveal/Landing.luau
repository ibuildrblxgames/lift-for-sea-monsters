-- One client coordinator per local player. IDs are unique strings per session.
-- The timeout fallback takes over delivery of any late result for its ID.
local Landing = {}
Landing.__index = Landing

local function text(s)
    return type(s) == "string" and s:find("%S") ~= nil
end

function Landing.new(play, fallback, timeoutSeconds)
    assert(type(play) == "function" and type(fallback) == "function", "Expected play and fallback")
    local waitTime = timeoutSeconds or 2
    assert(type(waitTime) == "number" and waitTime > 0 and waitTime < math.huge, "Invalid timeout")
    return setmetatable({play=play, fallback=fallback, timeout=waitTime, seen={}, fish={}}, Landing)
end

local function match(self, id)
    local a = self.active
    return a and not a.done and a.id == id and a or nil
end

local function finish(self, a, reason)
    if a.done or self.active ~= a then return end
    a.done, self.active = true, nil
    local ok, err = true, nil
    if reason == "error" or reason == "timeout" then
        ok, err = pcall(self.fallback, a.id, a.options, reason)
    elseif a.options and a.options.OnFinished then
        ok, err = pcall(a.options.OnFinished, reason)
    end
    if not ok then warn("Landing callback failed", err) end
end

local function start(self, a)
    if a.started or not a.options or not a.landed then return end
    a.started = true
    local opts = table.clone(a.options)
    opts.OnFinished = function(reason)
        if reason ~= "complete" and reason ~= "skipped" and reason ~= "cancelled" then reason = "error" end
        finish(self, a, a.failed and "error" or reason)
    end
    local ok, h = pcall(self.play, opts)
    if not ok or type(h) ~= "table" or type(h.Cancel) ~= "function" or type(h.Skip) ~= "function" then
        finish(self, a, "error")
    elseif a.cancelled then
        pcall(h.Cancel, h) -- Cancel may have arrived while play yielded.
    elseif not a.done then
        a.handle = h
    end
end

function Landing:Begin(id)
    if self.closed or self.active or not text(id) or self.seen[id] then return false end
    self.seen[id] = true
    self.active = {id=id}
    return true
end

function Landing:Confirmed(id, options)
    local a = match(self, id)
    if not a or a.options or type(options) ~= "table" then return false end
    if options.SlamId ~= nil and options.SlamId ~= id then return false end
    if not text(options.Id) or not text(options.Uid) or self.fish[options.Uid] then return false end
    if not text(options.Income) or (options.OnFinished ~= nil and type(options.OnFinished) ~= "function") then return false end
    a.options = table.clone(options)
    self.fish[options.Uid] = true
    start(self, a)
    return true
end

function Landing:Landed(id)
    local a = match(self, id)
    if not a or a.landed then return false end
    a.landed = true
    if a.options then start(self, a) else
        task.delay(self.timeout, function()
            if self.active == a and not a.options then finish(self, a, "timeout") end
        end)
    end
    return true
end

function Landing:Skip(id)
    local a = match(self, id)
    if not a or not a.handle or a.skipping or a.cancelled then return false end
    a.skipping = true
    local ok = pcall(a.handle.Skip, a.handle)
    if not ok and not a.done then
        a.failed = true
        pcall(a.handle.Cancel, a.handle)
        finish(self, a, "error")
    end
    return true
end

function Landing:Cancel(id)
    local a = match(self, id)
    if not a or a.cancelled then return false end
    a.cancelled = true
    local ok = not a.handle or pcall(a.handle.Cancel, a.handle)
    finish(self, a, ok and "cancelled" or "error")
    return true
end

function Landing:Destroy()
    self.closed = true
    if self.active then self:Cancel(self.active.id) end
    self.seen, self.fish = {}, {}
end
return Landing
