# ==============================
# Azure Automation Hybrid Worker
# AzCopy Blob Migration Script
# ==============================
Import-Module Az.Storage

# Source details
$SourceStorageAccount = "rehydarchivestorage219"
$SourceContainer = "archive"
$SourceBlob = "file1.csv"

# Target details
$TargetStorageAccount = "targetrehydstorage219"
$TargetContainer = "targetcontainer"

# AzCopy executable
#$AzCopy = "azcopy"

azcopy logout
azcopy login --identity

# Login using Hybrid Worker Managed Identity
Write-Output "Authenticating AzCopy..."

azcopy login --identity

if ($LASTEXITCODE -ne 0) {
    throw "AzCopy authentication failed"
}


<#try {
    $tokenResponse = Invoke-RestMethod -Uri 'http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=https://storage.azure.com/' -Headers @{Metadata="true"}
    $payload = $tokenResponse.access_token.Split('.')[1]
    $payload += '=' * ((4 - ($payload.Length % 4)) % 4)
    $decoded = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($payload)) | ConvertFrom-Json
    Write-Output "Token oid: $($decoded.oid)"
    Write-Output "Token appid: $($decoded.appid)"
    Write-Output "Token xms_mirid: $($decoded.xms_mirid)"
} catch {
    Write-Output "IMDS call failed: $($_.Exception.Message)"
}#>


# Build URLs
$SourceUrl = "https://$SourceStorageAccount.blob.core.windows.net/$SourceContainer/$SourceBlob"

$TargetUrl = "https://$TargetStorageAccount.blob.core.windows.net/$TargetContainer/$SourceBlob"


Write-Output "Starting copy..."
Write-Output "Source: $SourceUrl"
Write-Output "Target: $TargetUrl"


# =====================================
# Copy Blob using AzCopy
# --overwrite=false prevents accidental overwrite
# --check-length validates size
# --log-level INFO keeps logs
# =====================================

azcopy copy `
    $SourceUrl `
    $TargetUrl `
    --overwrite=false `
    --check-length=true `
    --recursive=false `
    --log-level=INFO


if ($LASTEXITCODE -ne 0) {

    Write-Output "Initial copy interrupted or failed."

    Write-Output "Attempting resume..."

    azcopy jobs list

    # Resume last failed job
    $JobId = azcopy jobs list --output-type json |
        ConvertFrom-Json |
        Select-Object -ExpandProperty Jobs |
        Select-Object -First 1 |
        Select-Object -ExpandProperty JobId


    if ($JobId) {

        azcopy jobs resume $JobId

        if ($LASTEXITCODE -ne 0) {
            throw "AzCopy resume failed"
        }

    }
    else {
        throw "No resumable AzCopy job found"
    }
}


Write-Output "Copy completed successfully"


# =====================================
# Verify transfer
# =====================================

# =====================================
# Connect using Managed Identity (for Az.Storage context)
# =====================================

Write-Output "Connecting to Azure using Managed Identity..."

Connect-AzAccount -Identity | Out-Null

# =====================================
# Verify Target Blob
# =====================================

Write-Output "Verifying target blob..."

$TargetContext = New-AzStorageContext -StorageAccountName $TargetStorageAccount -UseConnectedAccount

$TargetBlobCheck = Get-AzStorageBlob `
    -Container $TargetContainer `
    -Blob $SourceBlob `
    -Context $TargetContext `
    -ErrorAction SilentlyContinue
    

if (-not $TargetBlobCheck) {
    throw "Verification failed. Target blob not found."
}

Write-Output "Verification successful"

# =====================================
# Change Blob Tier to HOT
# =====================================

Write-Output "Changing target blob tier to Hot..."

try {
    $TargetBlobCheck.ICloudBlob.SetStandardBlobTier([Microsoft.Azure.Storage.Blob.StandardBlobTier]::Hot)
    Write-Output "Blob successfully moved to Hot tier"
}
catch {
    throw "Failed to change blob tier: $($_.Exception.Message)"
}


Write-Output "Blob successfully moved to Hot tier"


Write-Output "Migration completed successfully"