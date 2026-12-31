$ErrorActionPreference = "Stop"

$RepoRoot  = $PSScriptRoot
$ExeDir    = Join-Path $RepoRoot "exe"
$ToolsDir  = Join-Path $RepoRoot "tools"
$XamppDir  = Join-Path $RepoRoot "xampp"
$ZipDir    = Join-Path $RepoRoot "zip"
$EnvPath   = Join-Path $RepoRoot ".env"
$JsonPath  = Join-Path $RepoRoot "version.json"
$TempRoot  = Join-Path $env:TEMP "bns_pos_hash_temp"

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

$7zPath = "7z"
if (-not (Get-Command $7zPath -ErrorAction SilentlyContinue)) {
    $default7z = "C:\Program Files\7-Zip\7z.exe"
    if (Test-Path $default7z) {
        $7zPath = $default7z
    } else {
        throw "7-Zip tidak ditemukan. Pastikan 7-Zip terinstall atau ada di PATH."
    }
}

if (-not (Test-Path $JsonPath)) { throw "File 'version.json' tidak ditemukan di: $JsonPath" }
if (-not (Test-Path $ZipDir)) {
    New-Item -ItemType Directory -Path $ZipDir | Out-Null
}

$manifest = Get-Content $JsonPath -Raw | ConvertFrom-Json

if (Test-Path $TempRoot) { Remove-Item $TempRoot -Recurse -Force }
New-Item -ItemType Directory -Path $TempRoot | Out-Null

function Get-DirectExeHash {
    param ([string]$ExePath)
    $hash = (Get-FileHash $ExePath -Algorithm SHA256).Hash
    Write-Host "  -> $(Split-Path $ExePath -Leaf) : $hash" -ForegroundColor Green
    return $hash
}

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
    return $safeName
}

function Process-ToolFile {
    param ([System.IO.FileInfo]$File)
    $toolsVer = $manifest.tools.updater.version
    if ([string]::IsNullOrWhiteSpace($toolsVer)) { $toolsVer = "1.1.0" }
    $nameLower = $File.Name.ToLower()
    $hash = Get-DirectExeHash -ExePath $File.FullName
    $zipName = New-EncryptedZip -InstallerPath $File.FullName -OutDir $ZipDir -Password $ArchivePassword
    $url = "https://github.com/fadlifirdaus/bns-pos-update/releases/download/tools-v$toolsVer/$zipName"

    switch ($nameLower) {
        "pos-updater.exe" {
            $manifest.tools.updater.sha256 = $hash
            $manifest.tools.updater.url    = $url
            $script:updated = $true
        }
        "udaya-setup.exe" {
            $manifest.tools.setup.sha256 = $hash
            $manifest.tools.setup.url    = $url
            $script:updated = $true
        }
        "udaya-import.exe" {
            $manifest.tools.import.sha256 = $hash
            $manifest.tools.import.url    = $url
            $script:updated = $true
        }
        default {
            Write-Host "[SKIP] Tool tidak dikenal: $($File.Name)" -ForegroundColor Yellow
        }
    }
}

function Process-XamppFile {
    param ([System.IO.FileInfo]$File)
    $nameLower = $File.Name.ToLower()
    $is64 = ($nameLower -match "x64|64bit|-64-")
    $is32 = ($nameLower -match "x86|32bit|-32-")

    if (-not ($is64 -or $is32)) {
        Write-Host "[SKIP] Tidak bisa mendeteksi arsitektur (x64/x86) XAMPP dari nama file: $($File.Name)" -ForegroundColor Yellow
        return
    }

    $xamppVer = $manifest.xampp.version
    if ([string]::IsNullOrWhiteSpace($xamppVer)) { $xamppVer = "8.6.1" }
    $hash = Get-DirectExeHash -ExePath $File.FullName
    $zipName = New-EncryptedZip -InstallerPath $File.FullName -OutDir $ZipDir -Password $ArchivePassword
    $url = "https://github.com/fadlifirdaus/bns-pos-update/releases/download/xampp-v$xamppVer/$zipName"

    if ($is64) {
        $manifest.xampp.sha256_64 = $hash
        $manifest.xampp.url_64    = $url
    } else {
        $manifest.xampp.sha256_32 = $hash
        $manifest.xampp.url_32    = $url
    }
    $script:updated = $true
}

try {
    $script:updated = $false

    # 1. Folder exe/ (POS, Admin, atau sekaligus tools & XAMPP)
    if (Test-Path $ExeDir) {
        $installers = Get-ChildItem -Path $ExeDir -Filter "*.exe" -File
        foreach ($file in $installers) {
            $name      = $file.Name
            $nameLower = $name.ToLower()

            if ($nameLower -in @("pos-updater.exe", "udaya-setup.exe", "udaya-import.exe")) {
                Process-ToolFile -File $file
                continue
            }
            if ($nameLower -match "xampp") {
                Process-XamppFile -File $file
                continue
            }

            $isAdmin = $name -match "Admin"
            $is32    = $name -match "32Bit"
            $is64    = $name -match "64Bit"

            if (-not ($is32 -or $is64)) {
                Write-Host "[SKIP] Tidak bisa mendeteksi 32Bit/64Bit dari nama file: $name" -ForegroundColor Yellow
                continue
            }

            $zipName = New-EncryptedZip -InstallerPath $file.FullName -OutDir $ZipDir -Password $ArchivePassword
            if ($isAdmin) {
                $adminVer = $manifest.admin.version
                $url = "https://github.com/fadlifirdaus/bns-pos-update/releases/download/admin-v$adminVer/$zipName"
                $hash = Get-ExtractedExeHash -InstallerPath $file.FullName -TargetExeName "BNSUDAYAPOSAdmin.exe" -SubFolder "admin_$(if($is32){'32'}else{'64'})"
                if ($is32) {
                    $manifest.admin.sha256_32 = $hash
                    $manifest.admin.url_32    = $url
                } else {
                    $manifest.admin.sha256_64 = $hash
                    $manifest.admin.url_64    = $url
                }
            } else {
                $posVer = $manifest.pos.version
                $url = "https://github.com/fadlifirdaus/bns-pos-update/releases/download/v$posVer/$zipName"
                $hash = Get-ExtractedExeHash -InstallerPath $file.FullName -TargetExeName "BNSUDAYA.exe" -SubFolder "pos_$(if($is32){'32'}else{'64'})"
                if ($is32) {
                    $manifest.pos.sha256_32 = $hash
                    $manifest.pos.url_32    = $url
                } else {
                    $manifest.pos.sha256_64 = $hash
                    $manifest.pos.url_64    = $url
                }
            }

            $script:updated = $true
        }
    }

    # 2. Tools (folder tools/)
    if (Test-Path $ToolsDir) {
        $toolFiles = Get-ChildItem -Path $ToolsDir -Filter "*.exe" -File
        foreach ($file in $toolFiles) {
            Process-ToolFile -File $file
        }
    }

    # 3. XAMPP installer (folder xampp/)
    if (Test-Path $XamppDir) {
        $xamppFiles = Get-ChildItem -Path $XamppDir -Filter "*.exe" -File
        foreach ($file in $xamppFiles) {
            Process-XamppFile -File $file
        }
    }

    if ($script:updated) {
        $jsonOutput = $manifest | ConvertTo-Json -Depth 6
        [System.IO.File]::WriteAllText($JsonPath, $jsonOutput + "`n", [System.Text.UTF8Encoding]::new($false))
        Write-Host "`n[SUKSES] version.json diperbarui & semua ZIP ber-password siap di folder 'zip\'!" -ForegroundColor Green
    } else {
        Write-Host "[WARN] Tidak ada file .exe yang diproses di folder exe\, tools\, atau xampp\." -ForegroundColor Yellow
    }
}
finally {
    if (Test-Path $TempRoot) { Remove-Item $TempRoot -Recurse -Force }
}
