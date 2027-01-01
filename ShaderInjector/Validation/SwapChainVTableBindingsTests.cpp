#include <windows.h>
#include <dxgi1_4.h>
#include <atomic>
#include <cstdlib>
#include <cstring>
#include <iostream>
#include <memory>
#include <stdexcept>
#include <thread>
#include <type_traits>
#include <typeinfo>
#include <vector>
#include "HookD3D12/SwapChainVTableBindings.h"
#include "VTableIndex.h"

using HookD3D12::SwapChainMethodTargets;
using HookD3D12::SwapChainVTableBindings;
using InstallResult = SwapChainVTableBindings::InstallResult;

void Check(bool condition, const char* message)
{
    if (!condition)
        throw std::runtime_error(message);
}

//behaves like AMD's frame generation swap chain: it is handed out as an IDXGISwapChain3, but it
//also has private virtual methods and reaches them through its own method table.
class WrapperSwapChain : public IDXGISwapChain3
{
  public:
    explicit WrapperSwapChain(HRESULT identity) : identity(identity) {}
    virtual ~WrapperSwapChain() = default;

    std::atomic<ULONG> references = 1;
    HRESULT identity;

    ULONG STDMETHODCALLTYPE AddRef() override { return ++references; }
    ULONG STDMETHODCALLTYPE Release() override { return --references; }
    HRESULT STDMETHODCALLTYPE Present(UINT, UINT) override { return CallPrivateMethods(1); }
    HRESULT STDMETHODCALLTYPE Present1(UINT interval, UINT flags, const DXGI_PRESENT_PARAMETERS*) override
    {
        WrapperSwapChain* volatile self = this;
        return self->Present(interval, flags);
    }
    HRESULT STDMETHODCALLTYPE ResizeBuffers(UINT, UINT, UINT, DXGI_FORMAT, UINT) override { return CallPrivateMethods(2); }

    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID, void**) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE SetPrivateData(REFGUID, UINT, const void*) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE SetPrivateDataInterface(REFGUID, const IUnknown*) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE GetPrivateData(REFGUID, UINT*, void*) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE GetParent(REFIID, void**) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE GetDevice(REFIID, void**) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE GetBuffer(UINT, REFIID, void**) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE SetFullscreenState(BOOL, IDXGIOutput*) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE GetFullscreenState(BOOL*, IDXGIOutput**) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE GetDesc(DXGI_SWAP_CHAIN_DESC*) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE ResizeTarget(const DXGI_MODE_DESC*) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE GetContainingOutput(IDXGIOutput**) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE GetFrameStatistics(DXGI_FRAME_STATISTICS*) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE GetLastPresentCount(UINT*) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE GetDesc1(DXGI_SWAP_CHAIN_DESC1*) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE GetFullscreenDesc(DXGI_SWAP_CHAIN_FULLSCREEN_DESC*) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE GetHwnd(HWND*) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE GetCoreWindow(REFIID, void**) override { return E_NOTIMPL; }
    BOOL STDMETHODCALLTYPE IsTemporaryMonoSupported() override { return FALSE; }
    HRESULT STDMETHODCALLTYPE GetRestrictToOutput(IDXGIOutput**) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE SetBackgroundColor(const DXGI_RGBA*) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE GetBackgroundColor(DXGI_RGBA*) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE SetRotation(DXGI_MODE_ROTATION) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE GetRotation(DXGI_MODE_ROTATION*) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE SetSourceSize(UINT, UINT) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE GetSourceSize(UINT*, UINT*) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE SetMaximumFrameLatency(UINT) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE GetMaximumFrameLatency(UINT*) override { return E_NOTIMPL; }
    HANDLE STDMETHODCALLTYPE GetFrameLatencyWaitableObject() override { return nullptr; }
    HRESULT STDMETHODCALLTYPE SetMatrixTransform(const DXGI_MATRIX_3X2_F*) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE GetMatrixTransform(DXGI_MATRIX_3X2_F*) override { return E_NOTIMPL; }
    UINT STDMETHODCALLTYPE GetCurrentBackBufferIndex() override { return 0; }
    HRESULT STDMETHODCALLTYPE CheckColorSpaceSupport(DXGI_COLOR_SPACE_TYPE, UINT*) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE SetColorSpace1(DXGI_COLOR_SPACE_TYPE) override { return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE ResizeBuffers1(UINT, UINT, UINT, DXGI_FORMAT, UINT, const UINT*, IUnknown* const*) override { return E_NOTIMPL; }

    //each one lands in its own table entry after the DXGI methods.
    virtual HRESULT PrivateMethodA() { return identity + 10; }
    virtual HRESULT PrivateMethodB() { return identity + 20; }
    virtual HRESULT PrivateMethodC() { return identity + 30; }
    virtual HRESULT PrivateMethodD() { return identity + 40; }

  private:
    HRESULT CallPrivateMethods(HRESULT operation)
    {
        //the volatile pointer keeps the compiler from skipping the method table.
        WrapperSwapChain* volatile self = this;
        const HRESULT expected = identity * 4 + 100;

        if (self->PrivateMethodA() + self->PrivateMethodB() + self->PrivateMethodC() + self->PrivateMethodD() != expected)
            return E_UNEXPECTED;

        return identity + operation;
    }
};

SwapChainVTableBindings& gBindings = *new SwapChainVTableBindings();

//a hooked swap chain keeps using its copied table while the process shuts down, so the table must never be freed.
static_assert(!std::is_destructible_v<SwapChainVTableBindings>);
std::atomic<int> gHookCalls = 0;
std::atomic<int> gInactiveCalls = 0;

HRESULT STDMETHODCALLTYPE HookPresent(IDXGISwapChain3* swapChain, UINT interval, UINT flags)
{
    SwapChainMethodTargets originals;
    bool isActive = false;
    ++gHookCalls;

    if (!gBindings.FindOriginals(swapChain, originals, isActive))
        return E_POINTER;

    if (!isActive)
        ++gInactiveCalls;

    return reinterpret_cast<decltype(&HookPresent)>(originals.present)(swapChain, interval, flags);
}

HRESULT STDMETHODCALLTYPE HookPresent1(IDXGISwapChain3* swapChain, UINT interval, UINT flags, const DXGI_PRESENT_PARAMETERS* parameters)
{
    SwapChainMethodTargets originals;
    bool isActive = false;
    ++gHookCalls;

    if (!gBindings.FindOriginals(swapChain, originals, isActive))
        return E_POINTER;

    return reinterpret_cast<decltype(&HookPresent1)>(originals.present1)(swapChain, interval, flags, parameters);
}

HRESULT STDMETHODCALLTYPE HookResizeBuffers(IDXGISwapChain3* swapChain, UINT count, UINT width, UINT height, DXGI_FORMAT format, UINT flags)
{
    SwapChainMethodTargets originals;
    bool isActive = false;
    ++gHookCalls;

    if (!gBindings.FindOriginals(swapChain, originals, isActive))
        return E_POINTER;

    return reinterpret_cast<decltype(&HookResizeBuffers)>(originals.resizeBuffers)(swapChain, count, width, height, format, flags);
}

void**& TableOf(IDXGISwapChain3* swapChain)
{
    return *reinterpret_cast<void***>(swapChain);
}

int main()
try
{
    SwapChainMethodTargets hooks;
    hooks.present = reinterpret_cast<void*>(&HookPresent);
    hooks.present1 = reinterpret_cast<void*>(&HookPresent1);
    hooks.resizeBuffers = reinterpret_cast<void*>(&HookResizeBuffers);
    SwapChainMethodTargets originals;

    auto firstObject = std::make_unique<WrapperSwapChain>(1000);
    auto secondObject = std::make_unique<WrapperSwapChain>(2000);
    IDXGISwapChain3* volatile first = firstObject.get();
    IDXGISwapChain3* volatile second = secondObject.get();
    void** const classTable = TableOf(first);

    //a wrapper must still reach its private methods, which follow the DXGI ones in the table.
    Check(gBindings.Install(first, hooks, originals) == InstallResult::Installed, "install");
    Check(TableOf(first) != classTable && TableOf(second) == classTable, "only one object may be hooked");
    Check(first->ResizeBuffers(3, 1280, 720, DXGI_FORMAT_R10G10B10A2_UNORM, 0x802) == 1002, "ResizeBuffers lost the wrapper's private methods");
    Check(first->Present(0, 0) == 1001, "Present lost the wrapper's private methods");
    Check(gHookCalls == 2, "hooks were not called");
    Check(first->Present1(0, 0, nullptr) == 1001, "Present1 lost the wrapper's private methods");
    Check(gHookCalls == 4, "Present1 forwards to Present through the table");
    Check(typeid(*first) == typeid(WrapperSwapChain), "type information was lost");
    Check(dynamic_cast<WrapperSwapChain*>(static_cast<IDXGISwapChain3*>(first)) == firstObject.get(), "dynamic_cast failed on a hooked object");
    Check(gBindings.Install(first, hooks, originals) == InstallResult::AlreadyInstalled, "repeated install");
    Check(originals.present == classTable[VTableIndex::indexPresent], "repeated install must report the original methods");
    Check(firstObject->references == 2, "one reference while hooked");

    //hooking another swap chain hands the first one back, and late calls still go to the right object.
    void** const firstMirror = TableOf(first);
    Check(gBindings.Install(second, hooks, originals) == InstallResult::Installed, "second install");
    Check(TableOf(first) == classTable && firstObject->references == 1, "the first swap chain was not restored");
    Check(second->ResizeBuffers(3, 0, 0, DXGI_FORMAT_UNKNOWN, 0) == 2002, "second swap chain");
    Check(reinterpret_cast<decltype(&HookPresent)>(firstMirror[VTableIndex::indexPresent])(first, 0, 0) == 1001, "a late call reached the wrong swap chain");
    Check(gInactiveCalls == 1, "a late call must be reported as inactive");

    //another overlay's table must survive our cleanup.
    std::vector<void*> overlayTable(TableOf(second), TableOf(second) + 64);
    TableOf(second) = overlayTable.data();
    gBindings.RestoreActive();
    Check(TableOf(second) == overlayTable.data() && secondObject->references == 1, "another overlay's table was overwritten");
    TableOf(second) = classTable;

    //a table at the very end of readable memory must not be read past its end.
    SYSTEM_INFO systemInfo;
    GetSystemInfo(&systemInfo);
    const size_t pageSize = systemInfo.dwPageSize;
    char* const pages = static_cast<char*>(VirtualAlloc(nullptr, pageSize * 3, MEM_RESERVE, PAGE_NOACCESS));
    Check(pages && VirtualAlloc(pages + pageSize, pageSize, MEM_COMMIT, PAGE_READWRITE), "page allocation");
    char* const readableEnd = pages + pageSize * 2;
    constexpr size_t copiedMethods = 50;
    void** const edgeTable = reinterpret_cast<void**>(readableEnd) - copiedMethods;
    std::memcpy(edgeTable - 1, classTable - 1, (copiedMethods + 1) * sizeof(void*));
    TableOf(first) = edgeTable;
    Check(gBindings.Install(first, hooks, originals) == InstallResult::Installed, "table at the end of a page");
    Check(first->ResizeBuffers(3, 0, 0, DXGI_FORMAT_UNKNOWN, 0) == 1002, "wrapper with a table at the end of a page");
    Check(TableOf(first)[copiedMethods] == nullptr, "unreadable entries must be null");
    gBindings.RestoreActive();
    Check(TableOf(first) == edgeTable, "restore the table at the end of a page");
    TableOf(first) = reinterpret_cast<void**>(readableEnd) - VTableIndex::indexPresent1;
    Check(gBindings.Install(second, hooks, originals) == InstallResult::Installed, "install before a rejected table");
    Check(gBindings.Install(first, hooks, originals) == InstallResult::Failed, "a table without Present1 must be rejected");
    Check(firstObject->references == 1, "a rejected table must not leak a reference");
    TableOf(first) = classTable;
    VirtualFree(pages, 0, MEM_RELEASE);

    //swap chains are replaced while a presenter thread is running.
    std::atomic<bool> stop = false;
    std::atomic<int> wrongResults = 0;
    std::atomic<int> presents = 0;
    std::thread presenter([&]
    {
        while (!stop)
        {
            if (first->Present(0, 0) != 1001 || second->Present(0, 0) != 2001)
                ++wrongResults;

            ++presents;
        }
    });

    for (int iteration = 0; iteration < 3000 || presents < 3000; ++iteration)
    {
        IDXGISwapChain3* target = second;

        if (iteration % 2)
            target = first;

        gBindings.Install(target, hooks, originals);
        std::this_thread::yield();
    }

    stop = true;
    presenter.join();
    gBindings.RestoreActive();
    Check(wrongResults == 0, "a present went to the wrong swap chain while hooks were changing");
    Check(TableOf(first) == classTable && TableOf(second) == classTable, "final restore");
    Check(firstObject->references == 1 && secondObject->references == 1, "final reference count");

    std::cout << "swap-chain method table tests passed\n";
    return EXIT_SUCCESS;
}
catch (const std::exception& error)
{
    std::cerr << "FAILED: " << error.what() << '\n';
    return EXIT_FAILURE;
}
