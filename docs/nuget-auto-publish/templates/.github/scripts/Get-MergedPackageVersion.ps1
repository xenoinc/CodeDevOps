<#
.SYNOPSIS
  Calculates the build version for a pull request merged into develop.

.DESCRIPTION
  Finds the pull request that produced the current GitHub Actions commit.
  When the commit matches a merged pull request, the script reads
  NuGetBaseVersion from the props file named in .github/nuget-publish.psd1.
  It adds the number of PRs merged into develop through this commit to the
  base revision. RevisionBaselineCommit, if set, marks where counting
  starts. It then applies the release label or the default -pre suffix.

  PR labels to `develop` (vMajor.Minor.Build.Revision):
  * `release:major`     Increments major, no suffix
  * `release:minor`     Increments minor, no suffix
  * `release:revision`  Increments revision, no suffix
  * (default)           Increments revision and produces "-pre" suffix

.EXAMPLE
  ./.github/scripts/Get-MergedPackageVersion.ps1

  With base 1.5.1.13, the first merge after the baseline produces 1.5.1.14-pre.
  The release:revision label produces 1.5.1.14 for that merge.

.NOTES
  Run this script from GitHub Actions. GitHub supplies GITHUB_SHA,
  GITHUB_REPOSITORY, GITHUB_REF_NAME, and GITHUB_OUTPUT. GH_TOKEN lets the
  GitHub CLI read pull requests and their labels. The checkout needs full
  Git history so the script can count only merges on develop.

  The script writes the build version, SDK settings, and job switches to
  GITHUB_OUTPUT. When no merged PR matches, the outputs stay empty.
#>

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true

$mergeCommit = $env:GITHUB_SHA
if ($env:GITHUB_REF_NAME -ne 'develop') {
  return
}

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
$publishNuGet = $config.PublishNuGet ?? $true
$saveGitTag = $config.SaveGitTag ?? $false
if ($publishNuGet -isnot [bool] -or $saveGitTag -isnot [bool]) {
  throw 'Set PublishNuGet and SaveGitTag to $true or $false in .github/nuget-publish.psd1.'
}

[xml] $props = Get-Content -Raw -LiteralPath (Join-Path $repositoryRoot $config.VersionProps)
$baseVersion = $props.SelectSingleNode('/Project/PropertyGroup/NuGetBaseVersion').InnerText
if ($baseVersion -notmatch '^[0-9]+(?:\.[0-9]+){3}$') {
  throw "Expected a four-part NuGetBaseVersion in $($config.VersionProps)."
}

$current = [version] $baseVersion
# First-parent history follows develop itself and excludes commits inside PR branches.
$history = @(git -C $repositoryRoot rev-list --first-parent $mergeCommit)
if ($config.RevisionBaselineCommit) {
  $baseline = [string] $config.RevisionBaselineCommit
  if ($baseline -notmatch '^[a-f0-9]{40}$') {
    throw 'RevisionBaselineCommit must be the full SHA of a commit on develop.'
  }

  $baselineIndex = [array]::IndexOf($history, $baseline.ToLowerInvariant())
  if ($baselineIndex -lt 1) {
    throw 'RevisionBaselineCommit must precede this PR merge in the first-parent history of develop.'
  }
  $history = $history[0..($baselineIndex - 1)]
}

# Count actual merged PRs in this commit's history. Later runs and direct pushes have no effect.
$developCommits = [System.Collections.Generic.HashSet[string]]::new([string[]] $history)
$mergedCommits = gh api --paginate --jq '.[] | select(.merged_at and .merge_commit_sha) | .merge_commit_sha' `
  "repos/$env:GITHUB_REPOSITORY/pulls?state=closed&base=develop&per_page=100"
$mergesToCount = @($mergedCommits | Where-Object { $developCommits.Contains($_) } | Sort-Object -Unique)
if ($mergeCommit -notin $mergesToCount) {
  throw 'GitHub has not listed the current merge in develop yet. Rerun the job to retry the count.'
}
$revision = $current.Revision + $mergesToCount.Count

# If several labels are present, major wins over minor, then revision.
$labels = $pullRequest.labels.name
if ($labels -contains 'release:major')
{
  $buildVersion = "$($current.Major + 1).0.0.$revision"
}
elseif ($labels -contains 'release:minor')
{
  $buildVersion = "$($current.Major).$($current.Minor + 1).0.$revision"
}
else
{
  $buildVersion = "$($current.Major).$($current.Minor).$($current.Build).$revision"
  if ($labels -notcontains 'release:revision') {
    $buildVersion += '-pre'
  }
}

Write-Host "Build version $buildVersion for PR #$($pullRequest.number) at $mergeCommit"

# Pass the version and SDK settings to later workflow steps.
$outputs = @(
  "build-version=$buildVersion"
  "publish-nuget=$($publishNuGet.ToString().ToLowerInvariant())"
  "save-git-tag=$($saveGitTag.ToString().ToLowerInvariant())"
  "global-json-file=$($config.GlobalJson)"
  'additional-sdks<<END_SDKS'
  foreach ($sdk in $config.AdditionalSdks) {
    $sdk
  }
  'END_SDKS'
)

Add-Content -LiteralPath $env:GITHUB_OUTPUT -Value $outputs

