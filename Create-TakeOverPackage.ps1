<#
    .SYNOPSIS
    Creates or incrementally updates a "Take Over" package in Application Workspace.

    .DESCRIPTION
    Rerunnable version of Create-TakeOverPackage.ps1. Uses the same proven Liquit
    SDK calls as the original, but instead of always creating a new package it will:
    find or create the package, snapshot, and install action set, read the actions
    that already exist, skip any package whose take-over action already exists, and
    create take-over actions only for packages that are new since the last run.

    Supports Windows and macOS Process Start launch actions. macOS packages receive
    file-exists detection only; the process-not-running filter is Windows-only
    until macOS process naming is validated.

    Full detail is always written to the log file. Terminal output is controlled
    with -ConsoleOutput (Quiet, Normal, Verbose).

    .EXAMPLE
    .\Create-TakeOverPackage.ps1 -LiquitURL 'https://zone.example.com'

    .EXAMPLE
    # Include unmanaged packages in discovery.
    .\Create-TakeOverPackage.ps1 -AddUnmanaged

    .EXAMPLE
    # Show every detail in the terminal (troubleshooting).
    .\Create-TakeOverPackage.ps1 -ConsoleOutput Verbose

    .EXAMPLE
    # Unattended run: no grids, process filter applied to all Windows candidates.
    .\Create-TakeOverPackage.ps1 -SelectPackages:$false -SelectProcessFilterPackages:$false

    .EXAMPLE
    # No process-not-running filter at all.
    .\Create-TakeOverPackage.ps1 -AddProcessNotRunningFilter:$false

    .NOTES
    Version: 3.1
    Based on Create-TakeOverPackage.ps1 (John Yoakum, Recast Software).

    Changes:
    - Rerunnable package, snapshot, and action-set creation.
    - Existing-action detection; only new take-over actions are created.
    - Optional package selection and per-package process-filter selection.
    - Process-not-running filter in a separate filter set (AND logic).
    - macOS Process Start support (file-exists detection only).
    - Collection, identity, and entitlement retry handling.
    - Leveled logging: full detail to file, filtered output to terminal.
#>
param(
    [switch]$AddUnmanaged,
    [switch]$SelectPackages = $true,
    [switch]$AddProcessNotRunningFilter = $true,
    [switch]$SelectProcessFilterPackages = $true,
    [switch]$CreateCollections = $true,
    [switch]$CreateEntitlements = $true,
    [switch]$CreateDesktopIcons = $true,
    [switch]$CreateStartMenuIcons = $true,
    [string]$LiquitURL = '',
    [string]$Username = 'LOCAL\aw.api',
    [pscredential]$Credential,
    [string]$TakeOverPackageName = 'Take Over Applicationsv2',
    [string]$SnapshotName = 'Take Over',
    [string]$ActionSetName = 'Take Over Install',
    [string]$LiquitModulePath = 'C:\Program Files (x86)\Liquit Workspace\PowerShell\Liquit.Server.PowerShell.dll',
    [string]$LogPath,
    [ValidateSet('AppName', 'BundleName')]
    [string]$MacProcessNameFormat = 'AppName',

    [ValidateSet('Quiet', 'Normal', 'Verbose')]
    [string]$ConsoleOutput = 'Normal'
)

$ErrorActionPreference = 'Stop'

# ---- Parameter validation (same rules as the original) ------------------
if ($CreateEntitlements -and -not $CreateCollections) {
    throw 'The -CreateCollections parameter must be specified when -CreateEntitlements is specified.'
}
if (($CreateDesktopIcons -or $CreateStartMenuIcons) -and -not $CreateEntitlements) {
    throw 'The -CreateEntitlements parameter must be specified when icon creation is enabled.'
}
if ([string]::IsNullOrWhiteSpace($LiquitURL)) {
    $LiquitURL = Read-Host 'Enter the Application Workspace zone URL (for example https://zone.example.com)'
    if ([string]::IsNullOrWhiteSpace($LiquitURL)) {
        throw 'The -LiquitURL parameter is required.'
    }
}

# ---- Logging ------------------------------------------------------------
if ([string]::IsNullOrWhiteSpace($LogPath)) {
    $scriptDirectory = $PSScriptRoot
    if ([string]::IsNullOrWhiteSpace($scriptDirectory) -and $MyInvocation.MyCommand.Path) {
        $scriptDirectory = Split-Path -Parent $MyInvocation.MyCommand.Path
    }
    if ([string]::IsNullOrWhiteSpace($scriptDirectory)) {
        $scriptDirectory = (Get-Location).Path
    }
    $LogPath = Join-Path -Path $scriptDirectory -ChildPath ("Create-TakeOverPackage-{0:yyyyMMdd-HHmmss}.log" -f (Get-Date))
}

$script:Summary = [ordered]@{
    PackagesScanned       = 0
    PackagesSkipped       = 0
    SkippedUnmanaged      = 0
    SkippedNoProduction   = 0
    SkippedNoLaunchAction = 0
    CandidatesFound       = 0
    CandidatesSelected    = 0
    ActionsCreated        = 0
    ActionsSkipped        = 0
    CollectionsCreated    = 0
    EntitlementsCreated   = 0
    Warnings              = 0
    Errors                = 0
}

function Write-Log {
    param(
        [Parameter(Mandatory)]
        [ValidateSet('DEBUG', 'INFO', 'WARN', 'ERROR')]
        [string]$Level,

        [Parameter(Mandatory)]
        [string]$Message
    )

    # Local time, no UTC 'Z' suffix.
    $line = '{0:yyyy-MM-dd HH:mm:ss} [{1}] {2}' -f (Get-Date), $Level, $Message

    # The log file always receives full detail.
    Add-Content -LiteralPath $LogPath -Value $line -Encoding UTF8

    if ($Level -eq 'WARN')  { $script:Summary.Warnings++ }
    if ($Level -eq 'ERROR') { $script:Summary.Errors++ }

    # The terminal receives only what matches the console level.
    $showOnConsole = switch ($ConsoleOutput) {
        'Quiet'   { $Level -in @('WARN', 'ERROR') }
        'Normal'  { $Level -ne 'DEBUG' }
        'Verbose' { $true }
    }

    if ($showOnConsole) {
        $color = switch ($Level) {
            'DEBUG' { 'DarkGray' }
            'INFO'  { 'Gray' }
            'WARN'  { 'Yellow' }
            'ERROR' { 'Red' }
        }
        Write-Host $line -ForegroundColor $color
    }
}

function New-TakeOverEntitlementIcons {
    param([bool]$Desktop, [bool]$StartMenu)
    if (-not $Desktop -and -not $StartMenu) { return $null }
    $command = Get-Command New-LiquitPackageEntitlement -ErrorAction Stop
    $iconsParameter = $command.Parameters['Icons']
    if (-not $iconsParameter -or -not $iconsParameter.ParameterType) {
        throw 'New-LiquitPackageEntitlement does not expose a usable -Icons parameter.'
    }
    $icons = [Activator]::CreateInstance($iconsParameter.ParameterType)
    $icons.Desktop = $Desktop
    $icons.StartMenu = $StartMenu
    return $icons
}

Write-Host "Detailed log: $LogPath" -ForegroundColor Cyan

# ---- Load module (same as original) -------------------------------------
if (-not (Test-Path $LiquitModulePath)) {
    if ($MyInvocation.MyCommand.Source) {
        $LiquitModulePath = (Split-Path -Parent $MyInvocation.MyCommand.Definition) + '\Liquit.Server.PowerShell.dll'
    }
    if (-not (Test-Path $LiquitModulePath)) {
        throw 'Unable to find Liquit.Server.PowerShell.dll'
    }
}
Import-Module $LiquitModulePath -Global

[System.Reflection.Assembly]::LoadWithPartialName('System.IO.Compression') | Out-Null
[System.Reflection.Assembly]::LoadWithPartialName('System.IO.Compression.FileSystem') | Out-Null

# ---- Credentials --------------------------------------------------------
if (-not $Credential) {
    $Credential = Get-Credential -UserName $Username -Message "Enter credentials for $Username"
}
if (-not $Credential) { throw 'Credential prompt was canceled.' }

Connect-LiquitWorkspace -URI $LiquitURL -Credential $Credential
Write-Log INFO "Connected to $LiquitURL."

# ---- Discover one eligible Process Start launch action per package ------
#      (Windows and macOS)
$TakeOverCommands = [System.Collections.ArrayList]::new()
$AllPackages = @(Get-LiquitPackage)
$packageTotal = $AllPackages.Count
$packageIndex = 0

$systemPathPatterns = @(
    '^\$\{WinDir\}(\\|$)'
    '^\$\{SystemRoot\}(\\|$)'
    '^\$\{Windows\}(\\|$)'
)
$expandedSystemRoots = @(
    "$env:SystemRoot\System32"
    "$env:SystemRoot\SysWOW64"
    "$env:SystemRoot"
)

foreach ($Package in $AllPackages) {
    $packageIndex++
    Write-Progress `
        -Activity 'Discovering takeover candidates' `
        -Status "$packageIndex of $packageTotal - $($Package.Name)" `
        -PercentComplete (($packageIndex / [Math]::Max($packageTotal, 1)) * 100)

    $script:Summary.PackagesScanned++

    try {
        $Attribute = Get-LiquitAttribute -Entity $Package
        $Managed = [bool]$Attribute

        if (-not $Managed -and -not $AddUnmanaged) {
            $script:Summary.PackagesSkipped++
            $script:Summary.SkippedUnmanaged++
            Write-Log DEBUG "Skipped package '$($Package.Name)' because it is unmanaged (use -AddUnmanaged to include)."
            continue
        }

        $Snapshot = Get-LiquitPackageSnapshot -Package $Package |
            Where-Object { $_.Type -eq 'Production' } |
            Select-Object -First 1

        if (-not $Snapshot) {
            $script:Summary.PackagesSkipped++
            $script:Summary.SkippedNoProduction++
            Write-Log DEBUG "Skipped package '$($Package.Name)' because it has no Production snapshot."
            continue
        }

        $ActionSets = Get-LiquitActionSet -Snapshot $Snapshot | Where-Object { $_.Type -eq 'Launch' }
        $validActionFound = $false

        foreach ($Actionset in $ActionSets) {
            $AllLaunchActions = @(Get-LiquitAction -ActionSet $Actionset)

            foreach ($candidateAction in $AllLaunchActions) {
                $settingsText = ''
                try {
                    $settingsText = $candidateAction.Settings | ConvertTo-Json -Compress -Depth 5
                }
                catch {
                    $settingsText = '<settings could not be serialized>'
                }

                Write-Log DEBUG "Launch action found in package '$($Package.Name)' (action set '$($Actionset.Name)', action '$($candidateAction.Name)', type '$($candidateAction.Type)'): $settingsText"

                if ([string]$candidateAction.Type -ne 'processstart') { continue }

                $directory  = [string]$candidateAction.Settings.directory
                $actionFile = [string]$candidateAction.Settings.name
                if ([string]::IsNullOrWhiteSpace($actionFile)) { continue }

                # The full path may live entirely in 'name', or be split across
                # 'directory' + 'name'. Join only when 'name' is not already a path.
                $nameAlreadyContainsPath =
                    $actionFile -match '^[\\/]' -or
                    $actionFile -match '^[A-Za-z]:[\\/]' -or
                    $actionFile -match '^\$\{[^}]+\}[\\/]'

                if ([string]::IsNullOrWhiteSpace($directory) -or $nameAlreadyContainsPath) {
                    $filePath = $actionFile
                }
                else {
                    $filePath = Join-Path -Path $directory -ChildPath $actionFile
                }

                # ---- System executable exclusion (AW variables and expanded paths)
                $normalizedPath = $filePath.Replace('/', '\').Trim()
                $isSystemFile = $false

                foreach ($pattern in $systemPathPatterns) {
                    if ($normalizedPath -match $pattern) {
                        $isSystemFile = $true
                        break
                    }
                }

                if (-not $isSystemFile) {
                    $expandedPath = [Environment]::ExpandEnvironmentVariables($normalizedPath)
                    foreach ($systemRoot in $expandedSystemRoots) {
                        if (
                            -not [string]::IsNullOrWhiteSpace($systemRoot) -and
                            $expandedPath.StartsWith($systemRoot, [System.StringComparison]::OrdinalIgnoreCase)
                        ) {
                            $isSystemFile = $true
                            break
                        }
                    }
                }

                if ($isSystemFile) {
                    Write-Log DEBUG "Skipped a launch action in '$($Package.Name)' because it points to a system executable: $filePath"
                    continue
                }

                # ---- Platform and process name
                $displayName = if ($Package.DisplayName) { [string]$Package.DisplayName } else { [string]$Package.Name }

                $isMacPackage =
                    $Package.Name -like 'MAC -*' -or
                    $filePath -match '(?i)\.app(?:[/\\]|$)'
                if ($isMacPackage) {
                    $platform   = 'macOS'
                    $bundleName = Split-Path -Path $filePath -Leaf   # e.g. Slack.app

                    $processName = if ($MacProcessNameFormat -eq 'BundleName') {
                        $bundleName
                    }
                    else {
                        $bundleName -replace '(?i)\.app$', ''
                    }
                }
                else {
                    $platform    = 'Windows'
                    $processName = Split-Path -Path $filePath -Leaf   # e.g. chrome.exe
                }

                $NewPackage = [PSCustomObject]@{
                    PackageID   = [string]$Package.ID
                    PackageName = [string]$Package.Name
                    DisplayName = $displayName
                    PathToFile  = $directory
                    FileName    = $processName
                    FullPath    = [string]$filePath
                    Managed     = $Managed
                    Platform    = $platform
                }
                [void]$TakeOverCommands.Add($NewPackage)

                Write-Log DEBUG (
                    "Added takeover candidate: Package='$($Package.Name)'; " +
                    "PackageID='$($Package.ID)'; Platform='$platform'; " +
                    "Path='$filePath'; ProcessName='$processName'."
                )

                $validActionFound = $true
                break
            }

            if ($validActionFound) { break }
        }

        if (-not $validActionFound) {
            $script:Summary.PackagesSkipped++
            $script:Summary.SkippedNoLaunchAction++
            Write-Log DEBUG (
                "Skipped package '$($Package.Name)' because no supported file-based " +
                "Process Start launch action was found. Store, URL, service, runtime, " +
                "and dependency packages require separate detection logic."
            )
        }
    }
    catch {
        Write-Log ERROR "Discovery failed for package '$([string]$Package.Name)': $($_.Exception.Message)"
    }
}

Write-Progress -Activity 'Discovering takeover candidates' -Completed

$script:Summary.CandidatesFound    = $TakeOverCommands.Count
$script:Summary.CandidatesSelected = $TakeOverCommands.Count
Write-Log INFO "Found $($TakeOverCommands.Count) takeover candidates."

# ---- Optionally let the admin choose which packages get a take-over -----
#      action at all. Unselected candidates are dropped before any create
#      activity.
if ($SelectPackages -and $TakeOverCommands.Count -gt 0) {
    $pickInput = $TakeOverCommands | ForEach-Object {
        [pscustomobject]@{
            DisplayName = $_.DisplayName
            Platform    = $_.Platform
            FileName    = $_.FileName
            FullPath    = $_.FullPath
            PackageName = $_.PackageName
            PackageID   = $_.PackageID
        }
    }

    $picked = @($pickInput | Out-GridView -Title 'Select which packages to create take-over actions for (Ctrl/Shift for multi-select, then OK). Cancel = none.' -OutputMode Multiple)

    $pickedIds = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($p in $picked) { [void]$pickedIds.Add([string]$p.PackageID) }

    $filtered = [System.Collections.ArrayList]::new()
    foreach ($cmd in $TakeOverCommands) {
        if ($pickedIds.Contains([string]$cmd.PackageID)) {
            [void]$filtered.Add($cmd)
        }
        else {
            Write-Log DEBUG "Package '$($cmd.DisplayName)' was not selected in the takeover package grid."
        }
    }
    $TakeOverCommands = $filtered

    $script:Summary.CandidatesSelected = $TakeOverCommands.Count
    Write-Log INFO "Admin selected $($TakeOverCommands.Count) package(s) to create take-over actions for."
}

# ---- Warn about duplicate display names ---------------------------------
#      Action and collection names are based on DisplayName, so packages that
#      share one would collide.
$duplicateDisplayNames = $TakeOverCommands |
    Group-Object -Property DisplayName |
    Where-Object { $_.Count -gt 1 }

foreach ($group in $duplicateDisplayNames) {
    $packageNames = ($group.Group | ForEach-Object { $_.PackageName }) -join '; '
    Write-Log WARN (
        "Multiple selected packages share display name '$($group.Name)': $packageNames. " +
        "Only the first will receive 'Take Over $($group.Name)' and they will share one " +
        "collection. Select only one of them."
    )
}

# ---- Optionally let the admin choose which Windows packages get the -----
#      process-not-running filter. macOS packages are excluded because the
#      filter is Windows-only.
$processFilterIds = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)

if ($AddProcessNotRunningFilter -and $SelectProcessFilterPackages -and $TakeOverCommands.Count -gt 0) {
    $gridInput = $TakeOverCommands | ForEach-Object {
        [pscustomobject]@{
            DisplayName = $_.DisplayName
            Platform    = $_.Platform
            ProcessName = $_.FileName
            FullPath    = $_.FullPath
            PackageName = $_.PackageName
            PackageID   = $_.PackageID
        }
    }

    $selection = @($gridInput | Out-GridView -Title 'Select packages to receive the "process not running" filter (Ctrl/Shift for multi-select, then OK). Cancel = none.' -OutputMode Multiple)

    foreach ($sel in $selection) { [void]$processFilterIds.Add([string]$sel.PackageID) }
    Write-Log INFO "Admin selected $($processFilterIds.Count) package(s) for the process-not-running filter."
}
elseif ($AddProcessNotRunningFilter -and $TakeOverCommands.Count -gt 0) {
    foreach ($cmd in $TakeOverCommands) { [void]$processFilterIds.Add([string]$cmd.PackageID) }
    Write-Log INFO "Process-not-running filter will be applied to all $($processFilterIds.Count) candidate(s)."
}

if ($TakeOverCommands.Count -eq 0) {
    Write-Log WARN 'No packages are selected for takeover. Nothing to create.'
}

# ---- Find or create package / snapshot / install action set -------------
$targetPackageName = "TO - $TakeOverPackageName"

$AWPackage = Get-LiquitPackage -Name $targetPackageName -ErrorAction SilentlyContinue |
    Where-Object { [string]$_.Name -eq $targetPackageName } |
    Select-Object -First 1

if (-not $AWPackage) {
    $AWPackage = New-LiquitPackage -Name $targetPackageName -Type 'Custom' -DisplayName $TakeOverPackageName -Priority 100 -Enabled $true -Web $false
    Write-Log INFO "Created package '$targetPackageName'."
}
else {
    Write-Log INFO "Found existing package '$targetPackageName'."
}

$AWSnapshot = Get-LiquitPackageSnapshot -Package $AWPackage |
    Where-Object { $_.Name -eq $SnapshotName } |
    Select-Object -First 1

if (-not $AWSnapshot) {
    $AWSnapshot = New-LiquitPackageSnapshot -Package $AWPackage -Name $SnapshotName
    Write-Log INFO "Created snapshot '$SnapshotName'."
}
else {
    Write-Log INFO "Found existing snapshot '$SnapshotName'."
}

$ActionSet = Get-LiquitActionSet -Snapshot $AWSnapshot |
    Where-Object { $_.Type -eq 'Install' -and $_.Name -eq $ActionSetName } |
    Select-Object -First 1

if (-not $ActionSet) {
    $ActionSet = New-LiquitActionSet -Snapshot $AWSnapshot -Type Install -Name $ActionSetName -Enabled $true -Frequency OncePerDevice -Process Sequential
    Write-Log INFO "Created action set '$ActionSetName'."
}
else {
    Write-Log INFO "Found existing action set '$ActionSetName'."
}

# ---- Read existing action names so we can skip work already done --------
$existingActionNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
foreach ($existing in @(Get-LiquitAction -ActionSet $ActionSet)) {
    $existingName = [string]$existing.Name
    if (-not [string]::IsNullOrWhiteSpace($existingName)) {
        [void]$existingActionNames.Add($existingName)
    }
}
Write-Log INFO "Loaded $($existingActionNames.Count) existing action names."

# ---- Prepare entitlement icons once (if requested) ----------------------
$icons = $null
if ($CreateEntitlements -and ($CreateDesktopIcons -or $CreateStartMenuIcons)) {
    $icons = New-TakeOverEntitlementIcons -Desktop ([bool]$CreateDesktopIcons) -StartMenu ([bool]$CreateStartMenuIcons)
}

# ---- Create only the missing takeover actions ---------------------------
$commandTotal = $TakeOverCommands.Count
$commandIndex = 0

foreach ($Command in $TakeOverCommands) {
    $commandIndex++
    Write-Progress `
        -Activity 'Creating takeover actions' `
        -Status "$commandIndex of $commandTotal - $($Command.DisplayName)" `
        -PercentComplete (($commandIndex / [Math]::Max($commandTotal, 1)) * 100)

    if (-not $Command.Managed) {
        Write-Log WARN "Unmanaged package '$($Command.DisplayName)' was discovered, but takeover creation for unmanaged packages is not implemented; skipped."
        continue
    }

    $ActionName = "Take Over $($Command.DisplayName)"

    try {
        $CurrentPackage = Get-LiquitPackage -ID $Command.PackageID

        # --- Take-over install action (skip if it already exists) ---
        if ($existingActionNames.Contains($ActionName)) {
            $script:Summary.ActionsSkipped++
            Write-Log DEBUG "Existing action found; skipped '$ActionName'."
        }
        else {
            $Action = New-LiquitAction `
                -ActionSet $ActionSet `
                -Name $ActionName `
                -Type 'installpackage' `
                -Enabled $true `
                -Settings @{
                    title = "$($Command.DisplayName)"
                    value = $CurrentPackage.ID
                }

            $null = New-LiquitAttribute `
                -Entity $Action `
                -Link $CurrentPackage `
                -ID 'package'

            # File-exists detection.
            $FilterSet = New-LiquitFilterSet -Action $Action

            $null = New-LiquitFilter `
                -FilterSet $FilterSet `
                -Type 'fileexists' `
                -Settings @{ path = [string]$Command.FullPath } `
                -Value 'true'

            Write-Log DEBUG "Added file-exists filter '$($Command.FullPath)' to '$ActionName'."

            # Was this package selected for the process check?
            $processFilterRequested =
                $AddProcessNotRunningFilter -and
                $processFilterIds.Contains([string]$Command.PackageID)

            if ($processFilterRequested) {
                # Separate filter set = file exists AND process does not exist.
                $ProcessFilterSet = New-LiquitFilterSet -Action $Action

                $null = New-LiquitFilter `
                    -FilterSet $ProcessFilterSet `
                    -Type 'processexists' `
                    -Settings @{ name = [string]$Command.FileName } `
                    -Value 'false'

                Write-Log DEBUG "Added process-not-running filter for '$($Command.FileName)' ($($Command.Platform)) to '$ActionName'."
            }

            [void]$existingActionNames.Add($ActionName)
            $script:Summary.ActionsCreated++
            Write-Log INFO "Created '$ActionName'."
        }

        # --- User collection (find or create) ---
        $collection = $null
        if ($CreateCollections) {
            $collection = Get-LiquitUserCollection -Name $Command.DisplayName -ErrorAction SilentlyContinue |
                Where-Object { [string]$_.Name -eq $Command.DisplayName } |
                Select-Object -First 1

            if (-not $collection) {
                $collection = New-LiquitUserCollection -Name $Command.DisplayName
                $script:Summary.CollectionsCreated++
                Write-Log INFO "Created user collection '$($Command.DisplayName)'."
            }
        }

        # --- Entitlement + move-user action ---
        if ($CreateEntitlements -and $collection) {
            # A brand-new collection's identity can take a moment to become
            # queryable. Retry a few times before giving up.
            $identity = $null
            for ($attempt = 1; $attempt -le 5; $attempt++) {
                $identity = Get-LiquitIdentity -Name $collection.Name -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($identity) { break }
                Start-Sleep -Milliseconds 750
            }

            if (-not $identity) {
                Write-Log WARN "No identity found for collection '$($collection.Name)'; skipped entitlement for '$($Command.DisplayName)'."
            }
            else {
                # Create entitlement; treat an explicit duplicate response as an
                # idempotent skip, and retry the transient "resource does not
                # exist" error that can occur while a new identity commits.
                $entitlementParams = @{
                    Package  = $CurrentPackage
                    Publish  = 'Workspace'
                    Stage    = 'Production'
                    Identity = $identity
                }
                if ($icons) { $entitlementParams.Icons = $icons }

                $entitlementDone = $false
                for ($attempt = 1; $attempt -le 5 -and -not $entitlementDone; $attempt++) {
                    try {
                        $null = New-LiquitPackageEntitlement @entitlementParams
                        $script:Summary.EntitlementsCreated++
                        Write-Log INFO "Created entitlement for '$($Command.DisplayName)'."
                        $entitlementDone = $true
                    }
                    catch {
                        $msg = $_.Exception.Message
                        if ($msg -match '(?i)already exists|duplicate|conflict') {
                            Write-Log DEBUG "Entitlement already exists for '$($Command.DisplayName)'; skipped."
                            $entitlementDone = $true
                        }
                        elseif ($msg -match '(?i)does not exist or one of its queried reference' -and $attempt -lt 5) {
                            Write-Log DEBUG "Entitlement identity not ready for '$($Command.DisplayName)'; retry $attempt."
                            Start-Sleep -Milliseconds 1000
                        }
                        else {
                            Write-Log ERROR "Entitlement failed for '$($Command.DisplayName)': $msg"
                            $entitlementDone = $true
                        }
                    }
                }

                # Move-user action (skip if it already exists).
                $memberActionName = "Move User to $($Command.DisplayName)"
                if ($existingActionNames.Contains($memberActionName)) {
                    Write-Log DEBUG "Existing move-user action found; skipped '$memberActionName'."
                }
                else {
                    $AddUserAction = New-LiquitAction -ActionSet $ActionSet -Type 'identitymember' -Name $memberActionName -IgnoreErrors $true -Settings @{
                        add   = $true
                        title = "$($Command.DisplayName)"
                        group = $identity.ID
                    } -Context Server

                    $UserFilterSet = New-LiquitFilterSet -Action $AddUserAction
                    $UserFilter = New-LiquitFilter -FilterSet $UserFilterSet -Type 'packageinstalled' -Settings @{
                        title = "$($CurrentPackage.Name)"
                        value = "$($CurrentPackage.ID)"
                    } -Value '0'
                    $null = New-LiquitAttribute -Entity $UserFilter -Id 'package' -Link $CurrentPackage

                    [void]$existingActionNames.Add($memberActionName)
                    Write-Log INFO "Created '$memberActionName'."
                }
            }
        }
    }
    catch {
        $failedLine = $_.InvocationInfo.ScriptLineNumber
        $failedCode = ([string]$_.InvocationInfo.Line).Trim()

        Write-Log ERROR (
            "Failed to process '$($Command.DisplayName)' at line $failedLine " +
            "[$failedCode]: $($_.Exception.Message)"
        )
        Write-Log DEBUG "Exception type: $($_.Exception.GetType().FullName)"
        Write-Log DEBUG "Stack: $($_.ScriptStackTrace)"
    }
}

Write-Progress -Activity 'Creating takeover actions' -Completed

# ---- Summary ------------------------------------------------------------
$summaryText = [pscustomobject]$script:Summary | Format-List | Out-String
Add-Content -LiteralPath $LogPath -Value "Run summary$summaryText" -Encoding UTF8

Write-Host ''
Write-Host 'Run summary' -ForegroundColor Cyan
Write-Host $summaryText.TrimEnd()
Write-Host "Detailed log: $LogPath" -ForegroundColor Cyan

if ($script:Summary.Errors -gt 0) { exit 1 }
exit 0
