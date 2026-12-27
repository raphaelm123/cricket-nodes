@echo off
rem Builds cricket/bin/cricket_x64_N.dll with Microsoft's C++ tools. /MT puts their runtime inside, so nobody has to install it.
setlocal
rem As cricket_version in carve.cpp and VERSION in cricket/geom/compiled.rb. In the name, because SketchUp locks the file it uses: an update must bring a new one.
set "N=4"
set "VC=%ProgramFiles(x86)%\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat"
call "%VC%" >nul 2>nul
cd /d "%~dp0"
if not exist out mkdir out
if not exist ..\cricket\bin mkdir ..\cricket\bin
cl /nologo /std:c++17 /O2 /fp:precise /MT /EHsc /W3 /LD carve.cpp join.cpp parts.cpp /Fo:out\ /Fe:out\cricket_x64.dll || exit /b 1
copy /y out\cricket_x64.dll ..\cricket\bin\cricket_x64_%N%.dll >nul
dumpbin /nologo /dependents out\cricket_x64.dll | findstr /i "\.dll"
