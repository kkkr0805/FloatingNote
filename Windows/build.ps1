$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
dotnet build FloatingNote.csproj -c Release
if ($LASTEXITCODE) { throw "Windows build failed" }
New-Item -Type Directory -Force out | Out-Null
Compress-Archive -Path bin/Release/net48/FloatingNote.exe,Readme.txt,../LICENSE -DestinationPath out/FloatingNote-Windows.zip -Force
