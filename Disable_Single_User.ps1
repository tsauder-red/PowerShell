<#
This script is designed to do the following actions:
1. Collect credentials for the user running the script to ensure they have the necessary permissions to perform the actions.
2. Prompt for the user's email address.
3. Prompt for the manager's email address and store it in a variable for later use.
4. Disable a single user account in Active Directory.
5. Append " (inactive)" to the DisplayName.
6. Remove all group memberships except for "Domain Users".
7. Hide the user from the Global Address List (GAL).
8. Convert user's mailbox to a shared mailbox in Exchange Online.
9. Add the manager as a delegate to the shared mailbox.
10. Add OOO message to the shared mailbox.
11. Move the user to a "Disabled" Organizational Unit (OU).
#>

# Note: The script dynamically detects the "Domain Users" group distinguished name,
# so you do not need to manually replace domain components.

# Note about necessary permissions:
# This script requires that you have the appropriate Just-In-Time (JIT) permissions
# assigned to your account in order to run it successfully.
#
# Required permissions:
# - User Administrator
# - Exchange Administrator
# - Groups Administrator
# - SharePoint Administrator (optional, if managing SharePoint resources)
# - Teams Administrator (optional, if managing Teams resources)

Write-Host "Please make sure that you have assigned yourself the correct JIT permissions to run this script." -ForegroundColor Red
Write-Host "You will need the following permissions:`n- User Administrator`n- Exchange Administrator`n- Groups Administrator`n- SharePoint Administrator (optional)`n- Teams Administrator (optional)" -ForegroundColor Yellow
Read-Host -Prompt "Press Enter to continue or Ctrl+C to cancel"

# 1. Connect to Microsoft Services (Exchange Online)
Connect-ExchangeOnline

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
                DistinguishedName
# Validate user exists in AD
if (-not $userMail) {
        Write-Host "User not found. Canceling operation."
            exit
}

# 3. Store manager information and get information from AD
$managerMailInput = Read-Host -Prompt "Please enter the manager's Email Address for this user"

$managerMail = Get-ADUser -Filter "mail -eq '$managerMailInput'" `
    -Properties DisplayName,
                Mail,
                SamAccountName

if (-not $managerMail) {
    Write-Host "Manager not found. Canceling operation."
    exit
}

# 4. Disable user account in AD and error if user not found
if ($userMail) {

    Disable-ADAccount -Identity $userMail.SamAccountName
    Write-Host "User account '$($userMail.SamAccountName)' has been disabled."

    # 5. Append " (inactive)" to the DisplayName
    $newDisplayName = "$($userMail.DisplayName) (inactive)"
    Set-ADUser -Identity $userMail.SamAccountName -DisplayName $newDisplayName

    Write-Host "User account '$($userMail.SamAccountName)' display name has been updated to '$newDisplayName'."

    # 6. Remove all group memberships except for "Domain Users"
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
        # 7. Hide user from GAL
        Set-ADUser -Identity $userMail.SamAccountName -Replace @{msExchHideFromAddressLists = $true}
        Write-Host "User account '$($userMail.SamAccountName)' has been hidden from the Global Address List."

        # 8. Convert user's mailbox to a shared mailbox in Exchange Online
        Set-Mailbox -Identity $userMailInput -Type Shared -ErrorAction Stop
        Write-Host "User mailbox '$userMailInput' has been converted to a shared mailbox."

        # 9. Add manager as delegate
        if ($managerMail) {

            Add-MailboxPermission `
                -Identity $userMailInput `
                -User $managerMailInput `
                -AccessRights FullAccess `
                -InheritanceType All

            Write-Host "Manager '$managerMailInput' has been added as a delegate to the shared mailbox '$userMailInput'."

        }
        else {

            Write-Error "Manager not found. Applying default OOO message."

            Set-MailboxAutoReplyConfiguration `
                -Identity $userMailInput `
                -AutoReplyState Enabled `
                -ExternalMessage "Hello,`nI am no longer with [Company Name] and this inbox is no longer monitored.`nThank you." `
                -InternalMessage "Hello,`nI am no longer with [Company Name] and this inbox is no longer monitored.`nThank you."
        }

        # 10. Add OOO message to the shared mailbox
        Set-MailboxAutoReplyConfiguration `
            -Identity $userMailInput `
            -AutoReplyState Enabled `
            -ExternalMessage "Hello,`nI am no longer with [Company Name]. Please reach out to '$($managerMail.DisplayName)' at '$($managerMail.Mail)' for further assistance.`nThank you." `
            -InternalMessage "Hello,`nI am no longer with [Company Name]. Please reach out to '$($managerMail.DisplayName)' at '$($managerMail.Mail)' for further assistance.`nThank you."

        Write-Host "Out of office message has been set for the shared mailbox '$userMailInput'."

        # 11. Pause and move user to Disabled OU
        Read-Host "Pausing to allow for review and completion of any necessary tasks. Press Enter to continue..."

        $disabledOU = "OU=Disabled Accounts,OU=Name,DC=Name,DC=Name" # Replace with the actual distinguished name of your Disabled OU

        Move-ADObject `
            -Identity $userMail.DistinguishedName `
            -TargetPath $disabledOU

        Write-Host "User account '$($userMail.SamAccountName)' has been moved to '$disabledOU'."
    }
else {
    Write-Error "User not found. Canceling operation."
}