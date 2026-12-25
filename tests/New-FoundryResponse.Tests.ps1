#Requires -Modules @{ ModuleName='Pester'; ModuleVersion='5.0' }

BeforeAll {
    Import-Module "$PSScriptRoot/../src/PwshLocalFoundry/PwshLocalFoundry.psd1" -Force

    function New-MockResponse {
        param(
            [string] $Id = 'resp_1',
            [string] $Status = 'completed',
            [string] $Text = 'Hello!',
            [object[]] $Output,
            [bool] $Store = $false,
            [string] $IncompleteReason
        )
        if (-not $Output) {
            $Output = @(
                [PSCustomObject]@{ type = 'reasoning'; summary = @([PSCustomObject]@{ type = 'summary_text'; text = "`nthinking`n" }) }
                [PSCustomObject]@{ type = 'message'; role = 'assistant'; content = @([PSCustomObject]@{ type = 'output_text'; text = $Text }) }
            )
        }
        [PSCustomObject]@{
            id                   = $Id
            object               = 'response'
            model                = 'qwen3-0.6b-generic-gpu:2'
            status               = $Status
            created_at           = 1794606651
            output               = $Output
            output_text          = "`n$Text"
            store                = $Store
            previous_response_id = $null
            error                = $null
            incomplete_details   = if ($IncompleteReason) { [PSCustomObject]@{ reason = $IncompleteReason } } else { $null }
            usage                = [PSCustomObject]@{ input_tokens = 10; output_tokens = 5; total_tokens = 15 }
        }
    }

    function New-MockCall {
        param([string] $CallId = 'call_1', [string] $Arguments = '{"city":"Paris"}')
        [PSCustomObject]@{ type = 'function_call'; call_id = $CallId; name = 'get_weather'; arguments = $Arguments }
    }
}

Describe 'New-FoundryResponse' {

    BeforeAll {
        Mock -ModuleName PwshLocalFoundry Initialize-FoundryModel { 'qwen3-0.6b-generic-gpu:2' }
    }

    Context 'Request body' {
        BeforeAll {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryApiRequest { New-MockResponse }
        }

        It 'sends the resolved model and the prompt as input' {
            New-FoundryResponse -Model 'qwen3-0.6b' -Prompt 'Hi'
            Should -Invoke Invoke-FoundryApiRequest -ModuleName PwshLocalFoundry -ParameterFilter {
                $Action -eq 'response-create' -and $Method -eq 'POST' -and
                $Body.model -eq 'qwen3-0.6b-generic-gpu:2' -and $Body.input -eq 'Hi'
            }
        }

        It 'sends only the parameters that are given' {
            New-FoundryResponse -Model 'qwen3-0.6b' -Prompt 'Hi'
            Should -Invoke Invoke-FoundryApiRequest -ModuleName PwshLocalFoundry -ParameterFilter {
                @($Body.Keys) -join ',' -eq 'model,input'
            }
        }

        It 'maps the optional parameters to the service keys' {
            New-FoundryResponse -Model 'qwen3-0.6b' -Prompt 'Hi' -Instructions 'Be brief' -Store `
                -MaxOutputTokens 300 -Temperature 0.5 -TopP 0.9 -Seed 42 -ReasoningEffort low -Metadata @{ run = 7 }
            Should -Invoke Invoke-FoundryApiRequest -ModuleName PwshLocalFoundry -ParameterFilter {
                $Body.instructions -eq 'Be brief' -and $Body.store -eq $true -and
                $Body.max_output_tokens -eq 300 -and $Body.temperature -eq 0.5 -and $Body.top_p -eq 0.9 -and
                $Body.seed -eq 42 -and $Body.reasoning.effort -eq 'low' -and $Body.metadata['run'] -eq '7'
            }
        }

        It 'sends a single -InputItem as a one-item array' {
            $items = @(@{ type = 'message'; role = 'user'; content = 'Hi' })
            New-FoundryResponse -Model 'qwen3-0.6b' -InputItem $items
            Should -Invoke Invoke-FoundryApiRequest -ModuleName PwshLocalFoundry -ParameterFilter {
                ($Body | ConvertTo-Json -Depth 10 -Compress) -like '*"input":`[{*"role":"user"*}`]*'
            }
        }

        It 'sends a json_schema text format for -JsonSchema' {
            New-FoundryResponse -Model 'qwen3-0.6b' -Prompt 'Hi' -JsonSchema @{ type = 'object' }
            Should -Invoke Invoke-FoundryApiRequest -ModuleName PwshLocalFoundry -ParameterFilter {
                $Body.text.format.type -eq 'json_schema' -and $Body.text.format.schema.type -eq 'object'
            }
        }

        It 'sends a lark_grammar text format for -Grammar' {
            New-FoundryResponse -Model 'qwen3-0.6b' -Prompt 'Hi' -Grammar 'start: "yes" | "no"'
            Should -Invoke Invoke-FoundryApiRequest -ModuleName PwshLocalFoundry -ParameterFilter {
                $Body.text.format.type -eq 'lark_grammar' -and $Body.text.format.grammar -eq 'start: "yes" | "no"'
            }
        }

        It 'does not resolve the model on the Local catalog' {
            New-FoundryResponse -Model 'my-byom' -Prompt 'Hi' -Catalog Local
            Should -Invoke Initialize-FoundryModel -ModuleName PwshLocalFoundry -Times 0 -Exactly -Scope It
            Should -Invoke Invoke-FoundryApiRequest -ModuleName PwshLocalFoundry -ParameterFilter {
                $Catalog -eq 'Local' -and $Body.model -eq 'my-byom'
            }
        }
    }

    Context 'Chaining' {
        BeforeAll {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryApiRequest { New-MockResponse -Id 'resp_2' }
        }

        It 'sends -PreviousResponseId' {
            New-FoundryResponse -Model 'qwen3-0.6b' -Prompt 'Next' -PreviousResponseId 'resp_1'
            Should -Invoke Invoke-FoundryApiRequest -ModuleName PwshLocalFoundry -ParameterFilter {
                $Body.previous_response_id -eq 'resp_1'
            }
        }

        It 'uses the Id of a piped response, not its own PreviousResponseId' {
            $previous = [PSCustomObject]@{ PSTypeName = 'PwshLocalFoundry.Response'; Id = 'resp_1'; PreviousResponseId = 'resp_0' }
            $previous | New-FoundryResponse -Model 'qwen3-0.6b' -Prompt 'Next'
            Should -Invoke Invoke-FoundryApiRequest -ModuleName PwshLocalFoundry -ParameterFilter {
                $Body.previous_response_id -eq 'resp_1'
            }
        }

        It 'uses the id of a piped raw response' {
            [PSCustomObject]@{ id = 'resp_raw' } | New-FoundryResponse -Model 'qwen3-0.6b' -Prompt 'Next'
            Should -Invoke Invoke-FoundryApiRequest -ModuleName PwshLocalFoundry -ParameterFilter {
                $Body.previous_response_id -eq 'resp_raw'
            }
        }

        It 'accepts a piped id string' {
            'resp_str' | New-FoundryResponse -Model 'qwen3-0.6b' -Prompt 'Next'
            Should -Invoke Invoke-FoundryApiRequest -ModuleName PwshLocalFoundry -ParameterFilter {
                $Body.previous_response_id -eq 'resp_str'
            }
        }
    }

    Context 'Output' {
        It 'returns a PwshLocalFoundry.Response with trimmed text and reasoning' {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryApiRequest { New-MockResponse -Store $true }
            $result = New-FoundryResponse -Model 'qwen3-0.6b' -Prompt 'Hi'
            $result.PSObject.TypeNames[0] | Should -Be 'PwshLocalFoundry.Response'
            $result.Id | Should -Be 'resp_1'
            $result.Text | Should -Be 'Hello!'
            $result.Reasoning | Should -Be 'thinking'
            $result.Stored | Should -BeTrue
            $result.Usage.total_tokens | Should -Be 15
            $result.CreatedAt | Should -BeOfType [datetime]
        }

        It 'returns the raw response with -Raw' {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryApiRequest { New-MockResponse }
            $result = New-FoundryResponse -Model 'qwen3-0.6b' -Prompt 'Hi' -Raw
            $result.output_text | Should -Be "`nHello!"
        }

        It 'warns when the response is incomplete' {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryApiRequest {
                New-MockResponse -Status 'incomplete' -IncompleteReason 'max_output_tokens'
            }
            $null = New-FoundryResponse -Model 'qwen3-0.6b' -Prompt 'Hi' -WarningVariable warnings -WarningAction SilentlyContinue
            $warnings | Should -HaveCount 1
            "$warnings" | Should -BeLike '*incomplete (max_output_tokens)*'
        }

        It 'throws when the response failed' {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryApiRequest {
                $r = New-MockResponse -Status 'failed'
                $r.error = [PSCustomObject]@{ code = 'server_error'; message = 'generation crashed' }
                $r
            }
            { New-FoundryResponse -Model 'qwen3-0.6b' -Prompt 'Hi' } |
                Should -Throw -ErrorId 'FoundryResponseFailed*' -ExpectedMessage '*generation crashed*'
        }
    }

    Context 'Tools' {
        BeforeAll {
            $script:tool = New-FoundryTool -Name 'get_weather' -Description 'Weather' `
                -Parameters @{ city = @{ type = 'string' } } -Required 'city' `
                -Handler { param($city) "sunny in $city" }
        }

        It 'sends tools in the flat Responses shape and a forced tool_choice' {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryApiRequest { New-MockResponse }
            New-FoundryResponse -Model 'qwen3-0.6b' -Prompt 'Weather?' -Tools $tool -ToolChoice 'get_weather'
            Should -Invoke Invoke-FoundryApiRequest -ModuleName PwshLocalFoundry -ParameterFilter {
                $Body.tools[0].name -eq 'get_weather' -and $Body.tools[0].type -eq 'function' -and
                -not $Body.tools[0].ContainsKey('function') -and
                $Body.tool_choice.type -eq 'function' -and $Body.tool_choice.name -eq 'get_weather'
            }
        }

        It 'rejects a ToolChoice that is not a mode or a tool name' {
            { New-FoundryResponse -Model 'qwen3-0.6b' -Prompt 'Weather?' -Tools $tool -ToolChoice 'nope' } |
                Should -Throw -ErrorId 'FoundryInvalidToolChoice*'
        }

        It 'resends the history with the tool result when the response is not stored' {
            $script:calls = 0
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryApiRequest {
                $script:calls++
                if ($script:calls -eq 1) { New-MockResponse -Output @(New-MockCall) } else { New-MockResponse -Id 'resp_2' -Text 'Sunny.' }
            }
            $result = New-FoundryResponse -Model 'qwen3-0.6b' -Prompt 'Weather?' -Tools $tool -ToolChoice 'get_weather'
            $result.Text | Should -Be 'Sunny.'
            Should -Invoke Invoke-FoundryApiRequest -ModuleName PwshLocalFoundry -Times 2 -Exactly -Scope It
            Should -Invoke Invoke-FoundryApiRequest -ModuleName PwshLocalFoundry -Scope It -ParameterFilter {
                $Body.input.Count -eq 3 -and
                $Body.input[0].role -eq 'user' -and $Body.input[0].content -eq 'Weather?' -and
                $Body.input[1].type -eq 'function_call' -and $Body.input[1].call_id -eq 'call_1' -and
                $Body.input[2].type -eq 'function_call_output' -and $Body.input[2].output -eq 'sunny in Paris' -and
                -not $Body.Contains('tool_choice') -and -not $Body.Contains('previous_response_id')
            }
        }

        It 'continues with previous_response_id and only the tool result when the response is stored' {
            $script:calls = 0
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryApiRequest {
                $script:calls++
                if ($script:calls -eq 1) { New-MockResponse -Output @(New-MockCall) -Store $true } else { New-MockResponse -Id 'resp_2' -Store $true }
            }
            $null = New-FoundryResponse -Model 'qwen3-0.6b' -Prompt 'Weather?' -Tools $tool -Store
            Should -Invoke Invoke-FoundryApiRequest -ModuleName PwshLocalFoundry -Scope It -ParameterFilter {
                $Body.previous_response_id -eq 'resp_1' -and $Body.input.Count -eq 1 -and
                $Body.input[0].type -eq 'function_call_output'
            }
        }

        It 'reuses the result of a repeated call and switches to tool_choice none' {
            $script:calls = 0
            $script:handlerRuns = 0
            $countingTool = New-FoundryTool -Name 'get_weather' -Description 'Weather' `
                -Parameters @{ city = @{ type = 'string' } } -Required 'city' `
                -Handler { param($city) $script:handlerRuns++; "sunny in $city" }
            # The module reuses one body dictionary across rounds, so snapshot each request as sent.
            $script:sent = [System.Collections.Generic.List[string]]::new()
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryApiRequest {
                $script:sent.Add(($Body | ConvertTo-Json -Depth 10 -Compress))
                $script:calls++
                switch ($script:calls) {
                    1 { New-MockResponse -Output @(New-MockCall -CallId 'call_1') }
                    2 { New-MockResponse -Output @(New-MockCall -CallId 'call_2') }
                    default { New-MockResponse -Id 'resp_3' -Text 'Sunny.' }
                }
            }
            $result = New-FoundryResponse -Model 'qwen3-0.6b' -Prompt 'Weather?' -Tools $countingTool
            $result.Text | Should -Be 'Sunny.'
            $script:handlerRuns | Should -Be 1
            $script:sent | Should -HaveCount 3
            $script:sent[1] | Should -Not -BeLike '*"tool_choice"*'
            $script:sent[2] | Should -BeLike '*"tool_choice":"none"*'
            $script:sent[2] | Should -BeLike '*"call_id":"call_2","output":"sunny in Paris"*'
        }

        It 'stops after MaxToolRounds with tool_choice none' {
            $script:calls = 0
            $script:sent = [System.Collections.Generic.List[string]]::new()
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryApiRequest {
                $script:sent.Add(($Body | ConvertTo-Json -Depth 10 -Compress))
                $script:calls++
                New-MockResponse -Output @(New-MockCall -CallId "call_$script:calls" -Arguments "{`"city`":`"C$script:calls`"}")
            }
            $null = New-FoundryResponse -Model 'qwen3-0.6b' -Prompt 'Weather?' -Tools $tool -MaxToolRounds 2
            $script:sent | Should -HaveCount 3
            $script:sent[1] | Should -Not -BeLike '*"tool_choice"*'
            $script:sent[2] | Should -BeLike '*"tool_choice":"none"*'
        }

        It 'answers an unknown tool with an error message' {
            $script:calls = 0
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryApiRequest {
                $script:calls++
                if ($script:calls -eq 1) {
                    New-MockResponse -Output @([PSCustomObject]@{ type = 'function_call'; call_id = 'c'; name = 'nope'; arguments = '{}' })
                }
                else { New-MockResponse }
            }
            $null = New-FoundryResponse -Model 'qwen3-0.6b' -Prompt 'Weather?' -Tools $tool
            Should -Invoke Invoke-FoundryApiRequest -ModuleName PwshLocalFoundry -Scope It -ParameterFilter {
                $Body.input[-1].output -eq "Unknown tool 'nope'."
            }
        }

        It 'exposes the tool calls of the final response' {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryApiRequest { New-MockResponse -Output @(New-MockCall) }
            $result = New-FoundryResponse -Model 'qwen3-0.6b' -Prompt 'Weather?'
            $result.ToolCalls | Should -HaveCount 1
            $result.ToolCalls[0].Name | Should -Be 'get_weather'
            $result.ToolCalls[0].CallId | Should -Be 'call_1'
            $result.ToolCalls[0].Arguments | Should -Be '{"city":"Paris"}'
        }
    }

    Context 'Validation' {
        It 'rejects -JsonSchema with -Grammar' {
            { New-FoundryResponse -Model 'qwen3-0.6b' -Prompt 'Hi' -JsonSchema @{} -Grammar 'g' } |
                Should -Throw -ErrorId 'FoundryInvalidOutputFormat*'
        }

        It 'rejects -Prompt with -InputItem' {
            { New-FoundryResponse -Model 'qwen3-0.6b' -Prompt 'Hi' -InputItem @(@{}) } | Should -Throw
        }

        It 'rejects an invalid ReasoningEffort' {
            { New-FoundryResponse -Model 'qwen3-0.6b' -Prompt 'Hi' -ReasoningEffort 'max' } | Should -Throw
        }

        It 'does not call the service with -WhatIf' {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryApiRequest { New-MockResponse }
            New-FoundryResponse -Model 'qwen3-0.6b' -Prompt 'Hi' -Store -WhatIf | Should -BeNullOrEmpty
            Should -Invoke Invoke-FoundryApiRequest -ModuleName PwshLocalFoundry -Times 0 -Exactly -Scope It
        }

        It 'surfaces model resolution errors' {
            Mock -ModuleName PwshLocalFoundry Initialize-FoundryModel { throw 'Model not cached' }
            { New-FoundryResponse -Model 'qwen3-0.6b' -Prompt 'Hi' } | Should -Throw -ExpectedMessage '*not cached*'
        }
    }
}
