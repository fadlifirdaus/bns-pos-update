$ErrorActionPreference = "Stop"

$RepoRoot = $PSScriptRoot
$ZipDir   = Join-Path $RepoRoot "zip"
$JsonPath = Join-Path $RepoRoot "version.json"

if (-not (Get-Command "gh" -ErrorAction SilentlyContinue)) {
    throw "GitHub CLI (gh) belum terinstall. Jalankan: winget install --id GitHub.cli"
}

$manifest = Get-Content $JsonPath -Raw | ConvertFrom-Json
$posTag   = "v$($manifest.pos.version)"
$adminTag = "admin-v$($manifest.admin.version)"

function Upload-ToRelease {
    param (
        [string]$Tag,
        [string]$Title,
        [string[]]$Files
    )
    if ($Files.Count -eq 0) {
        Write-Host "[SKIP] Tidak ada file ZIP untuk $Tag" -ForegroundColor Yellow
        return
    }

    # Cek apakah release dengan tag ini sudah ada
    gh release view $Tag *> $null
    if ($LASTEXITCODE -eq 0) {
        Write-Host "[UPLOAD] Release $Tag sudah ada, meng-upload/menimpa aset..." -ForegroundColor Cyan
        gh release upload $Tag $Files --clobber
    } else {
        Write-Host "[CREATE] Membuat release baru $Tag & meng-upload aset..." -ForegroundColor Cyan
        gh release create $Tag $Files --title $Title --notes "Auto release $Title"
    }

    if ($LASTEXITCODE -ne 0) { throw "Gagal upload ke release $Tag" }
    Write-Host "[OK] Berhasil upload ke $Tag!" -ForegroundColor Green
}

$allZips  = Get-ChildItem -Path $ZipDir -Filter "*.zip" -File
$posZips  = @($allZips | Where-Object { $_.Name -notmatch "Admin" } | ForEach-Object { $_.FullName })
$adminZips = @($allZips | Where-Object { $_.Name -match "Admin" } | ForEach-Object { $_.FullName })

Upload-ToRelease -Tag $posTag   -Title "BNS UDAYA POS $posTag"         -Files $posZips
Upload-ToRelease -Tag $adminTag -Title "BNS UDAYA POS Admin $adminTag" -Files $adminZips