<#
.SYNOPSIS
    This script is just a filter script that can dictate when an application update can be ran.
.DESCRIPTION
    This script is used in conjunction with the CustomDelayPromptNotification script as a filter. This reads the users'
    registry settings and determines if it's time to update now or later. It retuns one of the following values:
    Update | Later
    But you can customize those return values if you'd like.

    This is offerred with no guarantee of support. So please evaluate the script prior to use.
#>
# Define script-level parameters
param(
    [Parameter(Mandatory=$false)]
    [string]$AppName = "Application" # Default value if not provided
)

Function Get-UpdateScheduleStatus {
    Param(
        [Parameter(Mandatory=$true)]
        [string]$ApplicationName
    )

    # region Registry Configuration
    $regBaseKey = "HKCU:\Software\UpdateDelay"
    $regAppKeyPath = Join-Path -Path $regBaseKey -ChildPath $ApplicationName
    $regValueName = "DelayUntil"
    # endregion

    # Check if the registry key exists
    if (-not (Test-Path $regAppKeyPath)) {
        #Write-Host "No scheduled update found for '$ApplicationName'. Registry key does not exist."
        return @{
            Status = "UpdateNow"
            Message = "No scheduled update found. Proceed with update."
            ScheduledTime = $null
            CurrentTime = Get-Date
        }
    }

    # Try to read the registry value
    try {
        $regValue = Get-ItemProperty -Path $regAppKeyPath -Name $regValueName -ErrorAction Stop
        $delayUntilValue = $regValue.$regValueName

        if ([string]::IsNullOrEmpty($delayUntilValue)) {
            #Write-Host "Registry value is empty for '$ApplicationName'."
            return @{
                Status = "UpdateNow"
                Message = "Registry value is empty. Proceed with update."
                ScheduledTime = $null
                CurrentTime = Get-Date
            }
        }
        #
        #Write-Host "Found registry value: $delayUntilValue"

        # Check if the value is "UserChoice" (special case)
        if ($delayUntilValue -eq "UserChoice") {
            #Write-Host "User has chosen to manually update. Waiting for user action."
            return @{
                Status = "Wait"
                Message = "User has chosen to manually initiate the update. Do not proceed automatically."
                ScheduledTime = "User Choice"
                CurrentTime = Get-Date
            }
        }

        # Try to parse the date/time value
        try {
            $scheduledDateTime = [DateTime]::ParseExact($delayUntilValue, "yyyy-MM-dd HH:mm:ss", $null)
            $currentDateTime = Get-Date

            #Write-Host "Scheduled Update Time: $($scheduledDateTime.ToString('yyyy-MM-dd hh:mm:ss tt'))"
           # Write-Host "Current Time:           $($currentDateTime.ToString('yyyy-MM-dd hh:mm:ss tt'))"

            # Compare the scheduled time with current time
            if ($currentDateTime -ge $scheduledDateTime) {
                # The scheduled time has passed or is now
                #Write-Host "Scheduled time has been reached or passed. Time to update!"
                
                # Optional: Clean up the registry key after triggering update
                # Remove-ItemProperty -Path $regAppKeyPath -Name $regValueName -ErrorAction SilentlyContinue
                
                return @{
                    Status = "UpdateNow"
                    Message = "Scheduled update time has been reached. Proceed with update."
                    ScheduledTime = $scheduledDateTime
                    CurrentTime = $currentDateTime
                    TimeDifference = ($currentDateTime - $scheduledDateTime)
                }
            } else {
                # The scheduled time is still in the future
                $timeRemaining = $scheduledDateTime - $currentDateTime
                $hoursRemaining = [Math]::Floor($timeRemaining.TotalHours)
                $minutesRemaining = [Math]::Floor($timeRemaining.TotalMinutes % 60)
                
                
                return @{
                    Status = "Wait"
                    Message = "Update is scheduled for later. Do not proceed yet."
                    ScheduledTime = $scheduledDateTime
                    CurrentTime = $currentDateTime
                    TimeDifference = $timeRemaining
                    TimeRemaining = "$hoursRemaining hour(s) and $minutesRemaining minute(s)"
                }
            }
        }
        catch {
            return @{
                Status = "UpdateNow"
                Message = "Invalid date/time format in registry. Proceed with update."
                ScheduledTime = $null
                CurrentTime = Get-Date
                Error = $_.Exception.Message
            }
        }
    }
    catch {
        return @{
            Status = "UpdateNow"
            Message = "Could not read registry. Proceed with update."
            ScheduledTime = $null
            CurrentTime = Get-Date
            Error = $_.Exception.Message
        }
    }
}

# --- Main Script Execution ---


$updateStatus = Get-UpdateScheduleStatus -ApplicationName $AppName
if ($updateStatus.Status -eq "UpdateNow") {
    return 'Update'
    
} else {
    return 'Later'
}