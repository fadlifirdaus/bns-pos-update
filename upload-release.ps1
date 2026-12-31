$ErrorActionPreference = "Stop"

$RepoRoot = $PSScriptRoot
$ZipDir   = Join-Path $RepoRoot "zip"
$JsonPath = Join-Path $RepoRoot "version.json"

if (-not (Get-Command "gh" -ErrorAction SilentlyContinue)) {
    throw "GitHub CLI (gh) belum terinstall. Jalankan: winget install --id GitHub.cli"
}

$manifest  = Get-Content $JsonPath -Raw | ConvertFrom-Json
$posTag    = "v$($manifest.pos.version)"
$adminTag  = "admin-v$($manifest.admin.version)"
$toolsVer  = if ($manifest.tools -and $manifest.tools.updater.version) { $manifest.tools.updater.version } else { "1.1.0" }
$xamppVer  = if ($manifest.xampp -and $manifest.xampp.version) { $manifest.xampp.version } else { "8.6.1" }
$toolsTag  = "tools-v$toolsVer"
$xamppTag  = "xampp-v$xamppVer"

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

$allZips   = Get-ChildItem -Path $ZipDir -Filter "*.zip" -File
$toolsZips = @($allZips | Where-Object { $_.Name.ToLower() -in @("pos-updater.zip", "udaya-setup.zip", "udaya-import.zip") } | ForEach-Object { $_.FullName })
$xamppZips = @($allZips | Where-Object { $_.Name -match "(?i)xampp" } | ForEach-Object { $_.FullName })
$adminZips = @($allZips | Where-Object { $_.Name -match "(?i)admin" -and $_.FullName -notin $toolsZips -and $_.FullName -notin $xamppZips } | ForEach-Object { $_.FullName })
$posZips   = @($allZips | Where-Object { $_.FullName -notin $toolsZips -and $_.FullName -notin $xamppZips -and $_.FullName -notin $adminZips } | ForEach-Object { $_.FullName })

Upload-ToRelease -Tag $posTag   -Title "BNS UDAYA POS $posTag"         -Files $posZips
Upload-ToRelease -Tag $adminTag -Title "BNS UDAYA POS Admin $adminTag" -Files $adminZips
Upload-ToRelease -Tag $toolsTag -Title "BNS UDAYA Tools $toolsTag"     -Files $toolsZips
Upload-ToRelease -Tag $xamppTag -Title "XAMPP Installer $xamppTag"     -Files $xamppZips
