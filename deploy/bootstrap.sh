#!/usr/bin/env bash
#
# 새로 만든 Ubuntu VM 을 배포할 수 있는 상태로 만듭니다.
# Oracle Cloud 의 Ubuntu 22.04 / 24.04 이미지를 기준으로 합니다.
#
#   bash bootstrap.sh
#
# 여러 번 실행해도 안전합니다. 이미 되어 있는 단계는 건너뜁니다.
#
# 이 스크립트가 못 하는 일이 하나 있습니다. Oracle 콘솔의 보안 목록
# (Security List) 에서 80, 443 인그레스를 여는 것은 웹 화면에서만 됩니다.
# README 의 3단계를 먼저 끝내고 오세요.

set -euo pipefail

log() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }

if [[ $EUID -eq 0 ]]; then
    SUDO=""
else
    SUDO="sudo"
fi

# ----------------------------------------------------------------------
# 1. Docker
# ----------------------------------------------------------------------
if command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
    log "Docker 가 이미 설치되어 있습니다 ($(docker --version))"
else
    log "Docker 설치"
    $SUDO apt-get update -y
    $SUDO apt-get install -y ca-certificates curl gnupg

    $SUDO install -m 0755 -d /etc/apt/keyrings
    if [[ ! -f /etc/apt/keyrings/docker.asc ]]; then
        $SUDO curl -fsSL https://download.docker.com/linux/ubuntu/gpg \
            -o /etc/apt/keyrings/docker.asc
        $SUDO chmod a+r /etc/apt/keyrings/docker.asc
    fi

    # dpkg 가 아는 아키텍처를 그대로 씁니다 (ARM 이면 arm64, AMD 면 amd64)
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] \
https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" \
        | $SUDO tee /etc/apt/sources.list.d/docker.list >/dev/null

    $SUDO apt-get update -y
    $SUDO apt-get install -y docker-ce docker-ce-cli containerd.io \
        docker-buildx-plugin docker-compose-plugin
fi

$SUDO systemctl enable --now docker

if [[ -n "$SUDO" ]] && ! id -nG "$USER" | tr ' ' '\n' | grep -qx docker; then
    log "$USER 를 docker 그룹에 추가"
    $SUDO usermod -aG docker "$USER"
    NEED_RELOGIN=1
fi

# ----------------------------------------------------------------------
# 2. 방화벽 (호스트 쪽)
# ----------------------------------------------------------------------
# Oracle 의 Ubuntu 이미지는 22 번 포트만 열고 나머지를 막는 iptables 규칙을
# 기본으로 갖고 있습니다. 이걸 모르면 "보안 목록은 열었는데 접속이 안 된다"
# 에서 한참 헤매게 됩니다.
log "80, 443 포트 열기"
for port in 80 443; do
    if $SUDO iptables -C INPUT -p tcp --dport "$port" -m conntrack --ctstate NEW -j ACCEPT 2>/dev/null; then
        echo "  $port: 이미 열려 있음"
    else
        $SUDO iptables -I INPUT 1 -p tcp --dport "$port" -m conntrack --ctstate NEW -j ACCEPT
        echo "  $port: 열었음"
    fi
done

if command -v netfilter-persistent >/dev/null 2>&1; then
    # 저장하지 않으면 재부팅 때 원래대로 돌아갑니다.
    $SUDO netfilter-persistent save
    echo "  규칙 저장 완료 (재부팅해도 유지)"
else
    echo "  netfilter-persistent 가 없습니다. 재부팅하면 위 규칙이 사라집니다."
    echo "  sudo apt-get install -y iptables-persistent 후 다시 실행하세요."
fi

# ----------------------------------------------------------------------
# 3. 스왑 (메모리가 작은 인스턴스용)
# ----------------------------------------------------------------------
# ARM 2코어/12GB 를 받았다면 필요 없습니다. 용량이 없어서 AMD 마이크로
# (1GB) 로 갔다면, 스왑 없이는 Maven 빌드가 메모리 부족으로 죽습니다.
total_mb=$(awk '/MemTotal/ {print int($2/1024)}' /proc/meminfo)
if (( total_mb < 2048 )) && [[ ! -f /swapfile ]]; then
    log "메모리가 ${total_mb}MB 입니다. 2GB 스왑 생성"
    $SUDO fallocate -l 2G /swapfile
    $SUDO chmod 600 /swapfile
    $SUDO mkswap /swapfile
    $SUDO swapon /swapfile
    echo '/swapfile none swap sw 0 0' | $SUDO tee -a /etc/fstab >/dev/null
else
    log "스왑: 불필요하거나 이미 있음 (메모리 ${total_mb}MB)"
fi

log "준비 끝"
if [[ -n "${NEED_RELOGIN:-}" ]]; then
    echo "docker 그룹이 적용되려면 로그아웃했다 다시 접속하세요."
    echo "그 전까지는 docker 명령 앞에 sudo 를 붙여야 합니다."
fi
echo "다음: README.md 의 5단계 (.env 작성)"
