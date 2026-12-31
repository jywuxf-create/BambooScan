# One-command sync: commit all changes and push to Gitee + GitHub.
# Usage: powershell -ExecutionPolicy Bypass -File sync.ps1 "commit message"
param([string]$Message = 'update PageStraighten')

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$git = Join-Path $root '_tools\mingit\cmd\git.exe'
if (-not (Test-Path $git)) { $git = 'git' }

Push-Location $root
try {
  & $git add -A
  $st = & $git status --porcelain
  if ($st) {
    & $git commit -m $Message
    if ($LASTEXITCODE -ne 0) { throw 'commit failed' }
  } else {
    Write-Host 'nothing to commit'
  }
  & $git push origin main
  if ($LASTEXITCODE -ne 0) { throw 'push gitee failed' }
  & $git push github main
  if ($LASTEXITCODE -ne 0) { throw 'push github failed' }
  & $git push origin --tags
  & $git push github --tags
  Write-Host 'synced: gitee + github'
} finally {
  Pop-Location
}
