#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
config=${TLS_NGINX_CONFIG:-/www/server/nginx/conf/nginx.conf}
nginx=${TLS_NGINX_BIN:-/usr/sbin/nginx}
backup_root=${TLS_BACKUP_ROOT:-/root/ssl/renewal-backups}
webroot=/var/lib/xyglass-acme
script_dir=$(cd "$(dirname "$0")" && pwd)
[[ $(id -u) == 0 ]] || { echo 'This setup requires root.' >&2; exit 1; }
test -s "$config"
mkdir -p -m 700 "$backup_root"
backup=$(mktemp -d "$backup_root/nginx.XXXXXXXX")
cp -p "$config" "$backup/nginx.conf"
rendered=$(mktemp "${config}.acme.XXXXXXXX")
changed=0
complete=0
challenge_file=''
cleanup() {
  rc=$?
  trap - EXIT
  if (( changed && !complete )); then
    cp -p "$backup/nginx.conf" "$config"
    "$nginx" -t >/dev/null 2>&1 && "$nginx" -s reload >/dev/null 2>&1 || echo 'Nginx rollback failed.' >&2
    echo "HTTP challenge setup failed; restored prior configuration from $backup." >&2
  fi
  [[ -z "$challenge_file" || ! -f "$challenge_file" ]] || rm -- "$challenge_file"
  [[ ! -f "$rendered" ]] || rm -- "$rendered"
  exit "$rc"
}
trap cleanup EXIT
python3 "$script_dir/configure-http.py" "$config" "$rendered"
chmod --reference="$config" "$rendered"
"$nginx" -t -c "$rendered" >/dev/null
install -d -m 755 "$webroot/.well-known/acme-challenge"
if ! cmp -s "$config" "$rendered"; then
  changed=1
  mv -f -- "$rendered" "$config"
  "$nginx" -t >/dev/null
  "$nginx" -s reload
fi
challenge_file="$webroot/.well-known/acme-challenge/xyglass-setup-$(openssl rand -hex 12)"
value=$(openssl rand -hex 16)
printf '%s' "$value" > "$challenge_file"
chmod 644 "$challenge_file"
for domain in xyglassaccessories.com www.xyglassaccessories.com; do
  ready=0
  for _ in $(seq 1 10); do
    got=$(curl -fsS --noproxy '*' --max-time 5 --resolve "$domain:80:127.0.0.1" "http://$domain/.well-known/acme-challenge/${challenge_file##*/}" 2>/dev/null || true)
    if [[ "$got" == "$value" ]]; then ready=1; break; fi
    sleep 1
  done
  (( ready )) || { echo 'Challenge path does not return the expected value.' >&2; exit 1; }
done
complete=1
echo "HTTP challenge route verified; previous configuration saved at $backup"
