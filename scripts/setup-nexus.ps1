<#
  One-time Nexus setup for Practice 5. Run on the runner machine from the repo root:

    powershell -ExecutionPolicy Bypass -File scripts\setup-nexus.ps1 -AdminPassword "Admin123!" -DeployerPassword "Deploy123!"

  Idempotent (safe to re-run):
    1. Starts Nexus 3 (nexus/docker-compose.yml) and waits until it is ready.
    2. Changes the initial admin password to -AdminPassword (if not changed yet).
    3. Generates a GPG key and creates hosted APT repo "syspulse" (distribution: stable, Deploy policy: Allow).
    4. Creates role syspulse-deployer and user deployer.
    5. Enables anonymous read access.

  NOTE: this file is intentionally ASCII-only: Windows PowerShell 5.1 reads scripts
  without BOM in the ANSI code page and breaks on UTF-8 text.
#>
param(
    [Parameter(Mandatory = $true)] [string] $AdminPassword,
    [Parameter(Mandatory = $true)] [string] $DeployerPassword,
    [string] $NexusUrl = "http://localhost:8081",
    [string] $RepoName = "syspulse",
    [string] $Distribution = "stable",
    [string] $DeployerUser = "deployer"
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot

function Get-AuthHeader([string]$user, [string]$pass) {
    @{ Authorization = "Basic " + [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("${user}:${pass}")) }
}
function Test-Exists([string]$uri, $headers) {
    try { Invoke-RestMethod -Uri $uri -Headers $headers -UseBasicParsing | Out-Null; return $true }
    catch { if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 404) { return $false }; throw }
}
function Invoke-Json([string]$method, [string]$uri, $headers, $body) {
    $json = $body | ConvertTo-Json -Depth 10
    Invoke-RestMethod -Method $method -Uri $uri -Headers $headers -UseBasicParsing `
        -ContentType "application/json" -Body ([Text.Encoding]::UTF8.GetBytes($json))
}

# 1. Nexus
Write-Host "==> Starting Nexus..."
docker compose -f (Join-Path $root "nexus\docker-compose.yml") up -d
if ($LASTEXITCODE -ne 0) { throw "docker compose up failed" }

Write-Host "==> Waiting for Nexus (first start takes 1-3 minutes)..."
$ready = $false
for ($i = 1; $i -le 60; $i++) {
    try {
        $r = Invoke-WebRequest "$NexusUrl/service/rest/v1/status/writable" -UseBasicParsing -TimeoutSec 5
        if ($r.StatusCode -eq 200) { $ready = $true; break }
    } catch { }
    Start-Sleep -Seconds 5
}
if (-not $ready) { throw "Nexus did not become ready" }
Write-Host "Nexus is up"

# 2. Admin password
$admin = Get-AuthHeader "admin" $AdminPassword
$adminOk = $true
try { Invoke-RestMethod "$NexusUrl/service/rest/v1/security/users?userId=admin" -Headers $admin -UseBasicParsing | Out-Null }
catch { $adminOk = $false }

if (-not $adminOk) {
    $initial = (docker exec nexus cat /nexus-data/admin.password 2>$null)
    if (-not $initial) { throw "Admin password is wrong and /nexus-data/admin.password not found" }
    Write-Host "==> Changing initial admin password"
    $init = Get-AuthHeader "admin" $initial.Trim()
    Invoke-RestMethod -Method Put "$NexusUrl/service/rest/v1/security/users/admin/change-password" `
        -Headers $init -ContentType "text/plain" -Body $AdminPassword -UseBasicParsing | Out-Null
}

# 3. APT repository
if (Test-Exists "$NexusUrl/service/rest/v1/repositories/$RepoName" $admin) {
    Write-Host "Repository '$RepoName' already exists"
} else {
    Write-Host "==> Generating GPG signing key"
    $key = docker run --rm -v "$(Join-Path $root 'scripts'):/scripts:ro" debian:bookworm-slim bash /scripts/gen-gpg-key.sh
    if ($LASTEXITCODE -ne 0 -or -not $key) { throw "GPG key generation failed" }
    $keyText = ($key -join "`n") + "`n"

    Write-Host "==> Creating hosted APT repository '$RepoName'"
    Invoke-Json Post "$NexusUrl/service/rest/v1/repositories/apt/hosted" $admin @{
        name    = $RepoName
        online  = $true
        storage = @{ blobStoreName = "default"; strictContentTypeValidation = $true; writePolicy = "allow" }
        apt     = @{ distribution = $Distribution }
        aptSigning = @{ keypair = $keyText; passphrase = "" }
    } | Out-Null
}

# 4. Role and deployer user
$roleId = "syspulse-deployer"
if (-not (Test-Exists "$NexusUrl/service/rest/v1/security/roles/$roleId" $admin)) {
    Write-Host "==> Creating role $roleId"
    Invoke-Json Post "$NexusUrl/service/rest/v1/security/roles" $admin @{
        id = $roleId; name = $roleId; description = "Deploy/read for APT repo $RepoName"
        privileges = @("nx-repository-view-apt-$RepoName-*", "nx-repository-admin-apt-$RepoName-*", "nx-search-read")
        roles = @()
    } | Out-Null
}

$users = Invoke-RestMethod "$NexusUrl/service/rest/v1/security/users?userId=$DeployerUser" -Headers $admin -UseBasicParsing
if (@($users | Where-Object { $_.userId -eq $DeployerUser }).Count -eq 0) {
    Write-Host "==> Creating user $DeployerUser"
    Invoke-Json Post "$NexusUrl/service/rest/v1/security/users" $admin @{
        userId = $DeployerUser; firstName = "CI"; lastName = "Deployer"; emailAddress = "deployer@example.com"
        password = $DeployerPassword; status = "active"; roles = @($roleId)
    } | Out-Null
} else {
    Write-Host "User $DeployerUser exists - updating password"
    Invoke-RestMethod -Method Put "$NexusUrl/service/rest/v1/security/users/$DeployerUser/change-password" `
        -Headers $admin -ContentType "text/plain" -Body $DeployerPassword -UseBasicParsing | Out-Null
}

# 5. Anonymous read
Invoke-Json Put "$NexusUrl/service/rest/v1/security/anonymous" $admin @{
    enabled = $true; userId = "anonymous"; realmName = "NexusAuthorizingRealm"
} | Out-Null

Write-Host ""
Write-Host "Done. APT URL: $NexusUrl/repository/$RepoName/"
Write-Host "Add GitHub secrets: NEXUS_HOST=localhost, NEXUS_USER=$DeployerUser, NEXUS_PASSWORD=<DeployerPassword>"
