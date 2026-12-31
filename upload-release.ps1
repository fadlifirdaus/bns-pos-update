param (
    [string]$Target = ""
)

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

function Format-GroupSummary {
    param ([string[]]$Files)
    if (-not $Files -or $Files.Count -eq 0) {
        return "0 file"
    }
    $totalBytes = 0
    foreach ($f in $Files) {
        $totalBytes += (Get-Item $f).Length
    }
    $mb = [math]::Round($totalBytes / 1MB, 2)
    return "$($Files.Count) file, $mb MB"
}

function Upload-ToRelease {
    param (
        [string]$Tag,
        [string]$Title,
        [string[]]$Files
    )
    if (-not $Files -or $Files.Count -eq 0) {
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

$allZips   = if (Test-Path $ZipDir) { Get-ChildItem -Path $ZipDir -Filter "*.zip" -File } else { @() }
$toolsZips = @($allZips | Where-Object { $_.Name.ToLower() -in @("pos-updater.zip", "udaya-setup.zip", "udaya-import.zip") } | ForEach-Object { $_.FullName })
$xamppZips = @($allZips | Where-Object { $_.Name -match "(?i)xampp" } | ForEach-Object { $_.FullName })
$adminZips = @($allZips | Where-Object { $_.Name -match "(?i)admin" -and $_.FullName -notin $toolsZips -and $_.FullName -notin $xamppZips } | ForEach-Object { $_.FullName })
$posZips   = @($allZips | Where-Object { $_.FullName -notin $toolsZips -and $_.FullName -notin $xamppZips -and $_.FullName -notin $adminZips } | ForEach-Object { $_.FullName })

$doPos   = $false
$doAdmin = $false
$doTools = $false
$doXampp = $false

function Parse-Selection {
    param ([string]$Raw)
    $cleaned = ($Raw -replace '\s+', '')
    if ([string]::IsNullOrEmpty($cleaned) -or $cleaned -eq "0") {
        Write-Host "[INFO] Upload dibatalkan." -ForegroundColor Yellow
        exit 0
    }

    foreach ($tok in ($cleaned -split ',')) {
        switch ($tok.ToLower()) {
            { $_ -in @("1", "pos") }   { $script:doPos   = $true }
            { $_ -in @("2", "admin") } { $script:doAdmin = $true }
            { $_ -in @("3", "tools") } { $script:doTools = $true }
            { $_ -in @("4", "xampp") } { $script:doXampp = $true }
            { $_ -in @("a", "all") }   {
                $script:doPos   = $true
                $script:doAdmin = $true
                $script:doTools = $true
                $script:doXampp = $true
            }
            default {
                throw "Pilihan tidak valid: '$tok'. Gunakan 1/pos, 2/admin, 3/tools, 4/xampp, A/all, atau 0 untuk batal."
            }
        }
    }
}

if ([string]::IsNullOrWhiteSpace($Target)) {
    Write-Host "========================================" -ForegroundColor Cyan
    Write-Host "   PILIH TARGET RELEASE (zip\)          " -ForegroundColor Cyan
    Write-Host "========================================" -ForegroundColor Cyan
    Write-Host ("  [1] POS       ({0,-14}) : {1}" -f $posTag,   (Format-GroupSummary -Files $posZips))
    Write-Host ("  [2] POS Admin ({0,-14}) : {1}" -f $adminTag, (Format-GroupSummary -Files $adminZips))
    Write-Host ("  [3] Tools     ({0,-14}) : {1}" -f $toolsTag, (Format-GroupSummary -Files $toolsZips))
    Write-Host ("  [4] XAMPP     ({0,-14}) : {1}" -f $xamppTag, (Format-GroupSummary -Files $xamppZips))
    Write-Host "  [A] Semua kategori"
    Write-Host "  [0] Batal"
    Write-Host "----------------------------------------"
    if ($xamppZips.Count -gt 0) {
        Write-Host "[PERINGATAN] Folder zip\ berisi installer XAMPP berukuran besar." -ForegroundColor Yellow
        Write-Host "             Pilih kategori spesifik (mis. 3 untuk Tools saja) agar tidak upload ulang file yang tidak berubah." -ForegroundColor Yellow
        Write-Host ""
    }
    $choice = Read-Host "Pilih target release (pisah koma mis. 1,3 | A = Semua | 0 = Batal)"
    Parse-Selection -Raw $choice
} else {
    Parse-Selection -Raw $Target
}

if ($doPos)   { Upload-ToRelease -Tag $posTag   -Title "BNS UDAYA POS $posTag"         -Files $posZips }
if ($doAdmin) { Upload-ToRelease -Tag $adminTag -Title "BNS UDAYA POS Admin $adminTag" -Files $adminZips }
if ($doTools) { Upload-ToRelease -Tag $toolsTag -Title "BNS UDAYA Tools $toolsTag"     -Files $toolsZips }
if ($doXampp) { Upload-ToRelease -Tag $xamppTag -Title "XAMPP Installer $xamppTag"     -Files $xamppZips }
