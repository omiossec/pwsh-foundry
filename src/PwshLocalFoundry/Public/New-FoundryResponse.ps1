#Requires -Version 7.0

function New-FoundryResponse {
    <#
    .SYNOPSIS
        Creates a model response with the Foundry Local Responses API (/v1/responses).
    .DESCRIPTION
        POSTs a request to the OpenAI-compatible Responses API of Foundry Local 0.14.0+ and returns
        a PwshLocalFoundry.Response object (Id, Status, Text, Reasoning, ToolCalls, Usage, ...).

        Conversations can be chained without resending the history: create the first response with
        -Store, then pass its Id to -PreviousResponseId (or pipe the response object into the next
        call). Only stored responses can be continued, read back with Get-FoundryResponse or removed
        with Remove-FoundryResponse; the service does not store responses by default.

        When -Tools is given and the model calls them, each tool handler runs and its result is sent
        back until the model answers or MaxToolRounds is reached. Stored responses are continued with
        previous_response_id; otherwise the accumulated input is resent. When the model repeats a
        call it already made, the cached result is sent back with tool_choice 'none' so it answers.
    .PARAMETER Model
        Alias, id or versioned id of a chat model. The model is loaded automatically if needed.
    .PARAMETER Prompt
        The user prompt.
    .PARAMETER InputItem
        Raw Responses API input items (hashtables), for example messages with image content or
        function_call_output items. Use instead of -Prompt for full control.
    .PARAMETER Instructions
        System instructions for this response.
    .PARAMETER PreviousResponseId
        Id of a stored response to continue.
    .PARAMETER PreviousResponse
        A stored response to continue (a PwshLocalFoundry.Response object, a raw response, or an id
        string). Usually piped in. Ignored when -PreviousResponseId is given.
    .PARAMETER Store
        Store the response in the Foundry service so it can be continued, listed or retrieved.
    .PARAMETER Tools
        FoundryTool objects (New-FoundryTool) the model may call.
    .PARAMETER ToolChoice
        'auto', 'none', 'required', or the name of one of -Tools to force that call. Small local
        models usually need a forced tool name. Applies to the first request only.
    .PARAMETER MaxToolRounds
        Maximum number of tool-execution rounds. Defaults to 5. The request after the last round
        uses tool_choice 'none' so the model must answer.
    .PARAMETER JsonSchema
        JSON schema the output must follow (structured output). Text then contains the JSON.
    .PARAMETER Grammar
        Lark grammar the output must follow. Cannot be combined with -JsonSchema.
    .PARAMETER MaxOutputTokens
        Maximum number of generated tokens, reasoning included. Reasoning models (qwen3, phi-4-reasoning)
        can use most of it for reasoning; the response is then 'incomplete' with a warning.
    .PARAMETER ReasoningEffort
        Reasoning effort hint for reasoning models.
    .PARAMETER Metadata
        Key/value strings stored with the response.
    .PARAMETER Catalog
        'Public' (default) or 'Local' for models registered in the Local Catalog (BYOM). Local
        catalog models are not resolved nor loaded automatically.
    .PARAMETER Raw
        Return the raw service response instead of the PwshLocalFoundry.Response object.
    .EXAMPLE
        New-FoundryResponse -Model 'qwen3-0.6b' -Prompt 'Explain PowerShell pipelines in one sentence.'
    .EXAMPLE
        $first = New-FoundryResponse -Model 'phi-4-mini' -Prompt 'My name is Ada.' -Store
        $first | New-FoundryResponse -Model 'phi-4-mini' -Prompt 'What is my name?' -Store
    .EXAMPLE
        $schema = @{ type = 'object'; properties = @{ fruit = @{ type = 'string' } }; required = @('fruit') }
        (New-FoundryResponse -Model 'qwen3-0.6b' -Prompt 'Name a fruit.' -JsonSchema $schema).Text | ConvertFrom-Json
    .EXAMPLE
        $tool = New-FoundryTool -Name 'get_time' -Description 'Returns the current time' -Handler { Get-Date -Format o }
        New-FoundryResponse -Model 'qwen3-0.6b' -Prompt 'What time is it?' -Tools $tool -ToolChoice 'get_time'
    .NOTES
        Requires Foundry Local 0.14.0 or later. Only the neutral presence and frequency penalties are
        supported by the service, so they are not exposed.
    #>
    [CmdletBinding(DefaultParameterSetName = 'Prompt', SupportsShouldProcess)]
    [OutputType('PwshLocalFoundry.Response')]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $Model,

        [Parameter(Mandatory, Position = 0, ParameterSetName = 'Prompt')]
        [ValidateNotNullOrEmpty()]
        [string] $Prompt,

        [Parameter(Mandatory, ParameterSetName = 'InputItem')]
        [ValidateNotNullOrEmpty()]
        [object[]] $InputItem,

        [Parameter()]
        [string] $Instructions,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string] $PreviousResponseId,

        [Parameter(ValueFromPipeline)]
        [object] $PreviousResponse,

        [Parameter()]
        [switch] $Store,

        [Parameter()]
        [FoundryTool[]] $Tools,

        [Parameter()]
        [string] $ToolChoice,

        [Parameter()]
        [ValidateRange(1, 10)]
        [int] $MaxToolRounds = 5,

        [Parameter()]
        [hashtable] $JsonSchema,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string] $Grammar,

        [Parameter()]
        [ValidateRange(1, 131072)]
        [int] $MaxOutputTokens,

        [Parameter()]
        [ValidateRange(0.0, 2.0)]
        [double] $Temperature,

        [Parameter()]
        [ValidateRange(0.0, 1.0)]
        [double] $TopP,

        [Parameter()]
        [int] $Seed,

        [Parameter()]
        [ValidateSet('low', 'medium', 'high')]
        [string] $ReasoningEffort,

        [Parameter()]
        [hashtable] $Metadata,

        [Parameter()]
        [ValidateSet('Public', 'Local')]
        [string] $Catalog = 'Public',

        [Parameter()]
        [switch] $Raw
    )

    begin {
        if ($PSBoundParameters.ContainsKey('JsonSchema') -and $PSBoundParameters.ContainsKey('Grammar')) {
            $PSCmdlet.ThrowTerminatingError(
                [System.Management.Automation.ErrorRecord]::new(
                    [System.ArgumentException]::new('-JsonSchema and -Grammar cannot be used together.'),
                    'FoundryInvalidOutputFormat',
                    [System.Management.Automation.ErrorCategory]::InvalidArgument,
                    $null
                )
            )
        }

        if ($PSBoundParameters.ContainsKey('ToolChoice') -and
            $ToolChoice -notin 'auto', 'none', 'required' -and $Tools.Name -notcontains $ToolChoice) {
            $PSCmdlet.ThrowTerminatingError(
                [System.Management.Automation.ErrorRecord]::new(
                    [System.ArgumentException]::new(
                        "ToolChoice '$ToolChoice' must be 'auto', 'none', 'required', or the name of one of the supplied Tools."
                    ),
                    'FoundryInvalidToolChoice',
                    [System.Management.Automation.ErrorCategory]::InvalidArgument,
                    $ToolChoice
                )
            )
        }

        # The Responses API does not auto-load models and expects the versioned id of a loaded model.
        $resolvedModel = $Model
        if ($Catalog -eq 'Public') {
            try {
                $resolvedModel = (Initialize-FoundryModel -Name $Model -ErrorAction Stop) ?? $Model
            }
            catch {
                $PSCmdlet.ThrowTerminatingError($_)
            }
        }
    }

    process {
        $body = [ordered]@{ model = $resolvedModel }
        # Assigned in each branch: an if-expression would unroll a single input item into a bare object.
        if ($PSCmdlet.ParameterSetName -eq 'Prompt') {
            $body['input'] = $Prompt
        }
        else {
            $body['input'] = @($InputItem)
        }

        $previousId = if ($PreviousResponseId) {
            $PreviousResponseId
        }
        elseif ($PreviousResponse -is [string]) {
            $PreviousResponse
        }
        elseif ($PreviousResponse) {
            $PreviousResponse.Id
        }

        if ($PSBoundParameters.ContainsKey('Instructions')) { $body['instructions'] = $Instructions }
        if ($previousId) { $body['previous_response_id'] = "$previousId" }
        if ($Store) { $body['store'] = $true }
        if ($PSBoundParameters.ContainsKey('MaxOutputTokens')) { $body['max_output_tokens'] = $MaxOutputTokens }
        if ($PSBoundParameters.ContainsKey('Temperature')) { $body['temperature'] = $Temperature }
        if ($PSBoundParameters.ContainsKey('TopP')) { $body['top_p'] = $TopP }
        if ($PSBoundParameters.ContainsKey('Seed')) { $body['seed'] = $Seed }
        if ($ReasoningEffort) { $body['reasoning'] = @{ effort = $ReasoningEffort } }

        if ($Metadata) {
            $stringMetadata = [ordered]@{}
            foreach ($key in $Metadata.Keys) { $stringMetadata["$key"] = "$($Metadata[$key])" }
            $body['metadata'] = $stringMetadata
        }

        if ($JsonSchema) {
            $body['text'] = @{ format = @{ type = 'json_schema'; name = 'output'; schema = $JsonSchema } }
        }
        elseif ($Grammar) {
            $body['text'] = @{ format = @{ type = 'lark_grammar'; grammar = $Grammar } }
        }

        if ($Tools) {
            $body['tools'] = @($Tools | ForEach-Object { $_.ToResponsesRequestObject() })
            if ($ToolChoice -in 'auto', 'none', 'required') {
                $body['tool_choice'] = $ToolChoice
            }
            elseif ($ToolChoice) {
                $body['tool_choice'] = @{ type = 'function'; name = $ToolChoice }
            }
        }

        $action = if ($Store) { 'Create and store a response' } else { 'Create a response' }
        if (-not $PSCmdlet.ShouldProcess($resolvedModel, $action)) {
            return
        }

        Write-Verbose "Creating a response with model '$resolvedModel'."
        try {
            $response = Invoke-FoundryApiRequest -Action 'response-create' -Method POST -Body $body `
                -Catalog $Catalog -ErrorAction Stop
        }
        catch {
            $PSCmdlet.ThrowTerminatingError($_)
        }

        # Results of executed calls, keyed by name + arguments, to detect a model that repeats a call.
        $executedCalls = @{}
        $round = 0
        while ($Tools -and $round -lt $MaxToolRounds) {
            $calls = @($response.output | Where-Object { $_.type -eq 'function_call' })
            if ($calls.Count -eq 0) {
                break
            }
            $round++

            $repeated = $true
            $results = foreach ($call in $calls) {
                $callKey = "$($call.name)|$($call.arguments)"
                if ($executedCalls.ContainsKey($callKey)) {
                    Write-Verbose "Tool '$($call.name)' was already called with these arguments; reusing its result."
                    $toolResult = $executedCalls[$callKey]
                }
                else {
                    $repeated = $false
                    $tool = $Tools | Where-Object { $_.Name -eq $call.name } | Select-Object -First 1
                    $toolResult = if ($null -eq $tool) {
                        "Unknown tool '$($call.name)'."
                    }
                    else {
                        $toolArguments = if ([string]::IsNullOrWhiteSpace($call.arguments)) {
                            @{}
                        }
                        else {
                            $call.arguments | ConvertFrom-Json -AsHashtable
                        }
                        Write-Verbose "Invoking tool '$($call.name)' with arguments: $($call.arguments)"
                        $tool.Invoke($toolArguments)
                    }
                    $executedCalls[$callKey] = $toolResult
                }
                [ordered]@{ type = 'function_call_output'; call_id = $call.call_id; output = $toolResult }
            }

            if ($response.store) {
                # The service keeps the conversation: only the tool results are sent.
                $body['previous_response_id'] = $response.id
                $body['input'] = @($results)
            }
            else {
                $history = if ($body['input'] -is [string]) {
                    @([ordered]@{ type = 'message'; role = 'user'; content = $body['input'] })
                }
                else {
                    @($body['input'])
                }
                $callItems = foreach ($call in $calls) {
                    [ordered]@{ type = 'function_call'; call_id = $call.call_id; name = $call.name; arguments = $call.arguments }
                }
                $body['input'] = @($history) + @($callItems) + @($results)
            }

            # A forced tool_choice would make the model call the tool again instead of answering.
            # Small local models also tend to repeat a call they already made: once they do, or on
            # the last allowed round, 'none' makes them answer with the results they have.
            if ($repeated -or $round -ge $MaxToolRounds) {
                $body['tool_choice'] = 'none'
            }
            else {
                $body.Remove('tool_choice')
            }

            Write-Verbose "Tool round ${round}: sending $($calls.Count) tool result(s)."
            try {
                $response = Invoke-FoundryApiRequest -Action 'response-create' -Method POST -Body $body `
                    -Catalog $Catalog -ErrorAction Stop
            }
            catch {
                $PSCmdlet.ThrowTerminatingError($_)
            }
        }

        if ($response.status -eq 'failed') {
            $PSCmdlet.ThrowTerminatingError(
                [System.Management.Automation.ErrorRecord]::new(
                    [System.InvalidOperationException]::new(
                        "Foundry response '$($response.id)' failed: $($response.error.message ?? 'unknown error')"
                    ),
                    'FoundryResponseFailed',
                    [System.Management.Automation.ErrorCategory]::InvalidResult,
                    $response.id
                )
            )
        }

        if ($response.status -eq 'incomplete') {
            Write-Warning ("Foundry response '$($response.id)' is incomplete " +
                "($($response.incomplete_details.reason ?? 'unknown reason')). Increase -MaxOutputTokens " +
                'or lower -ReasoningEffort.')
        }

        if ($Raw) {
            return $response
        }

        ConvertTo-FoundryResponseObject -InputObject $response
    }
}
