# Prepares a Windows runner of GitHub: the pinned Blood toolchain, checked against its SHA-256, and Microsoft's libraries and headers,
# which every such machine has, under folders without a space in their names.
$ErrorActionPreference = "Stop"
$version = "0.0.26"
$sha256 = "99ce754484151e748bb0a02d67c5e2889c25ba56f1b1a805a28bc4d96d3f3cbb"

$zip = "$env:RUNNER_TEMP\blood.zip"
curl.exe --fail --silent --show-error --location --proto "=https" --output $zip "https://github.com/anomalyco/blood/releases/download/v$version/blood-$version-windows-x86_64.zip"
if ($LASTEXITCODE) { exit 1 }
if ((Get-FileHash -Algorithm SHA256 $zip).Hash -ne $sha256) { throw "Blood's archive has the wrong checksum" }
New-Item -ItemType Directory C:\y | Out-Null
tar.exe -xf $zip -C C:\y
$blood = Get-ChildItem C:\y -Recurse -Filter blood.exe | Select-Object -First 1
if (-not $blood) { throw "there is no blood.exe in the archive" }

$studio = & "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -property installationPath
$tools = Get-ChildItem "$studio\VC\Tools\MSVC" | Sort-Object { [version]$_.Name } | Select-Object -Last 1
$kit = "${env:ProgramFiles(x86)}\Windows Kits\10"
$sdk = (Get-ChildItem "$kit\Lib" -Directory | Where-Object { $_.Name -match '^10\.[\d.]+$' -and (Test-Path "$($_.FullName)\um\x64\kernel32.lib") } | Sort-Object { [version]$_.Name } | Select-Object -Last 1).Name
New-Item -ItemType Junction C:\y\vc -Target $tools.FullName | Out-Null
New-Item -ItemType Junction C:\y\sdk -Target $kit | Out-Null
# Visual Studio's own clang: the other one there may be too old for these C++ headers.
New-Item -ItemType Junction C:\y\llvm -Target "$studio\VC\Tools\Llvm\x64" | Out-Null
$env:PATH = "C:\y\llvm\bin;$env:PATH"
foreach ($tool in "clang", "clang++", "lld-link", "llvm-ar") { if (-not (Test-Path "C:\y\llvm\bin\$tool.exe")) { throw "Visual Studio has no $tool" } }
"clang: $((clang --version | Select-Object -First 1)), tools $($tools.Name), SDK $sdk"

$blood.DirectoryName, "C:\y\llvm\bin" >> $env:GITHUB_PATH
@(
    "INCLUDE=C:/y/vc/include;C:/y/sdk/Include/$sdk/ucrt;C:/y/sdk/Include/$sdk/um;C:/y/sdk/Include/$sdk/shared"
    "LIB=C:/y/vc/lib/x64;C:/y/sdk/Lib/$sdk/um/x64;C:/y/sdk/Lib/$sdk/ucrt/x64"
    "BLOOD_TOOLCHAIN_AUTO=0"
    "BLOOD_QUERY_V2_COLD=1"
) >> $env:GITHUB_ENV
