############################################################
# Cross Tenant Azure Blob Copy using AzCopy
#
# Execution:
# Azure Automation Hybrid Worker VM
#
# Authentication:
#
# Tenant 2 Managed Identity
#        |
#        v
# Key Vault
#        |
#        v
# Tenant 1 Service Principal
#        |
#        v
# AzCopy (source via SAS, destination via OAuth/MI)
#
############################################################

Import-Module Az.Accounts
Import-Module Az.Storage
Import-Module Az.KeyVault

# ============================
# CONFIGURATION
# ============================
$Tenant1Id = "453f3c3e-2f1b-4536-b198-2106c4bc4112"
$Tenant2Id = "9645c5bf-a6ec-48e3-8748-bf423c1c9e5a"

# Source Tenant 1
$SourceStorageAccount = "crossarchivestorage219"
$SourceContainer      = "archive"
$BlobName             = "file1.csv"

# Destination Tenant 2
$DestinationStorageAccount = "targetrehydstorage219"
$DestinationContainer     = "targetcontainer"

# Service Principal (Tenant 1)
$ClientId = "7e8c405c-c7ce-43f8-b4ae-27e16cd88241"

# Key Vault (lives in Tenant 2, accessed via VM's managed identity)
$KeyVaultName = "kv-adf-rehydration"
$SecretName   = "adf-rehydration-client-secret"

# SAS token validity window for the source blob
$SasExpiryMinutes = 30

# ============================
# STEP 1: Authenticate to Tenant 2 using Managed Identity
# (needed to read the Service Principal secret from Key Vault)
# ============================

Write-Output "Connecting to Tenant 2 using Managed Identity..."

Disconnect-AzAccount -ErrorAction SilentlyContinue | Out-Null

Connect-AzAccount -Identity -Tenant $Tenant2Id | Out-Null

Write-Output "Retrieving Service Principal secret from Key Vault..."

$SecretObj = Get-AzKeyVaultSecret -VaultName $KeyVaultName -Name $SecretName

if (-not $SecretObj) {
    throw "Failed to retrieve secret '$SecretName' from Key Vault '$KeyVaultName'"
}

$ClientSecret = $SecretObj.SecretValue

Write-Output "Secret retrieved successfully."

# ============================
# STEP 2: Authenticate to Tenant 1 using the Service Principal
# (needed to generate a SAS token for the source blob)
# ============================

Write-Output "Connecting to Tenant 1 using Service Principal..."

$Credential = New-Object System.Management.Automation.PSCredential ($ClientId, $ClientSecret)

Disconnect-AzAccount -ErrorAction SilentlyContinue | Out-Null

Connect-AzAccount -ServicePrincipal -Credential $Credential -Tenant $Tenant1Id | Out-Null

Write-Output "Connected to Tenant 1."

# ============================
# STEP 3: Generate a User Delegation SAS token for the source blob
# ============================

Write-Output "Generating SAS token for source blob..."

$SourceContext = New-AzStorageContext -StorageAccountName $SourceStorageAccount -UseConnectedAccount

$SasStart  = (Get-Date).ToUniversalTime()
$SasExpiry = $SasStart.AddMinutes($SasExpiryMinutes)

$SasToken = New-AzStorageBlobSASToken `
    -Container $SourceContainer `
    -Blob $BlobName `
    -Permission "r" `
    -StartTime $SasStart `
    -ExpiryTime $SasExpiry `
    -Context $SourceContext `
    -FullUri:$false

if (-not $SasToken) {
    throw "Failed to generate SAS token for source blob"
}

Write-Output "SAS token generated (expires: $SasExpiry UTC)"

# Build source URL using the SAS token
$SourceUrl = "https://$SourceStorageAccount.blob.core.windows.net/$SourceContainer/$BlobName" + $SasToken

# ============================
# STEP 4: Authenticate AzCopy to Tenant 2 using Managed Identity
# (needed for the OAuth write to the destination)
# ============================

Write-Output "Re-authenticating AzCopy to Tenant 2 using Managed Identity..."

azcopy logout
azcopy login --identity --tenant-id $Tenant2Id

if ($LASTEXITCODE -ne 0) {
    throw "AzCopy authentication to Tenant 2 failed"
}

# Build destination URL (no SAS needed - AAD/OAuth via MI covers this)
$DestinationUrl = "https://$DestinationStorageAccount.blob.core.windows.net/$DestinationContainer/$BlobName"

Write-Output "Starting cross-tenant copy..."
Write-Output "Source (Tenant 1, SAS): https://$SourceStorageAccount.blob.core.windows.net/$SourceContainer/$BlobName"
Write-Output "Destination (Tenant 2, OAuth): $DestinationUrl"

# ============================
# STEP 5: Copy Blob using AzCopy
# Source authenticated via SAS (embedded in URL)
# Destination authenticated via OAuth (Managed Identity)
# ============================

azcopy copy `
    "$SourceUrl" `
    "$DestinationUrl" `
    --overwrite=false `
    --check-length=true `
    --recursive=false `
    --log-level=INFO

if ($LASTEXITCODE -ne 0) {

    Write-Output "Initial copy interrupted or failed."
    Write-Output "Attempting retry..."

    Start-Sleep -Seconds 15

    azcopy copy `
        "$SourceUrl" `
        "$DestinationUrl" `
        --overwrite=false `
        --check-length=true `
        --recursive=false `
        --log-level=INFO

    if ($LASTEXITCODE -ne 0) {
        throw "AzCopy copy failed after retry"
    }
}

Write-Output "Copy completed successfully"

# ============================
# STEP 6: Verify transfer (Tenant 2, via Az.Storage / Managed Identity)
# ============================

Write-Output "Connecting to Tenant 2 for verification (Managed Identity)..."

Disconnect-AzAccount -ErrorAction SilentlyContinue | Out-Null

Connect-AzAccount -Identity -Tenant $Tenant2Id | Out-Null

Write-Output "Verifying target blob..."

$TargetContext = New-AzStorageContext -StorageAccountName $DestinationStorageAccount -UseConnectedAccount

$TargetBlobCheck = Get-AzStorageBlob `
    -Container $DestinationContainer `
    -Blob $BlobName `
    -Context $TargetContext `
    -ErrorAction SilentlyContinue

if (-not $TargetBlobCheck) {
    throw "Verification failed. Target blob not found."
}

Write-Output "Verification successful"

# ============================
# STEP 7: Change Blob Tier to HOT
# ============================

Write-Output "Changing target blob tier to Hot..."

try {
    $TargetBlobCheck.ICloudBlob.SetStandardBlobTier([Microsoft.Azure.Storage.Blob.StandardBlobTier]::Hot)
    Write-Output "Blob successfully moved to Hot tier"
}
catch {
    throw "Failed to change blob tier: $($_.Exception.Message)"
}

Write-Output "Migration completed successfully"