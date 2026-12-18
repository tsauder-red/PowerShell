# Import CSV from Desktop
$UserList = Import-Csv "$HOME\Desktop\Users.csv"

# Create results collection
$Results = foreach ($User in $UserList) {

    Get-ADUser -Filter "Name -like '*$($User.Name)*' -or DisplayName -like '*$($User.Name)*'" `
        -Properties DisplayName, Enabled, msExchHideFromAddressLists, Surname, GivenName, LastLogonDate |

        Select-Object DisplayName,
                      SamAccountName,
                      @{Name='Account Enabled'; Expression={$_.Enabled}},
                      @{Name='Hidden from GAL'; Expression={$_.msExchHideFromAddressLists}},
                      @{
                          Name='Last Logon'
                          Expression={
                              if ($_.LastLogonDate) {
                                  $_.LastLogonDate.ToString('MM/dd/yyyy')
                              }
                          }
                      }
    }

if (-not $Results) {
    Write-Host "No matching users found."
    return
}

# Display results
$Results |
    Sort-Object DisplayName |
    Format-Table -AutoSize

# Export results
$Results |
    Export-Csv "$HOME\Desktop\ADUserReport.csv" -NoTypeInformation

Write-Host "Report exported to $HOME\Desktop\ADUserReport.csv"