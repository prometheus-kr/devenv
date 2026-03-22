<#
.SYNOPSIS
    서비스 초기 설정 자동화 스크립트
.DESCRIPTION
    docker compose up 이후 실행하여 각 서비스의 수동 초기화 작업을 자동 수행합니다.
    이미 초기화된 서비스는 자동 감지하여 건너뜁니다.

    자동화 항목:
    - Jenkins  : JCasC로 자동 설정 (Dockerfile/compose 수준, 이 스크립트 불필요)
    - Wiki.js  : 설치 마법사 완료 (admin 계정), Keycloak OIDC 인증 활성화
    - Vikunja  : 응답 확인 (OIDC는 config.yml로 자동 설정)
.NOTES
    start.ps1에서 자동 호출됩니다. 단독 실행도 가능합니다.
#>

param(
    [string]$Domain = "dev.local",
    [string]$KeycloakRealm = "devteam",
    [string]$AdminPassword = "Admin123!"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# ─────────────────────────────────────────────────────
# 헬퍼 함수
# ─────────────────────────────────────────────────────
function Write-Step { param($msg) Write-Host "`n[$((Get-Date).ToString('HH:mm:ss'))] $msg" -ForegroundColor Cyan }
function Write-Ok { param($msg) Write-Host "  [OK] $msg" -ForegroundColor Green }
function Write-Skip { param($msg) Write-Host "  [SKIP] $msg" -ForegroundColor DarkGray }
function Write-Warn { param($msg) Write-Host "  [!] $msg" -ForegroundColor Yellow }
function Write-Err { param($msg) Write-Host "  [ERROR] $msg" -ForegroundColor Red; $script:HasError = $true }

function Wait-ForUrl {
    param(
        [string]$Url,
        [string]$ServiceName,
        [int]$TimeoutSec = 300,
        [int]$IntervalSec = 5
    )

    Write-Host "  $ServiceName 응답 대기 중..." -ForegroundColor Gray
    $waited = 0
    while ($waited -lt $TimeoutSec) {
        try {
            $resp = Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 5 -ErrorAction SilentlyContinue
            if ($resp.StatusCode -eq 200) {
                Write-Host "  $ServiceName 준비 완료 ($waited 초)" -ForegroundColor Gray
                return $true
            }
        }
        catch { }
        Start-Sleep -Seconds $IntervalSec
        $waited += $IntervalSec
        if ($waited % 30 -eq 0) {
            Write-Host "  ... $waited 초 경과" -ForegroundColor Gray
        }
    }
    Write-Warn "$ServiceName 가 $TimeoutSec 초 내에 응답하지 않았습니다"
    return $false
}


# =============================================================
# 1. Wiki.js 초기화 (설치 마법사 완료 + OIDC 설정)
# =============================================================
function Initialize-WikiJs {
    Write-Step "Wiki.js 초기 설정"

    $wikiUrl = "http://wikijs.$Domain"

    # 서비스 대기
    $ready = Wait-ForUrl -Url "$wikiUrl" -ServiceName "Wiki.js" -TimeoutSec 120
    if (-not $ready) { return }

    # ── 설치 마법사 완료 여부 확인 (/finalize 가 404면 이미 초기화됨) ──
    try {
        Invoke-WebRequest -Uri "$wikiUrl/finalize" -Method GET `
            -UseBasicParsing -TimeoutSec 10 -ErrorAction Stop | Out-Null
        # 200 = 설치 마법사 대기 중 → 진행
    }
    catch {
        $statusCode = $_.Exception.Response.StatusCode.value__
        if ($statusCode -eq 404) {
            Write-Skip "Wiki.js 이미 초기화되어 있음"
            Initialize-WikiJsOidc
            return
        }
        # 그 외 에러는 무시하고 finalize 시도
    }

    # ── 설치 마법사 완료 (Finalize) ──
    Write-Host "  설치 마법사 진행 (admin 계정 생성)..." -ForegroundColor Gray

    $finalizeBody = @{
        adminEmail           = "devadmin@$Domain"
        adminPassword        = $AdminPassword
        adminPasswordConfirm = $AdminPassword
        siteUrl              = $wikiUrl
        telemetry            = $false
    } | ConvertTo-Json

    try {
        $resp = Invoke-WebRequest -Uri "$wikiUrl/finalize" -Method POST `
            -ContentType "application/json" `
            -Body $finalizeBody `
            -UseBasicParsing -TimeoutSec 30 -ErrorAction Stop

        if ($resp.StatusCode -in 200, 301, 302) {
            Write-Ok "Wiki.js 설치 마법사 완료 (admin: devadmin@$Domain)"
        }
        else {
            Write-Warn "Wiki.js finalize 응답 코드: $($resp.StatusCode)"
        }
    }
    catch {
        $statusCode = $_.Exception.Response.StatusCode.value__
        if ($statusCode -in 404, 409) {
            Write-Skip "Wiki.js 이미 초기화됨"
        }
        else {
            Write-Err "Wiki.js 설치 마법사 실패: $_"
            return
        }
    }

    # 설치 후 재시작 대기
    Start-Sleep -Seconds 5
    Wait-ForUrl -Url "$wikiUrl" -ServiceName "Wiki.js (재시작)" -TimeoutSec 60 | Out-Null

    Initialize-WikiJsOidc
}

function Initialize-WikiJsOidc {
    $wikiUrl = "http://wikijs.$Domain"

    # ── JWT 토큰 획득 (로그인) ──
    Write-Host "  OIDC 인증 전략 설정 중..." -ForegroundColor Gray

    $loginQuery = @{
        query = @"
mutation {
  authentication {
    login(username: "devadmin@$Domain", password: "$AdminPassword", strategy: "local") {
      responseResult { succeeded, message }
      jwt
    }
  }
}
"@
    } | ConvertTo-Json

    try {
        $loginResp = Invoke-WebRequest -Uri "$wikiUrl/graphql" -Method POST `
            -ContentType "application/json" `
            -Body $loginQuery `
            -UseBasicParsing -TimeoutSec 10 -ErrorAction Stop

        $loginData = ($loginResp.Content | ConvertFrom-Json).data.authentication.login
        if (-not $loginData.responseResult.succeeded) {
            Write-Warn "Wiki.js 로그인 실패: $($loginData.responseResult.message)"
            return
        }
        $jwt = $loginData.jwt
    }
    catch {
        Write-Err "Wiki.js 로그인 API 호출 실패: $_"
        return
    }

    $headers = @{ Authorization = "Bearer $jwt" }

    # ── 현재 인증 전략 확인 ──
    $checkAuthQuery = @{
        query = @"
{
  authentication {
    activeStrategies { key, strategy { key }, displayName, isEnabled }
  }
}
"@
    } | ConvertTo-Json

    try {
        $authResp = Invoke-WebRequest -Uri "$wikiUrl/graphql" -Method POST `
            -ContentType "application/json" `
            -Body $checkAuthQuery `
            -Headers $headers `
            -UseBasicParsing -TimeoutSec 10 -ErrorAction Stop

        $strategies = ($authResp.Content | ConvertFrom-Json).data.authentication.activeStrategies
        $oidcExists = $strategies | Where-Object { $_.key -eq "keycloak" -or ($_.strategy.key -eq "oidc" -and $_.isEnabled) }

        if ($oidcExists) {
            Write-Skip "Wiki.js Keycloak OIDC 인증이 이미 활성화되어 있음"
            return
        }
    }
    catch {
        Write-Warn "Wiki.js 인증 전략 조회 실패, OIDC 설정을 시도합니다"
    }

    # ── Keycloak OIDC 전략 활성화 ──
    $oidcSecret = if ($env:WIKIJS_OIDC_SECRET) { $env:WIKIJS_OIDC_SECRET } else { "wikijs-oidc-secret-local" }

    $updateAuthQuery = @{
        query = @"
mutation {
  authentication {
    updateStrategies(
      strategies: [
        {
          key: "local"
          strategyKey: "local"
          displayName: "로컬 로그인"
          order: 0
          isEnabled: true
          selfRegistration: false
          domainWhitelist: []
          autoEnrollGroups: []
          config: []
        }
        {
          key: "keycloak"
          strategyKey: "oidc"
          displayName: "Keycloak SSO 로그인"
          order: 1
          isEnabled: true
          selfRegistration: true
          domainWhitelist: []
          autoEnrollGroups: [1]
          config: [
            { key: "clientId", value: "{\"v\":\"wikijs\"}" }
            { key: "clientSecret", value: "{\"v\":\"$oidcSecret\"}" }
            { key: "authorizationURL", value: "{\"v\":\"http://keycloak.$Domain/realms/$KeycloakRealm/protocol/openid-connect/auth\"}" }
            { key: "tokenURL", value: "{\"v\":\"http://keycloak.$Domain/realms/$KeycloakRealm/protocol/openid-connect/token\"}" }
            { key: "userInfoURL", value: "{\"v\":\"http://keycloak.$Domain/realms/$KeycloakRealm/protocol/openid-connect/userinfo\"}" }
            { key: "issuer", value: "{\"v\":\"http://keycloak.$Domain/realms/$KeycloakRealm\"}" }
            { key: "emailClaim", value: "{\"v\":\"email\"}" }
            { key: "displayNameClaim", value: "{\"v\":\"name\"}" }
            { key: "mapGroups", value: "{\"v\":false}" }
            { key: "logoutURL", value: "{\"v\":\"http://keycloak.$Domain/realms/$KeycloakRealm/protocol/openid-connect/logout\"}" }
          ]
        }
      ]
    ) {
      responseResult { succeeded, message }
    }
  }
}
"@
    } | ConvertTo-Json

    try {
        $updateResp = Invoke-WebRequest -Uri "$wikiUrl/graphql" -Method POST `
            -ContentType "application/json" `
            -Body $updateAuthQuery `
            -Headers $headers `
            -UseBasicParsing -TimeoutSec 10 -ErrorAction Stop

        $result = ($updateResp.Content | ConvertFrom-Json).data.authentication.updateStrategies.responseResult
        if ($result.succeeded) {
            Write-Ok "Wiki.js Keycloak OIDC 인증 전략 활성화 완료"
        }
        else {
            Write-Warn "Wiki.js OIDC 설정 실패: $($result.message)"
        }
    }
    catch {
        Write-Err "Wiki.js OIDC 설정 API 호출 실패: $_"
    }
}


# =============================================================
# 2. Vikunja 확인 (OIDC는 config.yml로 자동 설정됨)
# =============================================================
function Verify-Vikunja {
    Write-Step "Vikunja 프로젝트 관리 확인"

    $vikunjaUrl = "http://vikunja.$Domain"

    $ready = Wait-ForUrl -Url "$vikunjaUrl" -ServiceName "Vikunja" -TimeoutSec 120
    if (-not $ready) { return }

    Write-Ok "Vikunja 실행 중 (Keycloak OIDC 자동 설정)"
}


# =============================================================
# 3. Jenkins 확인 (JCasC로 자동 설정되므로 검증만)
# =============================================================
function Verify-Jenkins {
    Write-Step "Jenkins 설정 확인 (JCasC 자동 적용)"

    $jenkinsUrl = "http://jenkins.$Domain"

    $ready = Wait-ForUrl -Url "$jenkinsUrl/login" -ServiceName "Jenkins" -TimeoutSec 180
    if (-not $ready) { return }

    # JCasC 적용 확인
    try {
        $resp = Invoke-WebRequest -Uri "$jenkinsUrl/login" -UseBasicParsing -TimeoutSec 10 -ErrorAction Stop
        if ($resp.Content -match "oic|openid|SSO|Keycloak") {
            Write-Ok "Jenkins OIDC 로그인 페이지 확인됨"
        }
        else {
            Write-Ok "Jenkins 실행 중 (JCasC 설정 적용 확인 필요)"
        }
    }
    catch {
        # 302 redirect도 정상 (OIDC 리다이렉트)
        $statusCode = $_.Exception.Response.StatusCode.value__
        if ($statusCode -eq 302) {
            Write-Ok "Jenkins OIDC 리다이렉트 확인됨 (SSO 로그인 활성)"
        }
        else {
            Write-Warn "Jenkins 상태 확인 실패 (수동 확인 필요)"
        }
    }

    # 비상 탈출구(Escape Hatch) 안내
    Write-Host "  [참고] OIDC 장애 시 비상 로그인:" -ForegroundColor Gray
    Write-Host "    URL: $jenkinsUrl/securityRealm/commenceLogin?from=/manage" -ForegroundColor DarkYellow
    Write-Host "    계정: admin / $AdminPassword" -ForegroundColor DarkYellow
}


# =============================================================
# 4. GitLab devadmin 관리자 승격
# =============================================================
function Initialize-GitLab {
    Write-Step "GitLab devadmin 관리자 설정"

    $gitlabUrl = "http://gitlab.$Domain"

    # GitLab은 초기 시작에 시간이 오래 걸림 - 최대 10분 대기
    $ready = Wait-ForUrl -Url "$gitlabUrl/users/sign_in" -ServiceName "GitLab" -TimeoutSec 600
    if (-not $ready) {
        Write-Warn "GitLab이 아직 준비되지 않음 - devadmin 관리자 설정을 건너뜁니다"
        Write-Host "  GitLab 준비 후 수동 실행: .\scripts\init-services.ps1" -ForegroundColor Yellow
        return
    }

    # gitlab-rails runner로 devadmin 관리자 계정 생성/승격
    Write-Host "  GitLab Rails 콘솔로 devadmin 관리자 설정 중..." -ForegroundColor Gray

    $gitlabRuby = @"
begin
  user = User.find_by(username: 'devadmin')
  if user
    if user.admin?
      puts '[SKIP] devadmin is already admin'
    else
      user.admin = true
      user.save!
      puts '[OK] devadmin promoted to admin'
    end
  else
    admin = User.find_by(username: 'root')
    org = Organizations::Organization.first
    pw = SecureRandom.hex(16) + 'A1!'
    params = {
      username: 'devadmin',
      email: 'devadmin@$Domain',
      name: 'Dev Admin',
      admin: true,
      skip_confirmation: true,
      password: pw,
      password_confirmation: pw,
      organization_id: org.id
    }
    resp = Users::CreateService.new(admin, params).execute
    if resp.success?
      puts '[OK] devadmin admin account created'
    else
      puts "[ERROR] #{resp.message}"
    end
  end
rescue => e
  puts "[ERROR] #{e.message}"
end
"@

    try {
        $result = $gitlabRuby | docker exec -i dev-gitlab gitlab-rails runner - 2>&1
        $resultStr = ($result | Where-Object { $_ -match '\[(OK|SKIP|ERROR)\]' }) -join "`n"

        if ($resultStr -match '\[OK\]') {
            $line = ($resultStr -split "`n" | Select-String '\[OK\]' | Select-Object -First 1).Line.Trim() -replace '^\[OK\]\s*', ''
            Write-Ok $line
        }
        elseif ($resultStr -match '\[SKIP\]') {
            $line = ($resultStr -split "`n" | Select-String '\[SKIP\]' | Select-Object -First 1).Line.Trim() -replace '^\[SKIP\]\s*', ''
            Write-Skip $line
        }
        else {
            $fullResult = $result -join "`n"
            Write-Warn "GitLab devadmin 설정 결과: $fullResult"
        }
    }
    catch {
        Write-Warn "GitLab devadmin 설정 실패: $_ (GitLab 준비 후 재시도 가능)"
    }
}


# =============================================================
# 5. Keycloak 사용자 확인
# =============================================================
function Verify-Keycloak {
    Write-Step "Keycloak SSO 확인"

    $ssoUrl = "http://keycloak.$Domain"

    $ready = Wait-ForUrl -Url "$ssoUrl/realms/$KeycloakRealm" -ServiceName "Keycloak" -TimeoutSec 120
    if (-not $ready) { return }

    try {
        $resp = Invoke-WebRequest -Uri "$ssoUrl/realms/$KeycloakRealm" `
            -UseBasicParsing -TimeoutSec 10 -ErrorAction Stop
        $realmInfo = $resp.Content | ConvertFrom-Json
        if ($realmInfo.realm) {
            Write-Ok "Realm '$($realmInfo.realm)' 활성"
        }
        else {
            Write-Warn "Keycloak realm 응답 형식 확인 필요"
        }
    }
    catch {
        Write-Warn "Keycloak realm 확인 실패: $_"
    }

    Write-Host "  SSO 계정: devadmin / $AdminPassword" -ForegroundColor Gray
}


# =============================================================
# 메인 실행
# =============================================================
$script:HasError = $false

Write-Host ""
Write-Host "=============================================================" -ForegroundColor Cyan
Write-Host "  서비스 초기 설정 자동화" -ForegroundColor Cyan
Write-Host "=============================================================" -ForegroundColor Cyan

$steps = @(
    { Verify-Keycloak },
    { Verify-Jenkins },
    { Initialize-WikiJs },
    { Verify-Vikunja },
    { Initialize-GitLab }
)

foreach ($step in $steps) {
    & $step
    if ($script:HasError) {
        Write-Host ""
        Write-Host "=============================================================" -ForegroundColor Red
        Write-Host "  오류 발생으로 초기 설정을 중단합니다" -ForegroundColor Red
        Write-Host "=============================================================" -ForegroundColor Red
        Write-Host "  문제 해결 후 다시 실행하세요: .\scripts\init-services.ps1" -ForegroundColor Yellow
        Write-Host ""
        exit 1
    }
}

Write-Host ""
Write-Host "=============================================================" -ForegroundColor Green
Write-Host "  초기 설정 완료" -ForegroundColor Green
Write-Host "=============================================================" -ForegroundColor Green
Write-Host ""
Write-Host "  통합 계정: devadmin / $AdminPassword" -ForegroundColor White
Write-Host "  모든 서비스에서 Keycloak SSO 로그인" -ForegroundColor White
Write-Host "  각 서비스 내장 admin도 동일 비밀번호: $AdminPassword" -ForegroundColor Gray
Write-Host ""
