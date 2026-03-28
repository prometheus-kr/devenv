# ═══════════════════════════════════════════════════════
#  DevEnv 중지 스크립트
#  사용법: .\stop.ps1          — 서비스 중지 (데이터 유지)
#          .\stop.ps1 -Clean   — 완전 초기화 (볼륨 삭제)
# ═══════════════════════════════════════════════════════

param(
    [switch]$Clean
)

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

if ($Clean) {
    Write-Host "`n⚠  경고: 모든 데이터가 삭제됩니다! (볼륨 포함)" -ForegroundColor Red
    $confirm = Read-Host "정말 초기화하시겠습니까? (yes 입력)"
    if ($confirm -ne "yes") {
        Write-Host "취소되었습니다." -ForegroundColor Yellow
        exit 0
    }
    Write-Host "▶ 완전 초기화 (볼륨 삭제)..." -ForegroundColor Yellow
    docker compose down -v -t 10

    # 템플릿에서 생성된 파일 제거
    $generatedFiles = @(
        "$PSScriptRoot\keycloak\realm-devteam.json",
        "$PSScriptRoot\nginx\default.conf",
        "$PSScriptRoot\portal\index.html",
        "$PSScriptRoot\setup-client.ps1"
    )
    foreach ($f in $generatedFiles) {
        if (Test-Path $f) { Remove-Item $f -Force }
    }

    Write-Host "✓ 모든 컨테이너, 볼륨 및 생성된 설정 파일 삭제 완료" -ForegroundColor Green
}
else {
    Write-Host "▶ 서비스 중지 (데이터 유지)..." -ForegroundColor Cyan
    docker compose down -t 10
    Write-Host "✓ 모든 서비스 중지 완료 (볼륨 데이터는 유지됨)" -ForegroundColor Green
}
