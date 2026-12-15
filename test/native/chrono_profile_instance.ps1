# Run in a Visual Studio x64 Developer PowerShell, with Dart on PATH or:
#   .\test\native\chrono_profile_instance.ps1 -DartExe '...\dart.exe'
# No Flutter app, foreground desktop, registry or live app data is involved.
param([string] $DartExe = 'dart.exe')
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).Path
$build = Join-Path $root ('build\chrono-profile-test-' + [Guid]::NewGuid().ToString('N'))
$runner = Join-Path $root 'windows\runner'
$source = Join-Path $runner 'profile_instance.cpp'
$test = Join-Path $PSScriptRoot 'chrono_profile_instance_test.cpp'
$dart = (Get-Command -Name $DartExe -CommandType Application).Source
$null = New-Item -Path $build -ItemType Directory
$original = @{}
foreach ($item in 'LOCALAPPDATA','TMP','TEMP','DART_SUPPRESS_ANALYTICS') {
    $original[$item] = [Environment]::GetEnvironmentVariable($item, 'Process')
}
Push-Location -LiteralPath $build
try {
    $null = New-Item -Path 'profiles\alpha','profiles\beta','data','other\data','debug' -ItemType Directory
    $null = New-Item -Path '.chrono-test-only','data\app.so','other\data\app.so' -ItemType File
    & cl.exe /nologo /std:c++17 /EHsc /MD /W4 /WX /wd4100 /DNOMINMAX /DUNICODE /D_UNICODE /D_HAS_EXCEPTIONS=0 "/I$runner" $source $test bcrypt.lib user32.lib /Fe:profile_test.exe
    if ($LASTEXITCODE -ne 0) { throw "Native compile failed ($LASTEXITCODE)" }
    Copy-Item -LiteralPath 'profile_test.exe' -Destination 'other\profile_test.exe'
    Copy-Item -LiteralPath 'profile_test.exe' -Destination 'debug\profile_test.exe'
    $env:TMP = Join-Path $build 'profiles\alpha'
    $env:TEMP = Join-Path $build 'profiles\beta'
    $env:LOCALAPPDATA = $null
    $env:DART_SUPPRESS_ANALYTICS = 'true'
    $dartSource = 'import ''dart:io'';

void main(List<String> args) {
  final root = Platform.environment[''LOCALAPPDATA''] ?? Directory.systemTemp.path;
  final folder = Directory(''$root/clock_calendar_app'').absolute.path;
  if (folder.replaceAll(''/'', ''\\'').toUpperCase() != args.single.toUpperCase()) {
    stderr.writeln(''Synthetic Dart fallback did not match the expected TMP profile'');
    exit(71);
  }
  stdout.writeln(''DART_TEMP_FALLBACK_MATCH'');
}'
    [IO.File]::WriteAllText((Join-Path $build 'temp_probe.dart'), $dartSource)
    & $dart --disable-dart-dev (Join-Path $build 'temp_probe.dart') (Join-Path $env:TMP 'clock_calendar_app')
    if ($LASTEXITCODE -ne 0) { throw "Dart profile probe failed ($LASTEXITCODE)" }
    & (Join-Path $build 'profile_test.exe')
    if ($LASTEXITCODE -ne 0) { throw "Profile instance checks failed ($LASTEXITCODE)" }
} finally {
    foreach ($item in $original.Keys) {
        [Environment]::SetEnvironmentVariable($item, $original[$item], 'Process')
    }
    Pop-Location
}
