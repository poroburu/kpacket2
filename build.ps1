# Build kpacket2 (Ashita C++ plugin). Deployment is explicit and separate.
#
# Usage:
#   .\build.ps1                    # Release build and stage artifact (default)
#   .\build.ps1 -Configuration Debug
#   .\build.ps1 -SkipConfigure     # rebuild only
#   .\build.ps1 -BuildExamples     # also build packet_monitor tools
#   .\build.ps1 -Package           # Release ZIP with the linked ZeroMQ runtime
#   .\build.ps1 -Deploy             # explicitly install before launching the game

[CmdletBinding()]
param(
    [ValidateSet("Release", "Debug")]
    [string] $Configuration = "Release",

    [switch] $SkipConfigure,
    [switch] $BuildExamples,
    [switch] $Package,
    [switch] $Deploy,
    [switch] $SkipVcVars
)

$ErrorActionPreference = "Stop"

if ($Package -and ($Configuration -ne "Release" -or $Deploy -or $SkipConfigure)) {
    throw "Use -Package for a fresh Release configuration without -Deploy or -SkipConfigure."
}

$RepoRoot = $PSScriptRoot
$PresetName = if ($Configuration -eq "Debug") { "x86-debug-win" } else { "x86-release-win" }
$BuildDir = Join-Path $RepoRoot "out\build\$PresetName"
$PluginPath = Join-Path $env:APPDATA "HorizonXI-Launcher\HorizonXI\Game\plugins"
$SdkPath = Join-Path $PluginPath "sdk"
$VcpkgRoot = Join-Path $env:USERPROFILE "git\vcpkg"
$BinOutput = Join-Path $RepoRoot "bin\kpacket.dll"
$DeployedDll = Join-Path $PluginPath "kpacket.dll"
$StageDirectory = Join-Path $RepoRoot "bin\staged"

function Write-Step([string] $Message) {
    Write-Host ""
    Write-Host "==> $Message" -ForegroundColor Cyan
}

function Test-Command([string] $Name) {
    return [bool](Get-Command $Name -ErrorAction SilentlyContinue)
}

function Ensure-VcpkgPackages {
    if (-not (Test-Path $VcpkgRoot)) {
        throw "vcpkg not found at $VcpkgRoot. Clone it or update CMakePresets.json VCPKG_ROOT."
    }

    $vcpkgExe = Join-Path $VcpkgRoot "vcpkg.exe"
    if (-not (Test-Path $vcpkgExe)) {
        throw "vcpkg.exe not found at $vcpkgExe"
    }

    Write-Step "Ensuring vcpkg packages (x86-windows): cppzmq, nlohmann-json"
    & $vcpkgExe install cppzmq:x86-windows nlohmann-json:x86-windows
    if ($LASTEXITCODE -ne 0) {
        throw "vcpkg install failed with exit code $LASTEXITCODE"
    }
}

function Enter-MsvcX86Environment {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} "Microsoft Visual Studio\Installer\vswhere.exe"
    if (-not (Test-Path $vswhere)) {
        throw "cl.exe not on PATH and vswhere not found. Open an x86 Native Tools prompt or install Visual Studio C++ workload."
    }

    $vsPath = & $vswhere -latest -property installationPath
    if (-not $vsPath) {
        throw "Visual Studio installation not found."
    }

    $vcvars = Join-Path $vsPath "VC\Auxiliary\Build\vcvarsall.bat"
    if (-not (Test-Path $vcvars)) {
        throw "vcvarsall.bat not found at $vcvars"
    }

    Write-Step "Loading MSVC x86 environment via vcvarsall.bat"
    $extra = @()
    if ($SkipConfigure) { $extra += "-SkipConfigure" }
    if ($BuildExamples) { $extra += "-BuildExamples" }
    if ($Package) { $extra += "-Package" }
    if ($Deploy) { $extra += "-Deploy" }
    $extra += "-SkipVcVars"
    $argList = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $PSCommandPath, "-Configuration", $Configuration) + $extra
    $argString = ($argList | ForEach-Object { if ($_ -match '\s') { "`"$_`"" } else { $_ } }) -join ' '
    cmd /c "@call `"$vcvars`" x86 >nul && powershell $argString"
    exit $LASTEXITCODE
}

if (-not $SkipVcVars -and -not (Test-Command cl.exe)) {
    Enter-MsvcX86Environment
}

Write-Step "kpacket2 build ($Configuration)"
Write-Host "Repo:       $RepoRoot"
Write-Host "Preset:     $PresetName"
Write-Host "Build dir:  $BuildDir"
Write-Host "Deploy to:  $PluginPath (only with -Deploy)"

if (-not (Test-Command cmake)) {
    throw "cmake not found on PATH."
}

if (-not (Test-Path (Join-Path $SdkPath "Ashita.h"))) {
    throw "Ashita SDK not found at $SdkPath (expected Ashita.h). Install HorizonXI / Ashita SDK first."
}

if (-not (Test-Path $PluginPath)) {
    New-Item -ItemType Directory -Path $PluginPath -Force | Out-Null
    Write-Host "Created plugin directory: $PluginPath"
}

Ensure-VcpkgPackages

$env:ASHITA4_PLUGIN_PATH = $PluginPath
$env:ASHITA4_SDK_PATH = $SdkPath
$env:VCPKG_ROOT = $VcpkgRoot

function Deploy-Plugin {
    if (-not (Test-Path $BinOutput)) {
        return $false
    }

    Write-Step "Deploying plugin to HorizonXI"
    try {
        Copy-Item -Path $BinOutput -Destination $DeployedDll -Force -ErrorAction Stop

        $zmqDll = Join-Path $VcpkgRoot "installed\x86-windows\bin\libzmq-mt-4_3_5.dll"
        if ($Configuration -eq "Debug") {
            $zmqDll = Join-Path $VcpkgRoot "installed\x86-windows\debug\bin\libzmq-mt-gd-4_3_5.dll"
        }
        if (Test-Path $zmqDll) {
            Copy-Item -Path $zmqDll -Destination $PluginPath -Force -ErrorAction Stop
        }

        return $true
    }
    catch {
        Write-Warning "Could not overwrite $DeployedDll`: $($_.Exception.Message)"
        Write-Warning "Close HorizonXI/Ashita, then deploy with:"
        Write-Host "  Copy-Item '$BinOutput' '$DeployedDll' -Force" -ForegroundColor Yellow
        return $false
    }
}

Push-Location $RepoRoot
try {
    # Keep deployment out of CMake's POST_BUILD hook. A live game may hold
    # the destination DLL open; the build must still produce a usable staged
    # artifact in that case.
    $cmakeDeploy = "OFF"
    if (-not $SkipConfigure) {
        Write-Step "Configuring CMake preset: $PresetName"
        cmake --preset $PresetName --fresh "-DKPACKET_DEPLOY=$cmakeDeploy"
        if ($LASTEXITCODE -ne 0) {
            throw "cmake configure failed with exit code $LASTEXITCODE"
        }
    }
    else {
        cmake -S $RepoRoot -B $BuildDir "-DKPACKET_DEPLOY=$cmakeDeploy"
        if ($LASTEXITCODE -ne 0) {
            throw "cmake configure failed with exit code $LASTEXITCODE"
        }
    }

    Write-Step "Building ($Configuration)"
    cmake --build $BuildDir --config $Configuration --target kpacket
    $buildExit = $LASTEXITCODE

    if ($BuildExamples) {
        Write-Step "Building examples (packet_monitor)"
        cmake --build $BuildDir --config $Configuration --target packet_monitor packet_monitor_ftxui
        if ($LASTEXITCODE -ne 0) {
            throw "example build failed with exit code $LASTEXITCODE"
        }
    }
}
finally {
    Pop-Location
}

if (-not (Test-Path $BinOutput)) {
    if ($buildExit -ne 0) {
        throw "cmake build failed with exit code $buildExit"
    }
    throw "Build finished but $BinOutput was not produced."
}

if ($buildExit -ne 0) {
    throw "cmake build failed with exit code $buildExit"
}

$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
New-Item -ItemType Directory -Path $StageDirectory -Force | Out-Null
$stagedOutput = Join-Path $StageDirectory "kpacket-$Configuration-$stamp.dll"
Copy-Item -Path $BinOutput -Destination $stagedOutput -Force
Write-Host "Staged artifact: $stagedOutput"

Write-Step "Verifying outputs"

$found = @()
if (Test-Path $BinOutput) { $found += $BinOutput }
if (Test-Path $DeployedDll) { $found += $DeployedDll }

foreach ($path in $found) {
    $item = Get-Item $path
    Write-Host "OK  $($item.FullName)  ($([math]::Round($item.Length / 1KB, 1)) KB, $($item.LastWriteTime))"
}

if ($Package) {
    $version = (Get-Content -LiteralPath "$RepoRoot\VERSION" -Raw).Trim()
    $headers = & dumpbin /nologo /headers $BinOutput
    if ($LASTEXITCODE -or -not ($headers -match '14C machine \(x86\)')) { throw "Ashita requires an x86 plugin." }
    $exports = & dumpbin /nologo /exports $BinOutput
    if ($LASTEXITCODE) { throw "Cannot inspect plugin exports." }
    foreach ($symbol in 'expCreatePlugin', 'expDestroyPlugin', 'expGetInterfaceVersion') {
        if (-not ($exports -match "\s$symbol\s*$")) { throw "Missing Ashita export $symbol" }
    }
    $imports = & dumpbin /nologo /dependents $BinOutput
    if ($LASTEXITCODE) { throw "Cannot inspect plugin dependencies." }
    $zmq = @($imports | ForEach-Object { $_.Trim() } | Where-Object { $_ -match '^libzmq-mt-[\d_]+\.dll$' })
    if ($zmq.Count -ne 1) { throw "Expected one dynamically linked x86 Release ZeroMQ runtime." }
    $runtime = Join-Path "$VcpkgRoot\installed\x86-windows\bin" $zmq[0]
    $files = @($BinOutput, $runtime, "$RepoRoot\README.md", "$RepoRoot\CHANGELOG.md",
               "$RepoRoot\LICENSE.md", "$RepoRoot\LICENSES.md", "$RepoRoot\VERSION",
               "$VcpkgRoot\installed\x86-windows\share\zeromq\copyright")
    $dist = New-Item -ItemType Directory -Force -Path "$RepoRoot\dist"
    $archive = Join-Path $dist.FullName "kpacket2-v$version-win-x86.zip"
    Compress-Archive -LiteralPath $files -DestinationPath $archive -Force
    Get-FileHash -LiteralPath $archive -Algorithm SHA256
}

if (-not $Deploy) {
    Write-Host ""
    Write-Host "Build succeeded without touching the running game. Use -Deploy before the next game launch." -ForegroundColor Green
    exit 0
}

if (-not (Deploy-Plugin)) {
    Write-Host ""
    Write-Host "Build succeeded, but deployment was skipped because kpacket.dll is loaded. The game does not need to be reset for parser work." -ForegroundColor Yellow
    exit 2
}

Write-Host ""
Write-Host "Build succeeded. In game: /load kpacket" -ForegroundColor Green
Write-Host "Test:  dotnet run --project C:\Users\porob\git\kparser2\kparser2.Cli\kparser2.Cli.fsproj -- hello"
