$ErrorActionPreference = 'Stop'

$key = 'D:\Documents\Azure\fif002.pem'
$server = 'fif@13.70.4.164'
$installer = 'D:\Documents\Chat-now\web\downloads\Chat-now-Setup-0.2.1.exe'
$remoteTmp = '/opt/fif-im/web/downloads/Chat-now-Setup-0.2.1.exe.tmp'
$remote = '/opt/fif-im/web/downloads/Chat-now-Setup-0.2.1.exe'

if (-not (Test-Path -LiteralPath $installer)) {
    throw "Installer not found: $installer"
}

$backup = ssh -i $key -o StrictHostKeyChecking=no $server @'
set -e
backup=/opt/fif-im/backups/web-setup-021-retry-$(date +%Y%m%d-%H%M%S)
mkdir -p "$backup/downloads" "$backup/assets"
cp /opt/fif-im/web/index.html "$backup/index.html" 2>/dev/null || true
cp /opt/fif-im/web/assets/styles.css "$backup/assets/styles.css" 2>/dev/null || true
cp /opt/fif-im/web/downloads/latest.json "$backup/downloads/latest.json" 2>/dev/null || true
cp /opt/fif-im/web/downloads/Chat-now-Setup-0.2.0.exe "$backup/downloads/Chat-now-Setup-0.2.0.exe" 2>/dev/null || true
cp /opt/fif-im/web/downloads/Chat-now-Setup-0.2.1.exe "$backup/downloads/Chat-now-Setup-0.2.1.exe" 2>/dev/null || true
echo "$backup"
'@

scp -i $key -o StrictHostKeyChecking=no 'D:\Documents\Chat-now\web\index.html' "${server}:/opt/fif-im/web/index.html"
scp -i $key -o StrictHostKeyChecking=no 'D:\Documents\Chat-now\web\assets\styles.css' "${server}:/opt/fif-im/web/assets/styles.css"
scp -i $key -o StrictHostKeyChecking=no 'D:\Documents\Chat-now\web\downloads\latest.json' "${server}:/opt/fif-im/web/downloads/latest.json"

ssh -i $key -o StrictHostKeyChecking=no $server "rm -f $remoteTmp"
scp -C -i $key -o StrictHostKeyChecking=no $installer "${server}:$remoteTmp"

$localHash = (Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash.ToLowerInvariant()
$localSize = (Get-Item -LiteralPath $installer).Length
$remoteInfo = ssh -i $key -o StrictHostKeyChecking=no $server "set -e; stat -c %s $remoteTmp; sha256sum $remoteTmp | awk '{print `$1}'"
$remoteLines = $remoteInfo -split "`n" | Where-Object { $_.Trim() }
$remoteSize = [int64]$remoteLines[0].Trim()
$remoteHash = $remoteLines[1].Trim().ToLowerInvariant()

if ($remoteSize -ne $localSize -or $remoteHash -ne $localHash) {
    throw "Installer verification failed: local $localSize/$localHash remote $remoteSize/$remoteHash"
}

ssh -i $key -o StrictHostKeyChecking=no $server "mv $remoteTmp $remote; rm -f /opt/fif-im/web/downloads/Chat-now-Setup-0.2.0.exe"

Write-Host "Backup: $backup"
Write-Host "Published: $remote"
Write-Host "Size: $localSize"
Write-Host "SHA256: $localHash"
