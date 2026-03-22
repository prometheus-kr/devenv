# 사내 개발환경 (Docker Compose)

> Keycloak SSO 기반 통합 개발환경: GitLab · Jenkins · Vikunja · Wiki.js

---

## 아키텍처 구성도

```
[브라우저] ──▶ [Nginx :80] ──┬── keycloak.dev.local     ──▶ Keycloak  (SSO)
                              ├── gitlab.dev.local   ──▶ GitLab CE (Git)
                              ├── jenkins.dev.local  ──▶ Jenkins   (CI/CD)
                              ├── vikunja.dev.local  ──▶ Vikunja   (프로젝트 관리)
                              └── wikijs.dev.local     ──▶ Wiki.js   (문서 관리)

[PostgreSQL] ◀── Keycloak, Wiki.js, Vikunja 공유 DB
[GitLab]     ◀── 자체 내장 PostgreSQL

    ┌─────────────────────────────────────────┐
    │  Keycloak SSO (OIDC)                    │
    │  devadmin / Admin123!                   │
    │                                         │
    │  GitLab ◀──── OIDC ────▶ Keycloak      │
    │  Jenkins ◀─── OIDC ────▶ Keycloak      │
    │  Vikunja ◀─── OIDC ────▶ Keycloak      │
    │  Wiki.js ◀─── OIDC ────▶ Keycloak      │
    └─────────────────────────────────────────┘
    → 한번 로그인으로 모든 서비스 SSO 연동
```

## 서비스 목록

| 서비스 | URL | 용도 | 인증 |
|--------|-----|------|------|
| **Keycloak** | http://keycloak.dev.local | SSO 로그인 / 사용자 관리 | admin / Admin123! |
| **GitLab CE** | http://gitlab.dev.local | Git 저장소, 코드 리뷰, MR | SSO (내장: root / Admin123!) |
| **Jenkins** | http://jenkins.dev.local | CI/CD 파이프라인 | SSO (비상: admin / Admin123!) |
| **Vikunja** | http://vikunja.dev.local | 프로젝트 관리 (태스크/칸반) | SSO |
| **Wiki.js** | http://wikijs.dev.local | 문서/위키 관리 | SSO |

**통합 계정: `devadmin / Admin123!`** — 모든 서비스에서 Keycloak SSO로 로그인

---

## 사전 요구사항

- **Docker Desktop** (Windows) 또는 **Docker Engine** + **Docker Compose v2**
- 최소 **16GB RAM** (권장 32GB)
- 최소 **50GB 디스크** 여유 공간

---

## 1단계: 사전 준비

### 1.1 hosts 파일 설정

서버 컴퓨터의 IP 주소를 확인한 후, **모든 개발자 PC**와 **서버** 자체의 hosts 파일에 추가합니다.

```
# Windows: C:\Windows\System32\drivers\etc\hosts
# 서버 IP를 실제 값으로 변경하세요

192.168.1.100  keycloak.dev.local
192.168.1.100  gitlab.dev.local
192.168.1.100  jenkins.dev.local
192.168.1.100  vikunja.dev.local
192.168.1.100  wikijs.dev.local
```

> **팁**: PowerShell 관리자 모드에서 아래 명령으로 한번에 추가:
> ```powershell
> $ip = "192.168.1.100"  # 실제 서버 IP
> $entries = @("sso","gitlab","jenkins","project","wiki") | ForEach-Object { "$ip  $_.dev.local" }
> $entries | Add-Content C:\Windows\System32\drivers\etc\hosts
> ```

### 1.2 .env 파일 수정

`.env` 파일을 열어 **반드시 비밀번호를 변경**합니다:

```env
DOMAIN=dev.local
ADMIN_PASSWORD=여기를_변경하세요
POSTGRES_PASSWORD=여기를_변경하세요
```

---

## 2단계: 인터넷이 안 되는 환경 (에어갭) 준비

인터넷이 가능한 컴퓨터에서 Docker 이미지를 미리 받아 이동합니다.

### 2.1 인터넷이 되는 PC에서 이미지 다운로드

```powershell
# 이미지 Pull
docker pull postgres:16-alpine
docker pull quay.io/keycloak/keycloak:24.0
docker pull gitlab/gitlab-ce:latest
docker pull jenkins/jenkins:lts
docker pull vikunja/vikunja:latest
docker pull ghcr.io/requarks/wiki:2
docker pull nginx:alpine

# 이미지를 파일로 저장
docker save -o dev-images.tar `
  postgres:16-alpine `
  quay.io/keycloak/keycloak:24.0 `
  gitlab/gitlab-ce:latest `
  jenkins/jenkins:lts `
  vikunja/vikunja:latest `
  ghcr.io/requarks/wiki:2 `
  nginx:alpine
```

### 2.2 사내 서버로 이동 후 로드

```powershell
# USB 등으로 dev-images.tar 파일 이동 후
docker load -i dev-images.tar
```

### 2.3 Jenkins 이미지 빌드 (플러그인 포함)

Jenkins는 커스텀 Dockerfile로 플러그인을 사전 설치합니다.
인터넷이 되는 PC에서 빌드 후 저장하는 것을 권장합니다:

```powershell
# 인터넷 되는 PC에서
cd jenkins
docker build -t dev-jenkins:lts .
docker save -o jenkins-custom.tar dev-jenkins:lts

# 사내 서버에서
docker load -i jenkins-custom.tar
```

사내 서버에서 직접 빌드하려면, `docker-compose.yml`에서 Jenkins 서비스의 `build` 대신 `image: dev-jenkins:lts`로 변경하세요.

---

## 3단계: 서비스 시작

```powershell
# 관리자 PowerShell에서 실행 (hosts 파일 자동 등록)
cd "프로젝트_디렉토리"
.\start.ps1
```

> `start.ps1`이 자동으로 수행하는 작업:
> 1. hosts 파일 등록 (관리자 권한 필요)
> 2. Jenkins 커스텀 이미지 빌드
> 3. `docker compose up -d`
> 4. 서비스 헬스체크
> 5. Wiki.js OIDC 등 초기 설정 자동화

옵션:
- `-SkipHosts`: hosts 파일 수정 건너뛰기
- `-SkipBuild`: Jenkins 이미지 빌드 건너뛰기
- `-SkipInit`: 서비스 초기 설정 건너뛰기
- `-Pull`: 최신 이미지 pull

> 최초 실행 시 GitLab이 시작되기까지 **5~10분** 소요됩니다.
> 상태 확인: `docker compose ps`

---

## 4단계: SSO (Keycloak) 설정

### 4.1 Keycloak 관리 콘솔 접속

1. http://keycloak.dev.local/admin 접속
2. `.env`에 설정한 관리자 계정으로 로그인
3. 좌측 상단 드롭다운에서 **devteam** realm 선택 확인

> realm은 `realm-devteam.json`에 의해 자동 생성됩니다.

### 4.2 사용자 등록

**방법 A** - 관리자가 직접 생성:
1. Keycloak 관리 콘솔 → Users → Add user
2. 정보 입력 후 저장 → Credentials 탭에서 비밀번호 설정

**방법 B** - 사용자 자가 등록:
1. http://keycloak.dev.local/realms/devteam/account 접속
2. "Register" 클릭하여 계정 생성

---

## 5단계: 각 서비스별 SSO 연동

### 5.1 GitLab (자동 설정됨)

GitLab은 `docker-compose.yml`의 OMNIBUS_CONFIG에 OIDC가 미리 설정되어 있습니다.

1. http://gitlab.dev.local 접속
2. 로그인 화면에서 **"SSO 로그인"** 버튼 클릭
3. Keycloak 로그인 → GitLab으로 자동 리다이렉트

> 최초 관리 작업은 root / (GITLAB_ROOT_PASSWORD)로 로그인하세요.

### 5.2 Jenkins (자동 설정됨)

Jenkins는 JCasC(Configuration as Code)와 `oic-auth` 플러그인으로 Keycloak OIDC가 자동 설정됩니다.

1. http://jenkins.dev.local 접속
2. Keycloak SSO 로그인 페이지로 자동 리다이렉트
3. devadmin 계정으로 로그인

> **비상 로그인** (OIDC 장애 시): http://jenkins.dev.local/securityRealm/commenceLogin?from=/manage
> 계정: admin / `.env`의 `ADMIN_PASSWORD`

### 5.3 Vikunja (자동 설정됨)

Vikunja는 `vikunja/config.yml`에 Keycloak OIDC가 미리 설정되어 있습니다.

1. http://vikunja.dev.local 접속
2. **"SSO 로그인"** 버튼 클릭
3. Keycloak 로그인 → Vikunja로 자동 리다이렉트

> 로컬 계정 등록은 비활성화되어 있으며, SSO만 사용 가능합니다.

### 5.4 Wiki.js (자동 설정됨)

Wiki.js는 `start.ps1` 실행 시 `init-services.ps1`이 자동으로 설치 마법사 완료 및 Keycloak OIDC를 설정합니다.

1. http://wikijs.dev.local 접속
2. **"Keycloak SSO 로그인"** 버튼 클릭
3. Keycloak 로그인 → Wiki.js로 자동 리다이렉트

> 내장 관리자: devadmin@dev.local / `.env`의 `ADMIN_PASSWORD`
> 수동 초기화 필요 시: `.\scripts\init-services.ps1`

---

## 운영 가이드

### 서비스 시작 / 중지

```powershell
# 전체 시작
docker compose up -d

# 전체 중지
docker compose down

# 특정 서비스 재시작
docker compose restart gitlab

# 로그 확인
docker compose logs -f keycloak
docker compose logs -f gitlab --tail=100
```

### 데이터 백업

```powershell
# 볼륨 목록 확인
docker volume ls | Select-String "dev-"

# GitLab 백업
docker exec dev-gitlab gitlab-backup create

# PostgreSQL (Keycloak, Wiki.js, Vikunja) 백업
docker exec dev-postgres pg_dumpall -U postgres > backup_postgres.sql

# 전체 볼륨 백업 (서비스 중지 후)
docker compose down
$volumes = @("postgres_data","gitlab_config","gitlab_logs","gitlab_data","jenkins_data","vikunja_files")
foreach ($v in $volumes) {
    $fullName = "test_$v"  # docker compose 프로젝트명_볼륨명
    docker run --rm -v "${fullName}:/data" -v "${PWD}:/backup" alpine tar czf "/backup/backup_${v}.tar.gz" -C /data .
}
```

### 리소스 모니터링

```powershell
# 컨테이너별 리소스 사용량
docker stats --no-stream

# 디스크 사용량
docker system df -v
```

---

## 문제 해결 (Troubleshooting)

### Nginx 502 Bad Gateway

서비스가 아직 시작되지 않은 경우 발생합니다. 잠시 기다린 후 재시도하세요.

```powershell
# 서비스 상태 확인
docker compose ps

# Nginx 재시작 (백엔드 서비스 시작 후)
docker compose restart nginx
```

### GitLab이 시작되지 않음

GitLab은 최초 실행 시 시간이 오래 걸립니다 (5~10분).

```powershell
# 진행 상황 확인
docker compose logs -f gitlab | Select-String "ready"
```

### SSO 로그인이 안 됨

1. **hosts 파일** 확인: 서버와 클라이언트 모두에 설정되어 있는지
2. **Keycloak realm** 확인: devteam realm이 생성되었는지
3. **Client secret** 확인: `.env`와 Keycloak realm의 secret이 일치하는지
4. **Redirect URI** 확인: 서비스 URL이 Keycloak client 설정과 일치하는지

```powershell
# Keycloak OIDC 엔드포인트 테스트
curl http://keycloak.dev.local/realms/devteam/.well-known/openid-configuration
```

### Jenkins 초기 비밀번호를 모를 때

JCasC로 자동 설정되므로 초기 설정 마법사는 비활성화되어 있습니다.
OIDC 장애 시 비상 로그인: http://jenkins.dev.local/securityRealm/commenceLogin?from=/manage
계정: admin / `.env`의 `ADMIN_PASSWORD`

### Jenkins SSO 설정 후 로그인 불가

JCasC로 설정되므로 컨테이너 재시작 시 자동 복구됩니다.

```powershell
docker compose restart jenkins
```

---

## 도메인 변경 시

`.env`의 `DOMAIN`을 변경하면 아래 파일도 함께 수정해야 합니다:

1. **`nginx/default.conf`** - 모든 `server_name`의 도메인
2. **`keycloak/realm-devteam.json`** - 모든 `redirectUris`, `webOrigins`, `rootUrl`, `baseUrl`
3. **`vikunja/config.yml`** - `authurl`, `logouturl`의 도메인
4. **hosts 파일** - 모든 개발자 PC 업데이트

---

## 포트 요약

| 포트 | 서비스 | 설명 |
|------|--------|------|
| 80 | Nginx | 리버스 프록시 (HTTP) |
| 2222 | GitLab | Git SSH |

> 모든 웹 서비스는 Nginx(80)를 통해 서브도메인으로 접근합니다.
