#Requires -Version 7.0

function Get-FoundryResponse {
    <#
    .SYNOPSIS
        Gets responses stored by the Foundry Local Responses API.
    .DESCRIPTION
        Without -Id, lists the stored responses (GET /v1/responses), newest first by default.
        With -Id, gets the given responses (GET /v1/responses/{id}). Only responses created with
        New-FoundryResponse -Store are kept by the service.
    .PARAMETER Id
        Id of the response to get. Binds from the Id property of piped objects.
    .PARAMETER Limit
        Number of responses per page, 1 to 100. Defaults to 20.
    .PARAMETER Order
        'desc' (newest first, default) or 'asc'.
    .PARAMETER After
        Id of the response after which the listing starts (pagination cursor).
    .PARAMETER All
        Follow the pagination until every stored response is returned.
    .PARAMETER Catalog
        'Public' (default) or 'Local' for the Local Catalog (BYOM) response store.
    .PARAMETER Raw
        Return the raw service objects instead of PwshLocalFoundry.Response objects.
    .EXAMPLE
        Get-FoundryResponse -Limit 5
    .EXAMPLE
        Get-FoundryResponse -Id 'resp_846fcd65e775461c65abead7c493818a'
    .EXAMPLE
        Get-FoundryResponse -All | Where-Object Status -eq 'incomplete' | Remove-FoundryResponse
    .NOTES
        Requires Foundry Local 0.14.0 or later.
    #>
    [CmdletBinding(DefaultParameterSetName = 'List')]
    [OutputType('PwshLocalFoundry.Response')]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipelineByPropertyName, ParameterSetName = 'Id')]
        [ValidateNotNullOrEmpty()]
        [string[]] $Id,

        [Parameter(ParameterSetName = 'List')]
        [ValidateRange(1, 100)]
        [int] $Limit = 20,

        [Parameter(ParameterSetName = 'List')]
        [ValidateSet('asc', 'desc')]
        [string] $Order = 'desc',

        [Parameter(ParameterSetName = 'List')]
        [ValidateNotNullOrEmpty()]
        [string] $After,

        [Parameter(ParameterSetName = 'List')]
        [switch] $All,

        [Parameter()]
        [ValidateSet('Public', 'Local')]
        [string] $Catalog = 'Public',

        [Parameter()]
        [switch] $Raw
    )

    process {
        if ($PSCmdlet.ParameterSetName -eq 'Id') {
            foreach ($responseId in $Id) {
                try {
                    $response = Invoke-FoundryApiRequest -Action 'response-get' -Method GET `
                        -PathParameters @{ id = $responseId } -Catalog $Catalog -ErrorAction Stop
                }
                catch {
                    $PSCmdlet.WriteError($_)
                    continue
                }
                if ($Raw) { $response } else { ConvertTo-FoundryResponseObject -InputObject $response }
            }
            return
        }

        $cursor = $After
        do {
            $query = @{ limit = $Limit; order = $Order }
            if ($cursor) {
                $query['after'] = $cursor
            }
            try {
                $page = Invoke-FoundryApiRequest -Action 'response-list' -Method GET -Query $query `
                    -Catalog $Catalog -ErrorAction Stop
            }
            catch {
                $PSCmdlet.ThrowTerminatingError($_)
            }

            foreach ($response in @($page.data | Where-Object { $null -ne $_ })) {
                if ($Raw) { $response } else { ConvertTo-FoundryResponseObject -InputObject $response }
            }

            $cursor = $page.last_id
        } while ($All -and $page.has_more -and $cursor)
    }
}
