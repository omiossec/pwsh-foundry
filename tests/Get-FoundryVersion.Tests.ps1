#Requires -Modules @{ ModuleName='Pester'; ModuleVersion='5.0' }

BeforeAll {
    Import-Module "$PSScriptRoot/../src/PwshLocalFoundry/PwshLocalFoundry.psd1" -Force
}

Describe 'Get-FoundryVersion' {
    Context 'When CLI is available' {
        BeforeAll {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryCli { '0.9.0' }
        }

        It 'returns the CLI version' {
            $result = Get-FoundryVersion -ByPassCache
            $result.Source  | Should -Be 'CLI'
            $result.Version | Should -Be '0.9.0'
        }

        It 'extracts the version from longer output' {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryCli { 'foundry 0.14.0+abc123' }
            (Get-FoundryVersion -ByPassCache).Version | Should -Be '0.14.0'
        }

        It 'caches the result' {
            $null = Get-FoundryVersion -ByPassCache
            $null = Get-FoundryVersion
            Should -Invoke Invoke-FoundryCli -ModuleName PwshLocalFoundry -Times 1 -Exactly
        }
    }

    Context 'When CLI is missing' {
        BeforeAll {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryCli {
                throw [System.IO.FileNotFoundException] 'Foundry CLI not found.'
            }
        }

        It 'reports SDK mode instead of throwing' {
            $result = Get-FoundryVersion -ByPassCache
            $result.Source  | Should -Be 'SDK'
            $result.Version | Should -BeNullOrEmpty
        }
    }

    Context 'When the CLI fails' {
        It 'does not mistake a CLI failure for SDK mode' {
            Mock -ModuleName PwshLocalFoundry Invoke-FoundryCli { throw 'Foundry CLI exited 1' }
            { Get-FoundryVersion -ByPassCache } | Should -Throw '*exited 1*'
        }
    }
}
