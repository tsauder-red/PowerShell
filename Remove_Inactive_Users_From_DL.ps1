# This script will reference a CSV file that contains a list of email addresses and will remove them from a distribution list specified by the user. 
# The script will also check if the user is disabled in Active Directory and will only remove them if they are disabled. Export results to a CSV for verification.
if (-not (Get-PSSession | Where-Object { $_.ConfigurationName -eq 'Microsoft.Exchange' -and $_.State -eq 'Opened' })) {
    Connect-ExchangeOnline
}
# Load Active Directory module
Import-Module ActiveDirectory
# Prompt for Distribution Group
$GroupEmail = Read-Host "Please enter Group or Distribution List email address"
Write-Host "Getting information on '$GroupEmail'..." -ForegroundColor Green
# Import CSV from Desktop
$UserList = Import-Csv "$HOME\Desktop\Users.csv"
# Initialize results array
$Results = @()
foreach ($User in $UserList) {
    $Email = $User.EmailAddress
    Write-Host "Processing user '$Email'..." -ForegroundColor Cyan
    # Find AD account using email address
    $ADUser = Get-ADUser `
        -Filter "mail -eq `"$Email`"" `
        -Properties DisplayName,
                    Enabled,
                    msExchHideFromAddressLists,
                    LastLogonDate,
                    Mail

    if ($ADUser -and -not $ADUser.Enabled) {
        # Remove user from distribution group
        Remove-DistributionGroupMember -Identity $GroupEmail -Member $ADUser.Mail -Confirm:$false
        Write-Host "Removed disabled user '$($ADUser.DisplayName)' from group '$GroupEmail'." -ForegroundColor Green
        $Results += [PSCustomObject]@{
            EmailAddress = $Email
            DisplayName  = $ADUser.DisplayName
            Status       = "Removed (Disabled)"
            Time         = (Get-Date)
        }
    } elseif ($ADUser) {
        Write-Host "User '$($ADUser.DisplayName)' is enabled. Skipping removal." -ForegroundColor Yellow
        $Results += [PSCustomObject]@{
            EmailAddress = $Email
            DisplayName  = $ADUser.DisplayName
            Status       = "Enabled - Not Removed"
            Time         = (Get-Date)
        }
    } else {
        Write-Host "No AD user found for email '$Email'. Skipping." -ForegroundColor Red
        $Results += [PSCustomObject]@{
            EmailAddress = $Email
            DisplayName  = ""
            Status       = "Not Found"
            Time         = (Get-Date)
        }
    }
}
# Export results to a CSV file on the desktop that includes the Date and Time of the report generation
$TimeStamp = Get-Date -Format 'yyyy-MM-dd_HH-mm-ss'
$CsvPath = "$HOME\Desktop\Group_Removal_Report_$TimeStamp.csv"
$Results |
    Export-Csv $CsvPath -NoTypeInformation

Write-Host "Report exported to $CsvPath" -ForegroundColor Green
