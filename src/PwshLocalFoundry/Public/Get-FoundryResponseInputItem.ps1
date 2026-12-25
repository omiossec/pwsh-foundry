#Requires -Version 7.0

function Get-FoundryResponseInputItem {
    <#
    .SYNOPSIS
        Gets the input items that were sent to create a stored Foundry response.
    .DESCRIPTION
        Calls GET /v1/responses/{id}/input_items and returns each input item (messages,
        function_call_output items, ...) with a ResponseId property added. Only the input of that
        request is returned, not the input of the earlier responses in the chain.
    .PARAMETER Id
        Id of the stored response. Binds from the Id property of piped objects.
    .PARAMETER Catalog
        'Public' (default) or 'Local' for the Local Catalog (BYOM) response store.
    .EXAMPLE
        Get-FoundryResponseInputItem -Id 'resp_737c6fb390dc10d81a3c18ff5ab21da5'
    .EXAMPLE
        Get-FoundryResponse -Limit 1 | Get-FoundryResponseInputItem
    .NOTES
        Requires Foundry Local 0.14.0 or later.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipelineByPropertyName)]
        [ValidateNotNullOrEmpty()]
        [string[]] $Id,

        [Parameter()]
        [ValidateSet('Public', 'Local')]
        [string] $Catalog = 'Public'
    )

    process {
        foreach ($responseId in $Id) {
            try {
                $page = Invoke-FoundryApiRequest -Action 'response-input-items' -Method GET `
                    -PathParameters @{ id = $responseId } -Catalog $Catalog -ErrorAction Stop
            }
            catch {
                $PSCmdlet.WriteError($_)
                continue
            }

            foreach ($item in @($page.data | Where-Object { $null -ne $_ })) {
                $item | Add-Member -NotePropertyName 'ResponseId' -NotePropertyValue $responseId -Force -PassThru
            }
        }
    }
}
