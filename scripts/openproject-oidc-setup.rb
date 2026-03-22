# =============================================================
# OpenProject OIDC 프로바이더 자동 등록
# Rails 콘솔 스크립트 - docker exec로 실행
# =============================================================

# Keycloak OIDC 프로바이더가 이미 있으면 건너뜀
unless OpenProject::OpenIDConnect::Provider.exists?(display_name: "Keycloak SSO")
  OpenProject::OpenIDConnect::Provider.create!(
    display_name: "Keycloak SSO",
    slug: "keycloak",
    client_id: "openproject",
    client_secret: ENV.fetch("OPENPROJECT_OIDC__CLIENT__SECRET", "openproject-oidc-secret-local"),
    issuer: "http://keycloak.#{ENV.fetch('OPENPROJECT_OIDC__ISSUER_HOST', 'dev.local')}/realms/#{ENV.fetch('OPENPROJECT_OIDC__REALM', 'devteam')}",
    authorization_endpoint: "http://keycloak.#{ENV.fetch('OPENPROJECT_OIDC__ISSUER_HOST', 'dev.local')}/realms/#{ENV.fetch('OPENPROJECT_OIDC__REALM', 'devteam')}/protocol/openid-connect/auth",
    token_endpoint: "http://keycloak.#{ENV.fetch('OPENPROJECT_OIDC__ISSUER_HOST', 'dev.local')}/realms/#{ENV.fetch('OPENPROJECT_OIDC__REALM', 'devteam')}/protocol/openid-connect/token",
    userinfo_endpoint: "http://keycloak.#{ENV.fetch('OPENPROJECT_OIDC__ISSUER_HOST', 'dev.local')}/realms/#{ENV.fetch('OPENPROJECT_OIDC__REALM', 'devteam')}/protocol/openid-connect/userinfo",
    mapping_login: "preferred_username",
    mapping_email: "email",
    mapping_first_name: "given_name",
    mapping_last_name: "family_name"
  )
  puts "[OK] Keycloak OIDC provider created"
else
  puts "[SKIP] Keycloak OIDC provider already exists"
end
