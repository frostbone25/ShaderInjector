-- Run from Extras/KalmHandoff with Lua 5.4.
package.path = "KalmHandoff/Scripts/?.lua;" .. package.path
local Gate = require("kalm_gate")
local g = Gate.new()
local s = {pawn=true, control=true, stable=true, menu=true, cinema=false, paused=false, camera=true}
local function check(p, t, expected)
    s.progress, s.time = p, t
    local result = g:sample(s)
    assert(result == expected, ("%s at %s got %s, expected %s"):format(tostring(p),t,result,expected))
end
for _, p in ipairs({0,1010,1110,1999,2010,2080,2099,99999}) do
    for i=0,8 do check(p, i/4, "hold") end
end
for _, field in ipairs({"pawn","control","stable","menu","paused","cinema","camera"}) do
    s[field] = not s[field]
    for i=0,8 do check(2100, i/4, "hold") end
    s[field] = not s[field]
end
check(2100, 3, "hold")
check(2100, 4, "hold") -- gap
check(2100, 4.5, "hold")
check(2100, 5, "dip")
s.cinema=true
check(2100, 5.1, "hold") -- another cut
s.cinema=false
check(2100, 1, "hold") -- world time reset
check(2100, 1.5, "hold")
check(2100, 2, "dip")
check(2100, 2.25, "hold")
check(2100, 2.35, "reveal")
s.control=false
check(2110, 3, "on")
s.control=true
check(1010, 4, "hold")
check(nil, 5, "hold")
for _, p in ipairs({2100,2110,4499,14010}) do
    g = Gate.new()
    check(p, 0, "hold")
    check(p, 0.5, "hold")
    check(p, 1, "on")
end

-- Exercise the real adapter with a simulated scheduler, game objects and duplex pipe.
local restart, loop, progress, now, playing, paused, online, fade, changes
progress, now, playing, paused, online, fade, changes = 1010, 0, false, false, false, {}, {}
local function yes() return true end
local function no() return false end
local obj = {IsValid=yes, GetChapterProgress=function() return progress end,
    IsEnableFieldControler=yes, IsStable=yes, IsEnableFieldFullScreenMainMenu=yes,
    GetTimeSeconds=function() return now end, IsGamePaused=no,
    IsPlaying=function() return playing end, IsPaused=function() return paused end,
    ToString=function() return "PC0000_00_Cloud_C" end,
    StartCameraFade=function(_,a,b,t,_,audio,hold)
        assert(not audio and not hold and t>0)
        table.insert(fade, a..">"..b)
    end}
function obj:get() return self end
obj.Pawn, obj.PlayerCameraManager, obj.GetClass, obj.GetFName = obj, obj, obj.get, obj.get
function StaticFindObject() return obj end
function FindAllOf(name) assert(name=="EndCinemaSequencePlayer"); return {obj} end
function RegisterHook(_,_,fn) restart=fn end
function ExecuteInGameThread(fn) fn() end
function LoopAsync(ms,fn) assert(ms==50); loop=fn end
local open = io.open
function io.open(path,mode)
    assert(path==[[\\.\pipe\ShaderInjectorDebugBridge]] and mode=="r+b")
    if not online then return nil end
    return {write=function(self,msg)
        self.value=assert(msg:match('^{"id":1,"method":"set_option","params":{"name":"injectorEnabled","value":(%a+)}}\n$'))
        table.insert(changes,self.value)
        return true end,
        read=function(self) return '{"id":1,"result":{"name":"injectorEnabled","value":'..self.value..'}}' end,
        flush=yes,close=yes}
end
dofile("KalmHandoff/Scripts/main.lua")
local function run(n)
    for _=1,n do now=now+0.05; assert(loop()==false) end
end
run(4)
online=true
restart(obj)
run(40)
progress,playing=2100,true
run(40)
playing,paused=false,true
run(40)
assert(#fade==0 and table.concat(changes)=="false")
paused=false
run(60)
assert(table.concat(fade,",")=="0>1,1>0")
assert(table.concat(changes,",")=="false,true")
progress=1110
run(12)
assert(table.concat(changes,",")=="false,true,false")
io.open=open
print("KalmHandoff tests passed")
