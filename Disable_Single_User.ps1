<#
This script is designed to do the following actions:
1. Collect credentials for the user running the script to ensure they have the necessary permissions to perform the actions.
2. Prompt for the user's email address.
3. Prompt for the manager's email address and store it in a variable for later use.
4. Remove all group memberships except for "Domain Users".
5. Disable the user account in Active Directory.
6. Append " (inactive)" to the DisplayName.
7. Hide the user from the Global Address List (GAL).
8. Convert user's mailbox to a shared mailbox in Exchange Online.
9. Add the manager as a delegate to the shared mailbox.
10. Add OOO message to the shared mailbox.
11. Move the user to a "Disabled" Organizational Unit (OU).
12. Confirm the operation with the user before proceeding.
13. Disconnect the user from Exchange Online.

 Note: The script dynamically detects the "Domain Users" group distinguished name,
 so you do not need to manually replace domain components.

 Note about necessary permissions:
 This script requires that you have the appropriate Just-In-Time (JIT) permissions
assigned to your account in order to run it successfully.

 Required permissions:
 - User Administrator
 - Exchange Administrator
 - Groups Administrator
#>

#==================================
# Parameters
#==================================
param(
    [string]$UserEmail,
    [string]$DelegateEmail,
    [switch]$Live
)

#==================================
# Configuration
#==================================
$DryRun = -not $Live
$DisabledOU = "OU=Disabled Accounts,OU=Name,DC=Name,DC=Name"
$LogDirectory = "C:\ITLogs\Offboarding"
$InactiveSuffix = " (inactive)"
$RequireConfirmation = $true
$FailedSteps = @()
$MailboxReady = $false

# Dry Run Configuration
# $true to enable dry run mode, $false to run in live mode
if ($DryRun) {
    Write-Host "DRY RUN MODE ENABLED - No account changes will be made." -ForegroundColor Yellow
}
else {
    Write-Host "LIVE MODE ENABLED - Account changes will be made." -ForegroundColor Red
}

Write-Host "Please make sure that you have assigned yourself the correct JIT permissions to run this script." -ForegroundColor Red
Write-Host "You will need the following permissions:`n- User Administrator`n- Exchange Administrator`n- Groups Administrator" -ForegroundColor Yellow
Read-Host -Prompt "Press Enter to continue or Ctrl+C to cancel"

# 1. Connect to Microsoft Services (Exchange Online) 
Import-Module ActiveDirectory -ErrorAction Stop
Import-Module ExchangeOnlineManagement -ErrorAction Stop

# Logging Configuration
$logDirectory = "C:\ITLogs\Offboarding"

if (-not (Test-Path $logDirectory)) {
    New-Item -Path $logDirectory -ItemType Directory -Force -ErrorAction Stop | Out-Null
}

$logFile = Join-Path $logDirectory "Offboarding-$(Get-Date -Format 'yyyyMMdd-HHmmss').log"

function Write-Log {
    param(
        [string]$Message,

        [ValidateSet("INFO", "SUCCESS", "WARNING", "ERROR", "DRYRUN")]
        [string]$Level = "INFO"
    )

    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $logEntry = "[$timestamp] [$Level] $Message"

    Add-Content -Path $logFile -Value $logEntry -ErrorAction Stop
    Write-Host $logEntry
}
try{
Connect-ExchangeOnline -ErrorAction Stop

# 2. Import and Store User's Email Address from Prompt
if (-not $UserEmail) {
    $UserEmail = Read-Host "Please enter user's Email Address"
}
$userMailInput = $UserEmail
Write-Host "Getting information on '$userMailInput'!"

$userMail = Get-ADUser -Filter "mail -eq '$userMailInput'" `
    -Properties DisplayName,
                Enabled,
                msExchHideFromAddressLists,
                Surname,
                GivenName,
                SamAccountName,
                DistinguishedName,
                Company,
                Manager

if (-not $userMail) {
        throw "User '$userMailInput' not found."
}

# 3. Store manager information and get information from AD
if (-not $DelegateEmail) {
    $DelegateEmail = Read-Host "Please enter the manager's Email Address"
}

$delegateMailInput = $DelegateEmail

$delegateMail = Get-ADUser -Filter "mail -eq '$delegateMailInput'" `
    -Properties DisplayName,
                Mail,
                SamAccountName

if (-not $delegateMail) {
    throw "Manager '$delegateMailInput' not found."
}
# Confirm user and delegate information
Write-Host "User Information:"
Write-Host "DisplayName: $($userMail.DisplayName)"
Write-Host "Email: $userMailInput"
Write-Host "Manager: $($delegateMail.DisplayName) ($delegateMailInput)"
if ($RequireConfirmation) {
    $confirm = Read-Host -Prompt "Is this information correct? (Y/N)"
    if ($confirm -ne "Y") {
        Write-Host "Operation canceled by user."
        return
    }
}

Write-Log "Starting offboarding for $userMailInput"
Write-Log "Delegate selected: $delegateMailInput"

#Begin offboarding process
    # 4. Remove all group memberships except for "Domain Users"
# 4. Remove all group memberships except for "Domain Users"
try {
    # Retrieve current direct group memberships
    $Groups = (Get-ADUser `
        -Identity $userMail.SamAccountName `
        -Properties MemberOf `
        -ErrorAction Stop).MemberOf

    # Retrieve Domain Users group DN
    $domainUsersGroup = (Get-ADGroup `
        -Identity "Domain Users" `
        -ErrorAction Stop).DistinguishedName

    if ($Groups) {
        foreach ($Group in $Groups) {
            if ($Group -ne $domainUsersGroup) {

                if ($DryRun) {
                    Write-Log "DRY RUN: Would remove '$($userMail.SamAccountName)' from group '$Group'." -Level DRYRUN
                }
                else {
                    try {
                        Remove-ADGroupMember `
                            -Identity $Group `
                            -Members $userMail.SamAccountName `
                            -Confirm:$false `
                            -ErrorAction Stop

                        Write-Log "Removed '$($userMail.SamAccountName)' from group '$Group'." -Level SUCCESS
                    }
                    catch {
                        Write-Log "Failed to remove '$($userMail.SamAccountName)' from group '$Group': $($_.Exception.Message)" -Level ERROR

                        $FailedSteps += "Group removal failed: $Group"
                    }
                }
            }
        }
    }
    else {
        Write-Log "No direct group memberships found to remove for '$($userMail.SamAccountName)'." -Level INFO
    }
}
catch {
    Write-Log "Failed to retrieve group membership information: $($_.Exception.Message)" -Level ERROR

    $FailedSteps += "Group membership lookup failed"
}
    
    # 5. Disable user account in AD and error if user not found
    if ($DryRun) {
        Write-Log "DRY RUN: Would disable AD account for $($userMail.SamAccountName)" -Level DRYRUN
    }
    else {
        try {
            Disable-ADAccount -Identity $userMail.SamAccountName -ErrorAction Stop
            Write-Log "AD account disabled for $($userMail.SamAccountName)" -Level SUCCESS
        }
        catch {
            Write-Log "Failed to disable AD account for $($userMail.SamAccountName): $_" -Level ERROR
            $FailedSteps += "Failed to disable AD account for $($userMail.SamAccountName)"
            throw
        }
    }
    # 6. Append " (inactive)" to the DisplayName
    $newDisplayName = if ($userMail.DisplayName.EndsWith($InactiveSuffix)) {
        $userMail.DisplayName
    }
    else {
        "$($userMail.DisplayName)$InactiveSuffix"
    }

    if ($DryRun) {
        Write-Log "DRY RUN: Would update display name to '$($userMail.DisplayName)$InactiveSuffix' for $($userMail.SamAccountName)" -Level DRYRUN
    }
    else {
        try {
        Set-ADUser -Identity $userMail.SamAccountName -DisplayName $newDisplayName -ErrorAction Stop
        Write-Log "Display name updated to '$newDisplayName' for $($userMail.SamAccountName)" -Level SUCCESS
        }
        catch {
            Write-Log "Failed to update display name for user '$($userMail.SamAccountName)': $_" -Level ERROR
            $FailedSteps += "Failed to update display name for user '$($userMail.SamAccountName)'"
        }
    }
    # 7. Hide user from GAL
    if ($DryRun) {
        Write-Log "DRY RUN: Would hide user '$($userMail.SamAccountName)' from the Global Address List." -Level DRYRUN
    }
    else {
        try {
        Set-ADUser -Identity $userMail.SamAccountName -Replace @{msExchHideFromAddressLists = $true} -ErrorAction Stop
        Write-Log "User account '$($userMail.SamAccountName)' has been hidden from the Global Address List." -Level SUCCESS
        }
        catch {
            Write-Log "Failed to hide user '$($userMail.SamAccountName)' from the Global Address List: $_" -Level ERROR  
            $FailedSteps += "Failed to hide user '$($userMail.SamAccountName)' from the Global Address List: $($_.Exception.Message)"
        }
    }

        # 8. Convert user's mailbox to a shared mailbox in Exchange Online
     if ($DryRun) {
        Write-Log "DRY RUN: Would convert mailbox '$userMailInput' to a shared mailbox." -Level DRYRUN
    }
    else {
        try {
        Set-Mailbox -Identity $userMailInput -Type Shared -ErrorAction Stop
        $MailboxReady = $true
        Write-Log "User mailbox '$userMailInput' has been converted to a shared mailbox." -Level SUCCESS
        }
        catch {
            Write-Log "Failed to convert mailbox '$userMailInput' to shared mailbox: $_" -Level ERROR
            $FailedSteps += "Failed to convert mailbox '$userMailInput' to shared mailbox: $($_.Exception.Message)"
        }
    }
# 9. Add manager as delegate
if ($DryRun) {
    Write-Log "DRY RUN: Would add '$delegateMailInput' as a delegate to '$userMailInput'." -Level DRYRUN
}
elseif ($MailboxReady) {
    try {
        Add-MailboxPermission `
            -Identity $userMailInput `
            -User $delegateMailInput `
            -AccessRights FullAccess `
            -InheritanceType All `
            -ErrorAction Stop

        Write-Log "Delegate '$delegateMailInput' added to '$userMailInput'." -Level SUCCESS
    }
    catch {
        Write-Log "Failed to add delegate: $($_.Exception.Message)" -Level ERROR
        $FailedSteps += "Mailbox delegation failed"
    }
}
else {
    Write-Log "Skipping delegation because mailbox is not ready." -Level WARNING
    $FailedSteps += "Mailbox delegation skipped"
}
        # 10. Add OOO message to the shared mailbox
        if ($DryRun) {
            Write-Log "DRY RUN: Would set out of office message for the shared mailbox '$userMailInput'." -Level DRYRUN
        }
        elseif ($MailboxReady) {
        try {
        Set-MailboxAutoReplyConfiguration `
            -Identity $userMailInput `
            -AutoReplyState Enabled `
            -ExternalMessage "Hello,`nI am no longer with $($userMail.Company). Please reach out to $($delegateMail.DisplayName) at $($delegateMail.Mail) for further assistance.`nThank you." `
            -InternalMessage "Hello,`nI am no longer with $($userMail.Company). Please reach out to $($delegateMail.DisplayName) at $($delegateMail.Mail) for further assistance.`nThank you." `
            -ErrorAction Stop

        Write-Log "Out of office message has been set for the shared mailbox '$userMailInput'." -Level SUCCESS
        }
        catch {
            Write-Log "Failed to set out of office message for the shared mailbox '$userMailInput': $_" -Level ERROR
            $FailedSteps += "Failed to set out of office message for the shared mailbox '$userMailInput': $($_.Exception.Message)"
        }
    }
    else {
        Write-Log "Skipping setting out of office message for the shared mailbox '$userMailInput' because mailbox is not ready." -Level WARNING
        $FailedSteps += "Automatic replies skipped because mailbox was not ready"
    }
    
# 11. Move user to Disabled OU

if ($DryRun) {
    Write-Log "Would move user '$($userMail.SamAccountName)' to '$DisabledOU'." -Level DRYRUN
}
else {
    Read-Host "Pausing to allow for review. Press Enter to continue..."

    try {
        Move-ADObject `
            -Identity $userMail.DistinguishedName `
            -TargetPath $DisabledOU `
            -ErrorAction Stop

        Write-Log "User account '$($userMail.SamAccountName)' moved to '$DisabledOU'." -Level SUCCESS
    }
    catch {
        Write-Log "Failed to move user '$($userMail.SamAccountName)': $_" -Level ERROR
        $FailedSteps += "Failed to move user '$($userMail.SamAccountName)': $($_.Exception.Message)"
    }
}

    # 12. Completion summary
    if ($DryRun) {
        Write-Log "DRY RUN COMPLETE: No account modifications attempted." -Level DRYRUN
    }
    elseif ($FailedSteps.Count -eq 0) {
        Write-Log "Offboarding completed successfully." -Level SUCCESS
    }
    else {
        Write-Log "Offboarding completed with $($FailedSteps.Count) failed steps." -Level WARNING

        foreach ($Step in $FailedSteps) {
            Write-Log "Requires follow-up: $Step" -Level WARNING
        }
    }
}
catch {
    Write-Log "CRITICAL: Offboarding interrupted: $($_.Exception.Message)" -Level ERROR
}
finally {
    # 13. Disconnect from Exchange Online
    Write-Log "Disconnecting from Exchange Online..." -Level INFO

    try {
        Disconnect-ExchangeOnline -Confirm:$false -ErrorAction Stop
        Write-Log "Disconnected from Exchange Online." -Level SUCCESS
    }
    catch {
        Write-Log "Failed to disconnect from Exchange Online: $($_.Exception.Message)" -Level WARNING
    }
}