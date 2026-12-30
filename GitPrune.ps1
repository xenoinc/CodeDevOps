<#
  Git commandline helpers for PowerShell
  Author: Damian Suess
  Revision: 3 - 2026-11-26

  Usage:
    GitPrune                ; Fetch, prune, and delete local names missing from origin
    GitPrune -Sync          ; Only delete locals whose configured upstream is gone
    GitPrune -All           ; Same as default
    GitPrune -WhatIf        ; Preview local branch deletion
    GitPrune -Force         ; Also delete unmerged local branches without prompting
    GitPrune -Remote upstream ; Compare against another remote

  Notes:
    - Remote defaults to `origin`. No branches are deleted on the server.
    - Default cleanup compares branch names on the selected remote,
      including branches with no upstream. Names are case-sensitive.
    - Branches checked out in any worktree are skipped.
    - Deletion uses git branch -d; Force uses git branch -D.
    - Failed deletions are listed after the first pass, then offered for retry.
      Answer Yes to force-delete, No to keep, or Quit to stop the remaining prompts.
    - WhatIf still fetches and prunes remote-tracking refs, but deletes no locals.
    - A failed fetch stops local branch cleanup.

  Change Log:
    2026-11-26 - 0.3 - Automatically clean up locals whose upstream was pruned
    2026-11-01 - 0.2 - Added All, Remote, Force, and WhatIf support
    2019-03-21 - 0.1 - Created
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
  [switch] $Sync,
  [switch] $All = (-not $Sync),
  [ValidateNotNullOrEmpty()]
  [string] $Remote = 'origin',
  [switch] $Force
)

$ErrorActionPreference = 'Stop'

# Capture expected Git failures without terminating when native errors are enabled.
function Invoke-GitPruneBranchDelete {
  param([string] $Branch, [string] $DeleteOption)

  $ErrorActionPreference = 'Continue'
  $PSNativeCommandUseErrorActionPreference = $false
  $messages = @(git branch $DeleteOption -- $Branch 2>&1)
  $exitCode = $LASTEXITCODE
  [pscustomobject]@{ ExitCode = $exitCode; Messages = $messages }
}

$remotes = @(git remote)
if ($LASTEXITCODE -ne 0) { throw 'Cannot enumerate remotes. Run this script inside a Git repository.' }
if ($remotes -cnotcontains $Remote) { throw "Remote '$Remote' is not configured in this repository." }

# Fetch first; a failed fetch must never lead to local deletion.
git fetch --prune -- $Remote
if ($LASTEXITCODE -ne 0) {
  throw "Fetch/prune failed for '$Remote'; no local branches were deleted."
}

$remotePrefix = "refs/remotes/$Remote/"
$remoteRefs = @(git for-each-ref '--format=%(refname)' refs/remotes/)

if ($LASTEXITCODE -ne 0) {
  throw 'Cannot enumerate remote-tracking branches.'
}

$remoteNames = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
$remoteRefSet = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)

foreach ($ref in $remoteRefs)
{
  if ($ref.StartsWith($remotePrefix, [StringComparison]::Ordinal))
  {
    [void] $remoteRefSet.Add($ref)
    [void] $remoteNames.Add($ref.Substring($remotePrefix.Length))
  }
}

# Ref fields avoid parsing localized, decorated output from git branch -vv.
$localRefs = @(git for-each-ref '--format=%(refname:strip=2)%09%(upstream)%09%(worktreepath)' refs/heads/)
if ($LASTEXITCODE -ne 0) { throw 'Cannot enumerate local branches.' }

$deleted = 0
$failed = @()
foreach ($line in $localRefs) {
  $branch, $upstream, $worktreePath = $line -split "`t", 3

  if ($All) {
    $candidate = -not $remoteNames.Contains($branch)
  } else {
    $candidate = (
      $upstream.StartsWith($remotePrefix, [StringComparison]::Ordinal) -and
      -not $remoteRefSet.Contains($upstream)
    )
  }

  if (-not $candidate) {
    continue
  }

  if ($worktreePath) {
    Write-Warning "Skipping '$branch': checked out in '$worktreePath'."
    continue
  }

  $deleteOption = '-d'
  $action = 'Delete local branch (git branch -d)'

  if ($Force)
  {
    $deleteOption = '-D'
    $action = 'Force-delete local branch, including unmerged commits (git branch -D)'
  }

  if ($PSCmdlet.ShouldProcess($branch, $action))
  {
    $result = Invoke-GitPruneBranchDelete -Branch $branch -DeleteOption $deleteOption
    if ($result.ExitCode -ne 0) {
      $failed += [pscustomobject]@{ Branch = $branch; Messages = $result.Messages; Deleted = $false }
    } else {
      $result.Messages | ForEach-Object { Write-Host $_ }
      $deleted++
    }
  }
}

# Keep Git's failure diagnostics together after all first-pass successes.
foreach ($failure in $failed) {
  Write-Warning "[FAILED] '$($failure.Branch)' could not be deleted."
  $failure.Messages | ForEach-Object { Write-Host "  $_" }
}

if ($failed.Count -gt 0 -and -not $Force) {
  foreach ($failure in $failed) {
    $branch = $failure.Branch
    do {
      $answer = Read-Host "Force-delete '$branch' with git branch -D (may discard unmerged commits)? [Y]es/[N]o/[Q]uit (default: No)"
      $answer = ([string] $answer).Trim()
      $validAnswer = $answer -match '^(?i:y|yes|n|no|q|quit)?$'
      if (-not $validAnswer) { Write-Host 'Please enter Yes, No, or Quit.' }
    } until ($validAnswer)

    if ($answer -match '^(?i:q|quit)$') { break }
    if ($answer -notmatch '^(?i:y|yes)$') { continue }

    if ($PSCmdlet.ShouldProcess($branch, 'Force-delete local branch, including unmerged commits (git branch -D)')) {
      $result = Invoke-GitPruneBranchDelete -Branch $branch -DeleteOption '-D'
      if ($result.ExitCode -ne 0) {
        Write-Warning "[FAILED] '$branch' could not be force-deleted."
        $result.Messages | ForEach-Object { Write-Host "  $_" }
      } else {
        $result.Messages | ForEach-Object { Write-Host $_ }
        $deleted++
        $failure.Deleted = $true
      }
    }
  }
}

Write-Host "Git prune completed. Deleted $deleted local branch(es)." -ForegroundColor Green
$remaining = @($failed | Where-Object { -not $_.Deleted } | Select-Object -ExpandProperty Branch)
if ($remaining.Count -gt 0) {
  Write-Warning "Kept branches that failed deletion: $($remaining -join ', ')."
}
