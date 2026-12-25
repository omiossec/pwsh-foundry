#Requires -Modules @{ ModuleName='Pester'; ModuleVersion='5.0' }

BeforeAll {
    Import-Module "$PSScriptRoot/../src/PwshLocalFoundry/PwshLocalFoundry.psd1" -Force
}

Describe 'Get-FoundryModelList' {

    BeforeAll {
        # Shape of 'foundry model list --output json' (Foundry Local 0.14.0).
        $script:mockModels = @(
            [PSCustomObject]@{
                alias = 'phi-3-mini'; id = 'phi-3-mini-generic-cpu:3'; displayName = 'phi-3-mini-generic-cpu'
                source = 'Public'; type = 'Chat'; device = 'Cpu'; executionProvider = 'CPUExecutionProvider'
                fileSizeMb = 2590; cached = $true; license = 'MIT'; supportsToolCalling = $false
            }
            [PSCustomObject]@{
                alias = 'qwen3-0.6b'; id = 'qwen3-0.6b-generic-gpu:1'; displayName = 'qwen3-0.6b-generic-gpu'
                source = 'Public'; type = 'Chat'; device = 'Gpu'; executionProvider = 'WebGPUExecutionProvider'
                fileSizeMb = 520; cached = $false; license = 'apache-2.0'; supportsToolCalling = $true
            }
        )
        Mock -ModuleName PwshLocalFoundry Get-FoundryVersion {
            [PSCustomObject]@{ Source = 'CLI'; Version = '0.14.0'; Message = '0.14.0' }
        }
        Mock -ModuleName PwshLocalFoundry Get-FoundryModelListFromSdk { throw 'The SDK must not be used.' }
        Mock -ModuleName PwshLocalFoundry Invoke-FoundryCli { [PSCustomObject]@{ models = $script:mockModels } }
    }

    BeforeEach {
        InModuleScope PwshLocalFoundry { $script:FoundryModelCache = $null; $script:FoundryModelCacheTime = $null }
    }

    Context 'CLI returns models' {
        It 'returns one entry per model' {
            @(Get-FoundryModelList).Count | Should -Be 2
        }

        It 'maps <Property>' -TestCases @(
            @{ Property = 'alias'; Expected = 'phi-3-mini' }
            @{ Property = 'id'; Expected = 'phi-3-mini-generic-cpu:3' }
            @{ Property = 'displayName'; Expected = 'phi-3-mini-generic-cpu' }
            @{ Property = 'type'; Expected = 'Chat' }
            @{ Property = 'device'; Expected = 'Cpu' }
            @{ Property = 'fileSizeMb'; Expected = 2590 }
            @{ Property = 'license'; Expected = 'MIT' }
        ) {
            (Get-FoundryModelList)[0].$Property | Should -Be $Expected
        }

        It 'maps cached and supportsToolCalling for each model' {
            $result = Get-FoundryModelList
            $result.cached              | Should -Be @($true, $false)
            $result.supportsToolCalling | Should -Be @($false, $true)
        }

        It 'excludes properties not in the selection' {
            $names = (Get-FoundryModelList)[0].PSObject.Properties.Name
            $names | Should -Not -Contain 'source'
            $names | Should -Not -Contain 'executionProvider'
        }

        It 'accepts a direct array' {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryCli { $script:mockModels }
            @(Get-FoundryModelList).Count | Should -Be 2
        }

        It 'runs "foundry model list" with JSON output' {
            $null = Get-FoundryModelList
            Should -Invoke Invoke-FoundryCli -ModuleName PwshLocalFoundry -Times 1 -Exactly -ParameterFilter {
                "$Arguments" -eq 'model list' -and $Json
            }
        }
    }

    Context 'Cache' {
        It 'reuses the first result' {
            $null = Get-FoundryModelList
            $null = Get-FoundryModelList
            Should -Invoke Invoke-FoundryCli -ModuleName PwshLocalFoundry -Times 1 -Exactly
        }

        It 'asks again with -ByPassCache' {
            $null = Get-FoundryModelList
            $null = Get-FoundryModelList -ByPassCache
            Should -Invoke Invoke-FoundryCli -ModuleName PwshLocalFoundry -Times 2 -Exactly
        }
    }

    Context 'No models available' {
        It 'returns nothing for an empty list' {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryCli { [PSCustomObject]@{ models = @() } }
            @(Get-FoundryModelList).Count | Should -Be 0
        }

        It 'returns nothing for a null response' {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryCli { $null }
            @(Get-FoundryModelList).Count | Should -Be 0
        }
    }

    Context 'CLI fails' {
        It 'propagates the error' {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryCli { throw 'Foundry CLI exited 1' }
            { Get-FoundryModelList } | Should -Throw -ExpectedMessage '*exited 1*'
        }
    }

    Context 'SDK mode' {
        It 'uses the SDK and not the CLI' {
            Mock -ModuleName PwshLocalFoundry Get-FoundryVersion { [PSCustomObject]@{ Source = 'SDK'; Version = $null } }
            Mock -ModuleName PwshLocalFoundry Get-FoundryModelListFromSdk { $script:mockModels }
            @(Get-FoundryModelList).Count | Should -Be 2
            Should -Invoke Invoke-FoundryCli -ModuleName PwshLocalFoundry -Times 0 -Exactly
        }
    }
}
