#!/bin/sh
# Adds the playground to the box's nginx without touching what is there: two new files, and one include line in the
# 8080 server of conf.d/dudu-demo.conf. A backup is taken first, and a timer puts the old state back after 7 minutes
# unless it is stopped (systemctl stop nax-nginx-rollback.timer), so a mistake cannot lock anybody out of the tunnel.
set -eu
cd "$(dirname "$0")"
conf=/etc/nginx/conf.d/dudu-demo.conf

if grep -q nax-playground.locations "$conf"; then
    echo "already applied"; exit 0
fi

install -m 0644 00-nax-playground-zones.conf /etc/nginx/conf.d/00-nax-playground-zones.conf
install -m 0644 nax-playground.locations /etc/nginx/nax-playground.locations
cp -a "$conf" "$conf.nax-bak"

systemctl stop nax-nginx-rollback.timer nax-nginx-rollback.service 2>/dev/null || true
systemd-run --quiet --unit=nax-nginx-rollback --on-active=420 --timer-property=AccuracySec=1s /bin/sh -c "cp -a $conf.nax-bak $conf && rm -f /etc/nginx/nax-playground.locations /etc/nginx/conf.d/00-nax-playground-zones.conf && nginx -t && nginx -s reload"

python3 - "$conf" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
anchor = "    location / {\n        proxy_pass http://127.0.0.1:3170;\n"
assert s.count(anchor) == 1
s = s.replace(anchor, "    # the nax playground API (see /opt/nax-playground)\n    include /etc/nginx/nax-playground.locations;\n\n" + anchor)
open(p, "w", encoding="utf-8").write(s)
PY

if nginx -t; then
    nginx -s reload
    echo "reloaded; rollback timer armed for 7 minutes"
else
    cp -a "$conf.nax-bak" "$conf"
    rm -f /etc/nginx/nax-playground.locations /etc/nginx/conf.d/00-nax-playground-zones.conf
    systemctl stop nax-nginx-rollback.timer nax-nginx-rollback.service 2>/dev/null || true
    echo "nginx -t failed, restored the old config"
    exit 1
fi
