############################################################
# Cross Tenant Azure Blob Archive Rehydration
#
# Execution:
# Azure Automation Runbook (Tenant 2)
#
# Authentication:
# Automation Managed Identity
#      |
#      -> Azure Key Vault
#      |
#      -> Tenant 2 Service Principal
#      |
#      -> Tenant 1 Storage
#
############################################################


# ============================================================
# CONFIGURATION
# ============================================================

Import-Module Az.Storage -RequiredVersion 6.1.0 -ErrorAction Stop
Import-Module Az.Accounts -RequiredVersion 2.15.0 -ErrorAction Stop
#Get-Command Set-AzStorageBlobTier -ErrorAction Stop | Select Name, Version, Source

Get-Module -ListAvailable Az.Storage, Az.Accounts | Select Name, Version, ModuleBase
try {
    Import-Module Az.Storage -RequiredVersion 6.1.0 -ErrorAction Stop
    Write-Output "Az.Storage loaded OK"
} catch {
    Write-Output "Az.Storage failed to load: $($_.Exception.Message)"    
}



# Tenant 1 where Storage Account exists

$Tenant1Id = "453f3c3e-2f1b-4536-b198-2106c4bc4112"


# Tenant 2 where Automation Account exists

$Tenant2Id = "9645c5bf-a6ec-48e3-8748-bf423c1c9e5a"


# Tenant 1 Storage Account

$StorageAccountName = "crossarchivestorage219"

$ContainerName = "archive"

$BlobName = "file1.csv"


# Tenant 2 Service Principal Application ID

$ClientId = "7e8c405c-c7ce-43f8-b4ae-27e16cd88241"


# Azure Key Vault in Tenant 2

$KeyVaultName = "kv-adf-rehydration"

$SecretName = "adf-rehydration-client-secret"



# ============================================================
# STEP 1
# Authenticate Azure Automation Managed Identity
# ============================================================


Write-Output "Connecting using Automation Managed Identity"


Connect-AzAccount -Identity


Write-Output "Managed Identity authentication successful"



# ============================================================
# STEP 2
# Retrieve Service Principal Secret from Key Vault
# ============================================================


Write-Output "Retrieving Service Principal Secret from Key Vault"


$ClientSecret = Get-AzKeyVaultSecret `
    -VaultName $KeyVaultName `
    -Name $SecretName `
    -AsPlainText



if(!$ClientSecret)
{
    throw "Unable to retrieve Service Principal secret"
}


Write-Output "Secret retrieved successfully"



# ============================================================
# FUNCTION
# Connect using Service Principal
# ============================================================


function Connect-ToTenant
{

    param
    (
        [string]$TenantId
    )


    Write-Output "Connecting to Tenant: $TenantId"



    $SecureSecret = ConvertTo-SecureString `
        $ClientSecret `
        -AsPlainText `
        -Force



    $Credential = New-Object `
        System.Management.Automation.PSCredential(
            $ClientId,
            $SecureSecret
        )



    Connect-AzAccount `
        -ServicePrincipal `
        -Tenant $TenantId `
        -Credential $Credential



    Write-Output "Connected to Tenant $TenantId"

}



# ============================================================
# STEP 3
# Connect to Tenant 1
# ============================================================


Connect-ToTenant $Tenant1Id


Write-Output "Current Azure Context"

Get-AzContext | Format-List `
    Account, `
    Tenant, `
    Subscription



# ============================================================
# STEP 4
# Create Storage Context
# ============================================================


Write-Output "Creating Storage Context"



$StorageContext = New-AzStorageContext `
    -StorageAccountName $StorageAccountName `
    -UseConnectedAccount



Write-Output "Storage Context created"



# ============================================================
# STEP 5
# Check Blob Status
# ============================================================

Write-Output "Checking Blob..."

$Blob = Get-AzStorageBlob `
    -Container $ContainerName `
    -Blob $BlobName `
    -Context $StorageContext `
    -ErrorAction Stop

if ($null -eq $Blob)
{
    throw "Blob '$BlobName' not found in container '$ContainerName'"
}

Write-Output "Blob found successfully"

Write-Output "Blob Name      : $($Blob.Name)"
Write-Output "Blob Type      : $($Blob.BlobType)"
Write-Output "Content Type   : $($Blob.ContentType)"
Write-Output "Current Tier   : $($Blob.AccessTier)"
Write-Output "Blob Length    : $($Blob.Length)"

$CurrentTier = $Blob.AccessTier
# Confirm the ICloudBlob property actually exists on this blob object
$blob | Get-Member -Name ICloudBlob

# Confirm the enum type resolves
[Microsoft.Azure.Storage.Blob.RehydratePriority]::High


# ============================================================
# STEP 6
# Start Rehydration
# ============================================================

if ($CurrentTier -eq "Archive")
{
    Write-Output "Starting Archive -> Hot rehydration..."

    $blob.ICloudBlob.SetStandardBlobTier(
        [Microsoft.Azure.Storage.Blob.StandardBlobTier]::Hot,
        [Microsoft.Azure.Storage.Blob.RehydratePriority]::High
    )

    Write-Output "Rehydration request submitted successfully."
}
else
{
    Write-Output "Blob is already in '$CurrentTier' tier."
}





# ============================================================
# COMPLETION
# ============================================================


Write-Output "===================================="

Write-Output "Archive Rehydration Completed"

Write-Output "Blob:"
Write-Output $BlobName

Write-Output "Storage:"
Write-Output $StorageAccountName

Write-Output "===================================="