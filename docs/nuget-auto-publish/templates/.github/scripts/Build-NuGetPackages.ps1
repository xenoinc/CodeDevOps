<#
.SYNOPSIS
  Builds, tests, and packs the projects configured for NuGet publishing.

.DESCRIPTION
  Reads project paths and optional build environment settings from
  .github/nuget-publish.psd1. Runs the optional preparation script, builds
  the Release solution with the SDK in
  global.json, runs the listed test projects, and packs the listed projects
  at the requested package version. The script stops on a build, test, or
  pack error and checks that each configured project produced a package.

.PARAMETER PackageVersion
  Four-part version to stamp on all packages. Add -pre for a prerelease.
  The publishing workflow supplies the version calculated for the merged PR.

.PARAMETER OutputDirectory
  Where to write the packages. Defaults to nuget-artifacts in the repo
  root. Choose a folder with no existing .nupkg files.

.EXAMPLE
  ./.github/scripts/Build-NuGetPackages.ps1 -PackageVersion '1.5.1.14-pre'

  Builds, tests, and writes packages to nuget-artifacts for local inspection.

.NOTES
  Requires PowerShell 7 and the .NET SDKs configured for the repository.
  The script creates local .nupkg files. GitHub Actions uploads them in the
  separate publish job.
#>

[CmdletBinding()]
param(
  [Parameter(Mandatory)]
  [ValidatePattern('^[0-9]+(?:\.[0-9]+){3}(?:-pre)?$')]
  [string] $PackageVersion,

  [string] $OutputDirectory
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true

# Read the repo-specific project list using paths relative to the repo root.
$repositoryRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../..')).Path
$config = Import-PowerShellDataFile -LiteralPath (Join-Path $repositoryRoot '.github/nuget-publish.psd1')
if (!$config.PackProjects) {
  throw 'List at least one project in PackProjects in .github/nuget-publish.psd1.'
}

# Start with a package-free output folder so stale packages cannot be picked up.
if (!$OutputDirectory) {
  $OutputDirectory = Join-Path $repositoryRoot 'nuget-artifacts'
}

$OutputDirectory = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory)
New-Item -Path $OutputDirectory -ItemType Directory -Force | Out-Null
if (Get-ChildItem -LiteralPath $OutputDirectory -Filter '*.nupkg' -File) {
  throw "Choose an output directory without NuGet packages: $OutputDirectory"
}

$sdkFile = (Resolve-Path -LiteralPath (Join-Path $repositoryRoot $config.GlobalJson)).Path
$solution = (Resolve-Path -LiteralPath (Join-Path $repositoryRoot $config.Solution)).Path
$buildOptions = @('--configuration', 'Release', '--verbosity', 'minimal', '-m:1', "-p:PackageVersion=$PackageVersion")

$previousEnvironment = @{}
Push-Location -LiteralPath $repositoryRoot
try {
  # Apply repo-specific settings for this build without changing the caller's shell.
  foreach ($name in $config.BuildEnvironment.Keys) {
    $previousEnvironment[$name] = [Environment]::GetEnvironmentVariable($name)
    [Environment]::SetEnvironmentVariable($name, [string] $config.BuildEnvironment[$name])
  }

  if ($config.PrepareScript) {
    & (Join-Path $repositoryRoot $config.PrepareScript)
  }

  # The .NET CLI reads global.json from the current directory or its parents.
  Set-Location -LiteralPath (Split-Path -Parent $sdkFile)
  dotnet build $solution @buildOptions
  # Reuse the Release build for every configured test project.
  foreach ($project in $config.TestProjects) {
    dotnet test (Join-Path $repositoryRoot $project) --no-build --no-restore @buildOptions
  }
  # Pack only the projects listed for distribution.
  foreach ($project in $config.PackProjects) {
    dotnet pack (Join-Path $repositoryRoot $project) --no-build --no-restore --output $OutputDirectory @buildOptions
  }
} finally {
  Pop-Location
  foreach ($name in $previousEnvironment.Keys) {
    if ($null -eq $previousEnvironment[$name]) {
      [Environment]::SetEnvironmentVariable($name, [NullString]::Value)
    } else {
      [Environment]::SetEnvironmentVariable($name, $previousEnvironment[$name])
    }
  }
}

# Check that every configured package was produced at the requested version.
$packages = @(Get-ChildItem -LiteralPath $OutputDirectory -Filter "*.$PackageVersion.nupkg" -File)
if ($packages.Count -ne $config.PackProjects.Count) {
  throw "Expected $($config.PackProjects.Count) packages at version $PackageVersion and found $($packages.Count)."
}
