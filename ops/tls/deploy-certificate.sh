#!/usr/bin/env bash
set -Eeuo pipefail
umask 077

lineage=${RENEWED_LINEAGE:?Renewal client must provide RENEWED_LINEAGE}
fullchain="$lineage/fullchain.pem"
private_key="$lineage/privkey.pem"
cert_target=${TLS_CERT_TARGET:-/root/ssl/xyglassaccessories.com.crt}
key_target=${TLS_KEY_TARGET:-/root/ssl/xyglassaccessories.com.key}
backup_root=${TLS_BACKUP_ROOT:-/root/ssl/renewal-backups}
ca_bundle=${TLS_CA_BUNDLE:-/etc/pki/tls/certs/ca-bundle.crt}
nginx=${TLS_NGINX_BIN:-/usr/sbin/nginx}
curl_bin=${TLS_CURL_BIN:-/usr/bin/curl}
lock=${TLS_LOCK_FILE:-/run/lock/xyglass-certificate-renewal.lock}
for f in "$fullchain" "$private_key" "$cert_target" "$key_target" "$ca_bundle"; do test -s "$f" || { echo 'Required certificate or key is missing.' >&2; exit 1; }; done
[[ "$(dirname "$cert_target")" == "$(dirname "$key_target")" ]] || { echo 'Certificate and key must share a directory.' >&2; exit 1; }
exec 9>"$lock"
flock -n 9 || { echo 'Another certificate deployment is running.' >&2; exit 1; }
openssl x509 -in "$fullchain" -noout -checkend 86400 >/dev/null
openssl x509 -in "$fullchain" -noout -checkhost xyglassaccessories.com >/dev/null
openssl x509 -in "$fullchain" -noout -checkhost www.xyglassaccessories.com >/dev/null
openssl verify -CAfile "$ca_bundle" -untrusted "$fullchain" "$fullchain" >/dev/null
cert_pub=$(openssl x509 -in "$fullchain" -pubkey -noout | openssl pkey -pubin -outform DER | sha256sum | cut -d' ' -f1)
key_pub=$(openssl pkey -in "$private_key" -pubout -outform DER | sha256sum | cut -d' ' -f1)
[[ "$cert_pub" == "$key_pub" ]] || { echo 'Certificate and key do not match.' >&2; exit 1; }
expected=$(openssl x509 -in "$fullchain" -noout -fingerprint -sha256)
wait_for_live_certificate() {
  local observed=''
  for _ in $(seq 1 10); do
    observed=$(timeout 5 openssl s_client -connect 127.0.0.1:443 -servername xyglassaccessories.com -verify_hostname xyglassaccessories.com -verify_return_error -CAfile "$ca_bundle" </dev/null 2>/dev/null | openssl x509 -noout -fingerprint -sha256 2>/dev/null || true)
    [[ "$expected" == "$observed" ]] && return 0
    sleep 1
  done
  return 1
}
current=$(openssl x509 -in "$cert_target" -noout -fingerprint -sha256)
if [[ "$expected" == "$current" ]]; then
  wait_for_live_certificate || { echo 'Installed certificate is not currently served.' >&2; exit 1; }
  "$curl_bin" -fsS --noproxy "*" --max-time 15 --resolve xyglassaccessories.com:443:127.0.0.1 https://xyglassaccessories.com/ -o /dev/null
  echo 'Certificate is already deployed and healthy.'
  exit 0
fi
old_end=$(date -d "$(openssl x509 -in "$cert_target" -noout -enddate | cut -d= -f2-)" +%s)
new_end=$(date -d "$(openssl x509 -in "$fullchain" -noout -enddate | cut -d= -f2-)" +%s)
(( new_end > old_end )) || { echo 'New certificate does not extend expiry.' >&2; exit 1; }
mkdir -p -m 700 "$backup_root"
backup=$(mktemp -d "$backup_root/cert.XXXXXXXX")
cp -p "$cert_target" "$backup/certificate.pem"
cp -p "$key_target" "$backup/private-key.pem"
chmod 600 "$backup/private-key.pem"
cert_tmp=$(mktemp "${cert_target}.new.XXXXXXXX")
key_tmp=$(mktemp "${key_target}.new.XXXXXXXX")
switched=0
success=0
cleanup() {
  status=$?
  trap - EXIT
  if (( switched && !success )); then
    cp -p "$backup/certificate.pem" "$cert_target"
    cp -p "$backup/private-key.pem" "$key_target"
    "$nginx" -t >/dev/null 2>&1 && "$nginx" -s reload >/dev/null 2>&1 || echo 'Certificate rollback reload failed.' >&2
    echo "Certificate deployment failed; previous certificate restored from $backup." >&2
  fi
  [[ ! -f "$cert_tmp" ]] || rm -- "$cert_tmp"
  [[ ! -f "$key_tmp" ]] || rm -- "$key_tmp"
  exit "$status"
}
trap cleanup EXIT
install -m 644 "$fullchain" "$cert_tmp"
install -m 600 "$private_key" "$key_tmp"
switched=1
mv -f -- "$cert_tmp" "$cert_target"
mv -f -- "$key_tmp" "$key_target"
"$nginx" -t >/dev/null
"$nginx" -s reload
wait_for_live_certificate || { echo 'Served certificate does not match the new certificate.' >&2; exit 1; }
"$curl_bin" -fsS --noproxy "*" --max-time 15 --resolve xyglassaccessories.com:443:127.0.0.1 https://xyglassaccessories.com/ -o /dev/null
success=1
echo "Certificate deployed and validated; backup: $backup"
