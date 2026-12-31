# bns-pos-update

Repository manifest (`version.json`) dan script packaging/rilis GitHub Releases (ZIP AES-256) untuk:
- **POS & POS Admin** (folder `exe/` -> tag `v<pos.version>`, `admin-v<admin.version>`)
- **Tools** (`pos-updater.exe`, `udaya-setup.exe`, `udaya-import.exe` di folder `exe/` maupun `tools/` -> tag `tools-v<tools.updater.version>`)
- **XAMPP Installer** (folder `exe/` maupun `xampp/` -> tag `xampp-v<xampp.version>`)

## Alur Rilis

### Linux
```bash
./update-hashes.sh && ./upload-release.sh && git add version.json && git commit -m "chore: update version manifest" && git push
```

### Windows (PowerShell)
```powershell
.\update-hashes.ps1
.\upload-release.ps1
git add version.json && git commit -m "chore: update version manifest" && git push
```
