#!/usr/bin/env bash
# One-time setup of SparingIn on the VPS. Run ON THE SERVER with sudo; safe to run again.
#   sudo bash ~/sparingin-setup.sh
#
# Adds only: system user + PHP-FPM pool "sparingin", its own MySQL container "sparingin_mysql" (port 3307,
# local only), /home/docker/sparingin, one Nginx site, one certificate. Other sites on this server are not modified.
set -euo pipefail

DOMAIN=sparingin.seovdetech.com
SERVER_IP=129.212.238.232
APP=/home/docker/sparingin
DEPLOYER="${SUDO_USER:?Jalankan dengan sudo dari user SSH}"   # SSH user that uploads the code
SVC=sparingin          # user PHP runs as: separate from www-data, so other sites can't read .env / payment proofs
DB=sparingin_mysql      # container; data lives in the Docker volume of the same name
DB_PORT=3307
DB_ENV=/root/sparingin-mysql.env   # root only: generated passwords
POOL=/etc/php/8.3/fpm/pool.d/sparingin.conf
SITE=/etc/nginx/sites-available/$DOMAIN
ENABLED=/etc/nginx/sites-enabled/$DOMAIN

[[ $EUID -eq 0 ]] || { echo "✗ Jalankan dengan sudo"; exit 1; }
docker info >/dev/null 2>&1 || { echo "✗ Docker tidak jalan. Belum ada yang diubah."; exit 1; }
if ! docker container inspect "$DB" >/dev/null 2>&1; then
  [[ -z "$(ss -Hltn "sport = :$DB_PORT")" ]] || { echo "✗ Port $DB_PORT sudah dipakai. Belum ada yang diubah."; exit 1; }
  (( $(df --output=avail -m / | tail -1) > 1024 )) || { echo "✗ Sisa disk kurang dari 1 GB. Belum ada yang diubah."; exit 1; }
fi

echo "→ User sistem"
id "$SVC" &>/dev/null || useradd --system --no-create-home --shell /usr/sbin/nologin "$SVC"
usermod -aG "$SVC" "$DEPLOYER"

echo "→ Folder aplikasi"
install -d -o "$DEPLOYER" -g "$SVC" -m 0755 "$APP" "$APP/public" "$APP/bootstrap"
# setgid: whatever the deployer or PHP creates stays in the shared group
install -d -o "$DEPLOYER" -g "$SVC" -m 2770 "$APP/bootstrap/cache"   # holds the cached config (secrets)
install -d -o "$DEPLOYER" -g "$SVC" -m 2775 "$APP/storage" "$APP/storage/app" "$APP/storage/app/public" \
  "$APP"/storage/app/public/{logos,player-photos,posters}
install -d -o "$DEPLOYER" -g "$SVC" -m 2770 "$APP/storage/app/private" "$APP"/storage/app/private/{proofs,livewire-tmp} \
  "$APP/storage/logs" "$APP/storage/framework" "$APP"/storage/framework/{cache,cache/data,sessions,views}
[[ -L "$APP/public/storage" ]] || ln -s ../storage/app/public "$APP/public/storage"

echo "→ MySQL (container $DB)"
if [[ ! -f "$DB_ENV" ]]; then
  (umask 077; cat > "$DB_ENV" <<ENV
MYSQL_ROOT_PASSWORD=$(openssl rand -hex 24)
MYSQL_DATABASE=sparingin
MYSQL_USER=sparingin
MYSQL_PASSWORD=$(openssl rand -hex 24)
ENV
  )
fi
if ! docker container inspect "$DB" >/dev/null 2>&1; then
  # Small buffers + a hard memory cap: this server has 1 GB RAM, the other sites come first
  docker run -d --name "$DB" --restart unless-stopped --env-file "$DB_ENV" \
    -p "127.0.0.1:$DB_PORT:3306" -v "$DB:/var/lib/mysql" --memory 384m --memory-swap 768m \
    --log-opt max-size=5m --log-opt max-file=2 mysql:8.0 \
    --character-set-server=utf8mb4 --collation-server=utf8mb4_unicode_ci --performance-schema=OFF \
    --innodb-buffer-pool-size=32M --innodb-redo-log-capacity=32M --max-connections=20 \
    --table-open-cache=200 --table-definition-cache=400 --skip-log-bin --mysqlx=OFF >/dev/null
fi
docker start "$DB" >/dev/null
DBPASS="$(sed -n 's/^MYSQL_PASSWORD=//p' "$DB_ENV")"
# Over TCP on purpose: during its first start MySQL runs a temporary server that only has the socket
db_ready() { MYSQL_PWD="$DBPASS" docker exec -e MYSQL_PWD "$DB" mysql -h127.0.0.1 --protocol=tcp -usparingin sparingin -e 'SELECT 1' >/dev/null 2>&1; }
for i in {1..90}; do
  db_ready && break
  [[ $i -lt 90 ]] || { echo "✗ MySQL belum siap setelah 3 menit. Cek: sudo docker logs --tail 30 $DB"; exit 1; }
  sleep 2
done

if [[ ! -f "$APP/.env" ]]; then
  echo "→ .env"
  install -o "$DEPLOYER" -g "$SVC" -m 0640 /dev/null "$APP/.env"
  cat > "$APP/.env" <<ENV
APP_NAME=SparingIn
APP_ENV=production
APP_KEY=base64:$(openssl rand -base64 32)
APP_DEBUG=false
APP_URL=https://$DOMAIN

APP_LOCALE=id
APP_FALLBACK_LOCALE=en
APP_FAKER_LOCALE=id_ID
APP_MAINTENANCE_DRIVER=file
BCRYPT_ROUNDS=12

LOG_CHANNEL=stack
LOG_STACK=single
LOG_DEPRECATIONS_CHANNEL=null
LOG_LEVEL=error

DB_CONNECTION=mysql
DB_HOST=127.0.0.1
DB_PORT=$DB_PORT
DB_DATABASE=sparingin
DB_USERNAME=sparingin
DB_PASSWORD=$DBPASS

SESSION_DRIVER=database
SESSION_LIFETIME=120
SESSION_ENCRYPT=false
SESSION_PATH=/
SESSION_DOMAIN=null
SESSION_SECURE_COOKIE=true

FILESYSTEM_DISK=local
QUEUE_CONNECTION=sync
CACHE_STORE=database
BROADCAST_CONNECTION=log

MAIL_MAILER=log
MAIL_FROM_ADDRESS="noreply@$DOMAIN"
MAIL_FROM_NAME="SparingIn"
ENV
else
  echo "→ .env sudah ada, tidak diubah"
fi

echo "→ PHP-FPM"
cat > "$POOL" <<'CONF'
[sparingin]
user = sparingin
group = sparingin
listen = /run/php/sparingin.sock
listen.owner = www-data
listen.group = www-data
listen.mode = 0660
; ondemand: no idle workers, this server has 1 GB RAM
pm = ondemand
pm.max_children = 4
pm.process_idle_timeout = 30s
pm.max_requests = 500
; payment proofs may be 5 MB; resizing phone photos needs memory
php_admin_value[upload_max_filesize] = 8M
php_admin_value[post_max_size] = 10M
php_admin_value[memory_limit] = 256M
CONF
php-fpm8.3 -t 2>/dev/null || { rm -f "$POOL"; echo "✗ Config PHP-FPM ditolak, dibatalkan"; exit 1; }
systemctl reload php8.3-fpm

echo "→ Nginx"
if [[ ! -f "$SITE" ]]; then   # never overwrite: certbot edits this file
  cat > "$SITE" <<'CONF'
server {
    listen 80;
    listen [::]:80;
    server_name sparingin.seovdetech.com;

    root /home/docker/sparingin/public;
    index index.php;
    charset utf-8;
    client_max_body_size 10M;

    location / {
        try_files $uri $uri/ /index.php?$query_string;
    }

    # Hashed file names: cache forever
    location ^~ /build/ {
        try_files $uri =404;
        add_header Cache-Control "public, max-age=31536000, immutable";
    }

    # User uploads: static only, never executed
    location ^~ /storage/ {
        try_files $uri =404;
        add_header X-Content-Type-Options "nosniff" always;
        add_header Cache-Control "public, max-age=604800";
    }

    location = /sw.js { add_header Cache-Control "no-cache"; }
    location ~ \.webmanifest$ {
        types { }
        default_type application/manifest+json;
    }

    location = /index.php {
        fastcgi_pass unix:/run/php/sparingin.sock;
        fastcgi_param SCRIPT_FILENAME $realpath_root$fastcgi_script_name;
        include fastcgi_params;
        fastcgi_hide_header X-Powered-By;
    }

    location ~ \.php$ { return 404; }
    location ~ /\.(?!well-known) { deny all; }
}
CONF
fi
ln -sfn "$SITE" "$ENABLED"
nginx -t 2>/dev/null || { rm -f "$ENABLED"; nginx -t || true; echo "✗ Config Nginx ditolak, situs tidak diaktifkan"; exit 1; }
systemctl reload nginx

echo "→ HTTPS"
if [[ -d "/etc/letsencrypt/live/$DOMAIN" ]] && grep -q ssl_certificate "$SITE"; then
  echo "  sertifikat sudah terpasang"
elif getent ahostsv4 "$DOMAIN" | grep -q "^$SERVER_IP "; then
  certbot --nginx -d "$DOMAIN" --non-interactive --redirect
else
  echo "⚠ DNS $DOMAIN belum mengarah ke $SERVER_IP. Tambahkan A record, tunggu aktif, lalu jalankan skrip ini lagi."
  exit 0
fi
echo "✓ Server siap. Lanjut dari laptop: bash deploy/vps/deploy.sh"
