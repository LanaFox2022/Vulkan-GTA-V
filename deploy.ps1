#Requires -Version 5.1

$ErrorActionPreference = "Stop"

Write-Host "=== GTA V Windows ADB Deployer (v3) ===" -ForegroundColor Yellow

$ObbDir      = "/sdcard/Android/obb/com.algoartist.gta5native.dev"
$DownloadDir = Join-Path $env:USERPROFILE "Downloads"
$RepoSlug    = "AlgoArtist06/Vulkan-GTA-V"
$Headers     = @{ "User-Agent" = "GTA5-Windows-ADB-Deployer" }

function Read-PathInput {
    param(
        [string]$PromptText,
        [string]$DefaultPath,
        [switch]$AllowEmpty
    )
    $label = if ([string]::IsNullOrWhiteSpace($DefaultPath)) { "<auto-pull latest from GitHub if blank>" } else { $DefaultPath }
    $userInput = Read-Host "$PromptText [$label]"
    $cleaned = $userInput.Trim().Trim('"').Trim("'")
    if ([string]::IsNullOrWhiteSpace($cleaned)) {
        if ($AllowEmpty) { return "" }
        return $DefaultPath
    }
    return $cleaned
}

function Find-SevenZip {
    $candidates = @(
        "C:\Program Files\7-Zip\7z.exe",
        "C:\Program Files (x86)\7-Zip\7z.exe"
    )
    $found = $candidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if ($found) { return $found }

    $cmd = Get-Command 7z -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }

    return $null
}

function Expand-ArchiveSmart {
    param(
        [string]$ArchivePath,
        [string]$DestinationPath,
        [string]$SevenZipPath
    )
    New-Item -ItemType Directory -Force -Path $DestinationPath | Out-Null
    if ($SevenZipPath) {
        & $SevenZipPath x "$ArchivePath" "-o$DestinationPath" -y
        if ($LASTEXITCODE -ne 0) {
            throw "7-Zip failed extracting '$ArchivePath'."
        }
    } else {
        Write-Host "7-Zip not found; using Expand-Archive fallback..." -ForegroundColor Yellow
        Expand-Archive -LiteralPath "$ArchivePath" -DestinationPath "$DestinationPath" -Force
    }
}

function Get-LatestReleaseData {
    param([string]$Slug)
    try {
        return Invoke-RestMethod -Uri "https://api.github.com/repos/$Slug/releases/latest" -Headers $Headers
    } catch {
        Write-Host "Note: Could not query latest release API ($($_.Exception.Message))." -ForegroundColor Yellow
        return $null
    }
}

function Download-ReleaseAssetByPattern {
    param(
        $ReleaseObj,
        [string]$Pattern,
        [string]$OutFile
    )
    if (-not $ReleaseObj -or -not $ReleaseObj.assets) { return $false }
    $asset = $ReleaseObj.assets | Where-Object { $_.name -match $Pattern } | Select-Object -First 1
    if (-not $asset) { return $false }
    Write-Host "Downloading $($asset.name) from release $($ReleaseObj.tag_name)..." -ForegroundColor Cyan
    Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $OutFile -Headers $Headers
    return (Test-Path -LiteralPath $OutFile)
}

# --- Ensure 7-Zip is available (auto-install via winget if needed) ---
$SevenZip = Find-SevenZip
if (-not $SevenZip) {
    Write-Host "`n7-Zip not found. Attempting to install via winget..." -ForegroundColor Yellow
    if (Get-Command winget -ErrorAction SilentlyContinue) {
        winget install -e --id 7zip.7zip --accept-package-agreements --accept-source-agreements
        if ($LASTEXITCODE -eq 0) {
            $machinePath = [System.Environment]::GetEnvironmentVariable("Path", "Machine")
            $userPath    = [System.Environment]::GetEnvironmentVariable("Path", "User")
            $env:Path    = "$machinePath;$userPath"
            $SevenZip    = Find-SevenZip
        }
    }
    if ($SevenZip) {
        Write-Host "✓ Installed 7-Zip ($SevenZip)." -ForegroundColor Green
    } else {
        Write-Host "Could not install 7-Zip automatically; will use Expand-Archive fallback if needed." -ForegroundColor Yellow
    }
}

# --- Pull and extract latest archive from original repo ---
$RepoWorkDir    = Join-Path $DownloadDir "vulkan_gta5_repo_latest"
$RepoExtractDir = Join-Path $RepoWorkDir "extracted"
New-Item -ItemType Directory -Force -Path $RepoWorkDir | Out-Null

Write-Host "`n[0/4] Pulling latest archive from $RepoSlug..." -ForegroundColor Yellow
$LatestRelease = Get-LatestReleaseData -Slug $RepoSlug
$downloadedZip = $null

if ($LatestRelease -and $LatestRelease.zipball_url) {
    $downloadedZip = Join-Path $RepoWorkDir "latest-release.zip"
    Write-Host "Downloading latest release source ZIP ($($LatestRelease.tag_name))..." -ForegroundColor Cyan
    Invoke-WebRequest -Uri $LatestRelease.zipball_url -OutFile $downloadedZip -Headers $Headers
} else {
    $downloadedZip = Join-Path $RepoWorkDir "Vulkan-GTA-V-main.zip"
    Write-Host "Downloading latest 'main' branch ZIP from $RepoSlug..." -ForegroundColor Cyan
    Invoke-WebRequest -Uri "https://github.com/$RepoSlug/archive/refs/heads/main.zip" -OutFile $downloadedZip -Headers $Headers
}

if (Test-Path -LiteralPath $RepoExtractDir) {
    Remove-Item -LiteralPath $RepoExtractDir -Recurse -Force
}
Write-Host "Extracting latest repo ZIP to '$RepoExtractDir'..." -ForegroundColor Yellow
Expand-ArchiveSmart -ArchivePath $downloadedZip -DestinationPath $RepoExtractDir -SevenZipPath $SevenZip
Write-Host "✓ Extracted latest repo archive to '$RepoExtractDir'." -ForegroundColor Green

# --- Prompt for required game/patch files ---
Write-Host "`nEnter file paths (leave APK or Patches blank to pull latest from GitHub):" -ForegroundColor Cyan
$GameZip  = Read-PathInput -PromptText "Shader / Game ZIP path (GTA5Webport.zip)" -DefaultPath (Join-Path $DownloadDir "GTA5Webport.zip")
$ApkFile  = Read-PathInput -PromptText "APK file path (GTA-V.apk)" -DefaultPath "" -AllowEmpty
$PatchZip = Read-PathInput -PromptText "Patches ZIP path (GTA-V-native-patches.zip)" -DefaultPath "" -AllowEmpty

if (-not (Test-Path -LiteralPath $GameZip)) {
    Write-Host "Error: Required game/shader ZIP not found: $GameZip" -ForegroundColor Red
    exit 1
}

# Resolve APK if not set or not found locally
if ([string]::IsNullOrWhiteSpace($ApkFile) -or -not (Test-Path -LiteralPath $ApkFile)) {
    $PulledApk = Join-Path $RepoWorkDir "GTA-V.apk"
    $gotApk = Download-ReleaseAssetByPattern -ReleaseObj $LatestRelease -Pattern "\.apk$" -OutFile $PulledApk
    if (-not $gotApk) {
        $foundApkInRepo = Get-ChildItem -Path $RepoExtractDir -Recurse -Filter "*.apk" -File | Select-Object -First 1 -ExpandProperty FullName
        if ($foundApkInRepo) {
            $ApkFile = $foundApkInRepo
        } else {
            $fallbackApk = Join-Path $DownloadDir "GTA-V.apk"
            if (Test-Path -LiteralPath $fallbackApk) { $ApkFile = $fallbackApk }
        }
    } else {
        $ApkFile = $PulledApk
    }
}

if ([string]::IsNullOrWhiteSpace($ApkFile) -or -not (Test-Path -LiteralPath $ApkFile)) {
    Write-Host "Error: Could not locate or download GTA-V.apk." -ForegroundColor Red
    exit 1
}

# Resolve Patches ZIP if not set or not found locally
if ([string]::IsNullOrWhiteSpace($PatchZip) -or -not (Test-Path -LiteralPath $PatchZip)) {
    $PulledPatch = Join-Path $RepoWorkDir "GTA-V-native-patches.zip"
    $gotPatch = Download-ReleaseAssetByPattern -ReleaseObj $LatestRelease -Pattern "patch.*\.zip$" -OutFile $PulledPatch
    if (-not $gotPatch) {
        $foundPatchInRepo = Get-ChildItem -Path $RepoExtractDir -Recurse -Filter "*patch*.zip" -File | Select-Object -First 1 -ExpandProperty FullName
        if ($foundPatchInRepo) {
            $PatchZip = $foundPatchInRepo
        } else {
            $fallbackPatch = Join-Path $DownloadDir "GTA-V-native-patches.zip"
            if (Test-Path -LiteralPath $fallbackPatch) { $PatchZip = $fallbackPatch }
        }
    } else {
        $PatchZip = $PulledPatch
    }
}

$TempExtract = Join-Path (Split-Path -Parent $GameZip) "gta5_extracted"

# 1. Extract Game ZIP (Skip if already done to save time)
$offlineDir = Join-Path $TempExtract "playgta5-offline"
if (-not (Test-Path -LiteralPath $offlineDir)) {
    Write-Host "`n[1/4] Extracting game ZIP (This takes a while)..." -ForegroundColor Yellow
    Expand-ArchiveSmart -ArchivePath $GameZip -DestinationPath $TempExtract -SevenZipPath $SevenZip
} else {
    Write-Host "`nExtraction already complete. Skipping to move..." -ForegroundColor Green
}

# 2. Find and Push
Write-Host "`n[2/4] Locating data/shaders and pushing to OBB..." -ForegroundColor Yellow
$dataDir    = Get-ChildItem -Path $TempExtract -Directory -Recurse -Filter "data"    | Select-Object -First 1 -ExpandProperty FullName
$shadersDir = Get-ChildItem -Path $TempExtract -Directory -Recurse -Filter "shaders" | Select-Object -First 1 -ExpandProperty FullName

if ([string]::IsNullOrWhiteSpace($dataDir) -or [string]::IsNullOrWhiteSpace($shadersDir)) {
    Write-Host "Error: Could not locate data or shaders folders." -ForegroundColor Red
    exit 1
}

adb shell "mkdir -p '$ObbDir'"
adb push "$dataDir" "$ObbDir/"
adb push "$shadersDir" "$ObbDir/"

# Clean up temp folder
Remove-Item -LiteralPath $TempExtract -Recurse -Force

# Verify
$fileCount = (adb shell "find '$ObbDir' -type f | wc -l" | Out-String).Trim()
Write-Host "Found $fileCount files in OBB." -ForegroundColor Green

# 3. Install APK (Using /data/local/tmp)
Write-Host "`n[3/4] Installing APK via /data/local/tmp..." -ForegroundColor Yellow
adb push "$ApkFile" /data/local/tmp/GTA-V.apk
adb shell "pm install -r /data/local/tmp/GTA-V.apk"

# 4. Apply Patches
Write-Host "`n[4/4] Applying Native Patches..." -ForegroundColor Yellow
if (-not [string]::IsNullOrWhiteSpace($PatchZip) -and (Test-Path -LiteralPath $PatchZip)) {
    $PatchExtractDir = Join-Path $RepoWorkDir "patches_extracted"
    if (Test-Path -LiteralPath $PatchExtractDir) {
        Remove-Item -LiteralPath $PatchExtractDir -Recurse -Force
    }
    Expand-ArchiveSmart -ArchivePath $PatchZip -DestinationPath $PatchExtractDir -SevenZipPath $SevenZip
    Get-ChildItem -Path $PatchExtractDir | ForEach-Object {
        adb push $_.FullName "$ObbDir/"
    }
    Write-Host "✓ Applied patches from '$PatchZip'." -ForegroundColor Green
} else {
    Write-Host "No patch ZIP available or found; skipping patch step." -ForegroundColor Yellow
}

Write-Host "`n=== ALL DONE! ===" -ForegroundColor Green
Write-Host "Try launching the game now!"