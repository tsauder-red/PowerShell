# Get user's name from input
$userInput = Read-Host -Prompt "Please enter user's SamAccountName"
Write-Host "Getting information on '$userInput'!"

# Store user information under '$Users and get information from AD
$Users = Get-ADUser -Filter "SamAccountName -eq '$userInput'" `
	-Properties DisplayName, Enabled, msExchHideFromAddressLists, Surname, GivenName
	
if (-not $Users) {
	Write-Host "No users found matching '$userInput'."
	return
}