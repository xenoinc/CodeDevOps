#requires -Version 7.4

<#
.SYNOPSIS
  Installs the shared GitHub auto-publish workflow in a .NET repository.

.DESCRIPTION
  Copies the workflow and both shared scripts byte for byte. Reads the
  target's solution and project settings to fill in its PowerShell data file.
  Existing configuration is kept unless settings are explicitly supplied.

.PARAMETER RepositoryPath
  Path inside the Git repository to install into. Defaults to this directory.

.PARAMETER Settings
  Configuration overrides, such as Solution, PublishNuGet, or SaveGitTag.
  Paths are relative to the repository root.

.PARAMETER Force
  Replace existing shared files that differ from the template.

.EXAMPLE
  devops -get gitautopub -GitAutoPublishSettings @{ PublishNuGet = $false; SaveGitTag = $true }
#>

[CmdletBinding()]
param(
  [string] $RepositoryPath = (Get-Location).Path,
  [hashtable] $Settings = @{},
  [switch] $Force
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true

$repoRoot = (Resolve-Path -LiteralPath (git -C $RepositoryPath rev-parse --show-toplevel)).Path
$configFile = '.github/nuget-publish-config.psd1'
$configPath = Join-Path $repoRoot $configFile
$templatePath = Join-Path $PSScriptRoot $configFile
$template = Import-PowerShellDataFile -LiteralPath $templatePath
$sharedFiles = @(
  '.github/workflows/publish-nuget.yml'
  '.github/scripts/Get-MergedPackageVersion.ps1'
  '.github/scripts/Build-NuGetPackages.ps1'
)

# Convert configured paths to repo-relative paths that work on Windows and Linux.
function Get-RelativeRepoPath([string] $Path) {
  $absolute = [IO.Path]::GetFullPath($Path, $repoRoot)
  $relative = [IO.Path]::GetRelativePath($repoRoot, $absolute).Replace('\', '/')
  if ($relative -match '^\.\.(?:/|$)' -or [IO.Path]::IsPathRooted($relative)) {
    throw "The path must be inside the target repository: $Path"
  }
  return $relative
}

# Find build files in the solution directory or one of its parent directories.
function Find-BuildFile([string] $Directory, [string] $Name) {
  while ($true) {
    $candidate = Join-Path $Directory $Name
    if (Test-Path -LiteralPath $candidate -PathType Leaf) {
      return Get-RelativeRepoPath $candidate
    }
    if ($Directory -eq $repoRoot) {
      return $Name
    }
    $Directory = Split-Path -Parent $Directory
  }
}

# Emit PowerShell data literals and escape apostrophes in strings and paths.
function Format-ConfigValue($Value) {
  if ($Value -is [bool]) {
    return '$' + $Value.ToString().ToLowerInvariant()
  }
  if ($Value -is [System.Collections.IDictionary]) {
    $fields = foreach ($name in ($Value.Keys | Sort-Object)) {
      "$(Format-ConfigValue $name) = $(Format-ConfigValue $Value[$name])"
    }
    return '@{' + ($fields -join '; ') + '}'
  }
  if ($Value -is [array]) {
    $items = foreach ($item in $Value) { Format-ConfigValue $item }
    return '@(' + ($items -join ', ') + ')'
  }
  return "'" + ([string] $Value).Replace("'", "''") + "'"
}

# Check the managed paths before writing anything, including on a reinstall.
foreach ($relative in (@('.github', '.github/workflows', '.github/scripts', $configFile) + $sharedFiles)) {
  $item = Get-Item -LiteralPath (Join-Path $repoRoot $relative) -Force -ErrorAction SilentlyContinue
  $expectsDirectory = $relative -in @('.github', '.github/workflows', '.github/scripts')
  if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint -or $item.PSIsContainer -ne $expectsDirectory)) {
    throw "Unexpected file, directory, or link at $($item.FullName)."
  }
}
foreach ($file in $sharedFiles) {
  $from = Join-Path $PSScriptRoot $file
  $to = Join-Path $repoRoot $file
  $sourceHash = (Get-FileHash -LiteralPath $from).Hash
  if (!$Force -and (Test-Path -LiteralPath $to) -and (Get-FileHash -LiteralPath $to).Hash -ne $sourceHash) {
    throw "$file already differs from the shared template. Review it, then rerun with -Force to replace it."
  }
}

$existingConfig = Test-Path -LiteralPath $configPath
$legacyPath = Join-Path $repoRoot '.github/nuget-publish.psd1'
$config = @{}
if ($existingConfig) {
  $config = Import-PowerShellDataFile -LiteralPath $configPath
} elseif (Test-Path -LiteralPath $legacyPath -PathType Leaf) {
  $config = Import-PowerShellDataFile -LiteralPath $legacyPath
}
foreach ($key in $Settings.Keys) {
  if (!$template.ContainsKey($key)) {
    throw "Unknown GitAutoPublish setting: $key"
  }
  $config[$key] = $Settings[$key]
}
foreach ($key in 'PublishNuGet', 'SaveGitTag') {
  if ($config.ContainsKey($key) -and $config[$key] -isnot [bool]) {
    throw ('Set {0} to $true or $false.' -f $key)
  }
}

if (!$existingConfig -or $Settings.Count) {
  if (!$config.Solution) {
    $repoFiles = @(git -C $repoRoot -c core.quotepath=false ls-files --cached --others --exclude-standard | Sort-Object -Unique)
    $entries = @($repoFiles | Where-Object { $_ -match '\.slnx?$' })
    if (!$entries) {
      $entries = @($repoFiles | Where-Object { $_ -match '\.(cs|fs|vb)proj$' })
    }
    $nearest = @($entries | Group-Object { ($_ -split '/').Count } | Sort-Object { [int] $_.Name } | Select-Object -First 1 -ExpandProperty Group)
    if ($nearest.Count -ne 1) {
      throw 'No single build entry was found. Set Solution in -GitAutoPublishSettings to the solution or project to build.'
    }
    $config.Solution = $nearest[0]
  }

  $config.Solution = Get-RelativeRepoPath $config.Solution
  $entryPath = (Resolve-Path -LiteralPath (Join-Path $repoRoot $config.Solution)).Path
  $entryDirectory = Split-Path -Parent $entryPath
  foreach ($setting in @(@('GlobalJson', 'global.json'), @('VersionProps', 'Directory.Build.props'))) {
    $key, $name = $setting
    $config[$key] = if ($config[$key]) { Get-RelativeRepoPath $config[$key] } else { Find-BuildFile $entryDirectory $name }
  }

  # Discover projects in the selected solution and evaluate their Release properties.
  $projectSettings = @()
  if (!$config.ContainsKey('TestProjects') -or !$config.ContainsKey('AdditionalSdks') -or
      ($config.PublishNuGet -ne $false -and !$config.ContainsKey('PackProjects'))) {
    Push-Location -LiteralPath $entryDirectory
    try {
      $projects = if ($entryPath -match '\.slnx?$') {
        dotnet sln $entryPath list | Where-Object { $_ -match '\.(cs|fs|vb)proj\s*$' }
      } else {
        $entryPath
      }

      $projectSettings = foreach ($project in $projects) {
        $projectPath = [IO.Path]::GetFullPath($project.Trim(), $entryDirectory)
        $relative = Get-RelativeRepoPath $projectPath
        $properties = dotnet msbuild $projectPath -nologo -p:Configuration=Release `
          '-getProperty:IsTestProject,IsTestingPlatformApplication,IsPackable,PackAsTool,GeneratePackageOnBuild,PackageLicenseFile,PackageLicenseExpression,PackageReadmeFile,TargetFramework,TargetFrameworks' |
          Out-String | ConvertFrom-Json
        $values = $properties.Properties
        $projectText = Get-Content -Raw -LiteralPath $projectPath
        $isTest = $values.IsTestProject -eq 'true' -or $values.IsTestingPlatformApplication -eq 'true' -or
          $projectText -match '<PackageReference\s+[^>]*(?:Microsoft\.NET\.Test\.Sdk|Microsoft\.Testing\.Platform\.MSBuild)'
        $hasPackageSettings = $values.PackAsTool -eq 'true' -or $values.GeneratePackageOnBuild -eq 'true' -or
          $values.PackageLicenseFile -or $values.PackageLicenseExpression -or $values.PackageReadmeFile -or
          $projectText -match '<PackageId[\s>]|<IsPackable>\s*true\s*</IsPackable>'
        [pscustomobject]@{
          Path = $relative
          IsTest = $isTest
          IsPackage = !$isTest -and $values.IsPackable -eq 'true' -and $hasPackageSettings
          Frameworks = $values.TargetFramework + ';' + $values.TargetFrameworks
        }
      }
    } finally {
      Pop-Location
    }
  }

  if (!$config.ContainsKey('TestProjects')) {
    $config.TestProjects = @($projectSettings | Where-Object IsTest | ForEach-Object Path)
  }
  if (!$config.ContainsKey('PackProjects')) {
    $config.PackProjects = @()
    if ($config.PublishNuGet -ne $false) {
      $config.PackProjects = @($projectSettings | Where-Object IsPackage | ForEach-Object Path)
    }
  }
  if (!$config.ContainsKey('PublishNuGet')) {
    $config.PublishNuGet = $config.PackProjects.Count -gt 0
  }

  foreach ($key in 'TestProjects', 'PackProjects') {
    $config[$key] = @(foreach ($project in $config[$key]) { Get-RelativeRepoPath $project })
  }
  if ($config.PublishNuGet -and !$config.PackProjects) {
    throw 'PublishNuGet is enabled. List the packable projects in -GitAutoPublishSettings @{ PackProjects = @(...) }.'
  }

  if (!$config.ContainsKey('AdditionalSdks')) {
    $sdkPath = Join-Path $repoRoot $config.GlobalJson
    $sdkVersion = if (Test-Path -LiteralPath $sdkPath) { (Get-Content -Raw -LiteralPath $sdkPath | ConvertFrom-Json).sdk.version }
    $pinnedRuntime = if ($sdkVersion -match '^(\d+\.\d+)\.') { $Matches[1] }
    $config.AdditionalSdks = @(foreach ($project in $projectSettings | Where-Object { $_.Path -in $config.TestProjects }) {
      foreach ($framework in $project.Frameworks -split ';') {
        if ($framework -match '^net(\d+\.\d+)(?:-|$)' -and $Matches[1] -ne $pinnedRuntime) {
          "$($Matches[1]).x"
        }
      }
    }) | Sort-Object -Unique
    $config.AdditionalSdks = @($config.AdditionalSdks | Where-Object { $_ })
  }

  if (!$config.ContainsKey('RevisionBaselineCommit')) {
    $refs = git -C $repoRoot for-each-ref '--format=%(refname) %(objectname)' refs/remotes/origin/develop refs/heads/develop
    $baseline = $refs | Where-Object { $_ -like 'refs/remotes/origin/develop *' } | Select-Object -First 1
    if (!$baseline) { $baseline = $refs | Where-Object { $_ -like 'refs/heads/develop *' } | Select-Object -First 1 }
    $config.RevisionBaselineCommit = if ($baseline) { ($baseline -split ' ')[-1] } else { '' }
  }

  if ($config.PrepareScript) { $config.PrepareScript = Get-RelativeRepoPath $config.PrepareScript }

  # Replace only data values, preserving the explanations in the config template.
  $text = Get-Content -Raw -LiteralPath $templatePath
  $ast = [System.Management.Automation.Language.Parser]::ParseInput($text, [ref] $null, [ref] $null)
  $table = $ast.Find({ param($node) $node -is [System.Management.Automation.Language.HashtableAst] }, $true)
  foreach ($pair in $table.KeyValuePairs | Sort-Object { $_.Item2.Extent.StartOffset } -Descending) {
    $key = $pair.Item1.Value
    if ($config.ContainsKey($key)) {
      $extent = $pair.Item2.Extent
      $text = $text.Remove($extent.StartOffset, $extent.EndOffset - $extent.StartOffset).Insert($extent.StartOffset, (Format-ConfigValue $config[$key]))
    }
  }
}

foreach ($file in $sharedFiles) {
  $to = Join-Path $repoRoot $file
  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $to) | Out-Null
  Copy-Item -LiteralPath (Join-Path $PSScriptRoot $file) -Destination $to
}
if (!$existingConfig -or $Settings.Count) {
  [IO.File]::WriteAllText($configPath, $text)
}

$sdkPath = Join-Path $repoRoot $config.GlobalJson
if (!(Test-Path -LiteralPath $sdkPath -PathType Leaf) -or !(Get-Content -Raw -LiteralPath $sdkPath | ConvertFrom-Json).sdk.version) {
  Write-Warning "Pin the build SDK in $($config.GlobalJson) before running the workflow."
}
$propsPath = Join-Path $repoRoot $config.VersionProps
if (!(Test-Path -LiteralPath $propsPath -PathType Leaf) -or !(Select-String -LiteralPath $propsPath -Pattern '<NuGetBaseVersion>\d+\.\d+\.\d+\.\d+</NuGetBaseVersion>' -Quiet)) {
  Write-Warning "Add a four-part NuGetBaseVersion to $($config.VersionProps) before running the workflow."
}
Write-Output "Installed GitHub auto-publish in $repoRoot. Review $configFile before merging it."
