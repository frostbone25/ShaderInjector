-- Optional UE4SS companion for Shader Injector 3.0.0. No game memory offsets.
local Gate = require("kalm_gate")
local state = Gate.new()
local pipe = [[\\.\pipe\ShaderInjectorDebugBridge]]
local controller, ready, queued = nil, false, false
local wanted, acknowledged, retry, generation = false, nil, 0, 0
local black = {R=0.0, G=0.0, B=0.0, A=1.0}
local function valid(o) return o ~= nil and o:IsValid() end
local function log(s) print("[KalmHandoff] " .. s .. "\n") end

-- No UObject access from the worker. set_option is the bridge's runtime-only
-- atomic switch. Never edit a user's preset, issue console commands or send keys.
local function publish(value)
    local f = io.open(pipe, "r+b")
    if not f then return false end
    local ok, reply = pcall(function()
        local msg = '{"id":1,"method":"set_option","params":{"name":"injectorEnabled","value":'
            .. tostring(value) .. '}}\n'
        assert(f:write(msg))
        assert(f:flush())
        return f:read("*l")
    end)
    f:close()
    return ok and reply and reply:find('"name":"injectorEnabled"',1,true)
        and reply:find('"value":' .. tostring(value),1,true) ~= nil
end

local function inCinema()
    -- Include paused sequences and the skip confirmation. Do not infer the end
    -- of the event from a map load, coordinates or elapsed cinematic duration.
    for _, player in pairs(FindAllOf("EndCinemaSequencePlayer") or {}) do
        if valid(player) and (player:IsPlaying() or player:IsPaused()) then return true end
    end
    return false
end

local function observe()
    if not valid(controller) or not valid(controller.Pawn) then return {} end
    local pawn = controller.Pawn
    local kind = pawn:GetClass():GetFName():ToString()
    if not (kind:match("^PC%d%d%d%d") or kind:match("^VE%d%d%d%d")) then return {} end
    local db = StaticFindObject("/Script/EndDataBase.Default__EndDataBaseDataBaseAPI")
    if not valid(db) then return {} end
    local s = {pawn=true, progress=db:GetChapterProgress()}
    if not s.progress or s.progress < 2100 or state.open then return s end
    local api = StaticFindObject("/Script/EndGame.Default__EndFieldAPI")
    local world = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    if not valid(api) or not valid(world) then return s end
    s.time = world:GetTimeSeconds(pawn)
    s.paused = world:IsGamePaused(pawn)
    s.control = api:IsEnableFieldControler(false)
    s.menu = api:IsEnableFieldFullScreenMainMenu()
    s.stable = api:IsStable()
    if s.control and s.menu and s.stable and not s.paused then s.cinema = inCinema() end
    s.camera = valid(controller.PlayerCameraManager)
    return s
end

local warned = false
local function step()
    local s = observe()
    local action = state:sample(s)
    wanted = action == "reveal" or action == "on"
    -- Both fades are self-terminating, even on reload, script failure or pipe loss.
    -- A later save and subsequent visits to town never trigger a camera fade.
    if action == "dip" and acknowledged == false then
        controller.PlayerCameraManager:StartCameraFade(0,1,0.42,black,false,false)
    elseif action == "reveal" and acknowledged == false then
        controller.PlayerCameraManager:StartCameraFade(1,0,1.6,black,false,false)
    end
end

-- Register the first game-thread callback from ClientRestart, after possession.
-- Queue at most one sample so a long load cannot accumulate pending callbacks.
RegisterHook("/Script/Engine.PlayerController:ClientRestart", function() end, function(self)
    generation = generation + 1
    controller = self:get()
    state:cancel()
    state.open, wanted, queued = false, false, false
    ExecuteInGameThread(function() ready = true end)
end)

local polls = 0
LoopAsync(50, function()
    if retry > 0 then retry = retry - 1 end
    if wanted ~= acknowledged and retry == 0 then
        local requested = wanted
        local ok, sent = pcall(publish, requested)
        if ok and sent then
            acknowledged = requested
            log(requested and "field effects enabled" or "authored lighting")
        else
            if acknowledged ~= nil or not warned then log("Bridge unavailable. Check [Logging] DebugBridge=1.") end
            warned, acknowledged, retry = true, nil, 20
        end
    end
    polls = polls + 1
    if not ready or queued or (not state.dip and polls % 4 ~= 0) then return false end
    local stamp = generation
    queued = true
    ExecuteInGameThread(function()
        if stamp ~= generation then return end
        local ok, err = pcall(step)
        if not ok then
            state:sample({})
            wanted = false
            if not warned then log("Holding authored lighting: " .. tostring(err)); warned = true end
        end
        queued = false
    end)
    return false
end)
