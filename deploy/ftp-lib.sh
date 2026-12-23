# FTP login + ftp_run() for the cPanel host. Sourced by ftp-deploy.sh and vps/pindah-data.sh; needs $ROOT.
CONF="${CONF:-$ROOT/deploy/ftp.env}"
command -v lftp >/dev/null || { echo "✗ lftp not installed: brew install lftp"; exit 1; }
[[ -f "$CONF" ]] || { echo "✗ $CONF missing — copy deploy/ftp.env.example and fill it in"; exit 1; }
# Read KEY=VALUE lines literally (no shell evaluation), so passwords with & $ ; ! etc. are safe.
while IFS= read -r line || [[ -n "$line" ]]; do
  [[ "$line" =~ ^[[:space:]]*(#|$) ]] && continue
  key="${line%%=*}"; value="${line#*=}"
  key="${key//[[:space:]]/}"
  # strip one pair of surrounding quotes, if any
  if [[ "$value" =~ ^\"(.*)\"$ || "$value" =~ ^\'(.*)\'$ ]]; then value="${BASH_REMATCH[1]}"; fi
  case "$key" in
    FTP_HOST|FTP_USER|FTP_PASSWORD|FTP_PROTOCOL|FTP_VERIFY_CERT|FTP_APP_DIR|FTP_WEB_DIR) printf -v "$key" '%s' "$value" ;;
  esac
done < "$CONF"
: "${FTP_HOST:?}" "${FTP_USER:?}" "${FTP_PASSWORD:?}"
FTP_PROTOCOL="${FTP_PROTOCOL:-ftps}"
FTP_APP_DIR="${FTP_APP_DIR:-sparingin}"
FTP_WEB_DIR="${FTP_WEB_DIR:-public_html}"
FTP_VERIFY_CERT="${FTP_VERIFY_CERT:-yes}"

# Run lftp commands on the server. Password goes via env (not argv), so it's not in the process list.
ftp_run() {
  local ssl="set ftp:ssl-allow no;"
  if [[ "$FTP_PROTOCOL" == "ftps" ]]; then
    ssl="set ftp:ssl-force yes; set ftp:ssl-protect-data yes; set ssl:verify-certificate $FTP_VERIFY_CERT;"
  fi
  local open="open -u \"$FTP_USER\" --env-password \"$FTP_HOST\""
  [[ "$FTP_HOST" == file://* ]] && open="open \"$FTP_HOST\""   # local folder target, for testing the script
  LFTP_PASSWORD="$FTP_PASSWORD" lftp -c "
    set net:max-retries 3; set net:timeout 30; set cmd:fail-exit yes; $ssl
    $open
    $1
  "
}
