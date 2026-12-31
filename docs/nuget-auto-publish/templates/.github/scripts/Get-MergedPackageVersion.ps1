<#
.SYNOPSIS
  Calculates the NuGet package version for a merged pull request.

.DESCRIPTION
  Finds the pull request that produced the current GitHub Actions commit.
  When the commit matches a merged pull request, the script reads
  NuGetBaseVersion from the props file named in .github/nuget-publish.psd1.
  It adds the workflow run number to the base revision, then applies the
  release label. Unlabeled releases get the -pre suffix.

  PR labels to `develop` (vMajor.Minor.Build.Revision):
  * `release:major`     Increments major, no suffix
  * `release:minor`     Increments minor, no suffix
  * `release:revision`  Increments revision, no suffix
  * (default)           Increments revision and produces "-pre" suffix

.EXAMPLE
  ./.github/scripts/Get-MergedPackageVersion.ps1

  In the workflow, run 1 with base 1.5.1.13 produces 1.5.1.14-pre.
  The release:revision label produces 1.5.1.14 for the same run.

.NOTES
  Run this script from GitHub Actions. GitHub supplies GITHUB_SHA,
  GITHUB_REPOSITORY, GITHUB_REF_NAME, GITHUB_RUN_NUMBER, and GITHUB_OUTPUT.
  GH_TOKEN lets the GitHub CLI read the matching pull request and its labels.

  The script writes package-version, global-json-file, and additional-sdks
  to GITHUB_OUTPUT. When no merged pull request matches, it leaves those
  outputs empty so the build and publish jobs are skipped.
#>

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true

$mergeCommit = $env:GITHUB_SHA
# Match the merge SHA so pushes unrelated to a merged PR do not publish.
# Retry briefly while GitHub links the new commit to the merged pull request.
for ($attempt = 1; $attempt -le 3; $attempt++) {
  $pullRequests = gh api --paginate --jq '.[]' "repos/$env:GITHUB_REPOSITORY/commits/$mergeCommit/pulls"
  $pullRequest = $pullRequests | ForEach-Object { ConvertFrom-Json -InputObject $_ } | Where-Object {
    $_.merged_at -and $_.base.ref -eq $env:GITHUB_REF_NAME -and $_.merge_commit_sha -eq $mergeCommit
  } | Select-Object -First 1

  if ($pullRequest) {
    break
  }
  if ($attempt -lt 3) {
    Start-Sleep -Seconds 5
  }
}

if (!$pullRequest) {
  Write-Host "No merged pull request into $env:GITHUB_REF_NAME matches $mergeCommit."
  return
}

# Read the shared base version and SDK settings from this repo.
$repositoryRoot = Join-Path $PSScriptRoot '../..'
$config = Import-PowerShellDataFile -LiteralPath (Join-Path $repositoryRoot '.github/nuget-publish.psd1')
[xml] $props = Get-Content -Raw -LiteralPath (Join-Path $repositoryRoot $config.VersionProps)
$baseVersion = $props.SelectSingleNode('/Project/PropertyGroup/NuGetBaseVersion').InnerText
if ($baseVersion -notmatch '^[0-9]+(?:\.[0-9]+){3}$') {
  throw "Expected a four-part NuGetBaseVersion in $($config.VersionProps)."
}

$current = [version] $baseVersion
$runNumber = [int] $env:GITHUB_RUN_NUMBER
if ($runNumber -lt 1) {
  throw 'Expected a positive GITHUB_RUN_NUMBER.'
}

# A rerun keeps the same run number. If several labels are present, major wins over minor, then revision.
$revision = $current.Revision + $runNumber
$labels = $pullRequest.labels.name
if ($labels -contains 'release:major')
{
  $packageVersion = "$($current.Major + 1).0.0.$revision"
}
elseif ($labels -contains 'release:minor')
{
  $packageVersion = "$($current.Major).$($current.Minor + 1).0.$revision"
}
else
{
  $packageVersion = "$($current.Major).$($current.Minor).$($current.Build).$revision"
  if ($labels -notcontains 'release:revision') {
    $packageVersion += '-pre'
  }
}

Write-Host "Package version $packageVersion for PR #$($pullRequest.number) at $mergeCommit"
# Pass the version and SDK settings to later jobs through GitHub Actions outputs.
$outputs = @(
  "package-version=$packageVersion"
  "global-json-file=$($config.GlobalJson)"
  'additional-sdks<<END_SDKS'
  foreach ($sdk in $config.AdditionalSdks) {
    $sdk
  }
  'END_SDKS'
)
Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value $outputs
