#!/usr/bin/env bash
# Move the live data from the old cPanel host to the VPS. Run from the laptop, in this order:
#   bash deploy/vps/pindah-data.sh tutup            old site shows "maintenance", so no booking gets lost
#   (export the database in phpMyAdmin: format SQL)
#   bash deploy/vps/pindah-data.sh salin dump.sql   copy database + uploads + APP_KEY to the VPS
#   (check the new site)
#   bash deploy/vps/pindah-data.sh alihkan          old address redirects (301) to the new one
#
# Way back:  buka = reopen the old site · batalkan = remove the redirect
# salin refuses to overwrite a VPS database that already has communities, unless --timpa is given.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
source "$ROOT/deploy/vps/config.sh"
source "$ROOT/deploy/ftp-lib.sh"
WORK="$ROOT/deploy/dist/pindah"   # gitignored
OLD_HTACCESS="$ROOT/deploy/dist/htaccess-lama"
mkdir -p "$WORK"; chmod 700 "$WORK"

tutup() {
  echo '{"status":503,"retry":300}' > "$WORK/down"
  ftp_run "put -O \"$FTP_APP_DIR/storage/framework\" \"$WORK/down\""
  echo "✓ Situs lama ditutup sementara (buka lagi: pindah-data.sh buka)"
}

buka() { ftp_run "rm -f \"$FTP_APP_DIR/storage/framework/down\""; echo "✓ Situs lama dibuka lagi"; }

salin() {
  local dump="${1:-}" force="${2:-}"
  [[ -f "$dump" ]] || { echo "✗ File dump tidak ada: $dump"; exit 1; }
  local sql="$WORK/dump.sql"
  case "$dump" in *.gz) gunzip -c "$dump" > "$sql" ;; *) cp "$dump" "$sql" ;; esac
  for t in users communities events registrations migrations; do
    grep -q "CREATE TABLE.*\`$t\`" "$sql" || { echo "✗ Tabel $t tidak ada di dump. Export ulang seluruh database."; exit 1; }
  done
  ! grep -qiE '^(USE |CREATE DATABASE|DROP DATABASE)' "$sql" || { echo "✗ Dump berisi perintah USE/CREATE DATABASE. Export dari dalam database-nya."; exit 1; }
  # collation that only newer MariaDB knows
  LC_ALL=C sed -i.bak 's/utf8mb4_uca1400_ai_ci/utf8mb4_unicode_ci/g' "$sql" && rm -f "$sql.bak"

  echo "→ Mengambil file upload dari hosting lama"
  mkdir -p "$WORK/public" "$WORK/private"
  ftp_run "mirror --delete \"$FTP_WEB_DIR/storage\" \"$WORK/public\"; mirror --delete -X livewire-tmp/ \"$FTP_APP_DIR/storage/app/private\" \"$WORK/private\""

  echo "→ Database"
  scp -q "$sql" "$VPS:$VPS_APP/storage/app/private/import.sql"
  ssh "$VPS" "bash -s -- '$VPS_APP' '$force'" <<'REMOTE'
set -euo pipefail
umask 007
cd "$1"
trap 'rm -f storage/app/private/import.sql' EXIT
get() { sed -n "s/^$1=//p" .env | head -1; }
db() { local bin=$1; shift; "$bin" --defaults-extra-file=<(printf '[client]\nprotocol=tcp\nhost=%s\nport=%s\nuser=%s\npassword=%s\n' "$(get DB_HOST)" "$(get DB_PORT)" "$(get DB_USERNAME)" "$(get DB_PASSWORD)") "$@" "$(get DB_DATABASE)"; }
if [[ -n "$(db mysql -N -e "SHOW TABLES LIKE 'communities'")" ]]; then
  n="$(db mysql -N -e 'SELECT COUNT(*) FROM communities')"
  if [[ "$n" != 0 && "$2" != --timpa ]]; then
    echo "✗ Database baru sudah berisi $n komunitas. Tambahkan --timpa kalau memang mau diganti."; exit 1
  fi
fi
mkdir -p -m 700 ~/sparingin-backup
b=~/sparingin-backup/sebelum-import-$(date +%F-%H%M%S).sql
db mysqldump --no-tablespaces > "$b"
echo "  cadangan database baru: $b"
php artisan db:wipe --force
db mysql < storage/app/private/import.sql
db mysql -e 'DELETE FROM sessions; DELETE FROM cache; DELETE FROM cache_locks'
php artisan migrate --force
REMOTE

  echo "→ File upload"
  rsync -rlz "$WORK/public/" "$VPS:$VPS_APP/storage/app/public/"
  rsync -rlz "$WORK/private/" "$VPS:$VPS_APP/storage/app/private/"

  echo "→ APP_KEY (dikirim langsung antar server, tidak ditampilkan)"
  ftp_run "cat \"$FTP_APP_DIR/.env\"" | sed -n 's/^APP_KEY=//p' | tr -d '"\r' | ssh "$VPS" "
    set -e; cd $VPS_APP; read -r k; case \"\$k\" in base64:*) ;; *) echo '✗ APP_KEY lama tidak ditemukan'; exit 1 ;; esac
    sed -i \"s|^APP_KEY=.*|APP_KEY=\$k|\" .env; chgrp sparingin .env; chmod 640 .env
    find storage/app/public -user \$USER -type d -exec chmod 2775 {} +; find storage/app/public -user \$USER -type f -exec chmod 664 {} +
    find storage/app/private -user \$USER -type d -exec chmod 2770 {} +; find storage/app/private -user \$USER -type f -exec chmod 660 {} +
    php artisan optimize >/dev/null
    php artisan tinker --execute 'foreach ([\"users\",\"communities\",\"events\",\"registrations\"] as \$t) echo \$t.\": \".DB::table(\$t)->count().PHP_EOL;'"
  rm -rf "$WORK"
  echo "✓ Data sudah dipindah. Cek $VPS_URL lalu jalankan: pindah-data.sh alihkan"
}

alihkan() {
  # cPanel may have added its own lines to .htaccess: keep the live copy for "batalkan"
  [[ -f "$OLD_HTACCESS" ]] || ftp_run "get \"$FTP_WEB_DIR/.htaccess\" -o \"$OLD_HTACCESS\""
  cat > "$WORK/.htaccess" <<HT
RewriteEngine On
# leave this path alone: cPanel renews the SSL certificate through it
RewriteCond %{REQUEST_URI} !^/\.well-known/
RewriteRule ^(.*)\$ $VPS_URL/\$1 [R=301,L,NE]
HT
  ftp_run "put -O \"$FTP_WEB_DIR\" \"$WORK/.htaccess\""
  echo "✓ Alamat lama sekarang mengarah ke $VPS_URL"
}

batalkan() {
  [[ -f "$OLD_HTACCESS" ]] || { echo "✗ Tidak ada cadangan .htaccess"; exit 1; }
  ftp_run "put \"$OLD_HTACCESS\" -o \"$FTP_WEB_DIR/.htaccess\""
  echo "✓ Pengalihan dihapus"
}

case "${1:-}" in
  tutup|buka|alihkan|batalkan) "$1" ;;
  salin) shift; salin "$@" ;;
  *) sed -n '2,12p' "$0"; exit 2 ;;
esac
