-- Times are from GameplayStatics.GetTimeSeconds, never wall time.
local Gate = {}
Gate.__index = Gate

function Gate.new()
    return setmetatable({open=false, sawOpening=false}, Gate)
end

function Gate:cancel()
    self.since, self.dip = nil, nil
end

-- The only persistent decision is for the current story run. Do not save a
-- "Kalm cleared" bit across Chapter Select, New Game or a different save.
function Gate:sample(s)
    local p = s.progress
    if type(p) ~= "number" or p ~= p or p < 1 or p >= 15000 or not s.pawn then
        self:cancel()
        self.open = false
        return "hold"
    end
    if p < 2100 then
        self.sawOpening = true
        self.open = false
        self:cancel()
        return "hold"
    end
    -- Later combat, conversations and return visits to Kalm do not replay the handoff.
    if self.open then return "on" end
    if not s.control or not s.menu or not s.stable or s.cinema ~= false or s.paused ~= false
       or type(s.time) ~= "number" or s.time ~= s.time then
        self:cancel()
        return "hold"
    end
    if self.last and (s.time < self.last or s.time - self.last > 0.5) then self:cancel() end
    self.last = s.time
    self.since = self.since or s.time
    -- Require uninterrupted field control. A skip can return control briefly between cuts.
    if s.time - self.since < 1.0 then return "hold" end
    if self.sawOpening and p == 2100 then
        if not s.camera then self:cancel(); return "hold" end
        if not self.dip then self.dip = s.time; return "dip" end
        if s.time - self.dip < 0.30 then return "hold" end
        self:cancel()
        self.open, self.sawOpening = true, false
        return "reveal"
    end
    -- A later save does not have to re-play the opening or the transition.
    self:cancel()
    self.open, self.sawOpening = true, false
    return "on"
end
return Gate
