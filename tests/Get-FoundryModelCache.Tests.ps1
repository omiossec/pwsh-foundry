#Requires -Modules @{ ModuleName='Pester'; ModuleVersion='5.0' }

BeforeAll {
    Import-Module "$PSScriptRoot/../src/PwshLocalFoundry/PwshLocalFoundry.psd1" -Force
}

Describe 'Get-FoundryModelCache' {

    Context 'Models are loaded' {
        BeforeAll {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryApiRequest { 'phi-3:1', 'llama-3:2' }
        }

        It 'returns one entry per model' {
            @(Get-FoundryModelCache).Count | Should -Be 2
        }

        It 'returns the model ids sent by the service' {
            Get-FoundryModelCache | Should -Be @('phi-3:1', 'llama-3:2')
        }

        It 'sends the models-loaded action with GET' {
            Get-FoundryModelCache
            Should -Invoke Invoke-FoundryApiRequest -ModuleName PwshLocalFoundry -Times 1 -Exactly -ParameterFilter {
                $Action -eq 'models-loaded' -and $Method -eq 'GET'
            }
        }
    }

    Context 'No models' {
        It 'returns nothing for an empty list' {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryApiRequest { @() }
            @(Get-FoundryModelCache).Count | Should -Be 0
        }

        It 'returns nothing for a null response' {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryApiRequest { $null }
            @(Get-FoundryModelCache).Count | Should -Be 0
        }
    }

    Context 'Service is not running' {
        It 'propagates the error from Get-FoundryServicePort' {
            Mock -ModuleName PwshLocalFoundry Get-FoundryVersion {
                [PSCustomObject]@{ Source = 'CLI'; Version = '0.14.0'; Message = '0.14.0' }
            }
            Mock -ModuleName PwshLocalFoundry Get-FoundryServicePort { throw 'Foundry service failed to start.' }
            { Get-FoundryModelCache } | Should -Throw -ExpectedMessage '*failed to start*'
        }
    }
}
