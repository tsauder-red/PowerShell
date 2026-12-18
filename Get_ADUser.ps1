# Get user's name from input
$userInput = Read-Host -Prompt "Please enter user's name"
Write-Host "Getting information on '$userInput'!"

# Store user information under '$Users and get information from AD
$Users = Get-ADUser -Filter "Name -like '*$userInput*' -or DisplayName -like '*$userInput*'" `
	-Properties DisplayName, Enabled, msExchHideFromAddressLists, Surname, GivenName
	
if (-not $Users) {
	Write-Host "No users found matching '$userInput'."
	return
}

# Display results
$Users |
	Sort-Object Surname, GivenName |
	Select-Object DisplayName,
		SamAccountName,
		@{Name='Account Enabled'; Expression={$_.Enabled}},
		@{Name='Hidden from GAL'; Expression={$_.msExchHideFromAddressLists}} |
		
Format-Table -AutoSize
