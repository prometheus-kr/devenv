# DevEnv — 사내 협업 도구 Docker Compose 환경

소스저장소(Gitea) · 파일저장소(Nextcloud) · 문서저장소(BookStack)를 **Keycloak SSO**로 통합한 개발팀 협업 환경.

## 서비스 구성

| 서비스 | URL (기본 `BASE_DOMAIN=dev.local`) | 설명 |
|--------|-----|------|
| **포탈** | http://portal.dev.local | 서비스 대시보드, SSO 로그인/로그아웃 |
| **Gitea** | http://git.dev.local | Git 소스 저장소 |
| **Nextcloud** | http://file.dev.local | 파일 저장소 |
| **BookStack** | http://docs.dev.local | 문서/위키 저장소 |
| **Keycloak** | http://sso.dev.local | SSO 관리 콘솔 |

> `.env`의 `BASE_DOMAIN`을 변경하면 모든 도메인이 자동 반영됩니다.

## 요구사항

- **Windows** + **PowerShell 7+** (pwsh)
- **Docker Desktop** 실행 중
- RAM **2.6GB 이상** 권장

## 빠른 시작

```powershell
# 1. .env 파일 생성 (최초 1회)
Copy-Item .env.example .env
# .env 파일을 열어 비밀번호를 설정하세요

# 2. 서비스 시작 (관리자 권한으로 실행 권장)
.\start.ps1
```

`start.ps1`이 자동으로:
- hosts 파일에 `*.{BASE_DOMAIN}` 도메인 등록
- 템플릿 파일에서 설정 파일 자동 생성 (realm JSON, nginx conf, portal HTML)
- Docker Compose 시작 및 헬스체크
- 각 서비스 OIDC 초기설정 (멱등성 보장)
- 클라이언트용 `setup-client.ps1` 동적 생성

### start.ps1 옵션

| 옵션 | 설명 |
|------|------|
| `-SkipHosts` | hosts 파일 수정 건너뛰기 |
| `-SkipInit` | 서비스 초기설정 건너뛰기 |
| `-Pull` | 최신 이미지 pull 후 시작 |

## 타 PC에서 접속

`start.ps1` 실행 완료 후 생성되는 `setup-client.ps1`을 클라이언트 PC에 복사하여 실행:

```powershell
# 클라이언트 PC에서 (관리자 권한 PowerShell)
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
.\setup-client.ps1
```

## 서비스 중지

```powershell
# 서비스 중지 (데이터 유지)
.\stop.ps1

# 완전 초기화 (모든 데이터 삭제)
.\stop.ps1 -Clean
```

## 백업 / 복원

```powershell
# 백업 (단일 zip 파일 생성)
.\backup.ps1

# 복원 (대화형 선택)
.\restore.ps1

# 복원 (파일 직접 지정)
.\restore.ps1 -File backups\devenv-backup-20260327_143000.zip
```

## 계정 정보

| 서비스 | 아이디 | 비밀번호 | 비고 |
|--------|--------|----------|------|
| Keycloak (master) | admin | .env의 ADMIN_PASSWORD | 마스터 관리자 |
| Keycloak (devteam) | devadmin | .env의 ADMIN_PASSWORD | realm 관리자 |
| Gitea | devadmin | .env의 ADMIN_PASSWORD | 자동 생성 |
| Nextcloud | admin | .env의 ADMIN_PASSWORD | 자동 생성 |
| BookStack | - | - | SSO 첫 로그인 시 자동 생성 |

일반 개발자는 http://sso.dev.local 에서 직접 가입 → 관리자가 Keycloak 콘솔에서 **Email Verified** 체크 시 사용 가능.

## 파일 구조

```
devenv/
├── .env                      # 환경변수 (비밀번호 포함, .gitignore)
├── .env.example              # .env 템플릿
├── .gitignore
├── docker-compose.yml        # 전체 서비스 정의
├── start.ps1                 # 시작 (자동 초기화)
├── stop.ps1                  # 중지 / 초기화
├── backup.ps1                # 백업
├── restore.ps1               # 복원
├── PLAN.md                   # 상세 계획서
├── keycloak/
│   ├── realm-devteam.template.json  # SSO realm 템플릿
│   └── realm-devteam.json           # (자동 생성, .gitignore)
├── nginx/
│   ├── default.template.conf        # 리버스 프록시 템플릿
│   └── default.conf                 # (자동 생성, .gitignore)
├── portal/
│   ├── index.template.html          # 포탈 페이지 템플릿
│   ├── index.html                   # (자동 생성, .gitignore)
│   └── silent-check-sso.html        # SSO 체크용
└── scripts/
    ├── init-db.sh                # PostgreSQL 다중 DB 생성
    ├── init-services.ps1         # 서비스별 OIDC 설정
    └── patch-bookstack-oidc.php  # BookStack HTTP OIDC 허용 패치
```

## 에어갭 환경

인터넷 미연결 환경에서는 이미지를 사전 다운로드/로드:

```powershell
# 인터넷 PC에서
docker save -o devenv-images.tar `
  postgres:16-alpine mariadb:11 `
  quay.io/keycloak/keycloak:24.0 `
  gitea/gitea:1.22 nextcloud:31-apache `
  lscr.io/linuxserver/bookstack:24.12.1 `
  nginx:1.27-alpine

# 사내 서버에서
docker load -i devenv-images.tar
```
