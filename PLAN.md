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
| **DB** | **PostgreSQL 16** | PostgreSQL License | 전체 서비스 공유 DB |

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
[브라우저] ──▶ [Nginx :80] ──┬── sso.dev.local      ──▶ Keycloak   (SSO)
                              ├── git.dev.local      ──▶ Gitea      (소스저장소)
                              ├── file.dev.local     ──▶ Nextcloud  (파일저장소)
                              └── docs.dev.local     ──▶ BookStack  (문서저장소)

[PostgreSQL] ◀── Keycloak, Gitea, BookStack, Nextcloud 공유 DB

    ┌──────────────────────────────────────┐
    │  Keycloak SSO (OIDC)                 │
    │                                      │
    │  Gitea     ◀── OIDC ──▶ Keycloak    │
    │  Nextcloud ◀── OIDC ──▶ Keycloak    │
    │  BookStack ◀── OIDC ──▶ Keycloak    │
    └──────────────────────────────────────┘
    → 한번 로그인으로 모든 서비스 SSO 연동
```

---

## 4. 도메인 체계

| 서비스 | URL | 포트 | 설명 |
|--------|-----|------|------|
| Keycloak | http://sso.dev.local | 80 (Nginx) | SSO 관리 콘솔 |
| Gitea | http://git.dev.local | 80 (Nginx) | Git 웹 UI |
| Gitea SSH | ssh://git@localhost:2222 | 2222 (직접) | Git SSH |
| Nextcloud | http://file.dev.local | 80 (Nginx) | 파일 웹 UI |
| BookStack | http://docs.dev.local | 80 (Nginx) | 문서 웹 UI |

---

## 5. 파일 구조

```
devenv/
├── .env                        # 비밀번호, 도메인 등 환경변수
├── docker-compose.yml          # 전체 서비스 정의
├── start.ps1                   # 시작 스크립트
├── stop.ps1                    # 중지 스크립트 (-Clean: 완전 초기화)
├── backup.ps1                  # 전체 백업
├── restore.ps1                 # 백업 복원
├── README.md                   # 설치/운영 가이드
├── PLAN.md                     # 이 파일 (계획서)
├── keycloak/
│   └── realm-devteam.json      # SSO realm 자동 import (클라이언트 사전 등록)
├── nginx/
│   └── default.conf            # 서브도메인 → 서비스 라우팅
└── scripts/
    └── init-services.ps1       # 서비스별 OIDC 초기설정 자동화
```

---

## 6. Docker Compose 서비스 명세

| 서비스명 | 이미지 | 내부 포트 | 외부 포트 | DB | 볼륨 |
|----------|--------|----------|----------|-----|------|
| postgres | postgres:16-alpine | 5432 | - | - | postgres_data |
| keycloak | quay.io/keycloak/keycloak:24.0 | 80 | - | keycloak | - |
| gitea | gitea/gitea:latest | 3000, 22 | 2222(SSH) | gitea | gitea_data |
| nextcloud | nextcloud:apache | 80 | - | nextcloud | nextcloud_data |
| bookstack | lscr.io/linuxserver/bookstack:latest | 80 | - | bookstack | bookstack_data |
| nginx | nginx:alpine | 80 | **80** | - | - |

### 리소스 예상

| 서비스 | RAM (최소) | RAM (권장) |
|--------|-----------|-----------|
| PostgreSQL | 128MB | 256MB |
| Keycloak | 512MB | 1GB |
| Gitea | 128MB | 256MB |
| Nextcloud | 256MB | 512MB |
| BookStack | 128MB | 256MB |
| Nginx | 16MB | 32MB |
| **합계** | **~1.2GB** | **~2.3GB** |

---

## 7. SSO 연동 방식

### Keycloak Realm: devteam

| 클라이언트 | Client ID | Redirect URI | 방식 |
|-----------|-----------|-------------|------|
| Gitea | gitea | http://git.dev.local/user/oauth2/keycloak/callback | OIDC (네이티브 설정) |
| Nextcloud | nextcloud | http://file.dev.local/apps/user_oidc/code | OIDC (앱 설치 후 설정) |
| BookStack | bookstack | http://docs.dev.local/oidc/callback | OIDC (환경변수 설정) |

### 사전 등록 계정

- **관리자**: devadmin / (ADMIN_PASSWORD from .env)
- 모든 서비스에서 Keycloak SSO로 통합 로그인

---

## 8. 스크립트 설계

### start.ps1

```
실행 흐름:
1. Docker Desktop 실행 확인
2. .env 파일 검증
3. hosts 파일에 *.dev.local → 127.0.0.1 등록 (관리자 권한)
4. docker compose up -d
5. 서비스 헬스체크 (Keycloak → PostgreSQL → 나머지)
6. init-services.ps1 호출 (Nextcloud OIDC 등 초기설정)
7. 서비스 URL 목록 출력
```

옵션:
- `-SkipHosts`: hosts 파일 수정 건너뛰기
- `-SkipInit`: 초기 설정 건너뛰기
- `-Pull`: 최신 이미지 pull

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
1. 타임스탬프 기반 백업 디렉토리 생성 (backups/YYYYMMDD_HHmmss/)
2. PostgreSQL pg_dumpall → backup.sql
3. 각 볼륨 → tar.gz 압축
4. 백업 목록/크기 출력
```

옵션:
- `-BackupDir`: 백업 저장 경로 지정

### restore.ps1

```
실행 흐름:
1. 백업 디렉토리 선택 (최근 목록 표시)
2. 확인 프롬프트 (기존 데이터 덮어쓰기 경고)
3. docker compose down -v (기존 볼륨 삭제)
4. PostgreSQL 복원
5. 볼륨 복원
6. docker compose up -d
```

### scripts/init-services.ps1

```
자동화 항목:
- Keycloak     : realm-devteam.json으로 자동 설정 (추가 작업 없음)
- Gitea        : API로 OAuth2 소스 등록 (또는 환경변수로)
- Nextcloud    : occ 명령어로 OIDC 앱 설치 + 설정
- BookStack    : 환경변수로 OIDC 자동 설정 (추가 작업 없음)
```

---

## 9. 구현 순서

| # | 작업 | 의존성 | 예상 파일 |
|---|------|--------|----------|
| 1 | .env 환경변수 정의 | - | .env |
| 2 | docker-compose.yml 작성 | .env | docker-compose.yml |
| 3 | Keycloak realm JSON (SSO 클라이언트 사전등록) | - | keycloak/realm-devteam.json |
| 4 | Nginx 리버스 프록시 설정 | - | nginx/default.conf |
| 5 | 서비스 초기설정 스크립트 | 2, 3 | scripts/init-services.ps1 |
| 6 | 시작 스크립트 | 2, 4, 5 | start.ps1 |
| 7 | 중지 스크립트 | 2 | stop.ps1 |
| 8 | 백업 스크립트 | 2 | backup.ps1 |
| 9 | 복원 스크립트 | 2, 8 | restore.ps1 |
| 10 | README 문서 | 전체 | README.md |

---

## 10. 주의사항 / 교훈 (이전 경험 기반)

- **Seafile**: memcached DNS 별칭 필수, seahub_settings.py에 직접 주입 필요, OAuth id는 email 필드 사용
- **Wiki.js**: GraphQL API만 제공 → OIDC 자동화 복잡
- **heredoc in PowerShell**: `docker exec bash -c "cat << EOF"` 사용 시 EOF 마커가 파일에 남음 → `docker cp` 방식 사용
- **Nextcloud OIDC**: `user_oidc` 앱 설치 후 `occ` 명령어로 설정 (초기 마법사 완료 필요)
- **BookStack OIDC**: 환경변수만으로 설정 가능 (가장 간편)
- **Gitea OIDC**: 관리 API 또는 최초 관리자 계정으로 OAuth2 소스 등록

---

## 11. 에어갭 (인터넷 미연결) 환경 지원

```powershell
# 인터넷 되는 PC에서 이미지 다운로드
docker pull postgres:16-alpine
docker pull quay.io/keycloak/keycloak:24.0
docker pull gitea/gitea:latest
docker pull nextcloud:apache
docker pull lscr.io/linuxserver/bookstack:latest
docker pull nginx:alpine

# tar 파일로 저장
docker save -o devenv-images.tar `
  postgres:16-alpine `
  quay.io/keycloak/keycloak:24.0 `
  gitea/gitea:latest `
  nextcloud:apache `
  lscr.io/linuxserver/bookstack:latest `
  nginx:alpine

# 사내 서버에서 로드
docker load -i devenv-images.tar
```
