#pragma once

#include <filesystem>
#include <string>
#include <cwchar>
#include <system_error>

//Win32 file APIs reject paths of MAX_PATH (260) characters or more unless the path uses the extended-length
//"\\?\" form, or the host executable's manifest declares longPathAware. The game's does not, so the
//LongPathsEnabled registry setting has no effect in this process. Deep install folders plus our generated
//blob names (<pass>_Compiled.<hash>.cfg-<hash>.blob.<n>.candidate) pass 260 and every open, write, rename
//and existence check on them fails.
//
//Convert a path with ExtendedLengthPath only where it is handed to the OS (std::filesystem operations,
//fstreams, Win32 file calls). Keep logical paths, map keys, log text and DXC arguments in the plain form, and
//pass anything read back from the OS (directory iteration) through WithoutExtendedLengthPrefix.
namespace ShaderInjectorIO
{
	inline bool HasExtendedLengthPrefix(const std::filesystem::path& path)
	{
		#if defined(_WIN32)
			const std::wstring& text = path.native();
			return text.size() >= 4 && (text[0] == L'\\' || text[0] == L'/') && (text[1] == L'\\' || text[1] == L'/') &&
				   (text[2] == L'?' || text[2] == L'.') && (text[3] == L'\\' || text[3] == L'/');
		#else
			(void)path;
			return false;
		#endif
	}

	inline std::filesystem::path ExtendedLengthPath(const std::filesystem::path& path)
	{
		#if defined(_WIN32)
			if (path.empty() || HasExtendedLengthPrefix(path) || path.native().rfind(L"\\??\\", 0) == 0)
				return path;

			std::filesystem::path absolutePath = path;

			if (!absolutePath.is_absolute())
			{
				std::error_code error;
				const std::filesystem::path currentDirectory = std::filesystem::current_path(error);

				if (error)
					return path;

				absolutePath = currentDirectory / path;

				//drive-relative forms such as "D:file" stay relative; leave those to the normal Win32 rules.
				if (!absolutePath.is_absolute())
					return path;
			}

			//the extended form skips Win32 normalization, so resolve '.', '..' and '/' separators here first.
			const std::wstring normalizedPath = absolutePath.lexically_normal().native();

			if (normalizedPath.rfind(L"\\\\", 0) == 0)
				return std::filesystem::path(L"\\\\?\\UNC\\" + normalizedPath.substr(2));

			return std::filesystem::path(L"\\\\?\\" + normalizedPath);
		#else
			return path;
		#endif
	}

	inline std::filesystem::path WithoutExtendedLengthPrefix(const std::filesystem::path& path)
	{
		#if defined(_WIN32)
			if (!HasExtendedLengthPrefix(path) || path.native()[2] != L'?')
				return path;

			const std::wstring& text = path.native();

			if (text.size() >= 8 && _wcsnicmp(text.c_str() + 4, L"UNC\\", 4) == 0)
				return std::filesystem::path(L"\\\\" + text.substr(8));

			return std::filesystem::path(text.substr(4));
		#else
			return path;
		#endif
	}

	//weakly_canonical through the extended form, returned in plain form for keys and display.
	inline std::filesystem::path WeaklyCanonicalPath(const std::filesystem::path& path, std::error_code& error)
	{
		const std::filesystem::path canonicalPath = std::filesystem::weakly_canonical(ExtendedLengthPath(path), error);
		return WithoutExtendedLengthPrefix(canonicalPath);
	}
} //namespace ShaderInjectorIO
