# ═══════════════════════════════════════════════════════
#  서비스별 OIDC 초기설정 자동화
#  start.ps1에서 호출. 모든 함수는 멱등성 보장.
# ═══════════════════════════════════════════════════════

param(
    [string]$AdminPassword,
    [string]$GiteaClientSecret,
    [string]$NextcloudClientSecret,
    [string]$BaseDomain
)

$ErrorActionPreference = "Stop"
$ComposeProject = "devenv"

function Write-Step { param([string]$msg) Write-Host "  → $msg" -ForegroundColor Cyan }
function Write-OK { param([string]$msg) Write-Host "  ✓ $msg" -ForegroundColor Green }
function Write-Skip { param([string]$msg) Write-Host "  - $msg (이미 설정됨)" -ForegroundColor DarkGray }

# ─── 공통: 서비스 준비 대기 ───
function Wait-ServiceReady {
    param([string]$Name, [string]$Url, [int]$MaxRetries = 60, [int]$IntervalSec = 5)
    Write-Step "$Name 준비 대기 중..."
    for ($i = 1; $i -le $MaxRetries; $i++) {
        try {
            $resp = Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 5 -ErrorAction Stop
            if ($resp.StatusCode -eq 200) {
                Write-OK "$Name 준비 완료"
                return
            }
        }
        catch { }
        Start-Sleep -Seconds $IntervalSec
    }
    throw "$Name 가 ${MaxRetries}회 시도 후에도 응답하지 않습니다: $Url"
}

# ═══════════════════════════════════════════════════════
#  Keycloak — realm import 확인만
# ═══════════════════════════════════════════════════════
function Initialize-Keycloak {
    Write-Host "`n[Keycloak] 초기화 확인" -ForegroundColor Yellow
    Wait-ServiceReady "Keycloak" "http://sso.$BaseDomain/realms/devteam/.well-known/openid-configuration"
    Write-OK "devteam realm 활성 확인 완료"
}

# ═══════════════════════════════════════════════════════
#  Gitea — 관리자 생성 + OAuth2 소스 등록
# ═══════════════════════════════════════════════════════
function Initialize-Gitea {
    Write-Host "`n[Gitea] 초기화" -ForegroundColor Yellow
    Wait-ServiceReady "Gitea" "http://git.$BaseDomain/api/v1/version"

    # 관리자 계정 확인/생성
    Write-Step "관리자 계정 확인..."
    $userCheck = docker compose exec -T --user git gitea gitea admin user list --admin 2>&1
    if ($userCheck -match "devadmin") {
        Write-Skip "관리자 계정 존재"
    }
    else {
        Write-Step "관리자 계정 생성..."
        docker compose exec -T --user git gitea gitea admin user create `
            --admin --username devadmin --password $AdminPassword `
            --email "devadmin@$BaseDomain" --must-change-password=false
        if ($LASTEXITCODE -ne 0) { throw "Gitea 관리자 계정 생성 실패" }
        Write-OK "관리자 계정 생성 완료"
    }

    # OAuth2 인증 소스 확인/등록
    Write-Step "OAuth2 인증 소스 확인..."
    $authList = docker compose exec -T --user git gitea gitea admin auth list 2>&1
    if ($authList -match "keycloak") {
        Write-Skip "OAuth2 인증 소스 등록됨"
    }
    else {
        Write-Step "OAuth2 인증 소스 등록..."
        docker compose exec -T --user git gitea gitea admin auth add-oauth `
            --name keycloak `
            --provider openidConnect `
            --key gitea `
            --secret $GiteaClientSecret `
            --auto-discover-url "http://sso.$BaseDomain/realms/devteam/.well-known/openid-configuration" `
            --skip-local-2fa=true
        if ($LASTEXITCODE -ne 0) { throw "Gitea OAuth2 소스 등록 실패" }
        Write-OK "OAuth2 인증 소스 등록 완료"
    }
}

# ═══════════════════════════════════════════════════════
#  Nextcloud — OIDC 앱 설치 + 프로바이더 등록
# ═══════════════════════════════════════════════════════
function Initialize-Nextcloud {
    Write-Host "`n[Nextcloud] 초기화" -ForegroundColor Yellow
    Wait-ServiceReady "Nextcloud" "http://file.$BaseDomain/status.php"

    # trusted_proxies 설정
    Write-Step "프록시 설정..."
    docker compose exec -T -u www-data nextcloud php occ config:system:set trusted_proxies 0 --value="172.16.0.0/12"
    docker compose exec -T -u www-data nextcloud php occ config:system:set overwrite.cli.url --value="http://file.$BaseDomain"
    docker compose exec -T -u www-data nextcloud php occ config:system:set overwriteprotocol --value="http"
    # Docker 내부 네트워크에서 Keycloak 접근 허용
    docker compose exec -T -u www-data nextcloud php occ config:system:set allow_local_remote_servers --value=true --type=boolean
    Write-OK "프록시 설정 완료"

    # user_oidc 앱 설치
    Write-Step "OIDC 앱 확인..."
    $appList = docker compose exec -T -u www-data nextcloud php occ app:list 2>&1
    if ($appList -match "user_oidc") {
        Write-Skip "user_oidc 앱 설치됨"
    }
    else {
        Write-Step "user_oidc 앱 설치 중..."
        docker compose exec -T -u www-data nextcloud php occ app:install user_oidc
        Write-OK "user_oidc 앱 설치 완료"
    }
    docker compose exec -T -u www-data nextcloud php occ app:enable user_oidc 2>$null

    # OIDC 프로바이더 등록
    Write-Step "OIDC 프로바이더 확인..."
    $providerList = docker compose exec -T -u www-data nextcloud php occ user_oidc:provider 2>&1
    if ($providerList -match "keycloak") {
        Write-Skip "OIDC 프로바이더 등록됨"
    }
    else {
        Write-Step "OIDC 프로바이더 등록..."
        docker compose exec -T -u www-data nextcloud php occ user_oidc:provider keycloak `
            --clientid="nextcloud" `
            --clientsecret="$NextcloudClientSecret" `
            --discoveryuri="http://sso.$BaseDomain/realms/devteam/.well-known/openid-configuration" `
            --scope="openid email profile" `
            --unique-uid=0 `
            --mapping-uid="preferred_username"
        # 로그인 페이지에 SSO 버튼 표시
        docker compose exec -T -u www-data nextcloud php occ config:app:set user_oidc allow_multiple_user_backends --value=0
        # HTTP 환경에서 OIDC 허용 (개발환경)
        docker compose exec -T -u www-data nextcloud php occ config:app:set user_oidc allow_insecure_http --value=1
        if ($LASTEXITCODE -ne 0) { throw "Nextcloud OIDC 프로바이더 등록 실패" }
        Write-OK "OIDC 프로바이더 등록 완료"
    }
}

# ═══════════════════════════════════════════════════════
#  BookStack — .env 파일 동기화 + 기본 관리자 비밀번호 변경
#  LinuxServer.io 이미지는 최초 기동 시 /config/www/.env를
#  기본값으로 생성하고, 이후 컨테이너 환경변수를 반영하지 않음.
#  따라서 직접 .env 파일을 컨테이너 환경변수로 덮어씀.
# ═══════════════════════════════════════════════════════
function Initialize-BookStack {
    Write-Host "`n[BookStack] 초기화 확인" -ForegroundColor Yellow
    Wait-ServiceReady "BookStack" "http://docs.$BaseDomain/login"
    Write-OK "BookStack 응답 확인"

    # .env 파일을 컨테이너 환경변수 값으로 재생성
    Write-Step "BookStack .env 파일 동기화..."
    docker compose exec -T bookstack bash -c 'printf "%s\n" \
        "APP_KEY=\"$APP_KEY\"" \
        "APP_URL=\"$APP_URL\"" \
        "DB_HOST=\"$DB_HOST\"" \
        "DB_DATABASE=\"$DB_DATABASE\"" \
        "DB_USERNAME=\"$DB_USERNAME\"" \
        "DB_PASSWORD=\"$DB_PASSWORD\"" \
        "AUTH_METHOD=\"$AUTH_METHOD\"" \
        "OIDC_NAME=\"$OIDC_NAME\"" \
        "OIDC_DISPLAY_NAME_CLAIMS=\"$OIDC_DISPLAY_NAME_CLAIMS\"" \
        "OIDC_CLIENT_ID=\"$OIDC_CLIENT_ID\"" \
        "OIDC_CLIENT_SECRET=\"$OIDC_CLIENT_SECRET\"" \
        "OIDC_ISSUER=\"$OIDC_ISSUER\"" \
        "OIDC_ISSUER_DISCOVER=\"$OIDC_ISSUER_DISCOVER\"" \
        > /config/www/.env'
    if ($LASTEXITCODE -ne 0) { throw "BookStack .env 파일 동기화 실패" }
    Write-OK ".env 파일 동기화 완료"

    # 설정 캐시 초기화
    Write-Step "설정 캐시 초기화..."
    docker compose exec -T bookstack php /app/www/artisan config:clear 2>$null
    if ($LASTEXITCODE -eq 0) {
        Write-OK "설정 캐시 초기화 완료"
    }

    # BookStack OIDC는 issuer에 https:// 를 강제함 — 개발환경 http:// 허용 패치
    Write-Step "OIDC HTTP issuer 허용 패치..."
    docker compose cp "$PSScriptRoot/patch-bookstack-oidc.php" bookstack:/tmp/patch.php
    docker compose exec -T bookstack php /tmp/patch.php
    if ($LASTEXITCODE -eq 0) {
        Write-OK "OIDC HTTP 패치 완료"
    }

    # 기본 관리자(admin@admin.com) — OIDC 모드에서는 로컬 로그인 비활성화 가능
    # bookstack:create-admin으로 관리자 생성 확인
    Write-Step "관리자 계정 확인..."
    docker compose exec -T bookstack php /app/www/artisan bookstack:create-admin --email="admin@admin.com" --name="Admin" --password="$AdminPassword" 2>$null
    if ($LASTEXITCODE -eq 0) {
        Write-OK "관리자 계정 설정 완료 (admin@admin.com)"
    }
    else {
        Write-Skip "관리자 계정 이미 존재"
    }
}

# ═══════════════════════════════════════════════════════
#  메인 실행
# ═══════════════════════════════════════════════════════
function Invoke-AllInitialization {
    Write-Host "`n════════════════════════════════════════" -ForegroundColor White
    Write-Host "  서비스 초기화 시작" -ForegroundColor White
    Write-Host "════════════════════════════════════════`n" -ForegroundColor White

    Initialize-Keycloak
    Initialize-Gitea
    Initialize-Nextcloud
    Initialize-BookStack

    Write-Host "`n════════════════════════════════════════" -ForegroundColor Green
    Write-Host "  서비스 초기화 완료" -ForegroundColor Green
    Write-Host "════════════════════════════════════════`n" -ForegroundColor Green
}

# 직접 실행 시
if ($MyInvocation.InvocationName -ne '.') {
    Invoke-AllInitialization
}
