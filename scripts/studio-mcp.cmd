@echo off
rem Starts Roblox Studio's built-in MCP server (StudioMCP.exe) from the newest installed Studio version.
rem Roblox's own mcp.bat names one version folder, which every Studio update replaces.
setlocal
set "V=%LOCALAPPDATA%\Roblox\Versions"
for /f "delims=" %%D in ('dir /b /ad /o-d "%V%" 2^>nul') do (
  if exist "%V%\%%D\StudioMCP.exe" (
    set "EXE=%V%\%%D\StudioMCP.exe"
    goto :run
  )
)
echo StudioMCP.exe not found under %V%: install or update Roblox Studio. 1>&2
exit /b 1
:run
"%EXE%" %*
