-- ═══════════════════════════════════════════════════════
--  PostgreSQL 다중 DB / 사용자 초기 생성
--  /docker-entrypoint-initdb.d/init-db.sql 에 마운트
--  postgres 컨테이너 최초 기동 시 자동 실행
-- ═══════════════════════════════════════════════════════

-- Keycloak DB
CREATE USER keycloak WITH PASSWORD :'POSTGRES_PASSWORD';
CREATE DATABASE keycloak OWNER keycloak;

-- Gitea DB
CREATE USER gitea WITH PASSWORD :'POSTGRES_PASSWORD';
CREATE DATABASE gitea OWNER gitea;

-- Nextcloud DB
CREATE USER nextcloud WITH PASSWORD :'POSTGRES_PASSWORD';
CREATE DATABASE nextcloud OWNER nextcloud;
