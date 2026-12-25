#Requires -Version 7.0

function Remove-FoundryResponse {
    <#
    .SYNOPSIS
        Deletes stored responses from the Foundry Local Responses API.
    .DESCRIPTION
        Calls DELETE /v1/responses/{id}. The service also deletes every response chained after it
        (responses created with this one as previous_response_id, and their own descendants).
    .PARAMETER Id
        Id of the response to delete. Binds from the Id property of piped objects.
    .PARAMETER Catalog
        'Public' (default) or 'Local' for the Local Catalog (BYOM) response store.
    .PARAMETER PassThru
        Return the deletion result ({id, object, deleted}) for each response.
    .EXAMPLE
        Remove-FoundryResponse -Id 'resp_846fcd65e775461c65abead7c493818a'
    .EXAMPLE
        Get-FoundryResponse -All | Remove-FoundryResponse -Confirm:$false
    .NOTES
        Requires Foundry Local 0.14.0 or later.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipelineByPropertyName)]
        [ValidateNotNullOrEmpty()]
        [string[]] $Id,

        [Parameter()]
        [ValidateSet('Public', 'Local')]
        [string] $Catalog = 'Public',

        [Parameter()]
        [switch] $PassThru
    )

    process {
        foreach ($responseId in $Id) {
            if (-not $PSCmdlet.ShouldProcess($responseId, 'Delete the stored response and the responses chained after it')) {
                continue
            }

            try {
                $result = Invoke-FoundryApiRequest -Action 'response-delete' -Method DELETE `
                    -PathParameters @{ id = $responseId } -Catalog $Catalog -ErrorAction Stop
            }
            catch {
                $PSCmdlet.WriteError($_)
                continue
            }

            if ($PassThru) {
                $result
            }
        }
    }
}
