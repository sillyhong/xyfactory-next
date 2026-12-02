#!/usr/bin/env bash
set -u
rc=0
/opt/xyglass-acme/acme.sh --cron --home /opt/xyglass-acme --log /var/log/xyglass-acme.log || rc=$?
if [[ -s /root/ssl/acme-staging/fullchain.pem && -s /root/ssl/acme-staging/privkey.pem ]]; then
  RENEWED_LINEAGE=/root/ssl/acme-staging /usr/local/sbin/xyglass-deploy-certificate || rc=1
else
  echo 'Renewal staging certificate or key is missing.' >&2
  rc=1
fi
if ! openssl x509 -in /root/ssl/xyglassaccessories.com.crt -noout -checkend 604800 >/dev/null 2>&1; then
  echo 'Live certificate expires within seven days or cannot be read.' >&2
  rc=1
fi
exit "$rc"
