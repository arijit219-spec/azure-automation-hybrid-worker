############################################################
# Cross Tenant Azure Blob Copy using AzCopy - Server-side (BlobBlob)
#
# Execution:
# Azure Automation Hybrid Worker VM
#
# Authentication:
#
# Tenant 2 Managed Identity (Hybrid Worker)
#        |
#        v
# Key Vault (Tenant 2)
#        |
#        v
# Service Principal (home tenant = Tenant 2)
#   - Storage Blob Data Reader       on SOURCE storage account (Tenant 1)
#     via a direct cross-tenant role assignment (New-AzRoleAssignment
#     -ObjectId <this SP's Tenant 2 object id>, run against the Tenant 1
#     storage account)
#   - Storage Blob Data Contributor  on DESTINATION storage account (Tenant 2)
#     native, same-tenant assignment
#        |
#        v
# AzCopy login (Tenant 2 only) -> single OAuth token used for both
# the read (source, cross-tenant RBAC) and the write (destination,
# native RBAC) via server-side copy (--from-to BlobBlob).
#
# No SAS token. No local staging - the destination storage service
# pulls the blob directly from the source storage service.
#
############################################################

# ============================
# CONFIGURATION
# ============================
$Tenant1Id = "453f3c3e-2f1b-4536-b198-2106c4bc4112"
$Tenant2Id = "9645c5bf-a6ec-48e3-8748-bf423c1c9e5a"   # SP home tenant, also where the Hybrid Worker MI + Key Vault live

# Source Tenant 1
$SourceStorageAccount = "crossarchivestorage219"
$SourceContainer      = "archive"
$BlobName             = "file1.csv"

# Destination Tenant 2
$DestinationStorageAccount = "targetrehydstorage219"
$DestinationContainer      = "targetcontainer"

# Service Principal (home tenant = Tenant 2)
$ClientId = "7e8c405c-c7ce-43f8-b4ae-27e16cd88241"

# Key Vault (Tenant 2) holding the SP's client secret
$KeyVaultName = "kv-adf-rehydration"
$SecretName   = "adf-rehydration-client-secret"

# AzCopy location
$AzCopy = "azcopy"

# Retry configuration
$MaxRetries    = 5
$RetryDelaySec = 15

# ============================
# STEP 1: Connect Hybrid Worker via Managed Identity (Tenant 2)
# ============================

Write-Output "Connecting using Hybrid Worker Managed Identity..."

Disconnect-AzAccount -ErrorAction SilentlyContinue | Out-Null
Connect-AzAccount -Identity -Tenant $Tenant2Id | Out-Null

Write-Output "Connected to Tenant 2 via Managed Identity."

# ============================
# STEP 2: Retrieve Service Principal secret from Key Vault
# ============================

Write-Output "Reading Service Principal secret from Key Vault..."

$ClientSecret = Get-AzKeyVaultSecret `
    -VaultName $KeyVaultName `
    -Name $SecretName `
    -AsPlainText

if (-not $ClientSecret) {
    throw "Secret retrieval failed from Key Vault '$KeyVaultName'"
}

Write-Output "Secret retrieved successfully."

# ============================
# STEP 3: Build source and destination blob URLs
# ============================

$SourceUrl      = "https://$SourceStorageAccount.blob.core.windows.net/$SourceContainer/$BlobName"
$DestinationUrl = "https://$DestinationStorageAccount.blob.core.windows.net/$DestinationContainer/$BlobName"

Write-Output "Source:      $SourceUrl"
Write-Output "Destination: $DestinationUrl"

# ============================
# STEP 4: AzCopy login - Tenant 2 ONLY
# The resulting token is valid for the destination write (native RBAC)
# AND the source read (cross-tenant RBAC assignment made in Tenant 1
# against this SP's Tenant 2 object id).
# ============================

Write-Output "Logging AzCopy into Tenant 1 with Service Principal..."

$env:AZCOPY_TENANT_ID = $Tenant1Id

$env:AZCOPY_SPA_CLIENT_SECRET = $ClientSecret

& $AzCopy login `
    --service-principal `
    --application-id $ClientId `
    --tenant-id $Tenant1Id

<#& $AzCopy login `
    --service-principal `
    --application-id $ClientId `
    --tenant-id $Tenant2Id `
    --service-principal-client-secret $ClientSecret
#>

if ($LASTEXITCODE -ne 0) {
    throw "AzCopy login to Tenant 2 failed"
}

Write-Output "AzCopy login successful."

azcopy list "https://crossarchivestorage219.blob.core.windows.net/archive"

azcopy list "https://targetrehydstorage219.blob.core.windows.net/targetcontainer"


# ============================
# STEP 5: Server-side copy (BlobBlob) with retry
# ============================

Write-Output "Starting server-side copy (source -> destination, no local staging)..."

$CopySucceeded = $false

for ($Attempt = 1; $Attempt -le $MaxRetries; $Attempt++) {

    Write-Output "----------------------------------------------------"
    Write-Output "Copy attempt $Attempt of $MaxRetries"
    Write-Output "----------------------------------------------------"

    & $AzCopy copy `
        $SourceUrl `
        $DestinationUrl `
        --recursive=false `
        --overwrite=true `
        --from-to BlobBlob `
        --check-length=true `
        --log-level=INFO

    if ($LASTEXITCODE -eq 0) {
        $CopySucceeded = $true
        Write-Output "Copy succeeded on attempt $Attempt."
        break
    }

    Write-Output "Copy attempt $Attempt failed (exit code $LASTEXITCODE)."

    if ($Attempt -lt $MaxRetries) {
        Write-Output "Waiting $RetryDelaySec seconds before retrying..."
        Start-Sleep -Seconds $RetryDelaySec
    }
}

if (-not $CopySucceeded) {
    & $AzCopy logout | Out-Null
    throw "AzCopy copy failed after $MaxRetries attempts"
}

# ============================
# STEP 6: Cleanup
# ============================

& $AzCopy logout | Out-Null

Write-Output "================================"
Write-Output "Cross Tenant Copy Completed"
Write-Output "Blob: $BlobName"
Write-Output "================================"