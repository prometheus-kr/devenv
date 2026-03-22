#!/bin/sh
# =============================================================
# Wiki.js 초기 설정 자동화 스크립트
# - 컨테이너 내에서 실행되지 않음 (호스트에서 curl로 호출)
# - Wiki.js GraphQL API를 통해:
#   1) 설치 마법사 완료 (admin 계정 생성)
#   2) Keycloak OIDC 인증 전략 활성화
# =============================================================
# 이 파일은 PowerShell init-services.ps1에서 내용을 참조합니다.
# 실제 실행은 PowerShell에서 Invoke-RestMethod로 수행합니다.

# ── 1단계: 설치 마법사 완료 (Finalize) ──
# POST http://wikijs.dev.local/finalize
# Content-Type: application/json
#
# {
#   "adminEmail": "devadmin@dev.local",
#   "adminPassword": "WikiAdmin123!",
#   "adminPasswordConfirm": "WikiAdmin123!",
#   "siteUrl": "http://wikijs.dev.local",
#   "telemetry": false
# }

# ── 2단계: 관리자 로그인 후 GraphQL로 OIDC 설정 ──
# Wiki.js 2.x는 /graphql 엔드포인트에 JWT Bearer 토큰으로 인증
# 로그인하여 JWT 획득 후, authentication 전략 업데이트
