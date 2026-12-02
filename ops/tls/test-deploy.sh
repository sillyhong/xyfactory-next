#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
root=$(mktemp -d)
trap 'rm -rf -- "$root"' EXIT
mkdir -p "$root/bin" "$root/live" "$root/new" "$root/next" "$root/backup"
openssl req -x509 -newkey rsa:2048 -nodes -keyout "$root/ca.key" -out "$root/ca.crt" -subj /CN=FixtureCA -days 90 >/dev/null 2>&1
printf 'subjectAltName=DNS:xyglassaccessories.com,DNS:www.xyglassaccessories.com\n' > "$root/ext"
issue() {
  d=$1; days=$2
  openssl req -newkey rsa:2048 -nodes -keyout "$d/privkey.pem" -out "$d/request.csr" -subj /CN=xyglassaccessories.com >/dev/null 2>&1
  openssl x509 -req -in "$d/request.csr" -CA "$root/ca.crt" -CAkey "$root/ca.key" -CAcreateserial -out "$d/fullchain.pem" -days "$days" -extfile "$root/ext" >/dev/null 2>&1
}
issue "$root/live" 2
issue "$root/new" 30
issue "$root/next" 60
cp "$root/live/fullchain.pem" "$root/live/cert.pem"
cp "$root/live/privkey.pem" "$root/live/key.pem"
cat > "$root/bin/openssl" <<'SH'
#!/bin/sh
if [ "$1" = s_client ]; then cat "$FAKE_SERVED_CERT"; else exec /usr/bin/openssl "$@"; fi
SH
cat > "$root/bin/nginx" <<'SH'
#!/bin/sh
if [ "$1" = -t ] && [ "${FAIL_FIRST_TEST:-0}" = 1 ] && [ ! -e "$MARKER" ]; then : > "$MARKER"; exit 1; fi
exit 0
SH
cat > "$root/bin/curl" <<'SH'
#!/bin/sh
exit 0
SH
chmod +x "$root/bin"/*
export PATH="$root/bin:$PATH" TLS_CERT_TARGET="$root/live/cert.pem" TLS_KEY_TARGET="$root/live/key.pem" TLS_BACKUP_ROOT="$root/backup" TLS_CA_BUNDLE="$root/ca.crt" TLS_NGINX_BIN="$root/bin/nginx" TLS_CURL_BIN="$root/bin/curl" TLS_LOCK_FILE="$root/lock" FAKE_SERVED_CERT="$root/new/fullchain.pem" MARKER="$root/marker"
same() { [[ "$(sha256sum "$1" | cut -d' ' -f1)" == "$(sha256sum "$2" | cut -d' ' -f1)" ]]; }
RENEWED_LINEAGE="$root/new" bash ops/tls/deploy-certificate.sh >/dev/null
same "$root/live/cert.pem" "$root/new/fullchain.pem"
cp "$root/live/cert.pem" "$root/expected-cert"
cp "$root/live/key.pem" "$root/expected-key"
export FAIL_FIRST_TEST=1 FAKE_SERVED_CERT="$root/next/fullchain.pem"
if RENEWED_LINEAGE="$root/next" bash ops/tls/deploy-certificate.sh >/dev/null 2>&1; then echo 'Expected rollback test to fail' >&2; exit 1; fi
same "$root/live/cert.pem" "$root/expected-cert"
same "$root/live/key.pem" "$root/expected-key"
cp "$root/next/privkey.pem" "$root/new/privkey.pem"
if RENEWED_LINEAGE="$root/new" bash ops/tls/deploy-certificate.sh >/dev/null 2>&1; then echo 'Expected mismatched key to fail' >&2; exit 1; fi
same "$root/live/cert.pem" "$root/expected-cert"
echo 'Certificate deployment validation and rollback tests passed'
