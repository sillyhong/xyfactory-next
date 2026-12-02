#!/usr/bin/env bash
set -Eeuo pipefail
root=$(mktemp -d)
trap 'rm -rf -- "$root"' EXIT
mkdir -p "$root/bin" "$root/backups"
cat > "$root/bin/nginx" <<'SH'
#!/bin/sh
if [ "$1" = -s ] && [ "${FAIL_RELOAD_ONCE:-0}" = 1 ] && [ ! -e "$MARKER" ]; then : > "$MARKER"; exit 1; fi
exit 0
SH
cat > "$root/bin/curl" <<'SH'
#!/bin/sh
if [ "${FAIL_CURL_ONCE:-0}" = 1 ] && [ ! -e "$CURL_MARKER" ]; then : > "$CURL_MARKER"; printf 'old nginx'; exit 0; fi
for a in "$@"; do case "$a" in http://*) file=${a##*/};; esac; done
cat "/var/lib/xyglass-acme/.well-known/acme-challenge/$file"
SH
cat > "$root/bin/cmp" <<'SH'
#!/bin/sh
[ "$1" = -s ] && shift
[ "$(sha256sum "$1" | cut -d' ' -f1)" = "$(sha256sum "$2" | cut -d' ' -f1)" ]
SH
chmod +x "$root/bin"/*
export PATH="$root/bin:$PATH" TLS_NGINX_BIN="$root/bin/nginx" TLS_BACKUP_ROOT="$root/backups" MARKER="$root/marker" CURL_MARKER="$root/curl-marker" FAIL_CURL_ONCE=1
old='http { server { listen 80; server_name xyglassaccessories.com www.xyglassaccessories.com; rewrite ^(.*)$ https://$host$1 permanent; } }'
printf '%s\n' "$old" > "$root/success.conf"
TLS_NGINX_CONFIG="$root/success.conf" bash ops/tls/enable-http-challenge.sh >/dev/null
grep -q 'xyglass managed ACME challenge' "$root/success.conf"
printf '%s\n' "$old" > "$root/rollback.conf"
export FAIL_RELOAD_ONCE=1
if TLS_NGINX_CONFIG="$root/rollback.conf" bash ops/tls/enable-http-challenge.sh >/dev/null 2>&1; then echo 'Expected reload failure' >&2; exit 1; fi
[[ "$(cat "$root/rollback.conf")" == "$old" ]]
echo 'HTTP challenge configuration and rollback tests passed'
