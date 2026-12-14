#!/usr/bin/env bash
# Emergency disk on a 100% full Hostinger VPS. Does NOT delete MinIO/DB volumes.
set -euo pipefail

echo "==> before"
df -h / | tail -1

journalctl --vacuum-size=80M >/dev/null 2>&1 || true
apt-get clean >/dev/null 2>&1 || true
rm -f /var/cache/apt/archives/*.deb 2>/dev/null || true
find /var/log -type f \( -name '*.gz' -o -name '*.1' -o -name '*.old' \) -delete 2>/dev/null || true
find /var/log -type f -name '*.log' -exec truncate -s 0 {} \; 2>/dev/null || true
truncate -s 0 /var/log/syslog /var/log/auth.log /var/log/kern.log 2>/dev/null || true

docker builder prune -af >/dev/null 2>&1 || true
docker image prune -af >/dev/null 2>&1 || true
docker container prune -f >/dev/null 2>&1 || true
# NOT docker volume prune — that can wipe storage/DB

echo "==> after"
df -h / | tail -1
echo
echo "Largest dirs:"
du -xh / --max-depth=2 2>/dev/null | sort -h | tail -20
echo
echo "Docker:"
docker system df 2>/dev/null || true
