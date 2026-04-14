#!/usr/bin/env bash
# add_site.sh — create Apache vhost, web root, optional Let's Encrypt (Certbot).
#
# PREREQUISITES (one-time on Ubuntu/Debian):
#   sudo apt update && sudo apt install -y certbot python3-certbot-apache
#   DNS: A/AAAA for the domain (and www if using --www) must point to this host
#        before Certbot runs, or issuance will fail.
#
# USAGE:
#   sudo ./add_site.sh example.com [--www] [--email you@example.com] [--skip-cert] [--force]
#
#   --www        Include www.<domain> in vhost and certificate.
#   --email      For unattended Certbot: --non-interactive --agree-tos (recommended with TLS).
#   --skip-cert  Only HTTP vhost + reload; run Certbot later when DNS is ready.
#   --force      Overwrite existing /etc/apache2/sites-available/<domain>.conf
#
set -euo pipefail

usage() {
  echo "Usage: sudo $0 <domain> [--www] [--email addr] [--skip-cert] [--force]" >&2
  echo "See header comments in $0 for prerequisites." >&2
  exit 1
}

if [[ "${EUID:-}" -ne 0 ]]; then
  echo "Run as root: sudo $0 ..." >&2
  exit 1
fi

DOMAIN=""
INCLUDE_WWW=0
SKIP_CERT=0
EMAIL=""
FORCE=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --www)
      INCLUDE_WWW=1
      shift
      ;;
    --skip-cert)
      SKIP_CERT=1
      shift
      ;;
    --email)
      [[ -n "${2:-}" ]] || usage
      EMAIL="$2"
      shift 2
      ;;
    --force)
      FORCE=1
      shift
      ;;
    -h | --help)
      usage
      ;;
    -*)
      echo "Unknown option: $1" >&2
      usage
      ;;
    *)
      if [[ -n "$DOMAIN" ]]; then
        echo "Unexpected extra argument: $1" >&2
        usage
      fi
      DOMAIN="$1"
      shift
      ;;
  esac
done

[[ -n "$DOMAIN" ]] || usage

if [[ "$DOMAIN" =~ /|[[:space:]] ]]; then
  echo "Invalid domain (no slashes or spaces): $DOMAIN" >&2
  exit 1
fi

WEB_ROOT="/var/www/${DOMAIN}/public"
CONF_FILE="/etc/apache2/sites-available/${DOMAIN}.conf"

if [[ -f "$CONF_FILE" && "$FORCE" -eq 0 ]]; then
  echo "Site config already exists: $CONF_FILE" >&2
  echo "Use --force to overwrite (not recommended unless you know what you are doing)." >&2
  exit 1
fi

if ! command -v apache2ctl >/dev/null 2>&1; then
  echo "apache2ctl not found. Is Apache installed?" >&2
  exit 1
fi

mkdir -p "$WEB_ROOT"
if id www-data >/dev/null 2>&1; then
  chown www-data:www-data "$WEB_ROOT"
fi

if [[ "$FORCE" -eq 1 && -f "$CONF_FILE" ]]; then
  a2dissite -q "${DOMAIN}.conf" 2>/dev/null || true
  rm -f "$CONF_FILE"
fi

{
  echo "<VirtualHost *:80>"
  echo "    ServerName ${DOMAIN}"
  if [[ "$INCLUDE_WWW" -eq 1 ]]; then
    echo "    ServerAlias www.${DOMAIN}"
  fi
  echo "    DocumentRoot ${WEB_ROOT}"
  echo "    ErrorLog \${APACHE_LOG_DIR}/${DOMAIN}-error.log"
  echo "    CustomLog \${APACHE_LOG_DIR}/${DOMAIN}-access.log combined"
  echo "    <Directory ${WEB_ROOT}>"
  echo "        Options -Indexes +FollowSymLinks"
  echo "        AllowOverride All"
  echo "        Require all granted"
  echo "    </Directory>"
  echo "</VirtualHost>"
} >"$CONF_FILE"

a2ensite "${DOMAIN}.conf"
apache2ctl configtest
systemctl reload apache2

echo "HTTP site ready: DocumentRoot=$WEB_ROOT"

if [[ "$SKIP_CERT" -eq 1 ]]; then
  echo "Skipped TLS (--skip-cert). When DNS is ready, run e.g.:"
  if [[ "$INCLUDE_WWW" -eq 1 ]]; then
    echo "  certbot --apache --redirect -d ${DOMAIN} -d www.${DOMAIN}"
  else
    echo "  certbot --apache --redirect -d ${DOMAIN}"
  fi
  exit 0
fi

if ! command -v certbot >/dev/null 2>&1; then
  echo "certbot not found. Install: apt install -y certbot python3-certbot-apache" >&2
  exit 1
fi

CERTBOT_ARGS=(certbot --apache --redirect -d "$DOMAIN")
if [[ "$INCLUDE_WWW" -eq 1 ]]; then
  CERTBOT_ARGS+=(-d "www.${DOMAIN}")
fi

if [[ -n "$EMAIL" ]]; then
  CERTBOT_ARGS+=(--non-interactive --agree-tos -m "$EMAIL")
else
  echo "Note: no --email; Certbot will prompt interactively if needed." >&2
fi

if ! "${CERTBOT_ARGS[@]}"; then
  echo "Certbot failed. HTTP vhost is still active; fix DNS or errors and re-run certbot." >&2
  exit 1
fi

systemctl reload apache2
echo "TLS configured. Site should be available over HTTPS (with redirect from HTTP if Certbot applied it)."
