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
# AzCopy
#
############################################################


# ============================
# CONFIGURATION
# ============================


$Tenant1Id = "453f3c3e-2f1b-4536-b198-2106c4bc4112"


$Tenant2Id = "9645c5bf-a6ec-48e3-8748-bf423c1c9e5a"



# Source Tenant 1

$SourceStorageAccount = "crossarchivestorage219"

$SourceContainer = "archive"

$BlobName = "file1.csv"



# Destination Tenant 2

$DestinationStorageAccount = "targetrehydstorage219"

$DestinationContainer = "targetcontainer"



# Service Principal

$ClientId = "7e8c405c-c7ce-43f8-b4ae-27e16cd88241"



# Key Vault

$KeyVaultName = "kv-adf-rehydration"

$SecretName = "adf-rehydration-client-secret"



# AzCopy location

$AzCopy = "azcopy"



# ============================
# STEP 1
# Connect Hybrid Worker
# ============================


Write-Output "Connecting using Hybrid Worker Managed Identity"


Connect-AzAccount -Identity `
    -Tenant $Tenant2Id


Write-Output "Connected"



# ============================
# STEP 2
# Get Tenant 1 SP Secret
# ============================


Write-Output "Reading Service Principal secret"


$ClientSecret = Get-AzKeyVaultSecret `
    -VaultName $KeyVaultName `
    -Name $SecretName `
    -AsPlainText



if(!$ClientSecret)
{
    throw "Secret retrieval failed"
}


Write-Output "Secret retrieved"



# ============================
# STEP 3
# Build Source and Destination URLs
# ============================


$SourceUrl = `
"https://$SourceStorageAccount.blob.core.windows.net/$SourceContainer/$BlobName"



$DestinationUrl = `
"https://$DestinationStorageAccount.blob.core.windows.net/$DestinationContainer/$BlobName"



Write-Output "Source:"
Write-Output $SourceUrl


Write-Output "Destination:"
Write-Output $DestinationUrl



# ============================
# STEP 4
# Login AzCopy Tenant 1
# ============================


Write-Output "Logging AzCopy into Tenant 1"


$env:AZCOPY_TENANT_ID = $Tenant1Id
$env:AZCOPY_SPA_APPLICATION_ID = $ClientId
$env:AZCOPY_SPA_CLIENT_SECRET = $ClientSecret

& $AzCopy login `
    --service-principal `
    --tenant-id $Tenant1Id `
    --application-id $ClientId




<#& $AzCopy login `
    --service-principal `
    --application-id $ClientId `
    --tenant-id $Tenant1Id `
    --service-principal-client-secret $ClientSecret
#>


if($LASTEXITCODE -ne 0)
{
    throw "AzCopy login Tenant 1 failed"
}



Write-Output "Tenant 1 login successful"



# ============================
# STEP 5
# Create SAS based copy
# ============================

Write-Output "Starting copy"



& $AzCopy copy `
    $SourceUrl `
    $DestinationUrl `
    --recursive=false `
    --overwrite=true `
    --from-to BlobBlob `
    --check-length=true



if($LASTEXITCODE -ne 0)
{
    throw "AzCopy copy failed"
}



Write-Output "Copy completed"



# ============================
# STEP 6
# Cleanup
# ============================


& $AzCopy logout


Write-Output "================================"

Write-Output "Cross Tenant Copy Completed"

Write-Output "Blob:"
Write-Output $BlobName

Write-Output "================================"