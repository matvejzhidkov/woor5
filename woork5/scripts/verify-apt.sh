#!/usr/bin/env bash
# Проверка установки syspulse из Nexus через apt. Запускается в чистом ubuntu:22.04.
# Переменные окружения: NEXUS_URL, NEXUS_REPO, APT_DIST, APT_COMPONENT, PKG_VER,
#                       NEXUS_USER, NEXUS_PASSWORD (не выводятся в лог)
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

REPO_URL="${NEXUS_URL}/repository/${NEXUS_REPO}/"

# Источник APT (trusted=yes — без проверки GPG, как в задании)
echo "deb [trusted=yes] ${REPO_URL} ${APT_DIST} ${APT_COMPONENT}" > /etc/apt/sources.list.d/syspulse.list

# Учётные данные для apt — через auth.conf, а не в URL (не попадают в лог и sources.list)
mkdir -p /etc/apt/auth.conf.d
printf 'machine %s\nlogin %s\npassword %s\n' "${REPO_URL}" "${NEXUS_USER}" "${NEXUS_PASSWORD}" \
  > /etc/apt/auth.conf.d/syspulse.conf
chmod 600 /etc/apt/auth.conf.d/syspulse.conf

echo "==> apt-get update"
apt-get update

echo "==> apt-cache policy syspulse"
apt-cache policy syspulse

echo "==> apt-get install syspulse=${PKG_VER}"
apt-get install -y --no-install-recommends "syspulse=${PKG_VER}"

echo "---- package info ----"
dpkg -s syspulse | grep -E '^(Package|Version|Architecture|Status)'

echo "---- run app ----"
OUT=$(syspulse --version)
echo "${OUT}"
if [ "${OUT}" != "syspulse ${PKG_VER}" ]; then
  echo "ERROR: expected 'syspulse ${PKG_VER}', got '${OUT}'"
  exit 1
fi
syspulse
echo "VERIFY OK"
