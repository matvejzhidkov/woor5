# Практика №5 — syspulse: .deb → Nexus (APT) → apt install

Полный цикл **build → package → publish → install → verify** в GitHub Actions на self-hosted раннере (Windows + Docker Desktop из Практики №3).

## Структура

```
.
├── .github/workflows/publish-deb.yml   # CI-пайплайн (ветка release)
├── main.go, go.mod                      # приложение syspulse (Version = "1.2.0")
├── nexus/docker-compose.yml             # Nexus 3 на порту 8081
└── scripts/
    ├── setup-nexus.ps1                  # разовая настройка Nexus (репозиторий, пользователь)
    ├── gen-gpg-key.sh                   # ключ подписи APT-репозитория (нужен Nexus)
    ├── build-deb.sh                     # сборка .deb через dpkg-deb
    └── verify-apt.sh                    # установка через apt в ubuntu:22.04
```

Go, dpkg-deb и apt запускаются **внутри Docker-контейнеров**, поэтому на раннере нужен только Docker.

## Шаг 1. Nexus

На машине с раннером из корня репозитория:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\setup-nexus.ps1 -AdminPassword "Admin123!" -DeployerPassword "Deploy123!"
```

Скрипт поднимает Nexus, меняет стартовый пароль admin, создаёт hosted APT-репозиторий `syspulse`
(distribution `stable`, Deploy policy **Allow**, GPG-ключ подписи), роль `syspulse-deployer`
и пользователя `deployer`. Скрипт можно запускать повторно.

Проверка: http://localhost:8081/#browse/browse:syspulse

> Хотите вручную через UI: Administration → Repositories → Create repository → **apt (hosted)**,
> Name `syspulse`, Distribution `stable`, Deployment policy `Allow`, в поле Signing Key вставьте
> вывод `docker run --rm -v "${PWD}\scripts:/scripts:ro" debian:bookworm-slim bash /scripts/gen-gpg-key.sh`.

## Шаг 2. Секреты GitHub

Settings → Secrets and variables → Actions → **Repository secrets**:

| Секрет | Значение |
|---|---|
| `NEXUS_HOST` | `localhost` (Nexus на той же машине, что и раннер) |
| `NEXUS_USER` | `deployer` |
| `NEXUS_PASSWORD` | пароль из `-DeployerPassword` |

## Шаг 3. Запуск

```bash
git checkout -b release
git push -u origin release
```

## Что делает пайплайн

1. **Build** — `CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build` в `golang:1.21`, проверка `file` → *statically linked*.
2. **Package** — версия берётся из `const Version` в `main.go`, `dpkg-deb --build --root-owner-group`, вывод `dpkg-deb -I`.
3. **Publish** — загрузка `.deb` в Nexus (`POST /repository/syspulse/`), проверка сгенерированных `dists/stable/Release` и `Packages`.
   Если эта версия уже есть в Nexus, загрузка пропускается — повторный запуск идемпотентен.
4. **Verify** — чистый `ubuntu:22.04`: `deb [trusted=yes] … stable main`, `apt-get update`, `apt-get install syspulse=<версия>`, сравнение вывода `syspulse --version`.
5. **Artifact** — `.deb` сохраняется как артефакт `syspulse-deb`.

Новая версия пакета: поменяйте `const Version` в `main.go` и запушьте в `release`.
