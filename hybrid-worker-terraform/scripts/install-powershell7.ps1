$release = Invoke-RestMethod `
    -Uri "https://api.github.com/repos/PowerShell/PowerShell/releases/latest"

$url = $release.assets |
    Where-Object { $_.name -match "win-x64\.msi$" } |
    Select-Object -ExpandProperty browser_download_url

$installer = "$env:TEMP\PowerShell.msi"

Invoke-WebRequest -Uri $url -OutFile $installer

Start-Process msiexec.exe -ArgumentList "/i `"$installer`" /quiet /norestart" -Wait