"""A/B the ocean shader by #undef-ing features after its config block. Always restores the original include.
usage: python ocean_ab.py name1=UNDEF_A,UNDEF_B name2=... (the original is measured first and last)"""
import re, shutil, sys, time
sys.path.insert(0, r"G:\work\david-custom-shader-injector\ShaderInjector\Tools\mcp")
from shader_injector_mcp import BRIDGE

INC = r"D:\SteamLibrary\steamapps\common\FINAL FANTASY VII REBIRTH\End\Binaries\Win64\ShaderInjector\ModifiedShaders\Includes\PixelShaderPass_OceanA.hlsl"
BACKUP = r"G:\work\david-custom-shader-injector\ShaderInjector\PerformanceShaders\ClaudeCandidates\LiveBackup\PixelShaderPass_OceanA.hlsl"
LOG = r"D:\SteamLibrary\steamapps\common\FINAL FANTASY VII REBIRTH\End\Binaries\Win64\ShaderInjector\Logs\ShaderInjector.log"
ANCHOR = "//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||"
LINE = re.compile(r"^\[(\d\d:\d\d:\d\d)\] RenderPassGPUProfiler->Performance: pass=(\S+) .*?averageMs=([\d.]+)")
WATCH = ("TargetDraw:ShaderTarget_PixelShader_2CF9A4ABDBE155F7",)


def compile_and_wait():
    BRIDGE.call("recompile", {"scope": "modifiedShaders", "force": False})
    time.sleep(3)
    deadline = time.time() + 240
    while time.time() < deadline:
        progress = BRIDGE.call("compile_progress")["modifiedShaders"]
        if progress["total"] == 0 or progress["completed"] + progress["failed"] >= progress["total"]:
            return progress
        time.sleep(3)
    return progress


def measure(seconds=40):
    start = time.strftime("%H:%M:%S")
    time.sleep(seconds)
    fps = BRIDGE.call("frame_stats")
    values = []
    with open(LOG, encoding="utf-8", errors="replace") as handle:
        for line in handle:
            match = LINE.match(line)
            if match and match.group(1) > start and match.group(2) in WATCH:
                values.append(float(match.group(3)))
    return (sum(values) / len(values) if values else float("nan")), len(values), fps["averageFPS"]


CANDIDATE = r"G:\work\david-custom-shader-injector\ShaderInjector\PerformanceShaders\ClaudeCandidates\Includes\PixelShaderPass_OceanA.hlsl"


def run(label, defines):
    if defines is None:
        source = open(BACKUP, encoding="utf-8").read()
    else:
        source = open(CANDIDATE, encoding="utf-8").read()
        block = "".join(f"#undef {d.split('=')[0]}\n#define {d.replace('=', ' ')}\n" for d in defines)
        source = source.replace(ANCHOR, block + ANCHOR, 1)
    with open(INC, "w", encoding="utf-8", newline="") as handle:
        handle.write(source)
    progress = compile_and_wait()
    time.sleep(8)
    ms, n, fps = measure()
    print(f"{label:28s} ocean={ms:6.3f} ms (n={n})  fps={fps:5.2f}  compile={progress}", flush=True)


try:
    experiments = [("cap off", []), ("cap 1 px/step", ["WAVE_NORMAL_PARALLAX_SCREEN_FOOTPRINT_STEPS"]), ("cap 2 px/step", ["WAVE_NORMAL_PARALLAX_SCREEN_FOOTPRINT_STEPS", "WAVE_NORMAL_PARALLAX_SCREEN_FOOTPRINT_PIXELS_PER_STEP=2.0"]), ("cap off", []), ("cap 1 px/step", ["WAVE_NORMAL_PARALLAX_SCREEN_FOOTPRINT_STEPS"])]
    for label, undefs in experiments:
        run(label, undefs)
finally:
    shutil.copyfile(CANDIDATE, INC)
    compile_and_wait()
    print("installed the candidate (cap off by default) and recompiled", flush=True)

