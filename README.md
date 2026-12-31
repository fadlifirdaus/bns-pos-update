# bns-pos-update

Repository manifest (`version.json`) dan script packaging/rilis GitHub Releases (ZIP AES-256) untuk:
- **POS & POS Admin** (folder `exe/` -> tag `v<pos.version>`, `admin-v<admin.version>`)
- **Tools** (`pos-updater.exe`, `udaya-setup.exe`, `udaya-import.exe` di folder `exe/` maupun `tools/` -> tag `tools-v<tools.updater.version>`)
- **XAMPP Installer** (folder `exe/` maupun `xampp/` -> tag `xampp-v<xampp.version>`)

## Alur Rilis

### Linux
```bash
# Mode interaktif (pilih target release: 1=POS, 2=Admin, 3=Tools, 4=XAMPP, A=Semua)
./update-hashes.sh && ./upload-release.sh

# Atau langsung tentukan target (mis. tools saja, atau pos,admin)
./upload-release.sh tools
./upload-release.sh pos,admin

git add version.json && git commit -m "chore: update version manifest" && git push
```

### Windows (PowerShell)
```powershell
.\update-hashes.ps1
# Mode interaktif (tampilkan jumlah file, ukuran MB, & peringatan jika ada XAMPP)
.\upload-release.ps1

# Atau langsung tentukan target (mis. tools saja, atau pos,admin)
.\upload-release.ps1 -Target tools
.\upload-release.ps1 -Target pos,admin

git add version.json && git commit -m "chore: update version manifest" && git push
```
