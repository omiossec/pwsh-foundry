#Requires -Version 7.0

function ConvertTo-FoundryResponseObject {
    <#
    .SYNOPSIS
        Projects a raw Responses API object into a PwshLocalFoundry.Response object.
    .DESCRIPTION
        Shared by New-FoundryResponse and Get-FoundryResponse. Text is the trimmed output_text,
        Reasoning joins the reasoning summaries, and ToolCalls lists the function_call items. The
        raw service object stays available in the Response property.
    #>
    [CmdletBinding()]
    [OutputType('PwshLocalFoundry.Response')]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [object] $InputObject
    )

    process {
        $output = @($InputObject.output | Where-Object { $null -ne $_ })

        $reasoning = @(
            $output | Where-Object { $_.type -eq 'reasoning' } | ForEach-Object {
                $_.summary | Where-Object { $_.type -eq 'summary_text' } | ForEach-Object { "$($_.text)".Trim() }
            }
        ) -join [Environment]::NewLine

        $toolCalls = @(
            $output | Where-Object { $_.type -in 'function_call', 'custom_tool_call' } | ForEach-Object {
                [PSCustomObject]@{
                    PSTypeName = 'PwshLocalFoundry.ResponseToolCall'
                    Type       = $_.type
                    CallId     = $_.call_id
                    Name       = $_.name
                    Arguments  = if ($_.type -eq 'function_call') { $_.arguments } else { $_.input }
                }
            }
        )

        $createdAt = if ($InputObject.created_at) {
            [DateTimeOffset]::FromUnixTimeSeconds([long]$InputObject.created_at).LocalDateTime
        }

        [PSCustomObject]@{
            PSTypeName         = 'PwshLocalFoundry.Response'
            Id                 = $InputObject.id
            Model              = $InputObject.model
            Status             = $InputObject.status
            Text               = "$($InputObject.output_text)".Trim()
            Reasoning          = $reasoning
            ToolCalls          = $toolCalls
            IncompleteReason   = $InputObject.incomplete_details.reason
            Error              = $InputObject.error
            PreviousResponseId = $InputObject.previous_response_id
            Stored             = [bool]$InputObject.store
            CreatedAt          = $createdAt
            Usage              = $InputObject.usage
            Response           = $InputObject
        }
    }
}
