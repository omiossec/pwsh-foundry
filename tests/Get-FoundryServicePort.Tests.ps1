#Requires -Modules @{ ModuleName='Pester'; ModuleVersion='5.0' }

BeforeAll {
    Import-Module "$PSScriptRoot/../src/PwshLocalFoundry/PwshLocalFoundry.psd1" -Force
}

Describe 'Get-FoundryServicePort (Foundry Local <Version>)' -ForEach @(
    @{ Version = '0.9.0'; Command = 'service' }
    @{ Version = '0.14.0'; Command = 'server' }
) {

    BeforeAll {
        $script:version = $Version
        Mock -ModuleName PwshLocalFoundry Get-FoundryVersion {
            [PSCustomObject]@{ Source = 'CLI'; Version = $script:version; Message = $script:version }
        }

        # The CLI writes one string per line; the layout changed in 0.10.0.
        function script:Get-RunningStatus {
            param([string] $Version, [int] $Port)
            if ($Version -eq '0.9.0') {
                return "Foundry service is running on http://127.0.0.1:$Port/openai/status"
            }
            'State                    Ready                       '
            "Web URLs                 http://127.0.0.1:$Port      "
            "Public Catalog API       http://127.0.0.1:$Port/v1/  "
        }
        $script:running = @(Get-RunningStatus -Version $Version -Port 5273)
    }

    Context 'Service already running' {
        BeforeAll {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryCli { $script:running }
        }

        It 'returns the port as an [int]' {
            $port = InModuleScope PwshLocalFoundry { Get-FoundryServicePort }
            $port | Should -Be 5273
            $port | Should -BeOfType [int]
        }

        It 'calls "<Command> status" once and does not start the service' {
            $null = InModuleScope PwshLocalFoundry { Get-FoundryServicePort }
            Should -Invoke Invoke-FoundryCli -ModuleName PwshLocalFoundry -Times 1 -Exactly
            Should -Invoke Invoke-FoundryCli -ModuleName PwshLocalFoundry -Times 1 -Exactly -ParameterFilter {
                "$Arguments" -eq "$Command status"
            }
        }

        It 'extracts port <_>' -ForEach 5273, 8080, 11434 {
            $script:running = @(Get-RunningStatus -Version $Version -Port $_)
            InModuleScope PwshLocalFoundry { Get-FoundryServicePort } | Should -Be $_
        }
    }

    Context 'Service not running, starts successfully' {
        BeforeAll {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryCli {
                if ($Arguments -contains 'start') { $script:started = $true; return }
                if ($script:started) { $script:running } else { 'Foundry service is not running' }
            }
        }

        BeforeEach {
            $script:started = $false
            $script:running = @(Get-RunningStatus -Version $Version -Port 5273)
        }

        It 'returns the port after starting the service' {
            InModuleScope PwshLocalFoundry { Get-FoundryServicePort } | Should -Be 5273
        }

        It 'starts the service once and reads the status twice' {
            $null = InModuleScope PwshLocalFoundry { Get-FoundryServicePort }
            Should -Invoke Invoke-FoundryCli -ModuleName PwshLocalFoundry -Times 1 -Exactly -ParameterFilter {
                "$Arguments" -eq "$Command start"
            }
            Should -Invoke Invoke-FoundryCli -ModuleName PwshLocalFoundry -Times 2 -Exactly -ParameterFilter {
                "$Arguments" -eq "$Command status"
            }
        }
    }

    Context 'Service fails to start' {
        It 'throws a clear error' {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryCli {
                if ($Arguments -notcontains 'start') { 'Foundry service is not running' }
            }
            { InModuleScope PwshLocalFoundry { Get-FoundryServicePort } } |
                Should -Throw -ExpectedMessage '*failed to start*'
        }
    }

    Context 'Status output contains no URI' {
        It 'throws an error about the port' {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryCli { 'Foundry service is running but endpoint unknown' }
            { InModuleScope PwshLocalFoundry { Get-FoundryServicePort } } |
                Should -Throw -ExpectedMessage '*port*'
        }
    }
}
