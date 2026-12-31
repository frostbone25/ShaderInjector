#pragma once

#include <windows.h>
#include <dxgi1_4.h>
#include <cstddef>
#include <memory>
#include <mutex>
#include <vector>

namespace HookD3D12
{
	//the swap-chain methods replaced on a single live object.
	struct SwapChainMethodTargets
	{
		void* present = nullptr;
		void* present1 = nullptr;
		void* resizeBuffers = nullptr;
	};

	//Gives individual swap chains a private copy of their method table, so the injector can wrap
	//their methods without touching other swap chains that share the same class.
	//
	//A swap chain is not always a plain DXGI object. AMD's FSR frame generation returns its own class
	//through IDXGISwapChain3, and that class calls its private virtual methods through the same table,
	//well past the last DXGI method. The whole table has to be copied: a copy that ends with the DXGI
	//methods makes the object jump to whatever happens to follow the copy in memory.
	class SwapChainVTableBindings
	{
	  public:
		//far beyond any known swap-chain class. the FSR 3 frame generation swap chain has 66 methods.
		static constexpr size_t mirroredMethodCount = 512;

		//entries stored before the first method, where compilers keep the table's type information.
		static constexpr size_t mirroredPrefixCount = 4;

		enum class InstallResult
		{
			Failed,
			Installed,
			AlreadyInstalled,
		};

		SwapChainVTableBindings() = default;

		//a hooked swap chain can outlive the injector's own cleanup when the game closes, and it still calls
		//through its copied table. without a destructor this can only be created with new and never freed.
		~SwapChainVTableBindings() = delete;

		//replaces the methods of this swap chain and makes it the active one.
		//the previously active swap chain gets its own table back.
		InstallResult Install(IDXGISwapChain3* swapChain, const SwapChainMethodTargets& hooks, SwapChainMethodTargets& outOriginals);

		//gives the active swap chain its own table back.
		void RestoreActive();

		//finds the methods that were in place before this swap chain was hooked.
		//isActive is false for a swap chain that was hooked earlier and has since been replaced.
		bool FindOriginals(IDXGISwapChain3* swapChain, SwapChainMethodTargets& outOriginals, bool& isActive) const;

	  private:
		struct Binding
		{
			IDXGISwapChain3* swapChain = nullptr;
			void** originalVTable = nullptr;
			void** mirroredVTable = nullptr;
			std::unique_ptr<void*[]> storage;
			SwapChainMethodTargets originals;
		};

		static bool MirrorVTable(void** source, Binding& binding);

		//returns the swap chain whose reference the caller has to release once the lock is gone.
		IDXGISwapChain3* DetachActiveLocked();

		mutable std::mutex mutex;

		//replaced bindings are kept, never freed. A presenter thread may still be running through the
		//table, and another overlay may have copied our methods out of it.
		std::vector<std::unique_ptr<Binding>> bindings;
		Binding* active = nullptr;
	};
} //namespace HookD3D12
