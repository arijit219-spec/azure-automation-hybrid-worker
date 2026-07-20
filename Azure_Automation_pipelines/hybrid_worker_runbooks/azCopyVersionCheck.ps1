$AzCopy="C:\AzCopy\azcopy_windows_amd64_10.32.4\azcopy.exe"

Write-Output "Hostname:"
hostname

Write-Output "Identity:"
whoami

Write-Output "AzCopy Version:"
& $AzCopy --version

Write-Output "AzCopy Login:"
& $AzCopy login --identity

Write-Output "List Source:"
& $AzCopy list `
"https://rehydarchivestorage219.blob.core.windows.net/archive"