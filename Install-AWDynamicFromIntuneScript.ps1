<#
.SYNOPSIS
    Script-based Application Workspace Agent installation that supports multiple
    deployments based on the Autopilot group tag.

.DESCRIPTION
    Dynamic installation script for the Application Workspace Agent Bootstrapper.
    - Embeds the device registration certificate (no external files needed).
    - Generates Agent.json on demand.
    - Optionally looks up the Autopilot group tag ([OrderId]) through Microsoft Graph
      and maps it to an Application Workspace deployment edit line 272 for other group
      tags and their respective deployments.

    The app registration used for group-tag lookup needs these Graph application permissions:
        Device.Read.All
        DeviceManagementManagedDevices.Read.All

    LOGGING
        All logs are written to C:\InstallFiles\Logs
          AWDynamicInstall.log   - this script's step-by-step log
          (Bootstrapper logs)    - written by AgentBootstrapper.exe via --logPath

    EXIT CODES
        0     Success
        3010  Success, restart requested by the bootstrapper
        30    Group-tag lookup enabled but tenantId/clientId/clientSecret missing
        31    Graph token acquisition failed
        32    Graph device query failed
        34    Multiple Entra objects for this computer name contain an Autopilot OrderId
        40    Bootstrapper download failed
        41    Agent download failed (zone and fallback)
        42    Agent file missing after download
        50    Agent.json was not created
        60    Bootstrapper missing at install time
        61    Bootstrapper launch or post-install step failed
        99    Unhandled script error
        Any other non-zero value is passed through from AgentBootstrapper.exe

.EXAMPLE
    .\Install-AWDynamicFromIntuneScript.ps1

.NOTES
    Version:        1.5
    Author:         Chris A, Recast Software
    Modified:       12/01/2026
    Purpose/Change: - Based on John Yoakum's Install-AWDynamicFromIntuneScript.ps1
    				- Exact-match Graph device lookup; handles duplicate Entra objects
                      by selecting the object containing the Autopilot OrderId.
                    - Replaced silent 'return' paths with explicit non-zero exit codes
                      so Intune reports the real failure instead of 0x87D1041C.
                    - Added persistent logging to C:\InstallFiles\Logs.
                    - Validates downloads and captures the bootstrapper exit code.
#>

param (
    [string]$url             = "https://download.liquit.com/extra/Bootstrapper/AgentBootstrapper-Win-4.5.4364.3161.exe",
    [bool]  $StartDeployment = $false,		  # Set $true if you want to use a deployment
    [string]$deployment      = "Autopilot",   # Default deployment if no group tag mapping applies
    [bool]  $UseGroupTags    = $false,        # Set $true to skip use group tag mapping
    [bool]  $UseCertificate  = $true,
    [string]$AgentURL        = "https://download.liquit.com/release/4.4/4286/Liquit-Universal-Agent-Win-4.4.4286.6140.exe",
    [string]$ZoneURL         = "https://zone.recastsoftware.cloud",
    [string]$identitySource  = "identitySourceName",                    # Identity Source name used for SSO

    # App registration used for the group-tag lookup.
    # Do NOT reuse a secret that has been exposed. Rotate it in Entra first.
    [string]$tenantId        = "tenantid",
    [string]$clientId        = "clientid",
    [string]$clientSecret    = "clientsecret"
)

#####################################################
# Configuration
#####################################################

$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'   # Greatly speeds up Invoke-WebRequest in PS 5.1

# Ensure TLS 1.2 is available for downloads and Graph calls in Windows PowerShell 5.1
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$DestinationPath = "C:\InstallFiles"
$LogDirectory    = Join-Path $DestinationPath "Logs"
$ScriptLog       = Join-Path $LogDirectory "AWDynamicInstall.log"
$InstallerPath   = Join-Path $DestinationPath "AgentBootstrapper.exe"
$AgentPath       = Join-Path $DestinationPath "Agent.exe"
$CertPath        = Join-Path $DestinationPath "AgentRegistration.cer"
$jsonFilePath    = Join-Path $DestinationPath "Agent.json"
$AgentInstallerId = "118A90AD-C2EB-4AE3-A69E-B1154CF46962"

New-Item -ItemType Directory -Path $DestinationPath -Force | Out-Null
New-Item -ItemType Directory -Path $LogDirectory    -Force | Out-Null

#####################################################
# Logging
#####################################################

function Write-InstallLog {
    param(
        [Parameter(Mandatory)]
        [string]$Message,

        [ValidateSet('INFO', 'WARNING', 'ERROR')]
        [string]$Level = 'INFO'
    )

    $timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss.fff'
    $entry     = "[$timestamp] [$Level] $Message"

    Write-Output $entry
    Add-Content -Path $ScriptLog -Value $entry -Encoding UTF8
}

# Catch anything not explicitly handled so it is logged and returns non-zero
trap {
    Write-InstallLog -Level ERROR -Message "Unhandled error: $($_.Exception.Message)"
    Write-InstallLog -Level ERROR -Message "At: $($_.InvocationInfo.PositionMessage)"
    exit 99
}

Write-InstallLog "================================================="
Write-InstallLog "Application Workspace dynamic installation started."
Write-InstallLog "Script version: 1.5"
Write-InstallLog "Computer name: $env:COMPUTERNAME"
Write-InstallLog "Executing identity: $([System.Security.Principal.WindowsIdentity]::GetCurrent().Name)"
Write-InstallLog "PowerShell version: $($PSVersionTable.PSVersion)"
Write-InstallLog "64-bit process: $([Environment]::Is64BitProcess)"
Write-InstallLog "UseGroupTags: $UseGroupTags"
Write-InstallLog "UseCertificate: $UseCertificate"
Write-InstallLog "StartDeployment: $StartDeployment"
Write-InstallLog "Default deployment: $deployment"
Write-InstallLog "Zone URL: $ZoneURL"
Write-InstallLog "Log directory: $LogDirectory"
Write-InstallLog "================================================="

#####################################################
# Registration certificate
#####################################################

if ($UseCertificate) {
    $InstallerArguments += " --certificate `"$CertPath`" --registrationType Certificate"

    # Replace the below with the Device Registration certificate for YOUR zone.
    # The certificate must match the zone in $ZoneURL.
    $Certificate = @"
-----BEGIN CERTIFICATE-----
MIIDYjCCAkqgAwIBAgIQEFwkgv3qQ5ZKj+bQH38VQDANBgkqhkiG9w0BAQsFADAwMS4wLAYDVQQD
dHJhdGlvbjCCASIwDQYJKoZIhvcNAQEBBQADggEPADCCAQoCggEBALm0fhC52ALty9Te71fYhRuy
Q4X3JRhr1ekOlp9tu3sFHamwKSm7QqG6zXkNlfsbVM6jrPN4jclJ2tyqfvoFM/SDnNVfT8JolYB1
            Certificate Created for Device Registration
BBYEFBfGVh47YPTkvGm6C9ItoyZMmDaWMA0GCSqGSIb3DQEBCwUAA4IBAQBTB7s8dqOtxLMoxE/9
lNJMT0R9QYfpaslH7C0SlP27+RHSpk7A6J9uHjKqz5+y2kPNOfSSKSrlJENHju2Sr4Rc8xYHX4C6
w3YE/XCZTqK5eyX1guxYGrmt487HCCTPn1/AwdiT4YrT78f+wQt6iDIFVkRpmy/rgTQ9plvBf8Ck
l4AgAxqY2xDmoI19ZojNrsEp
-----END CERTIFICATE-----
"@

    New-Item -Path $CertPath -ItemType File -Value $Certificate -Force | Out-Null
    Write-InstallLog "Agent registration certificate written to '$CertPath'."
}
else {
    Write-InstallLog "Certificate registration disabled."
}

#####################################################
# Group tag lookup (Microsoft Graph)
#####################################################

$StartDeploymentRequested = [bool]$StartDeployment
$GroupTagDisablesDeployment = $false

if ($UseGroupTags) {

    Write-InstallLog "Group-tag lookup is enabled."

    $deviceName = $env:COMPUTERNAME
    Write-InstallLog "Looking up Entra device name: $deviceName"

    if ([string]::IsNullOrWhiteSpace($tenantId)     -or $tenantId     -like '<*>' -or
        [string]::IsNullOrWhiteSpace($clientId)     -or $clientId     -like '<*>' -or
        [string]::IsNullOrWhiteSpace($clientSecret) -or $clientSecret -like '<*>') {

        Write-InstallLog -Level ERROR -Message "Group-tag lookup is enabled, but tenantId, clientId, or clientSecret is not configured."
        exit 30
    }

    # --- Token ---
    $tokenUrl = "https://login.microsoftonline.com/$tenantId/oauth2/v2.0/token"
    $body = @{
        client_id     = $clientId
        scope         = "https://graph.microsoft.com/.default"
        client_secret = $clientSecret
        grant_type    = "client_credentials"
    }

    try {
        Write-InstallLog "Requesting Microsoft Graph access token."

        $response = Invoke-RestMethod -Method Post -Uri $tokenUrl -Body $body -ErrorAction Stop

        if ([string]::IsNullOrWhiteSpace($response.access_token)) {
            throw "Token response did not contain an access token."
        }

        $accessToken = $response.access_token
        Write-InstallLog "Microsoft Graph access token acquired."
    }
    catch {
        Write-InstallLog -Level ERROR -Message "Graph authentication failed: $($_.Exception.Message)"
        if ($_.ErrorDetails.Message) {
            Write-InstallLog -Level ERROR -Message "Token endpoint response: $($_.ErrorDetails.Message)"
        }
        exit 31
    }

    # --- Device query (exact match) ---
    $escapedDeviceName = $deviceName.Replace("'", "''")
    $graphApiUrl = "https://graph.microsoft.com/v1.0/devices?`$filter=displayName eq '$escapedDeviceName'&`$select=id,displayName,deviceId,physicalIds"
    $headers = @{ Authorization = "Bearer $accessToken" }

    try {
        Write-InstallLog "Querying Graph: displayName eq '$deviceName'"
        $deviceSearchResults = Invoke-RestMethod -Method Get -Uri $graphApiUrl -Headers $headers -ErrorAction Stop
    }
    catch {
        Write-InstallLog -Level ERROR -Message "Graph device lookup failed: $($_.Exception.Message)"
        if ($_.ErrorDetails.Message) {
            Write-InstallLog -Level ERROR -Message "Graph response: $($_.ErrorDetails.Message)"
        }
        exit 32
    }

    $returnedDevices = @($deviceSearchResults.value)
    Write-InstallLog "Graph returned $($returnedDevices.Count) device object(s)."

    foreach ($returnedDevice in $returnedDevices) {
        $hasOrderId = [bool](@($returnedDevice.physicalIds) -match '^\[OrderId\]:')
        Write-InstallLog ("Graph result: Id={0}; DisplayName={1}; DeviceId={2}; HasOrderId={3}" -f `
            $returnedDevice.id, $returnedDevice.displayName, $returnedDevice.deviceId, $hasOrderId)
    }

    if ($returnedDevices.Count -eq 0) {
        Write-InstallLog -Level WARNING -Message "No Entra device object was found for '$deviceName'. Using default deployment '$deployment'."
    }
    else {
        # Keep only objects that carry an Autopilot OrderId (group tag).
        # This handles stale duplicate Entra objects with the same display name.
        $devicesWithOrderId = @(
            $returnedDevices | Where-Object { @($_.physicalIds) -match '^\[OrderId\]:' }
        )

        Write-InstallLog "$($devicesWithOrderId.Count) object(s) contain an Autopilot OrderId."

        if ($devicesWithOrderId.Count -eq 0) {
            Write-InstallLog -Level WARNING -Message "No object for '$deviceName' contains an Autopilot OrderId. Using default deployment '$deployment'."
        }
        elseif ($devicesWithOrderId.Count -gt 1) {
            Write-InstallLog -Level ERROR -Message "Multiple objects named '$deviceName' contain an Autopilot OrderId. Cannot select a unique object."
            foreach ($duplicate in $devicesWithOrderId) {
                $dupTag = (@($duplicate.physicalIds) -match '^\[OrderId\]:' | Select-Object -First 1) -replace '^\[OrderId\]:', ''
                Write-InstallLog -Level ERROR -Message "Duplicate: Id=$($duplicate.id); DeviceId=$($duplicate.deviceId); GroupTag=$dupTag"
            }
            exit 34
        }
        else {
            $device = $devicesWithOrderId[0]

            $orderId      = @($device.physicalIds) -match '^\[OrderId\]:' | Select-Object -First 1
            $cleanOrderId = $orderId -replace '^\[OrderId\]:', ''

            Write-InstallLog "Selected Entra object Id: $($device.id)"
            Write-InstallLog "Autopilot group tag: $cleanOrderId"

            ###### Set your group tags and associated deployments here ######
            switch ($cleanOrderId) {
                'WIN-BASE' { $deployment = 'Base Apps Deployment' }
                'WIN-CA'   { $deployment = 'Test Deployment - With TakeOver' }
                'AW201-LAB'   { $deployment = 'CH - New Device Baseline' }
                'AW201-NODEPLOY' {
                    $deployment = ''
                    $GroupTagDisablesDeployment = $true
                }
                default {
                    Write-InstallLog -Level WARNING -Message "No mapping for group tag '$cleanOrderId'. Using default deployment '$deployment'."
                }
            }
        }
    }

    Write-InstallLog "Selected deployment: $deployment"
}
else {
    Write-InstallLog "Group-tag lookup disabled. Using deployment '$deployment'."
}

$StartDeployment = $StartDeploymentRequested -and -not $GroupTagDisablesDeployment
Write-InstallLog "StartDeployment requested: $StartDeploymentRequested; effective: $StartDeployment"

#####################################################
# Installer arguments
#####################################################

$InstallerArguments = ''

if ($UseCertificate) {
    $InstallerArguments += " --certificate `"$CertPath`" --registrationType Certificate"
}

if ($StartDeployment) {
    $InstallerArguments += " --startDeployment --wait"
}

$InstallerArguments += " --logPath `"$LogDirectory`""

#####################################################
# Downloads
#####################################################

Write-InstallLog "Beginning download phase."

# --- Bootstrapper ---
try {
    Write-InstallLog "Downloading Agent Bootstrapper from: $url"

    Invoke-WebRequest -Uri $url -OutFile $InstallerPath -UseBasicParsing -TimeoutSec 120 -ErrorAction Stop

    if (-not (Test-Path -LiteralPath $InstallerPath)) {
        throw "Download completed but '$InstallerPath' does not exist."
    }

    $bootstrapperFile = Get-Item -LiteralPath $InstallerPath
    if ($bootstrapperFile.Length -eq 0) {
        throw "Downloaded bootstrapper is zero bytes."
    }

    Write-InstallLog "Bootstrapper downloaded. Size=$($bootstrapperFile.Length) bytes"
}
catch {
    Write-InstallLog -Level ERROR -Message "Bootstrapper download failed: $($_.Exception.Message)"
    exit 40
}

# --- Agent (zone first, internet fallback) ---
$zoneAgentUrl = "$ZoneURL/api/agent/installers/$AgentInstallerId"

try {
    Write-InstallLog "Downloading Agent from zone: $zoneAgentUrl"
    Invoke-WebRequest -Uri $zoneAgentUrl -OutFile $AgentPath -UseBasicParsing -TimeoutSec 60 -ErrorAction Stop
    Write-InstallLog "Agent downloaded from zone."
}
catch {
    Write-InstallLog -Level WARNING -Message "Zone Agent download failed: $($_.Exception.Message)"

    try {
        Write-InstallLog "Attempting fallback Agent download from: $AgentURL"
        Invoke-WebRequest -Uri $AgentURL -OutFile $AgentPath -UseBasicParsing -TimeoutSec 120 -ErrorAction Stop
        Write-InstallLog "Fallback Agent download completed."
    }
    catch {
        Write-InstallLog -Level ERROR -Message "Fallback Agent download failed: $($_.Exception.Message)"
        exit 41
    }
}

if (-not (Test-Path -LiteralPath $AgentPath) -or (Get-Item -LiteralPath $AgentPath).Length -eq 0) {
    Write-InstallLog -Level ERROR -Message "Agent file missing or empty at '$AgentPath'."
    exit 42
}

Write-InstallLog "Agent file validated. Size=$((Get-Item -LiteralPath $AgentPath).Length) bytes"
Write-InstallLog "All downloads completed."

#####################################################
# Create Agent.json
#####################################################

$jsonData = @{
    zone       = $ZoneURL
    promptZone = "Disabled"
    login = @{
        enabled        = $true
        sso            = $true
        identitySource = $identitySource
        timeout        = 15
    }
    log = @{
        level        = "Debug"
        agentPath    = "Agent.log"
        userHostPath = "UserHost.log"
        rotateCount  = 5
        rotateSize   = 1048576
    }
    registration = @{
        type = "Certificate"
    }
    nativeIcons = @{
        enabled       = $true
        primary       = $true
        startMenuPath = '${Programs}'
    }
    launcher = @{
        enabled     = $true
        state       = "Default"
        start       = "Auto"
        tiles       = $false
        minimal     = $false
        contextMenu = $true
        sideMenu    = "Tags"
        close       = $true
    }
    deployment = @{
        zoneTimeout = 60
        enabled     = [bool]$StartDeployment
        start       = [bool]$StartDeployment
        context     = "Device"
        cancel      = $false
        triggers    = $true
        autoStart   = @{
            enabled    = [bool]$StartDeployment
            deployment = "$deployment"
            timer      = 0
        }
    }
    userHostStartupOperatingMode = "Background"
}

$jsonData | ConvertTo-Json -Depth 10 | Set-Content -Path $jsonFilePath -Encoding UTF8 -Force

if (-not (Test-Path -LiteralPath $jsonFilePath)) {
    Write-InstallLog -Level ERROR -Message "Agent.json was not created."
    exit 50
}

Write-InstallLog "Agent.json created at '$jsonFilePath'."
Write-InstallLog "Agent.json deployment: $deployment"

#####################################################
# Install
#####################################################

Set-Location $DestinationPath

if (-not (Test-Path -LiteralPath $InstallerPath)) {
    Write-InstallLog -Level ERROR -Message "Bootstrapper not present at install time: $InstallerPath"
    exit 60
}

try {
    Write-InstallLog "Starting Agent Bootstrapper."
    Write-InstallLog "Command: $InstallerPath$InstallerArguments"

    $process = Start-Process -FilePath $InstallerPath -ArgumentList $InstallerArguments -Wait -PassThru -ErrorAction Stop

    Write-InstallLog "Agent Bootstrapper exit code: $($process.ExitCode)"

    if ($process.ExitCode -notin @(0, 1641, 3010)) {
        Write-InstallLog -Level ERROR -Message "Agent Bootstrapper returned failure exit code $($process.ExitCode). See bootstrapper logs in '$LogDirectory'."
        exit $process.ExitCode
    }

    <# Stop userhost and restart the agent service so a reboot isn't required during Autopilot
    $userHostProcesses = Get-Process -Name "userhost" -ErrorAction SilentlyContinue
    if ($userHostProcesses) {
        Write-InstallLog "Stopping userhost process(es)."
        $userHostProcesses | Stop-Process -Force -ErrorAction Stop
    }
    else {
        Write-InstallLog "No userhost process running."
    }

    $serviceName = "LiquitUniversalAgent"
    $svc = Get-Service -Name $serviceName -ErrorAction SilentlyContinue

    if ($svc) {
        Write-InstallLog "$serviceName service status: $($svc.Status)"
        if ($svc.Status -eq 'Running') {
            Restart-Service -Name $serviceName -Force -ErrorAction Stop
            Write-InstallLog "$serviceName service restarted."
        }
    }
    else {
        Write-InstallLog -Level WARNING -Message "$serviceName service not found after installation."
    }
#>
    if ($process.ExitCode -in @(1641, 3010)) {
        Write-InstallLog "Installation completed. Bootstrapper requested a restart; returning 3010."
        exit 3010
    }

    Write-InstallLog "Application Workspace installation completed successfully."
    exit 0
}
catch {
    Write-InstallLog -Level ERROR -Message "Installation failed: $($_.Exception.Message)"
    exit 61
}
