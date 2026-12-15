#pragma once

#include <string>

//Local debug bridge: a named pipe (\\.\pipe\ShaderInjectorDebugBridge) that answers one JSON request
//per line with one JSON response per line. The MCP server in Tools/mcp forwards tool calls to it so an
//assistant (or any local script) can read frame statistics, gauges, metrics and the log tail, and flip
//a few runtime switches, while the game is running.
//
//It is off by default; enable it with [Logging] DebugBridge=1 in ShaderInjector.ini. The pipe only
//accepts local clients (PIPE_REJECT_REMOTE_CLIENTS) running as the same user.
namespace DebugBridge
{
	inline constexpr const wchar_t* pipeName = L"\\\\.\\pipe\\ShaderInjectorDebugBridge";

	//start the server thread when the INI enables it; safe to call more than once.
	void Start();

	//stop accepting requests (process detach). Does not join: the loader lock may be held.
	void Stop();

	bool IsRunning();

	//run requests that must execute on the present thread (they read state the hooks also mutate).
	void ProcessPresentThreadTasks();

	//handle one request line and return the response line; exposed for tests.
	std::string HandleRequest(const std::string& requestLine);
} //namespace DebugBridge
