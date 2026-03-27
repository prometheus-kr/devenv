# ═══════════════════════════════════════════════════════
#  DevEnv 백업 스크립트
#  사용법: .\backup.ps1 [-BackupDir <경로>]
# ═══════════════════════════════════════════════════════

param(
    [string]$BackupDir = "$PSScriptRoot\backups"
)

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

$timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
$tmpDir = Join-Path $BackupDir "_tmp_$timestamp"
$zipFile = Join-Path $BackupDir "devenv-backup-$timestamp.zip"

$volumes = @("postgres_data", "mariadb_data", "gitea_data", "nextcloud_data", "bookstack_data")
$projectName = (docker compose config --format json | ConvertFrom-Json).name

function Write-Step { param([string]$msg) Write-Host "▶ $msg" -ForegroundColor White }
function Write-OK { param([string]$msg) Write-Host "✓ $msg" -ForegroundColor Green }

Write-Host "`n═══════════════════════════════════════" -ForegroundColor Cyan
Write-Host "  DevEnv 백업 시작" -ForegroundColor Cyan
Write-Host "═══════════════════════════════════════`n" -ForegroundColor Cyan

# 0. 임시 디렉토리 생성
New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null

# 1. PostgreSQL 덤프 (실행 중 상태)
Write-Step "PostgreSQL 덤프..."
docker compose exec -T postgres pg_dumpall -U postgres > "$tmpDir\backup.sql"
Write-OK "PostgreSQL 덤프 완료 → backup.sql"

# 2. MariaDB 덤프 (실행 중 상태)
Write-Step "MariaDB 덤프..."
docker compose exec -T mariadb mysqldump -u root -p"$((Get-Content .env | Where-Object { $_ -match '^BOOKSTACK_DB_PASSWORD=' }) -replace 'BOOKSTACK_DB_PASSWORD=','')" --all-databases > "$tmpDir\bookstack.sql"
Write-OK "MariaDB 덤프 완료 → bookstack.sql"

# 3. 서비스 중지 (볼륨 일관성)
Write-Step "서비스 중지 (볼륨 일관성 보장)..."
docker compose stop
Write-OK "서비스 중지 완료"

# 4. 볼륨 tar 추출
foreach ($vol in $volumes) {
    $fullVol = "${projectName}_${vol}"
    Write-Step "볼륨 백업: $vol..."
    docker run --rm -v "${fullVol}:/data" -v "${tmpDir}:/backup" alpine tar cf "/backup/${vol}.tar" -C /data .
    Write-OK "$vol → ${vol}.tar"
}

# 5. Zip 압축
Write-Step "Zip 압축..."
Compress-Archive -Path "$tmpDir\*" -DestinationPath $zipFile -Force
Write-OK "압축 완료 → $zipFile"

# 6. 임시 디렉토리 삭제
Remove-Item -Path $tmpDir -Recurse -Force

# 7. 서비스 재개
Write-Step "서비스 재개..."
docker compose start
Write-OK "서비스 재개 완료"

# 8. 결과
$size = [math]::Round((Get-Item $zipFile).Length / 1MB, 1)
Write-Host "`n═══════════════════════════════════════" -ForegroundColor Green
Write-Host "  백업 완료!" -ForegroundColor Green
Write-Host "  파일: $zipFile" -ForegroundColor White
Write-Host "  크기: ${size} MB" -ForegroundColor White
Write-Host "═══════════════════════════════════════`n" -ForegroundColor Green
