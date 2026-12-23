# Shared by deploy/vps/*.sh. No secrets here.
# SSH login (VPS=user@server) stays out of Git: this repo is public
source "$ROOT/deploy/vps/host.env" 2>/dev/null || { echo "✗ Buat deploy/vps/host.env berisi: VPS=user@server"; exit 1; }
VPS_APP=/home/docker/sparingin
VPS_URL=https://sparingin.seovdetech.com
