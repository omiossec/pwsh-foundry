# Publishing PwshLocalFoundry

Releases are driven by a git tag. Pushing `vX.Y.Z` runs
[`.github/workflows/release.yml`](../.github/workflows/release.yml):

| Job | What it does | Runs for |
|---|---|---|
| `build` | checks the tag against the manifest and changelog, then `build.ps1 -Task All` | every tag |
| `publish` | `build.ps1 -Task Publish` to the PowerShell Gallery | stable tags only |
| `release` | GitHub release with the `.zip`, `.nupkg` and changelog notes | every tag, unless `publish` failed |

**A version published to the Gallery cannot be replaced or deleted.** You can only unlist it, and the version
number stays used. Fix mistakes by releasing the next patch version.

## One-time setup

### 1. PowerShell Gallery API key

1. Sign in at <https://www.powershellgallery.com> with a Microsoft account.
2. Open **API Keys** in your account menu, then **Create**.
3. Set the scope to **Push new packages and package versions**, the glob pattern to `PwshLocalFoundry`, and an
   expiry date.
4. Copy the key. It is shown only once.

### 2. GitHub environment and secret

1. In the repository: **Settings → Environments → New environment**, named `psgallery`.
2. Add yourself under **Required reviewers**, so each publish waits for your approval. Availability depends on
   the repository visibility and your GitHub plan.
3. Under **Deployment branches and tags**, choose **Selected branches and tags** and add the tag rule `v*`.
4. Add an **environment secret** named `PSGALLERY_API_KEY` with the key.

## Before the first release

CI and the release workflow both stop on any PSScriptAnalyzer warning or failing test. Check locally:

```powershell
./build/build.ps1 -Task All
```

The runners do not have Foundry Local installed: unit tests must mock every call to the CLI and the service.

## Releasing a version

1. **Branch** from an up-to-date `main`, for example `release/0.3.0`.
2. **Set the version** in `src/PwshLocalFoundry/PwshLocalFoundry.psd1` (`ModuleVersion = '0.3.0'`). It must be higher
   than the last tag (`git tag --sort=-v:refname`).
3. **Update `CHANGELOG.md`**: rename `[Unreleased]` to `[0.3.0] - YYYY-MM-DD`, add an empty `[Unreleased]`
   above it, and update the links at the bottom. The workflow fails if the section is missing or empty.
4. **Check** the build:

   ```powershell
   ./build/build.ps1 -Task All
   Import-Module ./build/output/PwshLocalFoundry/PwshLocalFoundry.psd1 -Force
   Get-Command -Module PwshLocalFoundry
   ```

5. **Merge** through a pull request.
6. **Tag** the merge commit on `main` and push the tag:

   ```powershell
   git switch main
   git pull
   git tag -a v0.3.0 -m 'PwshLocalFoundry 0.3.0'
   git push origin v0.3.0
   ```

7. **Approve** the `psgallery` deployment in the Actions run, if you set required reviewers.
8. **Verify**. The Gallery can take some minutes to index a new version.

   ```powershell
   Find-PSResource -Name PwshLocalFoundry -Repository PSGallery
   Install-PSResource -Name PwshLocalFoundry -Repository PSGallery
   ```

## Pre-releases

Set the label in the manifest, under `PrivateData.PSData`, and use the same suffix in the tag and changelog:

```powershell
ModuleVersion = '0.3.0'
# ...
Prerelease = 'alpha1'      # tag: v0.3.0-alpha1
```

The label may contain only letters and digits. A pre-release gets a GitHub pre-release and is **not** sent to
the Gallery. Remove or comment out `Prerelease` before the stable release.

## Publishing by hand

Use this only if GitHub Actions is unavailable. Run it from a clean checkout of the release tag.

```powershell
$key = Read-Host -AsSecureString 'PowerShell Gallery API key'
./build/build.ps1 -Task All, Publish -NuGetApiKey $key
```

To rehearse without touching the Gallery, publish to a local folder repository:

```powershell
$feed = Join-Path ([IO.Path]::GetTempPath()) 'pwshfoundry-feed'
$null = New-Item -ItemType Directory $feed -Force
Register-PSResourceRepository -Name LocalRehearsal -Uri $feed -Trusted
$key = ConvertTo-SecureString 'unused' -AsPlainText -Force
./build/build.ps1 -Task Build, Verify, Publish -Repository LocalRehearsal -NuGetApiKey $key
Find-PSResource -Name PwshLocalFoundry -Repository LocalRehearsal
Unregister-PSResourceRepository -Name LocalRehearsal
```

## Troubleshooting

| Symptom | Fix |
|---|---|
| `Tag 'vX' does not match the manifest version` | The manifest was not updated, or the tag is on the wrong commit. Delete the tag (below) and tag again. |
| `CHANGELOG.md has no '## [X]' section` | Add the section, merge, and tag again. |
| Analyze or Test fails | Fix on a branch, merge, and tag again. Nothing was published. |
| `The PSGALLERY_API_KEY secret is not set` | Add the secret to the `psgallery` environment, then **Re-run failed jobs**. |
| Publish returns 403 | The key has expired or its scope does not cover `PwshLocalFoundry`. Replace it and re-run. |
| Publish says the version already exists | Release the next patch version. |
| `release` fails after `publish` succeeded | **Re-run failed jobs**. Do not re-run all jobs: publishing the same version again fails. |

To delete a tag, **only if nothing was published for it**:

```powershell
git tag -d v0.3.0
git push origin :refs/tags/v0.3.0
```
