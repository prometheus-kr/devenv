<#
.SYNOPSIS
    개발환경 중지 / 정리 스크립트
.PARAMETER Clean
    컨테이너 + 볼륨 모두 삭제 (초기화)
#>

param(
    [switch]$Clean   # 볼륨까지 삭제하여 완전 초기화
)

$SCRIPT_DIR = Split-Path -Parent $MyInvocation.MyCommand.Definition
Push-Location $SCRIPT_DIR

function Write-Step { param($msg) Write-Host "`n[$((Get-Date).ToString('HH:mm:ss'))] $msg" -ForegroundColor Cyan }

if ($Clean) {
    Write-Step "전체 정리 (컨테이너 + 볼륨 삭제)"
    Write-Host "  모든 데이터가 삭제됩니다. 계속하시겠습니까? (y/N)" -ForegroundColor Red -NoNewline
    $confirm = Read-Host " "
    if ($confirm -ne 'y') {
        Write-Host "  취소되었습니다." -ForegroundColor Yellow
        Pop-Location
        exit 0
    }
    docker compose down -v --remove-orphans
    Write-Host "  [OK] 컨테이너 및 볼륨 모두 삭제 완료" -ForegroundColor Green
}
else {
    Write-Step "서비스 중지 (데이터 유지)"
    docker compose down
    Write-Host "  [OK] 서비스 중지 완료. 데이터는 볼륨에 보존됩니다." -ForegroundColor Green
    Write-Host "  완전 삭제: .\stop.ps1 -Clean" -ForegroundColor Gray
}

Pop-Location
