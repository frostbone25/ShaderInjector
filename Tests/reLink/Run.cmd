@echo off
setlocal
rem Run from an x64 Native Tools prompt. All outputs stay outside the checkout.
set "ROOT=%~dp0..\.."
set "SRC=%ROOT%\ShaderInjector"
set "TEST=%TEMP%\ShaderInjector-reLink-%RANDOM%-%RANDOM%"
mkdir "%TEST%" || exit /b 1
pushd "%TEST%" || exit /b 1
set "IMGUI=%SRC%\ExternalDependencies\imgui-1.92.8"
cl /nologo /std:c++17 /EHsc /MT /O1 /MP4 /I"%SRC%" /I"%IMGUI%" "%~dp0CursorTests.cpp" ^
 "%IMGUI%\imgui.cpp" "%IMGUI%\imgui_draw.cpp" "%IMGUI%\imgui_widgets.cpp" "%IMGUI%\imgui_tables.cpp" /Fe:CursorTests.exe
if errorlevel 1 (popd & exit /b 1)
CursorTests.exe
set "RESULT=%ERRORLEVEL%"
popd
exit /b %RESULT%
