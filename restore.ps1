# ═══════════════════════════════════════════════════════
#  DevEnv 복원 스크립트
#  사용법: .\restore.ps1 -File <zip경로>
#          .\restore.ps1              (최근 백업 목록에서 선택)
# ═══════════════════════════════════════════════════════

param(
    [string]$File
)

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

$volumes = @("postgres_data", "mariadb_data", "gitea_data", "nextcloud_data", "bookstack_data")
$projectName = (docker compose config --format json 2>$null | ConvertFrom-Json).name
if (-not $projectName) { $projectName = "devenv" }

function Write-Step { param([string]$msg) Write-Host "▶ $msg" -ForegroundColor White }
function Write-OK { param([string]$msg) Write-Host "✓ $msg" -ForegroundColor Green }

# ─── 1. 백업 파일 선택 ───
if (-not $File) {
    $backupDir = "$PSScriptRoot\backups"
    if (-not (Test-Path $backupDir)) {
        Write-Host "✗ backups/ 디렉토리가 없습니다." -ForegroundColor Red
        exit 1
    }
    $zips = Get-ChildItem "$backupDir\devenv-backup-*.zip" | Sort-Object LastWriteTime -Descending
    if ($zips.Count -eq 0) {
        Write-Host "✗ backups/ 에 백업 파일이 없습니다." -ForegroundColor Red
        exit 1
    }
    Write-Host "`n사용 가능한 백업:" -ForegroundColor Cyan
    for ($i = 0; $i -lt [Math]::Min($zips.Count, 10); $i++) {
        $size = [math]::Round($zips[$i].Length / 1MB, 1)
        Write-Host "  [$($i+1)] $($zips[$i].Name) (${size} MB)" -ForegroundColor White
    }
    $choice = Read-Host "`n번호 선택"
    $idx = [int]$choice - 1
    if ($idx -lt 0 -or $idx -ge $zips.Count) {
        Write-Host "✗ 잘못된 선택입니다." -ForegroundColor Red
        exit 1
    }
    $File = $zips[$idx].FullName
}

if (-not (Test-Path $File)) {
    Write-Host "✗ 파일을 찾을 수 없습니다: $File" -ForegroundColor Red
    exit 1
}

# ─── 2. 확인 프롬프트 ───
Write-Host "`n⚠  경고: 기존 모든 데이터가 백업 내용으로 대체됩니다!" -ForegroundColor Red
Write-Host "  복원 파일: $File" -ForegroundColor White
$confirm = Read-Host "정말 복원하시겠습니까? (yes 입력)"
if ($confirm -ne "yes") {
    Write-Host "취소되었습니다." -ForegroundColor Yellow
    exit 0
}

Write-Host "`n═══════════════════════════════════════" -ForegroundColor Cyan
Write-Host "  DevEnv 복원 시작" -ForegroundColor Cyan
Write-Host "═══════════════════════════════════════`n" -ForegroundColor Cyan

# ─── 3. 기존 환경 정리 ───
Write-Step "기존 컨테이너 및 볼륨 삭제..."
docker compose down -v 2>$null
Write-OK "기존 환경 정리 완료"

# ─── 4. Zip 해제 ───
$tmpDir = Join-Path $PSScriptRoot "backups\_restore_tmp"
if (Test-Path $tmpDir) { Remove-Item $tmpDir -Recurse -Force }
Write-Step "백업 파일 압축 해제..."
Expand-Archive -Path $File -DestinationPath $tmpDir -Force
Write-OK "압축 해제 완료"

# ─── 5. 볼륨 복원 ───
foreach ($vol in $volumes) {
    $tarFile = Join-Path $tmpDir "${vol}.tar"
    $fullVol = "${projectName}_${vol}"
    if (Test-Path $tarFile) {
        Write-Step "볼륨 복원: $vol..."
        docker volume create $fullVol | Out-Null
        docker run --rm -v "${fullVol}:/data" -v "${tmpDir}:/backup" alpine tar xf "/backup/${vol}.tar" -C /data
        Write-OK "$vol 복원 완료"
    }
    else {
        Write-Host "  - $vol.tar 없음 (스킵)" -ForegroundColor DarkGray
    }
}

# ─── 6. 임시 디렉토리 삭제 ───
Remove-Item $tmpDir -Recurse -Force

# ─── 7. 서비스 시작 ───
Write-Step "서비스 시작..."
docker compose up -d
Write-OK "서비스 시작 완료"

# ─── 8. 결과 ───
# .env에서 BASE_DOMAIN 읽기
$baseDomain = "dev.local"
Get-Content "$PSScriptRoot\.env" -ErrorAction SilentlyContinue | ForEach-Object {
    if ($_ -match '^\s*BASE_DOMAIN\s*=\s*(.+)') { $baseDomain = $Matches[1].Trim() }
}

Write-Host "`n═══════════════════════════════════════" -ForegroundColor Green
Write-Host "  복원 완료!" -ForegroundColor Green
Write-Host "  포탈        : http://portal.$baseDomain" -ForegroundColor White
Write-Host "  소스 저장소 : http://git.$baseDomain" -ForegroundColor White
Write-Host "  파일 저장소 : http://file.$baseDomain" -ForegroundColor White
Write-Host "  문서 저장소 : http://docs.$baseDomain" -ForegroundColor White
Write-Host "  SSO 관리    : http://sso.$baseDomain" -ForegroundColor White
Write-Host "═══════════════════════════════════════`n" -ForegroundColor Green
