# ═══════════════════════════════════════════════════════
#  DevEnv 시작 스크립트 — 완전 자동화 (Zero-Config)
#  사용법: .\start.ps1 [-SkipHosts] [-SkipInit] [-Pull]
# ═══════════════════════════════════════════════════════

param(
    [switch]$SkipHosts,
    [switch]$SkipInit,
    [switch]$Pull
)

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

$Domains = @("portal.dev.local", "sso.dev.local", "git.dev.local", "file.dev.local", "docs.dev.local")

function Write-Banner {
    param([string]$msg)
    Write-Host "`n═══════════════════════════════════════" -ForegroundColor Cyan
    Write-Host "  $msg" -ForegroundColor Cyan
    Write-Host "═══════════════════════════════════════`n" -ForegroundColor Cyan
}

function Write-Step { param([string]$msg) Write-Host "▶ $msg" -ForegroundColor White }
function Write-OK { param([string]$msg) Write-Host "✓ $msg" -ForegroundColor Green }
function Write-Warn { param([string]$msg) Write-Host "⚠ $msg" -ForegroundColor Yellow }

# ─── 1. Docker Desktop 확인 ───
Write-Banner "DevEnv 시작"
Write-Step "Docker Desktop 실행 확인..."
try {
    docker info 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { throw }
    Write-OK "Docker Desktop 실행 중"
}
catch {
    Write-Host "✗ Docker Desktop이 실행되지 않았습니다. 먼저 Docker Desktop을 시작해주세요." -ForegroundColor Red
    exit 1
}

# ─── 2. .env 파일 검증 ───
Write-Step ".env 파일 확인..."
if (-not (Test-Path ".env")) {
    Write-Host "✗ .env 파일이 없습니다. .env.example을 복사하여 .env를 만들어주세요." -ForegroundColor Red
    exit 1
}

# .env 로드
$envVars = @{}
Get-Content ".env" | ForEach-Object {
    $line = $_.Trim()
    if ($line -and -not $line.StartsWith("#")) {
        $parts = $line -split "=", 2
        if ($parts.Length -eq 2) {
            $envVars[$parts[0].Trim()] = $parts[1].Trim()
        }
    }
}

$requiredVars = @("ADMIN_PASSWORD", "POSTGRES_PASSWORD", "GITEA_CLIENT_SECRET", "NEXTCLOUD_CLIENT_SECRET", "BOOKSTACK_CLIENT_SECRET", "BOOKSTACK_DB_PASSWORD")
$missing = $requiredVars | Where-Object { -not $envVars[$_] }
if ($missing) {
    Write-Host "✗ .env에 필수 변수가 비어있습니다: $($missing -join ', ')" -ForegroundColor Red
    exit 1
}
Write-OK ".env 검증 완료"

# ─── 3. 서버 LAN IP 감지 ───# ─── 3. 서버 LAN IP 감지 ───
Write-Step "서버 LAN IP 감지..."IP 감지..."
$lanIP = (Get-NetIPAddress -AddressFamily IPv4 | Where-Object {P = (Get-NetIPAddress -AddressFamily IPv4 | Where-Object {
    $_.IPAddress -notmatch "^(127\. | 169\.254\.)" -and $_.PrefixOrigin -ne "WellKnown" $_.PrefixOrigin -ne "WellKnown"
} | Sort-Object -Property InterfaceIndex | Select-Object -First 1).IPAddress| Select-Object -First 1).IPAddress

if (-not $lanIP) {t $lanIP) {
    Write-Warn "LAN IP를 자동 감지할 수 없습니다. 127.0.0.1을 사용합니다.".0.0.1을 사용합니다."
$lanIP = "127.0.0.1"7.0.0.1"
}
Write-OK "서버 LAN IP: $lanIP"rite-OK "서버 LAN IP: $lanIP"

# ─── 4. hosts 파일 등록 ───
if (-not $SkipHosts) {
    Write-Step "hosts 파일에 도메인 등록..."
    $hostsPath = "$env:SystemRoot\System32\drivers\etc\hosts":SystemRoot\System32\drivers\etc\hosts"
$hostsLine = "127.0.0.1 $($Domains -join ' ')"
$marker = "# devenv-managed"    $marker = "# devenv-managed"

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)ole([Security.Principal.WindowsBuiltInRole]::Administrator)

if ($isAdmin) {
    n) {
    $content = Get-Content $hostsPath -Raw -ErrorAction SilentlyContinue
    if ($content -match [regex]::Escape($marker)) {
        $content = $content -replace "(?m)^.*$([regex]::Escape($marker)).*$", "$hostsLine $marker"       $content = $content -replace "(?m)^.*$([regex]::Escape($marker)).*$", "$hostsLine $marker"
    }
    else {        } else {
        $content = $content.TrimEnd() + "`n$hostsLine $marker`n"content.TrimEnd() + "`n$hostsLine $marker`n"
    }
    Set-Content -Path $hostsPath -Value $content -Encoding UTF8 -Force
    Write-OK "hosts 파일 등록 완료"
} else {
    Write-Warn "관리자 권한이 없어 hosts 파일을 수정할 수 없습니다."
    Write-Warn "수동으로 hosts 파일에 다음을 추가해주세요:"rite-Warn "수동으로 hosts 파일에 다음을 추가해주세요:"
    Write-Host "  $hostsLine" -ForegroundColor White   Write-Host "  $hostsLine" -ForegroundColor White
}
}

# ─── 5. docker compose up ───
if ($Pull) {
    Write-Step "최신 이미지 Pull..."
    docker compose pull
}

Write-Step "Docker Compose 시작..."시작..."
docker compose up -d
if ($LASTEXITCODE -ne 0) { throw "docker compose up 실패" } { throw "docker compose up 실패" }
Write-OK "모든 컨테이너 시작됨"

# ─── 6. 서비스 헬스체크 (Nginx가 마지막 — 모든 서비스 의존) ───서비스 헬스체크 (Nginx가 마지막 — 모든 서비스 의존) ───
Write-Step "서비스 준비 대기..."스 준비 대기..."
$maxWait = 300
$elapsed = 0 = 0
$interval = 5rval = 5

while ($elapsed -lt $maxWait) {
    while ($elapsed -lt $maxWait) {
        $health = docker compose ps --format json 2>&1 | ConvertFrom-JsonnvertFrom-Json
        $unhealthy = $health | Where-Object { $_.Health -and $_.Health -ne "healthy" }= $health | Where-Object { $_.Health -and $_.Health -ne "healthy" }
        if (-not $unhealthy) {
            Write-OK "모든 서비스 healthy"스 healthy"
        break        break
    }
    $waiting = ($unhealthy | ForEach-Object { $_.Service }) -join ", "_.Service }) -join ", "
    Write-Host "  대기 중... ($waiting)" -ForegroundColor DarkGray  대기 중... ($waiting)" -ForegroundColor DarkGray
            Start-Sleep -Seconds $intervalSleep -Seconds $interval
            $elapsed += $interval   $elapsed += $interval
        }

        if ($elapsed -ge $maxWait) {
            Write-Warn "일부 서비스가 시간 내 준비되지 않았습니다. 계속 진행합니다." 서비스가 시간 내 준비되지 않았습니다. 계속 진행합니다."
}

# ─── 7. 서비스별 초기화 ───
if (-not $SkipInit) {
    & "$PSScriptRoot\scripts\init-services.ps1" `ts\init-services.ps1" `
                -AdminPassword $envVars["ADMIN_PASSWORD"] `       -AdminPassword $envVars["ADMIN_PASSWORD"] `
                -GiteaClientSecret $envVars["GITEA_CLIENT_SECRET"] `        -GiteaClientSecret $envVars["GITEA_CLIENT_SECRET"] `
                -NextcloudClientSecret $envVars["NEXTCLOUD_CLIENT_SECRET"]NT_SECRET"]
}

# ─── 8. setup-client.ps1 동적 생성 ───ps1 동적 생성 ───
Write-Step "setup-client.ps1 생성..."
$setupClientContent = @"
            # ══════════════════════════════════════════════════════════════════════════════════
            #  DevEnv 클라이언트 설정 — 서버 PC에서 자동 생성된 파일일
            #  이 스크립트를 클라이언트 PC에서 관리자 권한으로 실행하세요.서 관리자 권한으로 실행하세요.
            # ══════════════════════════════════════════════════════════════════════════════════════════════════

            `$ServerIP = "$lanIP"
            `$Domains = @("portal.dev.local", "sso.dev.local", "git.dev.local", "file.dev.local", "docs.dev.local")$Domains = @("portal.dev.local", "sso.dev.local", "git.dev.local", "file.dev.local", "docs.dev.local")

            # 관리자 권한 확인
            `$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator).Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
        if (-not `$isAdmin) {
            Write-Host "관리자 권한이 필요합니다. UAC 요청 중..." -ForegroundColor Yellow 요청 중..." -ForegroundColor Yellow
    Start-Process pwsh -ArgumentList "-ExecutionPolicy Bypass -File `"`$PSCommandPath`"" -Verb RunAssh -ArgumentList "-ExecutionPolicy Bypass -File `"`$PSCommandPath`"" -Verb RunAs
    exit
}

`$hostsPath = "`$env:SystemRoot\System32\drivers\etc\hosts"h = "`$env:SystemRoot\System32\drivers\etc\hosts"
`$hostsLine = "`$ServerIP `$(`$Domains -join ' ')"$hostsLine = "`$ServerIP `$(`$Domains -join ' ')"
`$marker = "# devenv-managed"d"

            `$content = Get-Content `$hostsPath -Raw -ErrorAction SilentlyContinueilentlyContinue
            if (`$content -match [regex]::Escape(`$marker)) {
                h [regex]::Escape(`$marker)) {
                `$content = `$content -replace "(?m)^.*`$([regex]::Escape(`$marker)).*$", "`$hostsLine `$marker"Escape(`$marker)).*$", "`$hostsLine `$marker"
} else {
    `$content = `$content.TrimEnd() + "`n`$hostsLine `$marker`n"    `$content = `$content.TrimEnd() + "`n`$hostsLine `$marker`n"
}
Set-Content -Path `$hostsPath -Value `$content -Encoding UTF8 -Force

Write-Host "hosts 파일 등록 완료!" -ForegroundColor Green
Write-Host "  `$hostsLine" -ForegroundColor White
Write-Host ""
Write-Host "브라우저에서 http://portal.dev.local 에 접속해보세요." -ForegroundColor Cyan
Read-Host "아무 키나 누르면 종료합니다"
"@@
            Set-Content -Path "$PSScriptRoot\setup-client.ps1" -Value $setupClientContent -Encoding UTF8Set-Content -Path "$PSScriptRoot\setup-client.ps1" -Value $setupClientContent -Encoding UTF8
            Write-OK "setup-client.ps1 생성 완료 (서버 IP: $lanIP)"P: $lanIP)"

# ─── 9. 완료 메시지 ─── 메시지 ───
Write-Banner "DevEnv 시작 완료!""DevEnv 시작 완료!"

Write-Host "  서비스 URL:" -ForegroundColor White
Write-Host "    포탈        : http://portal.dev.local" -ForegroundColor Whitetp://portal.dev.local" -ForegroundColor White
        Write-Host "    소스 저장소 : http://git.dev.local" -ForegroundColor White 저장소 : http://git.dev.local" -ForegroundColor White
Write-Host "    파일 저장소 : http://file.dev.local" -ForegroundColor White
Write-Host "    문서 저장소 : http://docs.dev.local" -ForegroundColor White
Write-Host "    SSO 관리    : http://sso.dev.local" -ForegroundColor WhiteoundColor White
Write-Host ""-Host ""
Write-Host "  관리자 계정:" -ForegroundColor WhiteWrite-Host "  관리자 계정:" -ForegroundColor White
Write-Host "    Keycloak (master) : admin / $($envVars['ADMIN_PASSWORD'])" -ForegroundColor White(master) : admin / $($envVars['ADMIN_PASSWORD'])" -ForegroundColor White
        Write-Host "    Keycloak (devteam): devadmin / $($envVars['ADMIN_PASSWORD'])" -ForegroundColor Whiteeycloak (devteam): devadmin / $($envVars['ADMIN_PASSWORD'])" -ForegroundColor White
Write-Host "    Gitea             : admin / $($envVars['ADMIN_PASSWORD'])" -ForegroundColor White   Gitea             : admin / $($envVars['ADMIN_PASSWORD'])" -ForegroundColor White
        Write-Host "    Nextcloud         : admin / $($envVars['ADMIN_PASSWORD'])" -ForegroundColor White
        Write-Host ""

        Write-Host "═══════════════════════════════════════════════════════" -ForegroundColor Yellow══════════════════════════════════" -ForegroundColor Yellow
Write-Host "  타 PC에서 접속하려면:" -ForegroundColor Yellow-Host "  타 PC에서 접속하려면:" -ForegroundColor Yellow
Write-Host "  1. 이 파일을 클라이언트 PC에 복사: setup-client.ps1" -ForegroundColor WhiteWrite-Host "  1. 이 파일을 클라이언트 PC에 복사: setup-client.ps1" -ForegroundColor White
Write-Host "  2. PowerShell을 관리자 권한으로 실행" -ForegroundColor White한으로 실행" -ForegroundColor White
        Write-Host "  3. 실행 정책 허용 후 스크립트 실행:" -ForegroundColor White용 후 스크립트 실행:" -ForegroundColor White
Write-Host "     Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass" -ForegroundColor GrayutionPolicy Bypass" -ForegroundColor Gray
        Write-Host "     .\setup-client.ps1" -ForegroundColor Grayrite-Host "     .\setup-client.ps1" -ForegroundColor Gray
        Write-Host "  4. 브라우저에서 http://portal.dev.local 접속 확인" -ForegroundColor WhiteWrite-Host "  4. 브라우저에서 http://portal.dev.local 접속 확인" -ForegroundColor White
        Write-Host "  서버 LAN IP: $lanIP" -ForegroundColor CyananIP" -ForegroundColor Cyan
Write-Host "═══════════════════════════════════════════════════════" -ForegroundColor Yellow════════════════════════" -ForegroundColor Yellow
