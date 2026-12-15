#!/usr/bin/env bash
# Read-only checks for the SeaweedFS installer. Run from the storage install root.
set -euo pipefail
fail() { echo "$1" >&2; exit 1; }
base="${MINIO_INSTALL_DIR:-$PWD}/minio"
[[ -s "$base/seaweedfs/domain" ]] || fail "Run from the storage-service installation directory."
domain=$(cat "$base/seaweedfs/domain")
[[ "$domain" =~ ^[A-Za-z0-9][A-Za-z0-9.-]*$ ]] || fail "Invalid stored domain"
certs="$base/certs/minio"
job="$base/scripts/minio-cert-update.sh"
live="${CERTBOT_CONFIG_DIR:-/etc/letsencrypt}/live/$domain"
docker compose -f "$base/docker-compose.yaml" ps --status running --services |
  grep -Fx seaweedfs >/dev/null || fail "storage-service is not running"
[[ -x "$job" ]] || fail "Missing certificate update script. This check requires Let's Encrypt."
grep -Fq "DOMAIN=\"$domain\"" "$job" || fail "Renewal domain mismatch"
grep -Fq 'docker compose restart seaweedfs' "$job" || fail "Missing storage-service restart"
crontab -l | grep -Fx "0 3 * * 6 $job" >/dev/null || fail "Missing weekly certificate update job"
cmp -s "$live/fullchain.pem" "$certs/public.crt" || fail "Certificate differs from Certbot"
cmp -s "$live/privkey.pem" "$certs/private.key" || fail "Key differs from Certbot"
openssl x509 -in "$certs/public.crt" -checkend 0 -noout || fail "Certificate expired"
status=$(curl --silent --show-error --noproxy '*' --resolve "$domain:443:127.0.0.1" \
  --max-time 10 -o /dev/null -w '%{http_code}' "https://$domain/readyz")
[[ "$status" == 200 ]] || fail "Storage readiness returned HTTP $status"
echo "storage-service certificate, copy job and HTTPS readiness checks passed."
echo "To test Certbot separately, run sudo certbot renew --cert-name $domain --dry-run"
