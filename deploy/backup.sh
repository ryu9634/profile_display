#!/usr/bin/env bash
#
# 데이터베이스와 업로드 파일을 한 폴더로 내려받습니다.
#
#   bash backup.sh              # ./backups 에 저장
#   bash backup.sh /mnt/backup  # 경로 지정
#
# 무료 VM 은 언제든 사라질 수 있습니다. Oracle 은 오래 놀고 있는 무료
# 인스턴스를 회수하기도 합니다. 작품 이미지는 다시 만들 수 없으므로
# 주기적으로 받아서 VM 바깥(로컬 PC, 클라우드 드라이브)에 두세요.
#
# cron 으로 매일 새벽에 돌리려면:
#   crontab -e
#   17 4 * * * cd /home/ubuntu/profile_display/deploy && bash backup.sh >> backup.log 2>&1

set -euo pipefail

cd "$(dirname "$0")"

DEST="${1:-./backups}"
STAMP="$(date +%Y%m%d-%H%M%S)"
OUT="$DEST/$STAMP"

if [[ ! -f .env ]]; then
    echo ".env 가 없습니다. deploy 폴더에서 실행하세요." >&2
    exit 1
fi

# .env 의 값을 읽습니다 (DB 이름과 계정이 필요합니다)
set -a
# shellcheck disable=SC1091
source .env
set +a

mkdir -p "$OUT"

echo "==> 데이터베이스 덤프"
docker compose exec -T db \
    mariadb-dump \
        --user="${DB_USERNAME:-portfolio}" \
        --password="$DB_PASSWORD" \
        --single-transaction \
        --default-character-set=utf8mb4 \
        "${DB_NAME:-portfolio_prod}" \
    | gzip > "$OUT/db.sql.gz"

echo "==> 업로드 파일"
# 컨테이너 안의 볼륨을 tar 로 묶어 밖으로 흘려보냅니다.
docker compose exec -T app tar -C /opt/portfolio -cf - uploads \
    | gzip > "$OUT/uploads.tar.gz"

echo "==> 완료: $OUT"
du -sh "$OUT"/*

# 오래된 백업 정리 (최근 14개만 남김)
if [[ -d "$DEST" ]]; then
    find "$DEST" -mindepth 1 -maxdepth 1 -type d | sort | head -n -14 | while read -r old; do
        echo "==> 오래된 백업 삭제: $old"
        rm -rf "$old"
    done
fi

cat <<'EOF'

되돌리려면:
  gunzip -c db.sql.gz | docker compose exec -T db \
      mariadb --user=portfolio --password="$DB_PASSWORD" portfolio_prod
  gunzip -c uploads.tar.gz | docker compose exec -T app tar -C /opt/portfolio -xf -
EOF
