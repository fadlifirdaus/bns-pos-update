$ErrorActionPreference = "Stop"

# Konfigurasi path
$RepoRoot   = $PSScriptRoot
$ExeDir     = Join-Path $RepoRoot "exe"
$JsonPath   = Join-Path $RepoRoot "version.json"
$TempRoot   = Join-Path $env:TEMP "bns_pos_hash_temp"

# Cari lokasi 7z.exe
$7zPath = "7z"
if (-not (Get-Command $7zPath -ErrorAction SilentlyContinue)) {
    $default7z = "C:\Program Files\7-Zip\7z.exe"
    if (Test-Path $default7z) {
        $7zPath = $default7z
    } else {
        throw "7-Zip tidak ditemukan. Pastikan 7-Zip sudah terinstall di C:\Program Files\7-Zip\ atau ada di PATH."
    }
}

if (-not (Test-Path $ExeDir)) {
    throw "Folder 'exe' tidak ditemukan di: $ExeDir"
}

if (-not (Test-Path $JsonPath)) {
    throw "File 'version.json' tidak ditemukan di: $JsonPath"
}

# Baca version.json
$manifest = Get-Content $JsonPath -Raw | ConvertFrom-Json

# Bersihkan folder temp jika ada sisa sebelumnya
if (Test-Path $TempRoot) {
    Remove-Item $TempRoot -Recurse -Force
}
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

    if ($LASTEXITCODE -ne 0) {
        throw "Gagal mengekstrak $InstallerPath (exit code: $LASTEXITCODE)"
    }

    $targetFile = Get-ChildItem -Path $extractDir -Recurse -Filter $TargetExeName -File | Select-Object -First 1
    if (-not $targetFile) {
        throw "File '$TargetExeName' tidak ditemukan di dalam hasil ekstrak $(Split-Path $InstallerPath -Leaf)"
    }

    $hash = (Get-FileHash $targetFile.FullName -Algorithm SHA256).Hash
    Write-Host "  -> $TargetExeName : $hash" -ForegroundColor Green
    return $hash
}

try {
    $installers = Get-ChildItem -Path $ExeDir -Filter "*.exe" -File

    if ($installers.Count -eq 0) {
        Write-Host "[WARN] Tidak ada file .exe di dalam folder '$ExeDir'." -ForegroundColor Yellow
        exit 0
    }

    $updated = $false

    foreach ($file in $installers) {
        $name = $file.Name
        $isAdmin = $name -match "Admin"
        $is32    = $name -match "32Bit"
        $is64    = $name -match "64Bit"

        if (-not ($is32 -or $is64)) {
            Write-Host "[SKIP] Tidak bisa mendeteksi 32Bit/64Bit dari nama file: $name" -ForegroundColor Yellow
            continue
        }

        if ($isAdmin) {
            $hash = Get-ExtractedExeHash -InstallerPath $file.FullName -TargetExeName "BNSUDAYAPOSAdmin.exe" -SubFolder "admin_$(if($is32){'32'}else{'64'})"
            if ($is32) {
                $manifest.admin.sha256_32 = $hash
            } else {
                $manifest.admin.sha256_64 = $hash
            }
            $updated = $true
        } else {
            $hash = Get-ExtractedExeHash -InstallerPath $file.FullName -TargetExeName "BNSUDAYA.exe" -SubFolder "pos_$(if($is32){'32'}else{'64'})"
            if ($is32) {
                $manifest.pos.sha256_32 = $hash
            } else {
                $manifest.pos.sha256_64 = $hash
            }
            $updated = $true
        }
    }

    if ($updated) {
        # Simpan kembali version.json dengan format rapi (UTF-8 tanpa BOM)
        $jsonOutput = $manifest | ConvertTo-Json -Depth 5
        [System.IO.File]::WriteAllText($JsonPath, $jsonOutput + "`n", [System.Text.UTF8Encoding]::new($false))
        Write-Host "`n[SUKSES] version.json berhasil diperbarui!" -ForegroundColor Green
    } else {
        Write-Host "`n[INFO] Tidak ada perubahan pada version.json." -ForegroundColor Yellow
    }
}
finally {
    if (Test-Path $TempRoot) {
        Remove-Item $TempRoot -Recurse -Force
    }
}