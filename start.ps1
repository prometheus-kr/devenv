<#
.SYNOPSIS
    사내 개발환경 시작 스크립트 (로컬 테스트용)
.DESCRIPTION
    1) Docker Desktop 실행 확인
    2) hosts 파일에 *.dev.local → 127.0.0.1 등록 (관리자 권한 필요)
    3) Jenkins 커스텀 이미지 빌드
    4) docker compose up -d
    5) 서비스 상태 확인 및 URL 출력
#    6) 서비스 초기 설정 자동화 (Wiki.js OIDC, Vikunja 등)
.NOTES
    관리자(Administrator) 권한 PowerShell에서 실행하세요.
#>

param(
    [switch]$SkipHosts,     # hosts 파일 수정 건너뛰기
    [switch]$SkipBuild,     # Jenkins 이미지 빌드 건너뛰기
    [switch]$SkipInit,      # 서비스 초기 설정 건너뛰기
    [switch]$Pull           # 최신 이미지 pull
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$SCRIPT_DIR = Split-Path -Parent $MyInvocation.MyCommand.Definition
Push-Location $SCRIPT_DIR

# ─────────────────────────────────────────────────────
# 색상 출력 헬퍼
# ─────────────────────────────────────────────────────
function Write-Step { param($msg) Write-Host "`n[$((Get-Date).ToString('HH:mm:ss'))] $msg" -ForegroundColor Cyan }
function Write-Ok { param($msg) Write-Host "  [OK] $msg" -ForegroundColor Green }
function Write-Warn { param($msg) Write-Host "  [!] $msg" -ForegroundColor Yellow }
function Write-Err { param($msg) Write-Host "  [ERROR] $msg" -ForegroundColor Red }

# ─────────────────────────────────────────────────────
# .env 파일에서 설정값 로드
# ─────────────────────────────────────────────────────
$envVars = @{}
if (Test-Path ".env") {
    Get-Content ".env" | ForEach-Object {
        if ($_ -match '^\s*([^#][^=]+?)\s*=\s*(.+?)\s*$') {
            $envVars[$Matches[1]] = $Matches[2]
        }
    }
}
$Domain = if ($envVars['DOMAIN']) { $envVars['DOMAIN'] } else { 'dev.local' }
$KeycloakRealm = if ($envVars['KEYCLOAK_REALM']) { $envVars['KEYCLOAK_REALM'] } else { 'devteam' }
$AdminPassword = if ($envVars['ADMIN_PASSWORD']) { $envVars['ADMIN_PASSWORD'] } else { 'Admin123!' }

# ─────────────────────────────────────────────────────
# 1. Docker Desktop 확인
# ─────────────────────────────────────────────────────
Write-Step "Docker 실행 상태 확인"

try {
    $dockerVer = docker version --format '{{.Server.Version}}' 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Docker daemon not running" }
    Write-Ok "Docker Engine $dockerVer"
}
catch {
    Write-Err "Docker Desktop이 실행되고 있지 않습니다."
    Write-Host "  Docker Desktop을 시작한 후 다시 실행하세요." -ForegroundColor Yellow
    Pop-Location
    exit 1
}

# docker compose 확인
try {
    $composeVer = docker compose version --short 2>&1
    Write-Ok "Docker Compose $composeVer"
}
catch {
    Write-Err "docker compose를 찾을 수 없습니다."
    Pop-Location
    exit 1
}

# ─────────────────────────────────────────────────────
# 2. hosts 파일 등록 (관리자 권한 필요)
# ─────────────────────────────────────────────────────
if (-not $SkipHosts) {
    Write-Step "hosts 파일에 *.$Domain 등록 (127.0.0.1)"

    $hostsFile = "$env:SystemRoot\System32\drivers\etc\hosts"
    $domains = @("keycloak.$Domain", "gitlab.$Domain", "jenkins.$Domain", "vikunja.$Domain", "wikijs.$Domain")

    # 관리자 권한 확인
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator
    )

    if (-not $isAdmin) {
        Write-Warn "관리자 권한이 없어 hosts 파일을 수정할 수 없습니다."
        Write-Host "  관리자 PowerShell에서 실행하거나, -SkipHosts 옵션을 사용하세요." -ForegroundColor Yellow
        Write-Host "  또는 수동으로 hosts 파일에 아래 내용을 추가하세요:" -ForegroundColor Yellow
        foreach ($d in $domains) {
            Write-Host "    127.0.0.1  $d" -ForegroundColor Gray
        }
    }
    else {
        $hostsContent = Get-Content $hostsFile -Raw
        $added = 0
        foreach ($d in $domains) {
            if ($hostsContent -notmatch [regex]::Escape($d)) {
                Add-Content -Path $hostsFile -Value "127.0.0.1  $d"
                $added++
            }
        }
        if ($added -gt 0) {
            Write-Ok "$added 개 도메인 추가 완료"
            # DNS 캐시 초기화
            ipconfig /flushdns | Out-Null
            Write-Ok "DNS 캐시 초기화"
        }
        else {
            Write-Ok "이미 모든 도메인이 등록되어 있음"
        }
    }
}

# ─────────────────────────────────────────────────────
# 3. .env 파일 확인
# ─────────────────────────────────────────────────────
Write-Step ".env 파일 확인"

if (-not (Test-Path ".env")) {
    Write-Err ".env 파일이 없습니다. 프로젝트 루트에서 실행하세요."
    Pop-Location
    exit 1
}
Write-Ok ".env 파일 존재"

# ─────────────────────────────────────────────────────
# 4. 이미지 Pull (선택)
# ─────────────────────────────────────────────────────
if ($Pull) {
    Write-Step "최신 Docker 이미지 Pull"
    docker compose pull
    Write-Ok "이미지 Pull 완료"
}

# ─────────────────────────────────────────────────────
# 5. Jenkins 커스텀 이미지 빌드
# ─────────────────────────────────────────────────────
if (-not $SkipBuild) {
    Write-Step "Jenkins 커스텀 이미지 빌드 (플러그인 사전 설치)"
    docker compose build jenkins
    if ($LASTEXITCODE -ne 0) {
        Write-Err "Jenkins 이미지 빌드 실패"
        Pop-Location
        exit 1
    }
    Write-Ok "Jenkins 이미지 빌드 완료"
}

# ─────────────────────────────────────────────────────
# 6. Docker Compose 시작
# ─────────────────────────────────────────────────────
Write-Step "Docker Compose 서비스 시작"
docker compose up -d
if ($LASTEXITCODE -ne 0) {
    Write-Err "docker compose up 실패"
    Pop-Location
    exit 1
}
Write-Ok "모든 컨테이너 시작 요청 완료"

# ─────────────────────────────────────────────────────
# 7. 서비스 상태 대기 및 확인
# ─────────────────────────────────────────────────────
Write-Step "서비스 헬스체크 (최대 3분 대기)"

$services = @(
    @{ Name = "PostgreSQL"; Container = "dev-postgres"; Url = $null }
    @{ Name = "Keycloak SSO"; Container = "dev-keycloak"; Url = "http://keycloak.$Domain" }
    @{ Name = "GitLab CE"; Container = "dev-gitlab"; Url = "http://gitlab.$Domain" }
    @{ Name = "Jenkins"; Container = "dev-jenkins"; Url = "http://jenkins.$Domain" }
    @{ Name = "Vikunja"; Container = "dev-vikunja"; Url = "http://vikunja.$Domain" }
    @{ Name = "Wiki.js"; Container = "dev-wikijs"; Url = "http://wikijs.$Domain" }
    @{ Name = "Nginx"; Container = "dev-nginx"; Url = $null }
)

# 핵심 서비스(Postgres, Keycloak, Nginx) 대기
$maxWait = 180  # 초
$waited = 0
$interval = 5

Write-Host "  PostgreSQL, Keycloak, Nginx 준비 대기 중..." -ForegroundColor Gray
while ($waited -lt $maxWait) {
    $allUp = $true
    foreach ($svc in @("dev-postgres", "dev-keycloak", "dev-nginx")) {
        $state = docker inspect --format '{{.State.Running}}' $svc 2>$null
        if ($state -ne 'true') { $allUp = $false; break }
    }

    # Keycloak HTTP 응답 확인
    if ($allUp) {
        try {
            $resp = Invoke-WebRequest -Uri "http://keycloak.$Domain/realms/$KeycloakRealm" -UseBasicParsing -TimeoutSec 3 -ErrorAction SilentlyContinue
            if ($resp.StatusCode -eq 200) { break }
        }
        catch { $allUp = $false }
    }

    Start-Sleep -Seconds $interval
    $waited += $interval
    Write-Host "  ... $waited 초 경과" -ForegroundColor Gray
}

if ($waited -ge $maxWait) {
    Write-Warn "일부 서비스가 아직 준비되지 않았을 수 있습니다"
}

# ─────────────────────────────────────────────────────
# 8. 최종 상태 출력
# ─────────────────────────────────────────────────────
Write-Step "컨테이너 상태"
docker compose ps --format "table {{.Name}}\t{{.Status}}\t{{.Ports}}"

Write-Host ""
Write-Host "=============================================================" -ForegroundColor Cyan
Write-Host "  개발환경 서비스 URL" -ForegroundColor Cyan
Write-Host "=============================================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "  Keycloak (SSO 관리)  : http://keycloak.$Domain/admin" -ForegroundColor White
Write-Host "    - 관리자: admin / $AdminPassword" -ForegroundColor Gray
Write-Host "    - Realm : $KeycloakRealm" -ForegroundColor Gray
Write-Host ""
Write-Host "  GitLab  (Git 저장소)  : http://gitlab.$Domain" -ForegroundColor White
Write-Host "    - root / $AdminPassword (내장 admin)" -ForegroundColor Gray
Write-Host "    - SSH   : ssh://git@localhost:2222" -ForegroundColor Gray
Write-Host ""
Write-Host "  Jenkins (CI/CD)      : http://jenkins.$Domain" -ForegroundColor White
Write-Host "    - Keycloak SSO 로그인 (JCasC 자동 설정)" -ForegroundColor Gray
Write-Host "    - 비상 로컬 계정: admin / $AdminPassword" -ForegroundColor Gray
Write-Host ""
Write-Host "  Vikunja (프로젝트)   : http://vikunja.$Domain" -ForegroundColor White
Write-Host "    - SSO 로그인 (Keycloak OIDC)" -ForegroundColor Gray
Write-Host ""
Write-Host "  Wiki.js (Confluence) : http://wikijs.$Domain" -ForegroundColor White
Write-Host "    - SSO 로그인 (admin: devadmin@$Domain)" -ForegroundColor Gray
Write-Host ""
Write-Host "  ━━━ 통합 계정: devadmin / $AdminPassword ━━━" -ForegroundColor Yellow
Write-Host ""
Write-Host "=============================================================" -ForegroundColor Cyan
Write-Host "  GitLab은 초기 시작에 5~10분 소요됩니다." -ForegroundColor Yellow
Write-Host "  로그 확인: docker compose logs -f gitlab" -ForegroundColor Gray
Write-Host "=============================================================" -ForegroundColor Cyan
Write-Host ""

# ─────────────────────────────────────────────────────
# 9. 서비스 초기 설정 자동화
# ─────────────────────────────────────────────────────
if (-not $SkipInit) {
    Write-Step "서비스 초기 설정 시작 (Wiki.js OIDC 등)"
    Write-Host "  건너뛰려면 다음번에 -SkipInit 옵션을 사용하세요." -ForegroundColor Gray
    & "$SCRIPT_DIR\scripts\init-services.ps1" -Domain $Domain -KeycloakRealm $KeycloakRealm -AdminPassword $AdminPassword
}
else {
    Write-Host ""
    Write-Warn "서비스 초기 설정을 건너뛰었습니다. 수동 실행: .\scripts\init-services.ps1"
}

Pop-Location
