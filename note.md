windows:
.\update-hashes.ps1
.\upload-release.ps1
git add version.json && git commit -m "chore: update version manifest" && git push

linux:
./update-hashes.sh && ./upload-release.sh && git add version.json && git commit -m "chore: update version manifest" && git push