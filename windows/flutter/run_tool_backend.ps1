param(
  [Parameter(Mandatory = $true)][string]$TargetPlatform,
  [Parameter(Mandatory = $true)][string]$BuildConfig
)

$ErrorActionPreference = 'Stop'

$projectDir = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$effectiveDir = $projectDir

# Flutter's Windows AOT gen_snapshot.exe cannot open app.dill under non-ASCII paths on CP936/GBK locales.
# Route build tooling through a user-level NTFS directory junction in an ASCII path when needed.
if ($projectDir -match '[^\x00-\x7F]') {
  $baseTemp = $env:TEMP
  if ([string]::IsNullOrWhiteSpace($baseTemp) -or ($baseTemp -match '[^\x00-\x7F]')) {
    $baseTemp = Join-Path $env:SystemDrive 'Users\Public\Temp'
    if (-not (Test-Path $baseTemp)) {
      New-Item -ItemType Directory -Path $baseTemp -Force | Out-Null
    }
  }

  $linkPath = Join-Path $baseTemp 'timbre_build_link'
  $needsCreate = $true
  if (Test-Path -LiteralPath $linkPath) {
    $item = Get-Item -LiteralPath $linkPath -Force
    $targets = @($item.Target)
    if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -and ($targets -contains $projectDir)) {
      $needsCreate = $false
    } else {
      # Remove stale junction safely without touching target files
      cmd /c rmdir "$linkPath" | Out-Null
    }
  }

  if ($needsCreate) {
    New-Item -ItemType Junction -Path $linkPath -Target $projectDir | Out-Null
  }

  $effectiveDir = $linkPath

  # Remove stale non-ASCII flutter_build cache entries so Flutter's output cleanup
  # does not mistake junction-unpacked ephemeral files for stale outputs.
  $flutterBuildRoot = Join-Path $effectiveDir '.dart_tool\flutter_build'
  if (Test-Path -LiteralPath $flutterBuildRoot) {
    Get-ChildItem -LiteralPath $flutterBuildRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
      $outputsJson = Join-Path $_.FullName 'outputs.json'
      if (Test-Path -LiteralPath $outputsJson) {
        $text = Get-Content -LiteralPath $outputsJson -Raw -ErrorAction SilentlyContinue
        if ($text -and ($text -match '[^\x00-\x7F]')) {
          Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue
        }
      }
    }
  }

  # If ephemeral artifacts are missing, clear unpack_windows stamps so Flutter re-unpacks them.
  $ephemeralDll = Join-Path $effectiveDir 'windows\flutter\ephemeral\flutter_windows.dll'
  $ephemeralCc = Join-Path $effectiveDir 'windows\flutter\ephemeral\cpp_client_wrapper\core_implementations.cc'
  if ((-not (Test-Path -LiteralPath $ephemeralDll)) -or (-not (Test-Path -LiteralPath $ephemeralCc))) {
    if (Test-Path -LiteralPath $flutterBuildRoot) {
      Get-ChildItem -LiteralPath $flutterBuildRoot -Filter 'unpack_windows.stamp' -Recurse -ErrorAction SilentlyContinue |
        Remove-Item -Force -ErrorAction SilentlyContinue
    }
  }
}

$env:PROJECT_DIR = $effectiveDir
$env:FLUTTER_EPHEMERAL_DIR = Join-Path $effectiveDir 'windows\flutter\ephemeral'
$env:PACKAGE_CONFIG = Join-Path $effectiveDir '.dart_tool\package_config.json'

$toolBackend = Join-Path $env:FLUTTER_ROOT 'packages\flutter_tools\bin\tool_backend.bat'
& $toolBackend $TargetPlatform $BuildConfig
exit $LASTEXITCODE
