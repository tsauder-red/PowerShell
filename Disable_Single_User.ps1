<#
This script is designed to do the following actions:
1. Collect credentials for the user running the script to ensure they have the necessary permissions to perform the actions.
2. Prompt for the user's email address.
3. Prompt for the manager's email address and store it in a variable for later use.
4. Append " (inactive)" to the DisplayName.
5. Remove all group memberships except for "Domain Users".
6. Hide the user from the Global Address List (GAL).
7. Convert user's mailbox to a shared mailbox in Exchange Online.
8. Add the manager as a delegate to the shared mailbox.
9. Add OOO message to the shared mailbox.
10. Disable the user account in Active Directory.
11. Move the user to a "Disabled" Organizational Unit (OU).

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

Write-Host "Please make sure that you have assigned yourself the correct JIT permissions to run this script." -ForegroundColor Red
Write-Host "You will need the following permissions:`n- User Administrator`n- Exchange Administrator`n- Groups Administrator" -ForegroundColor Yellow
Read-Host -Prompt "Press Enter to continue or Ctrl+C to cancel"

# 1. Connect to Microsoft Services (Exchange Online) 
Import-Module ActiveDirectory -ErrorAction Stop
Import-Module ExchangeOnlineManagement -ErrorAction Stop

Connect-ExchangeOnline -ErrorAction Stop

# 2. Import and Store User's Email Address from Prompt
$userMailInput = Read-Host -Prompt "Please enter user's Email Address"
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
        Write-Host "User not found. Canceling operation."
        exit
}

# 3. Store manager information and get information from AD
$delegateMailInput = Read-Host -Prompt "Please enter the manager's Email Address for this user"

$delegateMail = Get-ADUser -Filter "mail -eq '$delegateMailInput'" `
    -Properties DisplayName,
                Mail,
                SamAccountName

if (-not $delegateMail) {
    Write-Host "Manager not found. Canceling operation."
    exit
}

    # 4. Append " (inactive)" to the DisplayName
    try {
    $newDisplayName = "$($userMail.DisplayName) (inactive)"
    Set-ADUser -Identity $userMail.SamAccountName -DisplayName $newDisplayName

    Write-Host "User account '$($userMail.SamAccountName)' display name has been updated to '$newDisplayName'." -ForegroundColor Green
    }
    catch {
        Write-Host "Failed to update display name for user '$($userMail.SamAccountName)': $_" -ForegroundColor Red
        Write-Error $_
    }

    # 5. Remove all group memberships except for "Domain Users"
    try {
        $Groups = Get-ADUser -Identity $userMail.SamAccountName -Properties MemberOf |
            Select-Object -ExpandProperty MemberOf

        if ($Groups) {
            # Dynamically get the distinguished name for the "Domain Users" group
            $domainUsersGroup = (Get-ADGroup -Filter { Name -eq "Domain Users" }).DistinguishedName

            foreach ($Group in $Groups) {
                if ($Group -ne $domainUsersGroup) {
                    Remove-ADGroupMember -Identity $Group -Members $userMail.SamAccountName -Confirm:$false
                    Write-Host "User account '$($userMail.SamAccountName)' has been removed from group '$Group'."
                }
            }
        }
    }
    catch {
        Write-Host "Failed to remove user '$($userMail.SamAccountName)' from groups: $_" -ForegroundColor Red
        Write-Error $_
    }

    # 6. Hide user from GAL
        try {
        Set-ADUser -Identity $userMail.SamAccountName -Replace @{msExchHideFromAddressLists = $true}
        Write-Host "User account '$($userMail.SamAccountName)' has been hidden from the Global Address List." -ForegroundColor Green
        }
        catch {
            Write-Host "Failed to hide user '$($userMail.SamAccountName)' from the Global Address List: $_" -ForegroundColor Red
            Write-Error $_
        }

        # 7. Convert user's mailbox to a shared mailbox in Exchange Online
        try {
        Set-Mailbox -Identity $userMailInput -Type Shared -ErrorAction Stop
        Write-Host "User mailbox '$userMailInput' has been converted to a shared mailbox." -ForegroundColor Green
        }
        catch {
            Write-Host "Failed to convert mailbox '$userMailInput' to shared mailbox: $_" -ForegroundColor Red
            Write-Error $_
        }

        # 8. Add manager as delegate
        try {
        Add-MailboxPermission `
            -Identity $userMailInput `
            -User $delegateMailInput `
            -AccessRights FullAccess `
            -InheritanceType All

        Write-Host "'$delegateMailInput' has been added as a delegate to the shared mailbox '$userMailInput'." -ForegroundColor Green
        }
        catch {
            Write-Host "Failed to add delegate '$delegateMailInput' to the shared mailbox '$userMailInput': $_" -ForegroundColor Red
            Write-Error $_
        }

        # 9. Add OOO message to the shared mailbox
        try {
        Set-MailboxAutoReplyConfiguration `
            -Identity $userMailInput `
            -AutoReplyState Enabled `
            -ExternalMessage "Hello,`nI am no longer with [Company Name]. Please reach out to '$($delegateMail.DisplayName)' at '$($delegateMail.Mail)' for further assistance.`nThank you." `
            -InternalMessage "Hello,`nI am no longer with [Company Name]. Please reach out to '$($delegateMail.DisplayName)' at '$($delegateMail.Mail)' for further assistance.`nThank you."

        Write-Host "Out of office message has been set for the shared mailbox '$userMailInput'." -ForegroundColor Green
        }
        catch {
            Write-Host "Failed to set out of office message for the shared mailbox '$userMailInput': $_" -ForegroundColor Red
            Write-Error $_
        }

        # 10. Disable user account in AD and error if user not found
        
        try {
            Disable-ADAccount -Identity $userMail.SamAccountName -ErrorAction Stop
            Write-Host "User account '$($userMail.SamAccountName)' has been disabled." -ForegroundColor Green
        }
        catch {
            Write-Host "Failed to disable user account '$($userMail.SamAccountName)': $_" -ForegroundColor Red
            Write-Error $_
            throw
        }

        # 11. Pause and move user to Disabled OU
        Read-Host "Pausing to allow for review and completion of any necessary tasks. Press Enter to continue..."

        $disabledOU = "OU=Disabled Accounts,OU=Name,DC=Name,DC=Name" # Replace with the actual distinguished name of your Disabled OU

        Move-ADObject `
            -Identity $userMail.DistinguishedName `
            -TargetPath $disabledOU

    Write-Host "User account '$($userMail.SamAccountName)' has been moved to '$disabledOU'."