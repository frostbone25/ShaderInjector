//DxpRuntimeCompat.cpp
//the prebuilt DirectXShaderPatcher library was compiled with v145 and calls four C++ library helpers that the
//v143 library does not have. they are supplied here so this DLL can be built with v143; v145 has its own.
#if defined(_MSC_VER) && _MSC_VER < 1950
#include <algorithm>
#include <cstddef>
#include <cstdint>

extern "C"
{
	//rotates a byte range so that it starts at middle.
	__declspec(noalias) void __stdcall __std_rotate(void* first, void* middle, void* last) noexcept
	{
		std::rotate(static_cast<unsigned char*>(first), static_cast<unsigned char*>(middle), static_cast<unsigned char*>(last));
	}

	//returns the first largest byte, or last when the range is empty.
	const void* __stdcall __std_max_element_1u(const void* first, const void* last) noexcept
	{
		return std::max_element(static_cast<const unsigned char*>(first), static_cast<const unsigned char*>(last));
	}

	//returns the index of the last byte that differs from value, or -1 when there is none.
	__declspec(noalias) size_t __stdcall __std_find_last_not_ch_pos_1(const void* first, const void* last, uint8_t value) noexcept
	{
		const auto* begin = static_cast<const uint8_t*>(first);
		for (const auto* current = static_cast<const uint8_t*>(last); current != begin;)
		{
			if (*--current != value)
				return static_cast<size_t>(current - begin);
		}
		return static_cast<size_t>(-1);
	}

	//removes consecutive duplicate 32-bit values and returns the new end.
	void* __stdcall __std_unique_4(void* first, void* last) noexcept
	{
		return std::unique(static_cast<uint32_t*>(first), static_cast<uint32_t*>(last));
	}
}
#endif
