[CmdletBinding()]
param([string]$FlutterSdk='D:\work\flutter\flutter',
  [ValidatePattern('^\d+\.\d+\.\d+$')][string]$Version='1.1.0',
  [ValidateRange(1,65535)][int]$BuildNumber=1,[switch]$SnapshotOnly)
$ErrorActionPreference='Stop'
$root=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$sdk=(Resolve-Path -LiteralPath $FlutterSdk).Path
$dart=Join-Path $sdk 'bin\cache\dart-sdk\bin\dart.exe'
$flutter=Join-Path $sdk 'bin\cache\flutter_tools.snapshot'
$toolPackages=Join-Path $sdk 'packages\flutter_tools\.dart_tool\package_config.json'
foreach($tool in @($dart,$flutter,$toolPackages)) {
  if (-not (Test-Path -LiteralPath $tool -PathType Leaf)) { throw "Missing cached Flutter tool: $tool" }
}
$tag=[DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ')+'-'+[Guid]::NewGuid().ToString('N').Substring(0,10)
$build=Join-Path $root 'build'
$null=[IO.Directory]::CreateDirectory($build)
$buildInfo=Get-Item -LiteralPath $build
if($buildInfo.FullName -ine $build -or ($buildInfo.Attributes -band [IO.FileAttributes]::ReparsePoint)){
  throw 'Build parent is not a normal directory in this checkout.'
}
$base=Join-Path $build ('chrono-native-'+$tag)
$source=Join-Path $base 'source'
if(Test-Path -LiteralPath $base){throw 'Snapshot already exists.'}
$null=[IO.Directory]::CreateDirectory($source)
$utf=[Text.UTF8Encoding]::new($false,$true)
function Get-Tree([string]$Directory,[string[]]$Omit) {
  $tree=Get-Item -LiteralPath $Directory
  if(-not $tree.PSIsContainer -or ($tree.Attributes -band [IO.FileAttributes]::ReparsePoint)){
    throw "Unexpected build directory: $Directory"
  }
  foreach($row in Get-ChildItem -LiteralPath $tree.FullName -Force) {
    if($row.Name -in $Omit){continue}
    if($row.Attributes -band [IO.FileAttributes]::ReparsePoint){throw "Unexpected input link: $($row.FullName)"}
    if($row.PSIsContainer){Get-Tree $row.FullName $Omit}else{$row.FullName}
  }
}
$roots=@('pubspec.yaml','pubspec.lock','analysis_options.yaml','README.md','USAGE.zh-CN.md',
  'OPEN_SOURCE.md','.metadata','.flutter-plugins','.flutter-plugins-dependencies','.dart_tool\package_config.json')
$inputs=@($roots | ForEach-Object{Join-Path $root $_})
foreach($folder in @('lib','assets','windows','third_party')) {
  $inputs+=@(Get-Tree (Join-Path $root $folder) @('.git','ephemeral','.dart_tool','build'))
}
$records=[ordered]@{}
foreach($item in $inputs|Sort-Object -Unique){
  $original=Get-Item -LiteralPath $item
  if($original.PSIsContainer -or ($original.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw "Bad snapshot input: $item"}
  $rel=$original.FullName.Substring($root.Length).TrimStart('\')
  $file=Join-Path $source $rel
  $null=[IO.Directory]::CreateDirectory((Split-Path -Parent $file))
  $expected=(Get-FileHash -LiteralPath $original.FullName -Algorithm SHA256).Hash
  Copy-Item -LiteralPath $original.FullName -Destination $file
  if((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -cne $expected){throw "Source changed during copy: $rel"}
  $records[$rel]=$expected
}
foreach($rel in $records.Keys){
  if((Get-FileHash -LiteralPath (Join-Path $root $rel) -Algorithm SHA256).Hash -cne $records[$rel]){throw "Source changed during snapshot: $rel"}
}
$config=Get-Content -LiteralPath (Join-Path $source '.dart_tool\package_config.json') -Raw -Encoding UTF8|ConvertFrom-Json
$local=@($config.packages|Where-Object name -CEQ 'clock_calendar_app')
$lunar=@($config.packages|Where-Object name -CEQ 'lunar')
if($local.Count -ne 1 -or $local[0].rootUri -cne '../' -or $lunar.Count -ne 1 -or $lunar[0].rootUri.Replace('\','/') -cne '../third_party/lunar'){
  throw 'Dependency mapping is not portable between snapshots of this checkout.'
}
$list=Join-Path $base 'source-hashes.json'
[IO.File]::WriteAllText($list,($records|ConvertTo-Json -Depth 6),$utf)
$sourceSHA=(Get-FileHash -LiteralPath $list -Algorithm SHA256).Hash
Write-Output "CHRONO_SOURCE_SNAPSHOT=$source"
Write-Output "CHRONO_SOURCE_HASH=$sourceSHA"
if($SnapshotOnly){return}
$oldPath=$env:Path;$oldCI=$env:CI;$oldTelemetry=$env:FLUTTER_SUPPRESS_ANALYTICS
$oldPathExt=$env:PATHEXT
$git=Split-Path -Parent (Get-Command git.exe -CommandType Application | Select-Object -First 1).Source
$buildLog=Join-Path $base 'flutter-windows.log'
Push-Location -LiteralPath $source
try{
  $env:Path="$env:SystemRoot\System32;$env:SystemRoot;$env:SystemRoot\System32\WindowsPowerShell\v1.0;$sdk\bin;$git"
  $env:CI='true';$env:FLUTTER_SUPPRESS_ANALYTICS='true';$env:PATHEXT='.COM;.EXE;.BAT;.CMD'
  $arguments=@('--disable-dart-dev',"--packages=$toolPackages",$flutter,'build','windows','--release','--no-pub',"--build-name=$Version","--build-number=$BuildNumber")
  & $dart @arguments 2>&1 | Tee-Object -FilePath $buildLog | Out-Host
  if($LASTEXITCODE -ne 0){throw "Isolated Windows build failed; see $buildLog"}
}finally{
  Pop-Location
  $env:Path=$oldPath;$env:CI=$oldCI;$env:FLUTTER_SUPPRESS_ANALYTICS=$oldTelemetry;$env:PATHEXT=$oldPathExt
}
$runner=Join-Path $source 'build\windows\x64\runner\Release'
foreach($name in @('clock_calendar_app.exe','flutter_windows.dll','data\app.so','data\icudtl.dat',
  'data\flutter_assets\AssetManifest.bin','data\flutter_assets\assets\fonts\NotoSansSC-VF.ttf')){
  if(-not(Test-Path -LiteralPath (Join-Path $runner $name) -PathType Leaf)){throw "Required release output missing: $name"}
}
$info=[Diagnostics.FileVersionInfo]::GetVersionInfo((Join-Path $runner 'clock_calendar_app.exe'))
if($info.ProductName -cne 'CHRONO' -or $info.FileVersion -cne "$Version+$BuildNumber"){
  throw "Native executable reports the wrong identity: $($info.ProductName) $($info.FileVersion)"
}
$stage=Join-Path $base 'package'
$null=[IO.Directory]::CreateDirectory($stage)
$files=@{}
foreach($abs in Get-Tree $runner @()){
  if([IO.Path]::GetExtension($abs) -in @('.pdb','.exp','.lib','.ilk','.log')){continue}
  $rel=$abs.Substring($runner.Length).TrimStart('\')
  $file=Join-Path $stage $rel
  $null=[IO.Directory]::CreateDirectory((Split-Path -Parent $file))
  Copy-Item -LiteralPath $abs -Destination $file
  $files[$rel]=$file
}
foreach($name in @('USAGE.zh-CN.md','OPEN_SOURCE.md')){
  Copy-Item -LiteralPath (Join-Path $source $name) -Destination $stage
  $files[$name]=Join-Path $stage $name
}
$manifest=[ordered]@{title='CHRONO';architecture='Windows x64';version=$Version;build=$BuildNumber;
  sourceSHA256=$sourceSHA;createdUTC=[DateTime]::UtcNow.ToString('o');files=@()}
foreach($name in $files.Keys|Sort-Object){
  $file=$files[$name]
  $manifest.files += [ordered]@{name=$name.Replace('\','/');bytes=(Get-Item -LiteralPath $file).Length;
    sha256=(Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash}
}
[IO.File]::WriteAllText((Join-Path $stage 'release-manifest.json'),($manifest|ConvertTo-Json -Depth 8),$utf)
$out=Join-Path $build 'releases'
$null=[IO.Directory]::CreateDirectory($out)
$outInfo=Get-Item -LiteralPath $out
if($outInfo.Parent.FullName -ine $buildInfo.FullName -or ($outInfo.Attributes -band [IO.FileAttributes]::ReparsePoint)){
  throw 'Release output parent is not a normal directory in the build workspace.'
}
$to=[IO.Path]::GetFullPath((Join-Path $out ("CHRONO-$Version-"+$tag)))
$from=(Resolve-Path -LiteralPath $stage).Path
$allowed=[IO.Path]::GetFullPath($build).TrimEnd('\')+'\'
if(-not $from.StartsWith($allowed,[StringComparison]::OrdinalIgnoreCase) -or
    -not $to.StartsWith($allowed,[StringComparison]::OrdinalIgnoreCase) -or (Test-Path -LiteralPath $to)){
  throw 'Release move escapes current build workspace or replaces another build.'
}
Move-Item -LiteralPath $from -Destination $to
$zipPath=$to+'.zip'
$zipStage=Join-Path $base 'distribution.part'
if(Test-Path -LiteralPath $zipPath){throw 'Archive already exists.'}
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip=[IO.Compression.ZipFile]::Open($zipStage,[IO.Compression.ZipArchiveMode]::Create)
try{
  foreach($rec in $manifest.files){
    $member=Join-Path $to ($rec.name.Replace('/','\'))
    $null=[IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip,$member,$rec.name,[IO.Compression.CompressionLevel]::Optimal)
  }
  $null=[IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip,(Join-Path $to 'release-manifest.json'),'release-manifest.json')
}finally{$zip.Dispose()}
$proof=[IO.Compression.ZipFile]::OpenRead($zipStage)
$sha=[Security.Cryptography.SHA256]::Create()
try{
  if($proof.Entries.Count -ne ($manifest.files.Count+1)){throw 'Unexpected ZIP member count'}
  $publicRecord=Join-Path $to 'release-manifest.json'
  $readBack=@($manifest.files)+@(@{name='release-manifest.json'; bytes=(Get-Item -LiteralPath $publicRecord).Length;
      sha256=(Get-FileHash -LiteralPath $publicRecord -Algorithm SHA256).Hash})
  foreach($rec in $readBack){
    $entry=$proof.GetEntry($rec.name)
    if($null -eq $entry -or $entry.Length -ne $rec.bytes){throw "Bad ZIP component: $($rec.name)"}
    $stream=$entry.Open()
    try{$actual=([BitConverter]::ToString($sha.ComputeHash($stream))).Replace('-','')}finally{$stream.Dispose()}
    if($actual -cne $rec.sha256){throw "Wrong ZIP hash: $($rec.name)"}
  }
}finally{$proof.Dispose();$sha.Dispose()}
# Only this just-verified temporary archive becomes the user-visible ZIP.
Move-Item -LiteralPath $zipStage -Destination $zipPath
Write-Output "CHRONO_NATIVE_RELEASE=$to"
Write-Output "CHRONO_NATIVE_ZIP=$zipPath"
Write-Output "CHRONO_NATIVE_ZIP_SHA=$((Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash)"
