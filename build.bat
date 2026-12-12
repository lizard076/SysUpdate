@echo off
setlocal
set "VSWHERE=C:\Program Files (x86)\Microsoft Visual Studio\Installer\vswhere.exe"
set "MSBUILD="

if exist "%VSWHERE%" (
  for /f "usebackq delims=" %%i in (`"%VSWHERE%" -latest -products * -requires Microsoft.Component.MSBuild -find MSBuild\**\Bin\MSBuild.exe`) do set "MSBUILD=%%i"
)

if not defined MSBUILD (
  if exist "C:\Program Files\Microsoft Visual Studio\2022\Professional\MSBuild\Current\Bin\MSBuild.exe" set "MSBUILD=C:\Program Files\Microsoft Visual Studio\2022\Professional\MSBuild\Current\Bin\MSBuild.exe"
)

if not defined MSBUILD (
  echo [!] MSBuild not found. Install Visual Studio 2022 or Build Tools first.
  exit /b 1
)

echo [*] Using MSBuild: %MSBUILD%
echo.
echo [*] Building single assembly: SysUpdate.exe ...
"%MSBUILD%" "%~dp0SigmaPotato.csproj" /p:Configuration=Release /p:Platform=AnyCPU /v:m /nologo
if errorlevel 1 (
  echo [!] Build failed.
  exit /b 1
)

echo.
echo [+] Build OK. Deliverable:
echo     %~dp0bin\Release\SysUpdate.exe
echo.
echo [i] Single-assembly build (no embedded encrypted blob): avoids the
echo     packer-like pattern that triggers ML-based detections (e.g. !MTB).
endlocal
