#!/bin/bash

set -e -o pipefail

######################################################################################
# Backup semua database + config penting sebelum instalasi Pterodactyl.
# Jalankan sebagai root:
#   sudo ./scripts/backup-databases.sh [output_dir]
######################################################################################

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PATCH_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"

if [ -f "$PATCH_ROOT/patch.conf" ]; then
  # shellcheck source=../patch.conf
  source "$PATCH_ROOT/patch.conf"
fi

: "${MYSQL_HOST:=127.0.0.1}"
: "${MYSQL_PORT:=3306}"
: "${MYSQL_ROOT_USER:=root}"
: "${MYSQL_ROOT_PASSWORD:=}"
: "${MYSQL_SOCKET:=}"

if [[ $EUID -ne 0 ]]; then
  echo "* ERROR: jalankan sebagai root." >&2
  exit 1
fi

OUT_DIR="${1:-/root/pterodactyl-preinstall-backup-$(date +%Y%m%d-%H%M%S)}"
umask 077
mkdir -p "$OUT_DIR"

DUMP_BIN=""
if command -v mariadb-dump >/dev/null 2>&1; then
  DUMP_BIN="mariadb-dump"
elif command -v mysqldump >/dev/null 2>&1; then
  DUMP_BIN="mysqldump"
else
  echo "* ERROR: mariadb-dump / mysqldump tidak ditemukan." >&2
  exit 1
fi

args=(-u "$MYSQL_ROOT_USER" --single-transaction --quick --routines --triggers --events --hex-blob --all-databases)
if [ "$MYSQL_HOST" != "localhost" ] && [ "$MYSQL_HOST" != "127.0.0.1" ]; then
  args+=(-h "$MYSQL_HOST" -P "$MYSQL_PORT")
fi
[ -n "$MYSQL_SOCKET" ] && args+=(--socket="$MYSQL_SOCKET")
[ -n "$MYSQL_ROOT_PASSWORD" ] && args+=("-p$MYSQL_ROOT_PASSWORD")

echo "* Backup semua database ke $OUT_DIR/all-databases.sql.gz ..."
"$DUMP_BIN" "${args[@]}" | gzip >"$OUT_DIR/all-databases.sql.gz"
chmod 600 "$OUT_DIR/all-databases.sql.gz"

echo "* Menyimpan daftar database & user ..."
"$DUMP_BIN" "${args[@]}" --no-data --skip-triggers 2>/dev/null |
  grep -E '^(CREATE DATABASE|USE )' >"$OUT_DIR/databases.txt" || true

echo "* Backup config sistem ..."
tar czf "$OUT_DIR/etc-configs.tar.gz" \
  --ignore-failed-read \
  /etc/nginx /etc/mysql /etc/my.cnf /etc/my.cnf.d /etc/redis \
  /etc/systemd/system/pteroq.service /etc/systemd/system/wings.service \
  2>/dev/null || true

echo "* Membuat checksum ..."
{
  sha256sum "$OUT_DIR/all-databases.sql.gz"
  [ -f "$OUT_DIR/etc-configs.tar.gz" ] && sha256sum "$OUT_DIR/etc-configs.tar.gz"
} >"$OUT_DIR/SHA256SUMS"

echo ""
echo "* Selesai. Backup ada di: $OUT_DIR"
ls -lh "$OUT_DIR"
