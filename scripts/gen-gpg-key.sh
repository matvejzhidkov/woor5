#!/usr/bin/env bash
# Генерирует GPG-ключ для подписи APT-репозитория Nexus и печатает приватный ключ (armored).
# Nexus требует ключ при создании hosted APT-репозитория.
set -euo pipefail
apt-get update -qq >/dev/null
apt-get install -y -qq gnupg >/dev/null 2>&1
export GNUPGHOME
GNUPGHOME=$(mktemp -d)
gpg --batch --pinentry-mode loopback --passphrase '' \
    --quick-gen-key "syspulse-repo <devops@example.com>" rsa3072 sign never >/dev/null 2>&1
gpg --batch --pinentry-mode loopback --passphrase '' --armor --export-secret-keys
