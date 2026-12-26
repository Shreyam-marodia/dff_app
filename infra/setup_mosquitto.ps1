param(
    [string[]]$TruckDeviceIds = @("1CDBD443ED20"),
    [string[]]$BrokerDnsNames = @("localhost"),
    [string[]]$BrokerIpAddresses = @("127.0.0.1")
)

$ErrorActionPreference = "Stop"

function Find-Executable {
    param(
        [string]$Name,
        [string[]]$CandidatePaths
    )

    $command = Get-Command $Name -ErrorAction SilentlyContinue
    if ($command) {
        return $command.Source
    }

    foreach ($candidate in $CandidatePaths) {
        if (Test-Path -LiteralPath $candidate) {
            return $candidate
        }
    }

    throw "$Name was not found. Install it and add it to PATH."
}

function Invoke-OpenSsl {
    param([string[]]$Arguments)

    & $script:OpenSsl @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "OpenSSL command failed."
    }
}

function New-Certificates {
    New-Item -ItemType Directory -Force -Path $script:CertDir | Out-Null
    New-Item `
        -ItemType Directory `
        -Force `
        -Path (Join-Path $script:MosquittoDir "data") | Out-Null

    $sanEntries = @()
    foreach ($dnsName in $BrokerDnsNames) {
        $sanEntries += "DNS:$dnsName"
    }
    foreach ($ipAddress in $BrokerIpAddresses) {
        $sanEntries += "IP:$ipAddress"
    }

    $serverExtPath = Join-Path $script:CertDir "server.ext"
    Set-Content `
        -LiteralPath $serverExtPath `
        -Value "subjectAltName=$($sanEntries -join ',')" `
        -Encoding ascii

    Invoke-OpenSsl @(
        "req", "-x509", "-newkey", "rsa:2048", "-sha256", "-nodes",
        "-days", "3650",
        "-keyout", (Join-Path $script:CertDir "ca.key"),
        "-out", (Join-Path $script:CertDir "ca.crt"),
        "-subj", "/CN=WasteKMC Local CA"
    )

    Invoke-OpenSsl @(
        "req", "-newkey", "rsa:2048", "-sha256", "-nodes",
        "-keyout", (Join-Path $script:CertDir "server.key"),
        "-out", (Join-Path $script:CertDir "server.csr"),
        "-subj", "/CN=localhost"
    )

    Invoke-OpenSsl @(
        "x509", "-req",
        "-in", (Join-Path $script:CertDir "server.csr"),
        "-CA", (Join-Path $script:CertDir "ca.crt"),
        "-CAkey", (Join-Path $script:CertDir "ca.key"),
        "-CAcreateserial",
        "-out", (Join-Path $script:CertDir "server.crt"),
        "-days", "825",
        "-sha256",
        "-extfile", $serverExtPath
    )

    Remove-Item -LiteralPath $serverExtPath -Force
    Remove-Item -LiteralPath (Join-Path $script:CertDir "server.csr") -Force
    Remove-Item -LiteralPath (Join-Path $script:CertDir "ca.srl") -Force `
        -ErrorAction SilentlyContinue
}

function New-PasswordFile {
    $passwordFile = Join-Path $script:MosquittoDir "passwords"

    Write-Host ""
    Write-Host "Create the 'backend' Mosquitto user."
    Write-Host "Enter the password to place in backend/.env as MQTT_PASSWORD."
    & $script:MosquittoPasswd -c $passwordFile backend
    if ($LASTEXITCODE -ne 0) {
        throw "Could not create the backend Mosquitto user."
    }

    foreach ($deviceId in $TruckDeviceIds) {
        Write-Host ""
        Write-Host "Create Mosquitto user '$deviceId'."
        & $script:MosquittoPasswd $passwordFile $deviceId
        if ($LASTEXITCODE -ne 0) {
            throw "Could not create Mosquitto user '$deviceId'."
        }
    }

    if (-not (Test-Path -LiteralPath $passwordFile)) {
        throw "The passwords file was not created."
    }
}

function New-AclFile {
    $aclLines = @(
        "user backend",
        "topic read WasteKMC/truck/+/data",
        "topic write WasteKMC/truck/+/stops",
        ""
    )

    foreach ($deviceId in $TruckDeviceIds) {
        $aclLines += @(
            "user $deviceId",
            "topic write WasteKMC/truck/$deviceId/data",
            "topic read WasteKMC/truck/$deviceId/stops",
            ""
        )
    }

    Set-Content `
        -LiteralPath (Join-Path $script:MosquittoDir "acl") `
        -Value $aclLines `
        -Encoding ascii
}

$script:MosquittoDir = Join-Path $PSScriptRoot "mosquitto"
$script:CertDir = Join-Path $script:MosquittoDir "certs"
$script:OpenSsl = Find-Executable `
    -Name "openssl" `
    -CandidatePaths @(
        "C:\Program Files\OpenSSL-Win64\bin\openssl.exe",
        "C:\Program Files\Git\usr\bin\openssl.exe"
    )
$script:MosquittoPasswd = Find-Executable `
    -Name "mosquitto_passwd" `
    -CandidatePaths @(
        "C:\Program Files\Mosquitto\mosquitto_passwd.exe",
        "C:\Program Files (x86)\Mosquitto\mosquitto_passwd.exe"
    )

New-Certificates
New-PasswordFile
New-AclFile

Write-Host ""
Write-Host "Native Mosquitto setup complete."
Write-Host "Created:"
Write-Host "  infra/mosquitto/passwords"
Write-Host "  infra/mosquitto/acl"
Write-Host "  infra/mosquitto/certs/ca.crt"
Write-Host "  infra/mosquitto/certs/server.crt"
Write-Host "  infra/mosquitto/certs/server.key"
Write-Host ""
Write-Host "Next:"
Write-Host "  1. Copy backend/.env.example to backend/.env."
Write-Host "  2. Set MQTT_PASSWORD to the backend password you entered."
Write-Host "  3. From the repository root, run:"
Write-Host "     mosquitto -c infra/mosquitto/mosquitto.conf -v"
