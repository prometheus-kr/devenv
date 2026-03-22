FROM jenkins/jenkins:lts

# OpenID Connect 및 필수 플러그인 사전 설치
RUN jenkins-plugin-cli --plugins \
    oic-auth \
    git \
    gitlab-plugin \
    workflow-aggregator \
    docker-workflow \
    docker-plugin \
    blueocean \
    configuration-as-code \
    locale \
    role-strategy

# 설치 마법사 비활성화 (JCasC로 대체)
ENV JAVA_OPTS="-Djenkins.install.runSetupWizard=false"
