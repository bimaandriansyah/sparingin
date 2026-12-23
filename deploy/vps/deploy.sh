#!/usr/bin/env bash
# Deploy from this laptop to the VPS over SSH: tests → build → upload changes → migrate → refresh caches.
# Never touched on the server: .env, storage/ (logs, uploads, payment proofs).
#
# Usage: bash deploy/vps/deploy.sh [--dry-run]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
source "$ROOT/deploy/vps/config.sh"
STAGE="$ROOT/deploy/dist/stage"
DRY=()
case "${1:-}" in
  '') ;;
  --dry-run) DRY=(--dry-run -i) ;;
  *) echo "Unknown option: $1"; exit 2 ;;
esac
cd "$ROOT"

ssh -o BatchMode=yes -o ConnectTimeout=15 "$VPS" "test -w $VPS_APP && test -r $VPS_APP/.env" \
  || { echo "✗ Server belum siap: jalankan server-setup.sh dulu (lihat DEPLOY-VPS.md)"; exit 1; }
[[ -z "$(git status --porcelain)" ]] || { echo "⚠ Ada perubahan yang belum di-commit, dan akan ikut ter-deploy:"; git status --short | head; }

echo "→ Tests"
php artisan test --compact || { echo "✗ Test gagal, tidak ada yang di-deploy"; exit 1; }
bash deploy/stage.sh "$STAGE"
cp public/index.php "$STAGE/public_html/index.php"   # standard layout here, not cPanel's

echo "→ Upload"
# No -p: keep the permissions server-setup.sh chose. -c: compare content, vendor/ is rebuilt every time.
rsync -rlzc --delete "${DRY[@]+"${DRY[@]}"}" --exclude '/.env' --exclude '/storage' --exclude '/public' \
  --exclude '/bootstrap/cache/config.php' --exclude '/bootstrap/cache/events.php' --exclude '/bootstrap/cache/routes-*.php' \
  "$STAGE/sparingin/" "$VPS:$VPS_APP/"
rsync -rlzc --delete "${DRY[@]+"${DRY[@]}"}" --exclude '/storage' --exclude '/.htaccess' "$STAGE/public_html/" "$VPS:$VPS_APP/public/"
[[ ${#DRY[@]} -eq 0 ]] || { echo "(dry run, tidak ada yang dikirim)"; exit 0; }

echo "→ Migrate + cache"
ssh "$VPS" "cd $VPS_APP && rm -f bootstrap/cache/{config,events}.php bootstrap/cache/routes-*.php && php artisan migrate --force && php artisan optimize"

code="$(curl -s -o /dev/null -m 20 -w '%{http_code}' "$VPS_URL/up" || true)"
[[ "$code" == 200 ]] || { echo "✗ File sudah terkirim, tapi $VPS_URL/up menjawab $code"; exit 1; }
echo "✓ Live: $VPS_URL ($(git rev-parse --short HEAD))"
