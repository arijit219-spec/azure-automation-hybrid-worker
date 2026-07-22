############################################################
# Cross Tenant Blob Copy
#
# Source:
# Tenant 1 Storage
# Dynamic User Delegation SAS
#
# Destination:
# Tenant 2 Storage
# OAuth Service Principal
#
# Execution:
# Azure Automation Hybrid Worker
#
### THIS script is working and it has been tested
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



# App Registration (Tenant 2)
$ClientId = "7e8c405c-c7ce-43f8-b4ae-27e16cd88241"
# Key Vault in Tenant 2
$KeyVaultName = "kv-adf-rehydration"
$SecretName = "adf-rehydration-client-secret"

$AzCopy = "azcopy"
# ============================
# STEP 1
# Connect Hybrid Worker
# ============================


Write-Output "Connecting Hybrid Worker using Managed Identity"


Connect-AzAccount `
    -Identity `
    -Tenant $Tenant2Id



Write-Output "Connected to Tenant 2"



# ============================
# STEP 2
# Get Service Principal Secret
# ============================


Write-Output "Reading Service Principal secret"


$ClientSecret = Get-AzKeyVaultSecret `
    -VaultName $KeyVaultName `
    -Name $SecretName `
    -AsPlainText



if(!$ClientSecret)
{
    throw "Client secret not found"
}


Write-Output "Secret retrieved"



# ============================
# STEP 3
# Create Tenant1 Credential
# ============================


Write-Output "Creating Tenant 1 credential"


$SecurePassword = ConvertTo-SecureString `
    $ClientSecret `
    -AsPlainText `
    -Force


$Credential = New-Object `
    System.Management.Automation.PSCredential(
        $ClientId,
        $SecurePassword
    )



# ============================
# STEP 4
# Login to Tenant 1
# ============================


Write-Output "Connecting to Tenant 1"


Connect-AzAccount `
    -ServicePrincipal `
    -Tenant $Tenant1Id `
    -Credential $Credential



Write-Output "Connected to Tenant 1"



# ============================
# STEP 5
# Generate User Delegation SAS
# ============================


Write-Output "Generating source SAS"


$Context = New-AzStorageContext `
    -StorageAccountName $SourceStorageAccount `
    -UseConnectedAccount



$StartTime = (Get-Date).AddMinutes(-10)

$ExpiryTime = (Get-Date).AddHours(12)



$SourceSasUrl = New-AzStorageBlobSASToken `
    -Context $Context `
    -Container $SourceContainer `
    -Blob $BlobName `
    -Permission r `
    -StartTime $StartTime `
    -ExpiryTime $ExpiryTime `
    -FullUri



Write-Output "Source SAS generated"



# ============================
# STEP 6
# Login AzCopy Tenant 2
# ============================


Write-Output "Logging AzCopy into Tenant 2"



$env:AZCOPY_TENANT_ID = $Tenant2Id

$env:AZCOPY_SPA_APPLICATION_ID = $ClientId

$env:AZCOPY_SPA_CLIENT_SECRET = $ClientSecret



& $AzCopy login `
    --service-principal `
    --tenant-id $Tenant2Id `
    --application-id $ClientId



if($LASTEXITCODE -ne 0)
{
    throw "AzCopy login failed"
}



Write-Output "AzCopy login successful"



# ============================
# STEP 7
# Copy Blob
# ============================


$DestinationUrl = `
"https://$DestinationStorageAccount.blob.core.windows.net/$DestinationContainer/$BlobName"



Write-Output "Starting server-side copy"


Write-Output "Source:"
Write-Output $SourceSasUrl


Write-Output "Destination:"
Write-Output $DestinationUrl



& $AzCopy copy `
    $SourceSasUrl `
    $DestinationUrl `
    --from-to BlobBlob `
    --overwrite=true `
    --check-length=true



if($LASTEXITCODE -ne 0)
{
    throw "AzCopy copy failed"
}



Write-Output "Copy completed successfully"



# ============================
# STEP 8
# Logout
# ============================


& $AzCopy logout


Write-Output "================================="
Write-Output "Cross Tenant Copy Completed"
Write-Output "Blob:"
Write-Output $BlobName
Write-Output "================================="