//ShaderInjectorGUI.cpp
#include "ShaderInjectorGUI.h"

#include <algorithm>
#include <cstdio>
#include <cstdint>
#include <cstdlib>
#include <string>
#include <mutex>
#include <vector>

//3RD Party
#include "imgui.h"

//custom
#include "HookD3D12.h"
#include "IO/ShaderInjectorIO.h"
#include "Hash/Hash.h"
#include "Globals.h"
#include "ModifiedShader/DatabaseModifiedShaders.h"
#include "RenderPass/DatabaseRenderPasses.h"
#include "ShaderConfiguration/DatabaseShaderConfigurations.h"
#include "ModifiedShader/ModifiedShaderCreation.h"
#include "RenderDoc/RenderDocIntegration.h"
#include "RenderPass/RenderPassRuntime.h"
#include "ShaderDiscovery/ShaderAutomaticDiscovery.h"
#include "StringHelper.h"
#include "GUI/ShaderInjectorGUITooltips.h"
#include "Input/Keycodes.h"
#include "ShaderInjectorVersion.h"

namespace ShaderInjectorGUI
{
	static std::mutex gRuntimeLogMutex;

	//the overlay copies and draws this text every frame while the Runtime Log header is open, and it
	//used to grow for the whole session. Keep only the newest part so memory and draw cost stay flat.
	static constexpr size_t runtimeLogMaximumBytes = 192 * 1024;
	static constexpr size_t runtimeLogTrimTargetBytes = 128 * 1024;

	static void TrimRuntimeLogLocked()
	{
		if (runtimeLogText.size() <= runtimeLogMaximumBytes)
			return;

		size_t cut = runtimeLogText.size() - runtimeLogTrimTargetBytes;
		const size_t lineBreak = runtimeLogText.find('\n', cut);

		if (lineBreak != std::string::npos)
			cut = lineBreak;

		runtimeLogText.erase(0, cut);
	}

	void WriteToRuntimeLog(std::string text)
	{
		{
			std::lock_guard<std::mutex> lock(gRuntimeLogMutex);
			runtimeLogText += "\n";
			runtimeLogText += text;
			TrimRuntimeLogLocked();
		}

		ShaderInjectorIO::WriteToLogFile(text);
	}

	void WriteToRuntimeLogError(std::string text)
	{
		{
			std::lock_guard<std::mutex> lock(gRuntimeLogMutex);
			runtimeLogText += "\n[ERROR] ";
			runtimeLogText += text;
			TrimRuntimeLogLocked();
		}

		ShaderInjectorIO::WriteToLogFileError(text);
	}

	void WriteToRuntimeLogSuccess(std::string text)
	{
		{
			std::lock_guard<std::mutex> lock(gRuntimeLogMutex);
			runtimeLogText += "\n[SUCCESS] ";
			runtimeLogText += text;
			TrimRuntimeLogLocked();
		}

		ShaderInjectorIO::WriteToLogFileSuccess(text);
	}

	void WriteToRuntimeLogWarning(std::string text)
	{
		{
			std::lock_guard<std::mutex> lock(gRuntimeLogMutex);
			runtimeLogText += "\n[WARNING] ";
			runtimeLogText += text;
			TrimRuntimeLogLocked();
		}

		ShaderInjectorIO::WriteToLogFileWarning(text);
	}

	void ClearRuntimeLog()
	{
		std::lock_guard<std::mutex> lock(gRuntimeLogMutex);
		runtimeLogText = "";
	}

	std::string GetRuntimeLogSnapshot()
	{
		std::lock_guard<std::mutex> lock(gRuntimeLogMutex);
		return runtimeLogText;
	}
} //namespace ShaderInjectorGUI
