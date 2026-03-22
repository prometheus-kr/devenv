-- =============================================================
-- 공유 PostgreSQL 초기 데이터베이스 생성
-- Keycloak, Wiki.js, Vikunja 에서 사용
-- =============================================================

CREATE DATABASE keycloak;
CREATE DATABASE wikijs;
CREATE DATABASE vikunja;
CREATE USER vikunja WITH PASSWORD 'vikunja';
GRANT ALL PRIVILEGES ON DATABASE vikunja TO vikunja;
ALTER DATABASE vikunja OWNER TO vikunja;
