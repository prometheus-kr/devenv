# 사내 협업 도구 Docker Compose 구성 계획

> 소스저장소 · 파일저장소 · 문서저장소를 Keycloak SSO로 통합 연동

---

## 1. 요구사항

| 항목 | 내용 |
|------|------|
| 소스저장소 | Git 호스팅 (코드 리뷰, PR, 이슈 등) |
| 파일저장소 | 팀 파일 공유 / 동기화 / 웹 미리보기 |
| 문서저장소 | 위키 / 기술문서 관리 (Confluence 대체) |
| SSO | 한번 로그인으로 전체 서비스 인증 (OIDC) |
| 라이선스 | Enterprise 기능 잠금 없는 완전 오픈소스 |
| 접근 | 서브도메인 기반 (*.dev.local) |
| 네트워크 | 같은 LAN 내 타 PC에서도 접근 가능해야 함 |
| 운영 | start / stop(완전 초기화) / backup / restore 스크립트 |
| 환경 | Windows + PowerShell (pwsh) |

---

## 2. 서비스 선정

| 역할 | 서비스 | 라이선스 | 선정 이유 |
|------|--------|----------|----------|
| **소스저장소** | **Gitea** | MIT | 경량(256MB RAM), 전체 기능 오픈, 네이티브 OIDC, Go 단일 바이너리 |
| **파일저장소** | **Nextcloud** | AGPLv3 | 가장 대중적 자체호스팅 파일 공유, OIDC 앱 지원, 데스크톱/모바일 동기화 |
| **문서저장소** | **BookStack** | MIT | 책>챕터>페이지 계층 구조, WYSIWYG+마크다운, 네이티브 OIDC |
| **SSO** | **Keycloak** | Apache 2.0 | 업계 표준 IdP, OIDC/SAML, 완전 오픈소스 |
| **리버스 프록시** | **Nginx** | BSD | 서브도메인 라우팅, 가볍고 안정적 |
| **DB** | **PostgreSQL 16** | PostgreSQL License | Keycloak, Gitea, Nextcloud 공유 DB |
| **DB (BookStack전용)** | **MariaDB 11** | GPLv2 | BookStack은 MySQL/MariaDB만 지원 |

### 탈락 후보

| 서비스 | 탈락 이유 |
|--------|----------|
| GitLab CE | RAM 8GB+ 필요, 기능 과잉, Enterprise 잠금 기능 多 |
| Seafile | OAuth 설정이 복잡, memcached 의존, 속성 매핑 이슈 경험 |
| Wiki.js | 개발 정체 (v3 미출시), GraphQL API만 제공 → 자동화 어려움 |
| Forgejo | Gitea 포크로 안정성 미검증 |

---

## 3. 아키텍처

```
[브라우저] ──▶ [Nginx :80] ──┬── portal.dev.local    ──▶ 포탈 (static HTML)
                              ├── sso.dev.local      ──▶ Keycloak :8080 (SSO)
                              ├── git.dev.local      ──▶ Gitea :3000   (소스저장소)
                              ├── file.dev.local     ──▶ Nextcloud :80 (파일저장소)
                              └── docs.dev.local     ──▶ BookStack :80   (문서저장소)

[PostgreSQL] ◀── Keycloak, Gitea, Nextcloud 공유 DB
[MariaDB]    ◀── BookStack 전용 DB (MySQL/MariaDB만 지원)

    ┌──────────────────────────────────────┐
    │  Keycloak SSO (OIDC)                 │
    │                                      │
    │  Portal    ◀── OIDC ──▶ Keycloak    │
    │  Gitea     ◀── OIDC ──▶ Keycloak    │
    │  Nextcloud ◀── OIDC ──▶ Keycloak    │
    │  BookStack ◀── OIDC ──▶ Keycloak    │
    └──────────────────────────────────────┘
    → 한번 로그인으로 모든 서비스 SSO 연동
```

### Docker 내부 DNS 해결

컨테이너 내부에서 OIDC 토큰 교환 시 `sso.dev.local` 등을 해석해야 하므로,
Nginx 서비스에 Docker network alias를 설정:
```yaml
nginx:
  networks:
    devnet:
      aliases:
        - sso.dev.local
        - portal.dev.local
        - git.dev.local
        - file.dev.local
        - docs.dev.local
```
→ 컨테이너 내부에서도 `http://sso.dev.local` → Nginx → Keycloak 경로로 해석됨

---

## 4. 도메인 체계

| 서비스 | URL | 포트 | 설명 |
|--------|-----|------|------|
| **포탈** | **http://portal.dev.local** | 80 (Nginx) | **서비스 대시보드 + SSO 로그인/로그아웃** |
| Keycloak | http://sso.dev.local | 80 (Nginx) | SSO 관리 콘솔 |
| Gitea | http://git.dev.local | 80 (Nginx) | Git 웹 UI |
| Gitea SSH | ssh://git@{서버IP}:2222 | 2222 (직접) | Git SSH |
| Nextcloud | http://file.dev.local | 80 (Nginx) | 파일 웹 UI |
| BookStack | http://docs.dev.local | 80 (Nginx) | 문서 웹 UI |

### 네트워크 접근

- **Nginx**는 `0.0.0.0:80`에 바인드 → 모든 네트워크 인터페이스에서 접근 가능
- **서버 PC** (Docker 실행 PC): hosts에 `127.0.0.1 portal.dev.local sso.dev.local git.dev.local ...` 등록
- **클라이언트 PC** (타 개발자): hosts에 `{서버 LAN IP} portal.dev.local sso.dev.local git.dev.local ...` 등록
- `start.ps1` 실행 시 서버 LAN IP를 자동 감지 → `setup-client.ps1`을 동적 생성
- 클라이언트 개발자는 서버에서 `setup-client.ps1`을 복사해 실행만 하면 됨 (IP 입력 불필요)

---

## 5. 파일 구조

```
devenv/
├── .env                        # 비밀번호, 도메인 등 환경변수 (⚠ .gitignore 등록)
├── .env.example                # .env 템플릿 (변수명 + 설명, 값은 비워둘)
├── .gitignore                  # .env, setup-client.ps1, backups/ 제외
├── docker-compose.yml          # 전체 서비스 정의
├── start.ps1                   # 시작 스크립트
├── stop.ps1                    # 중지 스크립트 (-Clean: 완전 초기화)
├── backup.ps1                  # 전체 백업
├── restore.ps1                 # 백업 복원
├── README.md                   # 설치/운영 가이드
├── PLAN.md                     # 이 파일 (계획서)
├── setup-client.ps1            # (start.ps1이 동적 생성) 클라이언트 PC용 hosts 등록
├── keycloak/
│   ├── realm-devteam.template.json  # SSO realm 템플릿 (__BASE_DOMAIN__ 등 플레이스홀더)
│   └── realm-devteam.json           # (start.ps1이 자동 생성, .gitignore)
├── nginx/
│   ├── default.template.conf        # 리버스 프록시 템플릿
│   └── default.conf                 # (start.ps1이 자동 생성, .gitignore)
├── portal/
│   ├── index.template.html          # 포탈 페이지 템플릿
│   ├── index.html                   # (start.ps1이 자동 생성, .gitignore)
│   └── silent-check-sso.html        # Keycloak JS adapter silent SSO 체크용 iframe 페이지
└── scripts/
    ├── init-db.sh                   # PostgreSQL 다중 DB/사용자 초기 생성
    ├── init-services.ps1            # 서비스별 OIDC 초기설정 자동화
    └── patch-bookstack-oidc.php     # BookStack OIDC HTTP 허용 패치 (개발환경)
```

---

## 6. Docker Compose 서비스 명세

| 서비스명 | 이미지 | 내부 포트 | 외부 포트 | DB | 볼륨 |
|----------|--------|----------|----------|-----|------|
| postgres | postgres:16-alpine | 5432 | - | - | postgres_data |
| mariadb | mariadb:11 | 3306 | - | - | mariadb_data |
| keycloak | quay.io/keycloak/keycloak:24.0 | 8080 | - | keycloak (PG) | - |
| gitea | gitea/gitea:1.22 | 3000, 22 | 2222(SSH) | gitea (PG) | gitea_data |
| nextcloud | nextcloud:31-apache | 80 | - | nextcloud (PG) | nextcloud_data |
| bookstack | lscr.io/linuxserver/bookstack:24.12.1 | 80 | - | bookstack (MariaDB) | bookstack_data |
| nginx | nginx:1.27-alpine | 80 | ${HTTP_PORT:-80} | - | ./portal (ro) |

> 이미지 버전을 명시하여 재현성 확보. `latest` 사용 금지.

### 주요 서비스 환경변수 (구동 필수)

**PostgreSQL**: `scripts/init-db.sh`를 `/docker-entrypoint-initdb.d/`에 마운트.
최초 실행 시 `keycloak`, `gitea`, `nextcloud` 3개 DB + 사용자 자동 생성.

**MariaDB**: BookStack 전용. `MYSQL_DATABASE=bookstack`, `MYSQL_USER`, `MYSQL_PASSWORD` 환경변수.

**Keycloak**:
- `command: start-dev --import-realm` — 개발 모드 + realm 자동 import
- `keycloak/realm-devteam.json` → `/opt/keycloak/data/import/` 볼륨 마운트
- `KC_PROXY_HEADERS=xforwarded` — 프록시 헤더 인식
- `KC_HTTP_ENABLED=true` — HTTP 허용 (SSL 미사용)
- Nginx에서 `X-Forwarded-*` 헤더 전달 필수

**Gitea**:
- `ROOT_URL=http://git.dev.local` — 프록시 뒤 URL 생성
- `SSH_PORT=2222` — Git clone SSH URL에 표시되는 포트
- `SSH_DOMAIN=git.dev.local` — Git clone SSH URL에 표시되는 도메인
- `INSTALL_LOCK=true` — 설치 마법사 스킵

**Nextcloud** (init-services.ps1에서 설정):
- `trusted_proxies` — Nginx 컨테이너 IP 등록
- `overwrite.cli.url=http://file.dev.local`
- `overwriteprotocol=http`

**Nginx**:
- `client_max_body_size 10G` — 파일 업로드 크기 제한 (기본 1MB → 파일저장소 용도로 상향)
- 프록시 헤더: `X-Forwarded-For`, `X-Forwarded-Proto`, `X-Forwarded-Host`
- `portal.dev.local` — 포탈 정적 파일 서빙 (`./portal:/usr/share/nginx/html/portal:ro` 볼륨 마운트)

### 리소스 예상

| 서비스 | RAM (최소) | RAM (권장) |
|--------|-----------|-----------|
| PostgreSQL | 128MB | 256MB |
| MariaDB | 128MB | 256MB |
| Keycloak | 512MB | 1GB |
| Gitea | 128MB | 256MB |
| Nextcloud | 256MB | 512MB |
| BookStack | 128MB | 256MB |
| Nginx | 16MB | 32MB |
| **합계** | **~1.3GB** | **~2.6GB** |

---

## 7. SSO 연동 방식

### Keycloak Realm: devteam

| 클라이언트 | Client ID | Redirect URI | 방식 |
|-----------|-----------|-------------|------|
| **포탈** | **portal** | **http://portal.dev.local/*** | **OIDC (Keycloak JS adapter, public client)** |
| Gitea | gitea | http://git.dev.local/* | OIDC (네이티브 설정) |
| Nextcloud | nextcloud | http://file.dev.local/* | OIDC (앱 설치 후 설정) |
| BookStack | bookstack | http://docs.dev.local/* | OIDC (환경변수 설정) |

> **Redirect URI 와일드카드**: 개발 환경이므로 모든 클라이언트에 `/*` 패턴 사용.
> 실제 콜백 경로 — Gitea: `/user/oauth2/keycloak/callback`, Nextcloud: `/apps/user_oidc/code`, BookStack: `/oidc/callback`

### 사용자 가입 / 승인 정책

- **셀프 가입 허용**: Keycloak 로그인 화면에 "가입" 링크 표시 (Registration enabled)
- **이메일 인증 활성화 (Verify Email = true)**: 단, SMTP 미설정 → 인증 메일 발송 불가
  - 가입한 사용자는 "이메일 인증 대기" 상태로 로그인 차단
  - 커스텀 코드 불필요 — Keycloak 내장 기능만으로 구현
- **관리자 승인 방법**: admin이 Keycloak 콘솔(http://sso.dev.local)에서
  해당 사용자의 **Email Verified = true** 체크 → 즉시 서비스 접근 가능
- **승인 전 접속 시**: 로그인 후 "이메일 인증을 완료해주세요" 화면에서 차단
- **realm-devteam.json 설정**:
  ```json
  "registrationAllowed": true,
  "verifyEmail": true,
  "smtpServer": {}    // 빈 값 → 메일 발송 불가 → admin 수동 승인 유도
  ```
- **⚠ SMTP 미설정 리스크**: 등록 직후 이메일 발송 실패로 에러 페이지가 보일 수 있음.
  계정은 생성되며 admin이 수동 승인 가능. 문제 시 **MailPit** 컨테이너 추가로 해결.

### 사전 등록 계정

- **Keycloak 마스터 관리자**: admin / (ADMIN_PASSWORD from .env) — master realm, 콘솔 접근용
- **devteam realm 관리자**: devadmin / (ADMIN_PASSWORD from .env) — enabled, Email Verified, realm-admin 역할
- 일반 개발자는 SSO 가입 화면에서 직접 가입 → admin이 Email Verified 체크하면 사용 가능

### 포탈 페이지 설계

**URL**: `http://portal.dev.local`
**파일**: `portal/index.html` (정적 HTML, Nginx가 직접 서빙)

#### 기능
1. **서비스 링크 목록** — 카드형 UI로 각 서비스 바로가기 표시
   - 소스 저장소 (Gitea) → http://git.dev.local
   - 파일 저장소 (Nextcloud) → http://file.dev.local
   - 문서 저장소 (BookStack) → http://docs.dev.local
   - SSO 관리 콘솔 (Keycloak) → http://sso.dev.local (관리자용)
2. **SSO 로그인/로그아웃** — Keycloak JS adapter 사용
   - 미인증 시: "SSO 로그인" 버튼 표시
   - 인증 후: 사용자 이름/이메일 표시 + "로그아웃" 버튼
3. **계정 관리** — Keycloak Account Console로 링크
   - http://sso.dev.local/realms/devteam/account (비밀번호 변경, 프로필 수정)

#### Keycloak 클라이언트 설정 (realm-devteam.json)
```json
{
  "clientId": "portal",
  "rootUrl": "http://portal.dev.local",
  "publicClient": true,
  "directAccessGrantsEnabled": false,
  "redirectUris": ["http://portal.dev.local/*"],
  "webOrigins": ["http://portal.dev.local"],
  "protocol": "openid-connect",
  "standardFlowEnabled": true
}
```
> **public client** (secret 없음) — 브라우저 SPA에서 직접 사용하므로 confidential 불필요.

#### Keycloak JS Adapter
- CDN 불가 (LAN 환경) → Keycloak 서버에서 직접 로드:
  `<script src="http://sso.dev.local/js/keycloak.js"></script>`
- 초기화 코드:
  ```javascript
  const keycloak = new Keycloak({
    url: 'http://sso.dev.local',
    realm: 'devteam',
    clientId: 'portal'
  });
  keycloak.init({
    onLoad: 'check-sso',
    silentCheckSsoRedirectUri: window.location.origin + '/silent-check-sso.html'
  }).then(authenticated => {
      if (authenticated) {
        // 사용자 정보 표시: keycloak.tokenParsed.name, .email
        // 로그아웃: keycloak.logout({ redirectUri: window.location.origin })
      } else {
        // 로그인 버튼 표시: keycloak.login()
      }
    });
  ```
- `check-sso`: 페이지 로드 시 이미 SSO 세션 있으면 자동 인증, 없으면 로그인 버튼만 표시
- `silentCheckSsoRedirectUri`: hidden iframe으로 SSO 상태 확인 (리다이렉트 없이)
- `silent-check-sso.html`: 내용은 `<html><body><script>parent.postMessage(location.href, location.origin)</script></body></html>` — Keycloak 공식 가이드 참조
- `keycloak.logout({ redirectUri })`: 로그아웃 후 포탈로 복귀 (미지정 시 Keycloak 페이지에 머무름)

#### Nginx 설정 (portal.dev.local 서버 블록)
```nginx
server {
    listen 80;
    server_name portal.dev.local;
    root /usr/share/nginx/html/portal;
    index index.html;
    location / {
        try_files $uri $uri/ /index.html;
    }
}
```
> `portal/` 디렉토리를 Nginx 컨테이너에 볼륨 마운트: `./portal:/usr/share/nginx/html/portal:ro`

#### UI 레이아웃 (단일 HTML)
```
┌─────────────────────────────────────────────────────┐
│  DevTeam Portal                    [사용자명] [로그아웃] │
│                            또는    [SSO 로그인]       │
├─────────────────────────────────────────────────────┤
│                                                      │
│  ┌──────────┐  ┌──────────┐  ┌──────────┐          │
│  │  📦 소스  │  │  📁 파일  │  │  📄 문서  │          │
│  │  저장소   │  │  저장소   │  │  저장소   │          │
│  │  Gitea   │  │ Nextcloud│  │ BookStack│          │
│  └──────────┘  └──────────┘  └──────────┘          │
│                                                      │
│  ┌──────────┐                                        │
│  │  🔑 SSO  │                                        │
│  │  관리콘솔│  ← 로그인 여부와 관계없이 항상 표시     │
│  │ Keycloak │                                        │
│  └──────────┘                                        │
│                                                      │
└─────────────────────────────────────────────────────┘
```
- 인라인 CSS로 구현 (외부 의존성 없음, 에어갭 호환)
- 반응형 카드 그리드 (CSS Grid / Flexbox)
- SSO 관리 콘솔 카드는 항상 표시 (계정 관리는 헤더 버튼으로 제공)

---

## 8. 스크립트 설계

### start.ps1 — 완전 자동화 (Zero-Config)

**목표**: `.\start.ps1` 한번 실행으로 모든 서비스가 SSO 연동 완료 상태가 되어야 함.
관리자/개발자가 **추가 설정 없이** 바로 SSO 로그인 가능해야 함.

```
실행 흐름:
1. Docker Desktop 실행 확인
2. .env 파일 검증 (BOOKSTACK_APP_KEY 미설정 시 자동 생성)
3. 템플릿 확장 (Expand-Template 함수):
   - keycloak/realm-devteam.template.json → realm-devteam.json
   - nginx/default.template.conf → default.conf
   - portal/index.template.html → index.html
   ※ __BASE_DOMAIN__, __KEYCLOAK_CLIENT_SECRET_*__ 등 플레이스홀더를 .env 값으로 치환
4. 서버 LAN IP 자동 감지
5. hosts 파일에 *.dev.local → 127.0.0.1 등록 (관리자 권한)
6. docker compose up -d
7. 서비스 헬스체크 (PostgreSQL + MariaDB → Keycloak → 나머지 순서)
8. 서비스별 초기화 스크립트 순차 호출:
   ├── Initialize-Keycloak   : realm 자동 생성 확인
   ├── Initialize-Gitea      : 관리자 생성 + OAuth2 소스 등록
   ├── Initialize-Nextcloud  : 관리자 생성 + OIDC 앱 설치 + 프로바이더 등록
   └── Initialize-BookStack  : .env 동기화 + OIDC HTTP 패치 + 관리자 생성
9. 최종 검증 (각 서비스 로그인 페이지에 SSO 버튼 존재 확인)
10. 서비스 URL + 계정 정보 출력
11. setup-client.ps1 동적 생성 (서버 LAN IP를 하드코딩)
12. 클라이언트 접속 안내 출력:
    - 서버 LAN IP 표시
    - "setup-client.ps1 을 클라이언트 PC에 복사 후 실행" 안내
```

옵션:
- `-SkipHosts`: hosts 파일 수정 건너뛰기
- `-SkipInit`: 초기 설정 건너뛰기
- `-Pull`: 최신 이미지 pull

### scripts/init-services.ps1 — 서비스별 초기화 상세

모든 초기화 함수는 **멱등성** 보장: 이미 설정된 경우 자동 스킵.

#### Keycloak (자동 — realm import)
```
- command: start-dev --import-realm
- keycloak/realm-devteam.json → /opt/keycloak/data/import/ 에 볼륨 마운트
- 클라이언트 4개 사전 등록: portal, gitea, nextcloud, bookstack
- 기본 사용자 devadmin 사전 생성
- 초기화 스크립트에서는 realm 활성 여부만 확인
```

#### Gitea (docker exec CLI 자동화)
```
1. 헬스체크 대기 (http://git.dev.local/api/v1/version)
2. 관리자 계정 존재 확인
   - 없으면: docker exec → gitea admin user create --admin ...
3. OAuth2 인증 소스 등록 확인
   - 없으면: docker exec → gitea admin auth add-oauth \
       --name keycloak \
       --provider openidConnect \
       --key gitea \
       --secret (from .env) \
       --auto-discover-url http://sso.dev.local/realms/devteam/.well-known/openid-configuration \
       --skip-local-2fa=true
   ※ API 대신 CLI 사용 — 버전 간 API 호환성 문제 회피
   ※ --name은 "keycloak" 사용 (Keycloak redirect_uri의 auth source 이름과 일치 필요)
4. docker-compose.yml에서 OAuth2 자동 등록 환경변수 설정:
   - GITEA__service__ALLOW_ONLY_EXTERNAL_REGISTRATION=true (일반 가입 차단, OAuth만 허용)
   - GITEA__oauth2_client__ENABLE_AUTO_REGISTRATION=true (SSO 로그인 시 자동 계정 생성)
   - GITEA__oauth2_client__ACCOUNT_LINKING=auto (이메일 기준 기존 계정 자동 연결)
   - GITEA__oauth2_client__USERNAME=preferred_username
5. 검증: 로그인 페이지에 "keycloak" 버튼 확인
```

#### Nextcloud (occ 명령어 자동화)
```
1. 헬스체크 대기
2. 설치 마법사 자동 완료 (첫 실행 시)
   - docker exec -u www-data occ maintenance:install --admin-user --admin-pass --database pgsql ...
   - 또는 환경변수(NEXTCLOUD_ADMIN_USER 등)로 자동 완료
   ※ occ 명령어는 반드시 `-u www-data`로 실행
3. 신뢰 도메인 추가
   - occ config:system:set trusted_domains 1 --value=file.dev.local
4. OIDC 앱 설치
   - occ app:install user_oidc   (※ 에어갭 환경에서는 앱 번들을 사전 마운트)
   - occ app:enable user_oidc
5. HTTP 환경 허용 설정
   - occ config:app:set user_oidc allow_insecure_http --value=1
   - occ config:system:set allow_local_remote_servers --value=true --type=boolean
6. OIDC 프로바이더 등록
   - occ user_oidc:provider keycloak \
       --clientid=nextcloud \
       --clientsecret=(...) \
       --discoveryuri=http://sso.dev.local/realms/devteam/.well-known/openid-configuration \
       --scope="openid email profile" \
       --unique-uid=0 \
       --mapping-uid=preferred_username
7. 로컬 로그인 비활성화 (SSO 전용)
   - occ config:app:set user_oidc allow_multiple_user_backends --value=0
8. 검증: 로그인 페이지에 SSO 버튼 확인
```

#### BookStack (환경변수 + 초기화 스크립트)
```
- docker-compose.yml 환경변수로 OIDC 설정:
  APP_URL=http://docs.dev.local
  AUTH_METHOD=oidc
  OIDC_NAME="SSO 로그인"
  OIDC_DISPLAY_NAME_CLAIMS=name
  OIDC_CLIENT_ID=bookstack
  OIDC_CLIENT_SECRET=(from .env)
  OIDC_ISSUER=http://sso.dev.local/realms/devteam
  OIDC_ISSUER_DISCOVER=true
  DB_HOST=mariadb
  DB_DATABASE=bookstack
  DB_USERNAME=bookstack
  DB_PASSWORD=(from .env)

- ⚠ LinuxServer.io 이미지 문제: 최초 기동 시 /config/www/.env를 기본값으로
  생성하고, 이후 컨테이너 환경변수를 반영하지 않음.
  → init-services.ps1에서 printenv로 환경변수를 추출하여 .env 파일 직접 재생성
  → sed로 값에 따옴표 추가 (OIDC_NAME에 공백 포함 → dotenv 파싱 에러 방지)

- ⚠ BookStack OIDC HTTPS 강제: OidcProviderSettings.php에서 issuer URL과
  endpoint URL(tokenEndpoint, authorizationEndpoint, userinfoEndpoint)에
  https:// 를 하드코딩으로 요구함.
  → scripts/patch-bookstack-oidc.php로 http:// 허용 패치 적용 (개발환경)
  → 컨테이너 재시작마다 패치 재적용 필요 (init-services.ps1에서 자동 처리)

- 관리자 계정: bookstack:create-admin artisan 명령으로 생성
- 첫 SSO 로그인 시 일반 사용자 자동 생성
```

### stop.ps1

```
실행 흐름:
1. docker compose down (데이터 유지)
   또는
   -Clean: 확인 프롬프트 → docker compose down -v (볼륨 삭제 = 완전 초기화)
```

### backup.ps1

```
실행 흐름:
0. 임시 백업 디렉토리 생성 (backups/_tmp_YYYYMMDD_HHmmss/)
1. PostgreSQL pg_dumpall → backup.sql (DB 실행 중 덤프)
2. MariaDB mysqldump → bookstack.sql (DB 실행 중 덤프)
3. docker compose stop (볼륨 파일 일관성 보장)
4. 각 볼륨 데이터를 임시 디렉토리에 tar로 추출
   - postgres_data.tar, mariadb_data.tar, gitea_data.tar,
     nextcloud_data.tar, bookstack_data.tar
5. 임시 디렉토리 전체를 단일 zip 파일로 압축
   → backups/devenv-backup-YYYYMMDD_HHmmss.zip
6. 임시 디렉토리 삭제
7. docker compose start (서비스 재개)
8. 최종 zip 파일 경로 + 크기 출력
```

옵션:
- `-BackupDir`: 백업 zip 저장 경로 지정

### restore.ps1

```
사용법: .\restore.ps1 -File backups/devenv-backup-20260327_143000.zip
        .\restore.ps1   (파라미터 없으면 backups/ 내 최근 zip 목록 표시 → 선택)

실행 흐름:
1. -File 파라미터로 zip 파일 지정, 또는 대화형 선택
2. 확인 프롬프트 (기존 데이터 덮어쓰기 경고)
3. docker compose down -v (기존 볼륨 삭제)
4. zip → 임시 디렉토리에 압축 해제
5. 볼륨 재생성 + tar 복원 (postgres_data, mariadb_data, gitea_data, nextcloud_data, bookstack_data)
   - docker run --rm -v 볼륨명:/data -v 임시:/backup alpine tar xf /backup/볼륨.tar -C /data
6. 임시 디렉토리 삭제
7. docker compose up -d (복원된 볼륨으로 기동)
8. 복원 완료 메시지 + 서비스 URL 출력
```

> backup.sql/bookstack.sql은 긴급 복구용 보험으로 포함. 기본 복원은 볼륨 tar 방식 (바이너리 정확 복원).

### setup-client.ps1 — 클라이언트 PC용 hosts 등록 (start.ps1이 동적 생성)

```
start.ps1이 서버 LAN IP를 감지한 후 아래 내용의 스크립트를 자동 생성.
클라이언트 개발자는 파라미터 없이 그냥 실행만 하면 됨.

사용법: .\setup-client.ps1   (파라미터 없음)

생성되는 스크립트 내용:
1. 서버 IP가 하드코딩됨 (예: $ServerIP = "192.168.0.100")
2. 관리자 권한 확인 (없으면 UAC 요청으로 자동 상승)
3. hosts 파일에 다음 추가:
   192.168.0.100 portal.dev.local sso.dev.local git.dev.local file.dev.local docs.dev.local
4. 이미 등록된 경우 IP만 갱신
5. 브라우저에서 http://portal.dev.local 접근 테스트
```

**클라이언트 실행 가이드** (start.ps1 완료 시 콘솔에 출력):
```
═══════════════════════════════════════════════════════
  타 PC에서 접속하려면:
  1. 이 파일을 클라이언트 PC에 복사: setup-client.ps1
  2. PowerShell을 관리자 권한으로 실행
  3. 실행 정책 허용 후 스크립트 실행:
     Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
     .\setup-client.ps1
  4. 브라우저에서 http://portal.dev.local 접속 확인
═══════════════════════════════════════════════════════
```
> 또는 스크립트 자체에 `-ExecutionPolicy Bypass` 자동 상승 로직을 포함시켜
> 클라이언트가 파일을 **우클릭 → PowerShell로 실행**만 해도 동작하게 구현.

### scripts/init-services.ps1

→ 상세 설계는 위 **start.ps1** 섹션의 서비스별 초기화 상세 참고

---

## 9. 구현 순서

| # | 작업 | 의존성 | 예상 파일 |
|---|------|--------|----------|
| 1 | .env 환경변수 정의 | - | .env, .env.example |
| 2 | docker-compose.yml 작성 | .env | docker-compose.yml |
| 3 | Keycloak realm JSON 템플릿 (SSO 클라이언트 사전등록) | - | keycloak/realm-devteam.template.json |
| 4 | Nginx 리버스 프록시 템플릿 | - | nginx/default.template.conf |
| 5 | 포탈 페이지 템플릿 | - | portal/index.template.html, portal/silent-check-sso.html |
| 6 | PostgreSQL 다중 DB 초기화 스크립트 | - | scripts/init-db.sh |
| 7 | BookStack OIDC HTTP 허용 패치 | - | scripts/patch-bookstack-oidc.php |
| 8 | 서비스 초기설정 스크립트 | 2, 3 | scripts/init-services.ps1 |
| 8 | 서비스 초기설정 스크립트 | 2, 3 | scripts/init-services.ps1 |
| 9 | 시작 스크립트 (템플릿 확장 포함) | 2, 4, 8 | start.ps1 |
| 10 | 중지 스크립트 | 2 | stop.ps1 |
| 11 | 백업 스크립트 | 2 | backup.ps1 |
| 12 | 복원 스크립트 | 2, 11 | restore.ps1 |
| 13 | README 문서 | 전체 | README.md |

> setup-client.ps1은 start.ps1이 동적 생성하므로 별도 구현 불필요

---

## 10. 주의사항 / 교훈 (이전 경험 기반)

- **Seafile**: memcached DNS 별칭 필수, seahub_settings.py에 직접 주입 필요, OAuth id는 email 필드 사용
- **Wiki.js**: GraphQL API만 제공 → OIDC 자동화 복잡
- **heredoc in PowerShell**: `docker exec bash -c "cat << EOF"` 사용 시 EOF 마커가 파일에 남음 → `docker cp` 방식 사용
- **Nextcloud OIDC**: `user_oidc` 앱 설치 후 `occ` 명령어로 설정 (초기 마법사 완료 필요)
- **Nextcloud occ**: 반드시 `docker exec -u www-data` 로 실행해야 권한 오류 없음
- **BookStack OIDC**: 환경변수만으로 OIDC 설정 가능하지만, linuxserver.io 이미지의 `.env` 덮어쓰기 문제 있음 (아래 참조)
- **BookStack .env 동기화 문제**: linuxserver.io 이미지는 최초 기동 시 `/config/www/.env`를 기본값으로 생성하고 이후 컨테이너 환경변수를 반영하지 않음. `printenv | grep | sed`로 `.env` 직접 재생성 필요
- **BookStack .env 값 따옴표**: `OIDC_NAME=SSO 로그인` 등 공백 포함 값은 dotenv 파싱 에러 유발. `sed "s/=\(.*\)/=\"\1\"/"` 로 모든 값에 따옴표 추가
- **BookStack OIDC HTTPS 강제**: OidcProviderSettings.php에서 issuer/endpoint URL에 `https://` 하드코딩. 개발환경에서는 `patch-bookstack-oidc.php`로 HTTP 허용 패치 적용 (컨테이너 재시작마다 재적용 필요)
- **BookStack 포트**: linuxserver.io bookstack:24.12.1 이미지의 내부 포트는 **80**
- **Gitea OIDC**: API 대신 `gitea admin auth add-oauth` CLI 사용 (API 호환성 문제 회피). `--name keycloak` (redirect_uri에 포함되는 auth source 이름)
- **Gitea OAuth2 자동 등록**: `GITEA__oauth2_client__ENABLE_AUTO_REGISTRATION=true` + `ACCOUNT_LINKING=auto` 필수. 없으면 SSO 로그인 후 `/user/link_account` 페이지로 리다이렉트
- **Gitea 예약 사용자명**: `admin`은 Gitea 예약어이므로 관리자 계정은 `devadmin` 사용
- **Gitea 외부 전용 가입**: `ALLOW_ONLY_EXTERNAL_REGISTRATION=true`로 일반 가입 차단, OAuth만 허용
- **Docker 내부 DNS**: 컨테이너→컨테이너 OIDC 요청 시 `*.dev.local` 해석 필요 → Nginx network alias 필수
- **Keycloak 포트**: 24.0 기본 포트는 **8080** (80 아님)
- **.local 도메인**: mDNS 예약 도메인(RFC 6762). Windows 전용 환경에서는 문제 없으나, macOS/Linux 클라이언트가 있으면 `.dev.local` 대신 `.dev.internal` 등 고려
- **BookStack DB**: MySQL/MariaDB만 지원 (PostgreSQL 불가). 별도 MariaDB 컨테이너 필수.
- **Keycloak 시작 명령**: 24.0은 `command: start-dev` 없이는 기동 안 됨
- **Gitea 프록시**: `ROOT_URL` 환경변수 필수 (Nginx 뒤), `INSTALL_LOCK=true`로 설치 마법사 스킵
- **Nextcloud 프록시**: `trusted_proxies`, `overwrite.cli.url` 설정 필수 (URL 오생성 방지)
- **Nginx 업로드 제한**: `client_max_body_size` 기본 1MB → 파일저장소용 상향 필수 (10G+ 권장)
- **.env 보안**: 비밀번호 포함 파일이므로 .gitignore에 등록 필수
- **Keycloak JS adapter**: `/js/keycloak.js`로 Keycloak 서버에서 직접 제공 → CDN 불필요, public client 사용
- **Keycloak 헬스체크**: HTTP endpoint(`/health`) 대신 TCP 포트 8080 체크 사용 (start-dev 모드에서 health endpoint 활성화 안 될 수 있음)
- **Nextcloud NC31 필수**: `user_oidc` 앱 8.7.0+은 Nextcloud 31 이상 필요 (NC29에서 설치 불가)
- **Nextcloud OIDC HTTPS 강제**: `allow_insecure_http` 설정 + `allow_local_remote_servers=true` 필수 (HTTP 환경)
- **템플릿 시스템**: `.env`의 시크릿 값을 설정 파일에 안전하게 주입하기 위해 `__PLACEHOLDER__` → 실값 치환 방식 사용. 생성된 파일은 `.gitignore`에 등록
- **PowerShell 리다이렉트 연산자**: `docker exec ... bash -c "printf ... > file"` 에서 PowerShell이 `>` 를 가로챔. 파이프라인(`printenv | grep | sed > file`) 또는 `docker cp` 방식 사용

---

## 11. 에어갭 (인터넷 미연결) 환경 지원

```powershell
# 인터넷 되는 PC에서 이미지 다운로드
docker pull postgres:16-alpine
docker pull mariadb:11
docker pull quay.io/keycloak/keycloak:24.0
docker pull gitea/gitea:1.22
docker pull nextcloud:31-apache
docker pull lscr.io/linuxserver/bookstack:24.12.1
docker pull nginx:1.27-alpine

# tar 파일로 저장
docker save -o devenv-images.tar `
  postgres:16-alpine `
  mariadb:11 `
  quay.io/keycloak/keycloak:24.0 `
  gitea/gitea:1.22 `
  nextcloud:31-apache `
  lscr.io/linuxserver/bookstack:24.12.1 `
  nginx:1.27-alpine

# 사내 서버에서 로드
docker load -i devenv-images.tar
```

> 포탈 페이지의 Keycloak JS adapter는 Keycloak 서버 자체에서 제공(`/js/keycloak.js`)하므로
> 에어갭 환경에서도 CDN 없이 정상 동작.
