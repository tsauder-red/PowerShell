# Connect to Exchange Online
Connect-ExchangeOnline

# Load Active Directory module
Import-Module ActiveDirectory

# Prompt for Distribution Group
$GroupEmail = Read-Host "Please enter Group or Distribution List email address"

Write-Host "Getting information on '$GroupEmail'..." -ForegroundColor Green

# Get group members
$Members = Get-DistributionGroupMember -Identity $GroupEmail

# Build results
$Results = foreach ($Member in $Members) {

    # Find AD account using email address
    $ADUser = Get-ADUser `
        -Filter "mail -eq `"$($Member.PrimarySmtpAddress)`"" `
        -Properties DisplayName,
                    Enabled,
                    msExchHideFromAddressLists,
                    LastLogonDate,
                    Mail

    if ($ADUser -and -not $ADUser.Enabled) {

        [PSCustomObject]@{
            DisplayName        = $ADUser.DisplayName
            SamAccountName     = $ADUser.SamAccountName
            EmailAddress       = $ADUser.Mail
	        RecipientType      = $Member.RecipientTypeDetails 
            'Account Disabled' = $true
            'Hidden from GAL'  = $ADUser.msExchHideFromAddressLists
            'Last Logon'       = if ($ADUser.LastLogonDate) {
                                     $ADUser.LastLogonDate.ToString('MM/dd/yyyy')
                                 }
                                 else {
                                     'Never'
                                 }
        }
    }
}

# Handle empty results
if (-not $Results) {
    Write-Host "No disabled users found in the specified group." -ForegroundColor Yellow
    return
}

# Display results
$Results |
    Sort-Object DisplayName |
    Format-Table -AutoSize

# Export results to a CSV file on the desktop that includes the Date and Time of the report generation
$TimeStamp = Get-Date -Format 'yyyy-MM-dd_HH-mm-ss'
$CsvPath = "$HOME\Desktop\ADUserReport_$TimeStamp.csv"

$Results |
    Export-Csv $CsvPath -NoTypeInformation

Write-Host "Report exported to $CsvPath" -ForegroundColor Green