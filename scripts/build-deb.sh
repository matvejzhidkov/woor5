#!/usr/bin/env bash
# Сборка .deb из dist/syspulse. Запускается внутри контейнера debian (есть dpkg-deb).
# Использование: bash scripts/build-deb.sh <version>
set -euo pipefail

PKG=syspulse
VER="${1:?usage: build-deb.sh <version>}"
BIN=dist/${PKG}

[ -f "${BIN}" ] || { echo "ERROR: ${BIN} not found, build the binary first"; exit 1; }

# Дерево пакета собираем во временной папке ВНУТРИ контейнера (Linux-ФС):
# на примонтированной папке Windows права 0755 не сохраняются, и dpkg-deb ругается.
STAGE=$(mktemp -d)
ROOT="${STAGE}/${PKG}_${VER}"
mkdir -p "${ROOT}/DEBIAN" "${ROOT}/usr/bin"
install -m 0755 "${BIN}" "${ROOT}/usr/bin/${PKG}"

SIZE_KB=$(du -sk "${ROOT}/usr" | cut -f1)

cat > "${ROOT}/DEBIAN/control" <<EOF
Package: ${PKG}
Version: ${VER}
Section: utils
Priority: optional
Architecture: amd64
Maintainer: DevOps Team <devops@example.com>
Installed-Size: ${SIZE_KB}
Depends: libc6 (>= 2.17)
Description: Lightweight CLI tool for a system health snapshot
 Reads /proc and reports uptime, load average and memory info.
EOF
chmod 0755 "${ROOT}/DEBIAN"
chmod 0644 "${ROOT}/DEBIAN/control"

OUT="${PKG}_${VER}_amd64.deb"
dpkg-deb --build --root-owner-group "${ROOT}" "${STAGE}/${OUT}"
cp "${STAGE}/${OUT}" "dist/${OUT}"

echo "---- dpkg-deb -I ----"
dpkg-deb -I "dist/${OUT}"
echo "---- dpkg-deb -c ----"
dpkg-deb -c "dist/${OUT}"
echo "Built dist/${OUT}"
