# Run in a Visual Studio x64 Developer PowerShell, after a Flutter Windows
# release build has made flutter_wrapper_app.lib. No system date/time changes.
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).Path
$build = Join-Path $root ('build\chrono-world-' + [Guid]::NewGuid().ToString('N'))
$wrapper = Join-Path $root 'build\windows\x64\flutter\Release\flutter_wrapper_app.lib'
$flutter = Join-Path $root 'windows\flutter\ephemeral'
$runner = Join-Path $root 'windows\runner'
$source = Join-Path $runner 'world_time.cpp'
$test = Join-Path $PSScriptRoot 'chrono_world_time_win32_test.cpp'
if (-not (Test-Path -LiteralPath $wrapper -PathType Leaf)) {
    throw 'Run a Windows Release build before this separate native test.'
}
$null = New-Item -Path $build -ItemType Directory
Push-Location -LiteralPath $build
$originalPath = $env:Path
try {
    $env:Path = "$flutter;$originalPath"
    & cl.exe /nologo /std:c++17 /EHsc /MD /W4 /WX /wd4100 /DNOMINMAX /DUNICODE /D_UNICODE /D_HAS_EXCEPTIONS=0 "/I$runner" "/I$flutter" "/I$flutter\cpp_client_wrapper\include" $source $test $wrapper "$flutter\flutter_windows.dll.lib" advapi32.lib /Fe:world_time_check.exe
    if ($LASTEXITCODE -ne 0) { throw "Native compile failed ($LASTEXITCODE)" }
    & (Join-Path $build 'world_time_check.exe')
    if ($LASTEXITCODE -ne 0) { throw "World time checks failed ($LASTEXITCODE)" }
} finally {
    $env:Path = $originalPath
    Pop-Location
}
