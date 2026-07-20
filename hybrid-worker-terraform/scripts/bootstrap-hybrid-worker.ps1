$ErrorActionPreference="Stop"

Write-Output "Installing PowerShell 7"

$release = Invoke-RestMethod `
    -Uri "https://api.github.com/repos/PowerShell/PowerShell/releases/latest"

$url = $release.assets |
    Where-Object { $_.name -match "win-x64\.msi$" } |
    Select-Object -ExpandProperty browser_download_url

$installer = "$env:TEMP\PowerShell.msi"

Invoke-WebRequest -Uri $url -OutFile $installer

Start-Process msiexec.exe -ArgumentList "/i `"$installer`" /quiet /norestart" -Wait

###############################################################
Write-Output "Installing Azure PowerShell modules"
###############################################################

Write-Output "Test Output"

# Install NuGet provider non-interactively
Install-PackageProvider `
    -Name NuGet `
    -MinimumVersion 2.8.5.201 `
    -Force

# Trust PSGallery
Set-PSRepository `
    -Name PSGallery `
    -InstallationPolicy Trusted


Install-Module Az.Accounts `
-Force `
-AllowClobber


Install-Module Az.KeyVault `
-Force `
-AllowClobber


Install-Module Az.Storage `
-Force `
-AllowClobber



Write-Output "Installing AzCopy"


New-Item `
"C:\AzCopy" `
-ItemType Directory `
-Force



Invoke-WebRequest `
"https://aka.ms/downloadazcopy-v10-windows" `
-OutFile "C:\AzCopy.zip"



Expand-Archive `
"C:\AzCopy.zip" `
"C:\AzCopy" `
-Force



$azcopy =
Get-ChildItem `
"C:\AzCopy" `
-Recurse `
-Filter azcopy.exe |
Select -First 1



[Environment]::SetEnvironmentVariable(
"Path",
$env:Path+";"+$azcopy.DirectoryName,
"Machine"
)



Write-Output "AzCopy installed"

& $azcopy.FullName --version


Write-Output "Hybrid Worker preparation completed"