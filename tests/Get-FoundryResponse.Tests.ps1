#Requires -Modules @{ ModuleName='Pester'; ModuleVersion='5.0' }

BeforeAll {
    Import-Module "$PSScriptRoot/../src/PwshLocalFoundry/PwshLocalFoundry.psd1" -Force

    function New-MockStoredResponse {
        param([string] $Id)
        [PSCustomObject]@{
            id = $Id; object = 'response'; model = 'm'; status = 'completed'; created_at = 1794606651
            output = @(); output_text = "`ntext $Id"; store = $true; previous_response_id = $null
            incomplete_details = $null; error = $null; usage = $null
        }
    }
}

Describe 'Get-FoundryResponse' {

    Context 'By id' {
        BeforeAll {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryApiRequest { New-MockStoredResponse -Id $PathParameters.id }
        }

        It 'gets each response by id' {
            $result = Get-FoundryResponse -Id 'resp_a', 'resp_b'
            $result | Should -HaveCount 2
            $result[1].Id | Should -Be 'resp_b'
            $result[1].Text | Should -Be 'text resp_b'
            Should -Invoke Invoke-FoundryApiRequest -ModuleName PwshLocalFoundry -ParameterFilter {
                $Action -eq 'response-get' -and $Method -eq 'GET' -and $PathParameters.id -eq 'resp_a'
            }
        }

        It 'binds Id from piped objects' {
            $result = [PSCustomObject]@{ Id = 'resp_p' } | Get-FoundryResponse
            $result.Id | Should -Be 'resp_p'
        }

        It 'returns raw objects with -Raw' {
            (Get-FoundryResponse -Id 'resp_a' -Raw).output_text | Should -Be "`ntext resp_a"
        }

        It 'writes a non-terminating error for a missing response and continues' {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryApiRequest {
                if ($PathParameters.id -eq 'missing') { throw 'HTTP 404 - response_not_found' }
                New-MockStoredResponse -Id $PathParameters.id
            }
            # Explicit: GitHub Actions sets a global ErrorActionPreference of 'stop'.
            $out = Get-FoundryResponse -Id 'missing', 'resp_ok' -ErrorAction Continue 2>&1
            $result = $out | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] }
            $errs = @($out | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] })
            $result.Id | Should -Be 'resp_ok'
            $errs | Should -HaveCount 1
        }
    }

    Context 'List' {
        It 'lists with the default query' {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryApiRequest {
                [PSCustomObject]@{ data = @(New-MockStoredResponse -Id 'r1'); has_more = $false; last_id = 'r1' }
            }
            $result = Get-FoundryResponse
            $result.Id | Should -Be 'r1'
            Should -Invoke Invoke-FoundryApiRequest -ModuleName PwshLocalFoundry -ParameterFilter {
                $Action -eq 'response-list' -and $Query.limit -eq 20 -and $Query.order -eq 'desc' -and -not $Query.ContainsKey('after')
            }
        }

        It 'passes Limit, Order and After' {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryApiRequest { [PSCustomObject]@{ data = @(); has_more = $false } }
            Get-FoundryResponse -Limit 5 -Order asc -After 'r9'
            Should -Invoke Invoke-FoundryApiRequest -ModuleName PwshLocalFoundry -ParameterFilter {
                $Query.limit -eq 5 -and $Query.order -eq 'asc' -and $Query.after -eq 'r9'
            }
        }

        It 'returns nothing for an empty store' {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryApiRequest { [PSCustomObject]@{ data = @(); has_more = $false } }
            Get-FoundryResponse | Should -BeNullOrEmpty
        }

        It 'reads one page without -All' {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryApiRequest {
                [PSCustomObject]@{ data = @(New-MockStoredResponse -Id 'r1'); has_more = $true; last_id = 'r1' }
            }
            Get-FoundryResponse -Limit 1 | Should -HaveCount 1
            Should -Invoke Invoke-FoundryApiRequest -ModuleName PwshLocalFoundry -Times 1 -Exactly -Scope It
        }

        It 'follows the pagination with -All' {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryApiRequest {
                if (-not $Query.after) {
                    [PSCustomObject]@{ data = @(New-MockStoredResponse -Id 'r1'); has_more = $true; last_id = 'r1' }
                }
                else {
                    [PSCustomObject]@{ data = @(New-MockStoredResponse -Id 'r2'); has_more = $false; last_id = 'r2' }
                }
            }
            $result = Get-FoundryResponse -All -Limit 1
            ($result.Id -join ',') | Should -Be 'r1,r2'
            Should -Invoke Invoke-FoundryApiRequest -ModuleName PwshLocalFoundry -Times 1 -Exactly -Scope It -ParameterFilter {
                $Query.after -eq 'r1'
            }
        }

        It 'rejects a Limit above 100' {
            { Get-FoundryResponse -Limit 101 } | Should -Throw
        }

        It 'passes -Catalog Local' {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryApiRequest { [PSCustomObject]@{ data = @(); has_more = $false } }
            Get-FoundryResponse -Catalog Local
            Should -Invoke Invoke-FoundryApiRequest -ModuleName PwshLocalFoundry -ParameterFilter { $Catalog -eq 'Local' }
        }
    }
}

Describe 'Get-FoundryResponseInputItem' {

    BeforeAll {
        Mock -ModuleName PwshLocalFoundry Invoke-FoundryApiRequest {
            [PSCustomObject]@{
                data     = @([PSCustomObject]@{ id = 'msg_1'; type = 'message'; role = 'user'; content = 'Hi' })
                has_more = $false
            }
        }
    }

    It 'returns the input items with the response id' {
        $result = Get-FoundryResponseInputItem -Id 'resp_1'
        $result.role | Should -Be 'user'
        $result.ResponseId | Should -Be 'resp_1'
        Should -Invoke Invoke-FoundryApiRequest -ModuleName PwshLocalFoundry -ParameterFilter {
            $Action -eq 'response-input-items' -and $PathParameters.id -eq 'resp_1'
        }
    }

    It 'binds Id from piped objects' {
        ([PSCustomObject]@{ Id = 'resp_p' } | Get-FoundryResponseInputItem).ResponseId | Should -Be 'resp_p'
    }

    It 'writes a non-terminating error for a missing response' {
        Mock -ModuleName PwshLocalFoundry Invoke-FoundryApiRequest { throw 'HTTP 404' }
        $out = Get-FoundryResponseInputItem -Id 'missing' -ErrorAction Continue 2>&1
        $errs = @($out | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] })
        $errs | Should -HaveCount 1
    }
}

Describe 'Remove-FoundryResponse' {

    BeforeAll {
        Mock -ModuleName PwshLocalFoundry Invoke-FoundryApiRequest {
            [PSCustomObject]@{ id = $PathParameters.id; object = 'response.deleted'; deleted = $true }
        }
    }

    It 'deletes each response' {
        Remove-FoundryResponse -Id 'r1', 'r2' -Confirm:$false
        Should -Invoke Invoke-FoundryApiRequest -ModuleName PwshLocalFoundry -Times 2 -Exactly -Scope It -ParameterFilter {
            $Action -eq 'response-delete' -and $Method -eq 'DELETE'
        }
    }

    It 'outputs nothing by default and the result with -PassThru' {
        Remove-FoundryResponse -Id 'r1' -Confirm:$false | Should -BeNullOrEmpty
        (Remove-FoundryResponse -Id 'r1' -Confirm:$false -PassThru).deleted | Should -BeTrue
    }

    It 'binds Id from piped responses' {
        [PSCustomObject]@{ Id = 'resp_p'; PreviousResponseId = 'resp_0' } | Remove-FoundryResponse -Confirm:$false
        Should -Invoke Invoke-FoundryApiRequest -ModuleName PwshLocalFoundry -Times 1 -Exactly -Scope It -ParameterFilter {
            $PathParameters.id -eq 'resp_p'
        }
    }

    It 'does not delete with -WhatIf' {
        Remove-FoundryResponse -Id 'r1' -WhatIf
        Should -Invoke Invoke-FoundryApiRequest -ModuleName PwshLocalFoundry -Times 0 -Exactly -Scope It
    }

    It 'writes a non-terminating error for a missing response and continues' {
        Mock -ModuleName PwshLocalFoundry Invoke-FoundryApiRequest {
            if ($PathParameters.id -eq 'missing') { throw 'HTTP 404' }
            [PSCustomObject]@{ id = $PathParameters.id; deleted = $true }
        }
        $out = Remove-FoundryResponse -Id 'missing', 'r2' -Confirm:$false -ErrorAction Continue 2>&1
        $errs = @($out | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] })
        $errs | Should -HaveCount 1
        Should -Invoke Invoke-FoundryApiRequest -ModuleName PwshLocalFoundry -Times 1 -Exactly -Scope It -ParameterFilter {
            $PathParameters.id -eq 'r2'
        }
    }
}
