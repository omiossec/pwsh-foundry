# Changelog

All notable changes to PwshLocalFoundry are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the module uses
[Semantic Versioning](https://semver.org/).

Pre-releases (`-alpha`, `-beta`, …) are attached to a GitHub pre-release only. Stable versions are also
published to the PowerShell Gallery. See [doc/PUBLISHING.md](doc/PUBLISHING.md).

## [Unreleased]

## [0.3.0] - 2026-12-25

### Changed

- **Breaking:** the module is renamed from `PwshFoundry` to `PwshLocalFoundry`. Cmdlet names do not change.
  Output type names follow the module name (for example `PwshLocalFoundry.Response`).

### Added

- `New-FoundryResponse`, `Get-FoundryResponse`, `Get-FoundryResponseInputItem`, `Remove-FoundryResponse`.
- `Invoke-FoundryDecision` and `Invoke-FoundryRank`.
- `Start-FoundryWebServer` and `Stop-FoundryWebServer` support `-WhatIf` and `-Confirm`.
- Release workflow publishing stable versions to the PowerShell Gallery.

### Fixed

- `New-FoundryChat -User` is sent to the service again; the value was silently ignored.
- `Get-FoundryModelCache` no longer fails when the service returns no model.
- `Get-FoundryModelList` accepts a CLI response that is a plain array.
- A clear error is shown when the service port cannot be read from the CLI status output.
- When Foundry loads another variant than the requested model id, the module now warns and uses the loaded variant.

## [0.2.1] - 2026-09-15

Tagged before PowerShell Gallery publishing was set up.

[Unreleased]: https://github.com/omiossec/pwsh-foundry/compare/v0.3.0...HEAD
[0.3.0]: https://github.com/omiossec/pwsh-foundry/compare/v0.2.1...v0.3.0
[0.2.1]: https://github.com/omiossec/pwsh-foundry/releases/tag/v0.2.1
