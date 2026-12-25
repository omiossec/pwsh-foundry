#Requires -Modules @{ ModuleName='Pester'; ModuleVersion='5.0' }

BeforeAll {
    Import-Module "$PSScriptRoot/../src/PwshLocalFoundry/PwshLocalFoundry.psd1" -Force
}

Describe 'Stop-FoundryWebServer' {

    Context 'No server is tracked' {
        BeforeAll {
            InModuleScope PwshLocalFoundry { $script:FoundryWebServerProcess = $null }
        }

        It 'emits a warning and does not throw' {
            { Stop-FoundryWebServer -WarningAction SilentlyContinue } | Should -Not -Throw
        }
    }

    Context 'Server process has already exited' {
        BeforeAll {
            InModuleScope PwshLocalFoundry {
                # Use a process that has definitely exited
                $p = Start-Process -FilePath 'cmd' -ArgumentList '/c exit 0' -PassThru -WindowStyle Hidden
                $p.WaitForExit(3000) | Out-Null
                $script:FoundryWebServerProcess  = $p
                $script:FoundryWebServerEndpoint = 'http://127.0.0.1:52495/v1'
                $script:FoundryWebServerModelId  = 'test-model'
                $script:FoundryWebServerTempDir  = $null
            }
        }

        It 'does not throw' {
            { Stop-FoundryWebServer } | Should -Not -Throw
        }

        It 'clears module state after stop' {
            $endpoint = InModuleScope PwshLocalFoundry { $script:FoundryWebServerEndpoint }
            $endpoint | Should -BeNullOrEmpty
        }
    }

    Context '-WhatIf' {
        AfterAll {
            InModuleScope PwshLocalFoundry {
                $script:FoundryWebServerProcess  = $null
                $script:FoundryWebServerEndpoint = $null
            }
        }

        It 'keeps the tracked server' {
            InModuleScope PwshLocalFoundry {
                $p = Start-Process -FilePath 'cmd' -ArgumentList '/c exit 0' -PassThru -WindowStyle Hidden
                $p.WaitForExit(3000) | Out-Null
                $script:FoundryWebServerProcess  = $p
                $script:FoundryWebServerEndpoint = 'http://127.0.0.1:52495/v1'
            }
            Stop-FoundryWebServer -WhatIf
            InModuleScope PwshLocalFoundry { $script:FoundryWebServerEndpoint } |
                Should -Be 'http://127.0.0.1:52495/v1'
        }
    }

    Context 'Clears all module state variables' {
        BeforeAll {
            InModuleScope PwshLocalFoundry {
                $p = Start-Process -FilePath 'cmd' -ArgumentList '/c exit 0' -PassThru -WindowStyle Hidden
                $p.WaitForExit(3000) | Out-Null
                $script:FoundryWebServerProcess  = $p
                $script:FoundryWebServerEndpoint = 'http://127.0.0.1:52495/v1'
                $script:FoundryWebServerModelId  = 'some-model'
                # Non-existent path — avoids Remove-Item touching real directories
                $script:FoundryWebServerTempDir  = Join-Path ([System.IO.Path]::GetTempPath()) "FoundryTest_$(New-Guid)"
            }
            Stop-FoundryWebServer
        }

        It 'clears FoundryWebServerProcess' {
            InModuleScope PwshLocalFoundry { $script:FoundryWebServerProcess } | Should -BeNullOrEmpty
        }

        It 'clears FoundryWebServerEndpoint' {
            InModuleScope PwshLocalFoundry { $script:FoundryWebServerEndpoint } | Should -BeNullOrEmpty
        }

        It 'clears FoundryWebServerModelId' {
            InModuleScope PwshLocalFoundry { $script:FoundryWebServerModelId } | Should -BeNullOrEmpty
        }

        It 'clears FoundryWebServerTempDir' {
            InModuleScope PwshLocalFoundry { $script:FoundryWebServerTempDir } | Should -BeNullOrEmpty
        }
    }
}
