$ErrorActionPreference = "Stop"

$RepoRoot = $PSScriptRoot
$ExeDir   = Join-Path $RepoRoot "exe"
$ZipDir   = Join-Path $RepoRoot "zip"
$EnvPath  = Join-Path $RepoRoot ".env"
$JsonPath = Join-Path $RepoRoot "version.json"
$TempRoot = Join-Path $env:TEMP "bns_pos_hash_temp"

# Baca ARCHIVE_PASSWORD dari .env
if (-not (Test-Path $EnvPath)) {
    throw "File '.env' tidak ditemukan di: $EnvPath"
}
$ArchivePassword = ""
foreach ($line in Get-Content $EnvPath) {
    $trimmed = $line.Trim()
    if ($trimmed -eq "" -or $trimmed.StartsWith("#")) { continue }
    $parts = $trimmed -split "=", 2
    if ($parts.Length -eq 2 -and $parts[0].Trim() -eq "ARCHIVE_PASSWORD") {
        $ArchivePassword = $parts[1].Trim().Trim('"').Trim("'")
        break
    }
}
if ([string]::IsNullOrWhiteSpace($ArchivePassword)) {
    throw "ARCHIVE_PASSWORD kosong atau tidak ditemukan di dalam .env"
}

# Cari 7z.exe
$7zPath = "7z"
if (-not (Get-Command $7zPath -ErrorAction SilentlyContinue)) {
    $default7z = "C:\Program Files\7-Zip\7z.exe"
    if (Test-Path $default7z) {
        $7zPath = $default7z
    } else {
        throw "7-Zip tidak ditemukan. Pastikan 7-Zip terinstall atau ada di PATH."
    }
}

if (-not (Test-Path $ExeDir))   { throw "Folder 'exe' tidak ditemukan di: $ExeDir" }
if (-not (Test-Path $JsonPath)) { throw "File 'version.json' tidak ditemukan di: $JsonPath" }

if (-not (Test-Path $ZipDir)) {
    New-Item -ItemType Directory -Path $ZipDir | Out-Null
}

$manifest = Get-Content $JsonPath -Raw | ConvertFrom-Json

if (Test-Path $TempRoot) { Remove-Item $TempRoot -Recurse -Force }
New-Item -ItemType Directory -Path $TempRoot | Out-Null

function Get-ExtractedExeHash {
    param (
        [string]$InstallerPath,
        [string]$TargetExeName,
        [string]$SubFolder
    )
    $extractDir = Join-Path $TempRoot $SubFolder
    New-Item -ItemType Directory -Path $extractDir | Out-Null

    Write-Host "[EXTRACT] $(Split-Path $InstallerPath -Leaf)..." -ForegroundColor Cyan
    & $7zPath x $InstallerPath "-o$extractDir" -y | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Gagal mengekstrak $InstallerPath" }

    $targetFile = Get-ChildItem -Path $extractDir -Recurse -Filter $TargetExeName -File | Select-Object -First 1
    if (-not $targetFile) { throw "File '$TargetExeName' tidak ditemukan di dalam $(Split-Path $InstallerPath -Leaf)" }

    $hash = (Get-FileHash $targetFile.FullName -Algorithm SHA256).Hash
    Write-Host "  -> $TargetExeName : $hash" -ForegroundColor Green
    return $hash
}

function New-EncryptedZip {
    param (
        [string]$InstallerPath,
        [string]$OutDir,
        [string]$Password
    )
    $baseName = [System.IO.Path]::GetFileNameWithoutExtension($InstallerPath)
    $safeName = ($baseName -replace '\s+', '.') + ".zip"
    $zipPath  = Join-Path $OutDir $safeName

    if (Test-Path $zipPath) { Remove-Item $zipPath -Force }

    Write-Host "[ZIP] Membuat $safeName (AES-256)..." -ForegroundColor Cyan
    & $7zPath a -tzip -mem=AES256 "-p$Password" $zipPath $InstallerPath | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Gagal membuat ZIP untuk $InstallerPath" }
    Write-Host "  -> Tersimpan di: zip\$safeName" -ForegroundColor Green
}

try {
    $installers = Get-ChildItem -Path $ExeDir -Filter "*.exe" -File
    if ($installers.Count -eq 0) {
        Write-Host "[WARN] Tidak ada file .exe di dalam folder '$ExeDir'." -ForegroundColor Yellow
        exit 0
    }

    $updated = $false
    foreach ($file in $installers) {
        $name    = $file.Name
        $isAdmin = $name -match "Admin"
        $is32    = $name -match "32Bit"
        $is64    = $name -match "64Bit"

        if (-not ($is32 -or $is64)) {
            Write-Host "[SKIP] Tidak bisa mendeteksi 32Bit/64Bit dari nama file: $name" -ForegroundColor Yellow
            continue
        }

        if ($isAdmin) {
            $hash = Get-ExtractedExeHash -InstallerPath $file.FullName -TargetExeName "BNSUDAYAPOSAdmin.exe" -SubFolder "admin_$(if($is32){'32'}else{'64'})"
            if ($is32) { $manifest.admin.sha256_32 = $hash } else { $manifest.admin.sha256_64 = $hash }
        } else {
            $hash = Get-ExtractedExeHash -InstallerPath $file.FullName -TargetExeName "BNSUDAYA.exe" -SubFolder "pos_$(if($is32){'32'}else{'64'})"
            if ($is32) { $manifest.pos.sha256_32 = $hash } else { $manifest.pos.sha256_64 = $hash }
        }

        New-EncryptedZip -InstallerPath $file.FullName -OutDir $ZipDir -Password $ArchivePassword
        $updated = $true
    }

    if ($updated) {
        $jsonOutput = $manifest | ConvertTo-Json -Depth 5
        [System.IO.File]::WriteAllText($JsonPath, $jsonOutput + "`n", [System.Text.UTF8Encoding]::new($false))
        Write-Host "`n[SUKSES] version.json diperbarui & semua ZIP ber-password siap di folder 'zip\'!" -ForegroundColor Green
    }
}
finally {
    if (Test-Path $TempRoot) { Remove-Item $TempRoot -Recurse -Force }
}