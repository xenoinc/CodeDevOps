# Integration checks use disposable repositories; never the caller's branches.
$ErrorActionPreference = 'Stop'
$scriptPath = (Resolve-Path "$PSScriptRoot/../GitPrune.ps1").Path
$testRoot = Join-Path ([IO.Path]::GetTempPath()) ("GitPrune-tests-" + [guid]::NewGuid())
New-Item -ItemType Directory -Path $testRoot | Out-Null

function Invoke-TestGit {
  & git @args | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Test setup command failed: git $args" }
}

function Assert-Branch([string] $Name, [bool] $Exists) {
  $refs = @(git for-each-ref '--format=%(refname:strip=2)' refs/heads/)
  if ($LASTEXITCODE -ne 0) { throw 'Cannot inspect test branches.' }
  if (($refs -ccontains $Name) -ne $Exists) {
    throw "Branch '$Name': expected Exists=$Exists."
  }
}

function Assert-Fails([scriptblock] $Action) {
  $failed = $false
  try { & $Action } catch { $failed = $true }
  if (-not $failed) { throw 'Expected operation to fail.' }
}

# Supply answers only in these disposable tests; unexpected prompts fail the run.
$script:pruneAnswers = New-Object 'System.Collections.Generic.Queue[string]'
$answers = $script:pruneAnswers
Set-Item Function:Read-Host -Value ({
  param([string] $Prompt)
  if ($answers.Count -eq 0) { throw "Unexpected prompt: $Prompt" }
  $answers.Dequeue()
}.GetNewClosure())

Push-Location $testRoot
try {
  Invoke-TestGit init --bare remote.git
  Invoke-TestGit init --initial-branch=main local
  Set-Location local
  Invoke-TestGit config user.name 'GitPrune Test'
  Invoke-TestGit config user.email 'gitprune@example.invalid'
  Invoke-TestGit commit --allow-empty -m initial
  Invoke-TestGit remote add origin ../remote.git
  Invoke-TestGit push -u origin main
  Invoke-TestGit branch gone
  Invoke-TestGit push -u origin gone
  Invoke-TestGit branch --track gone-renamed origin/gone
  Invoke-TestGit branch fresh-gone
  Invoke-TestGit push -u origin fresh-gone
  Invoke-TestGit branch renamed
  Invoke-TestGit branch --set-upstream-to=origin/main renamed
  Invoke-TestGit branch feature/present
  Invoke-TestGit push origin feature/present
  Invoke-TestGit branch local-only
  Invoke-TestGit branch held
  Invoke-TestGit worktree add ../held held
  Invoke-TestGit remote add upstream ../remote.git
  Invoke-TestGit fetch upstream
  Invoke-TestGit branch other-remote
  Invoke-TestGit branch --set-upstream-to=upstream/main other-remote
  Invoke-TestGit checkout -b unmerged
  Invoke-TestGit commit --allow-empty -m unmerged
  Invoke-TestGit checkout main
  # Delete directly on the server so the next fetch really has refs to prune.
  Invoke-TestGit --git-dir=../remote.git update-ref -d refs/heads/gone

  & $scriptPath -WhatIf
  Assert-Branch gone $true
  Assert-Branch gone-renamed $true
  Assert-Branch local-only $true
  $goneRef = @(git for-each-ref '--format=%(refname)' refs/remotes/origin/gone)
  if ($goneRef.Count -ne 0) { throw 'Default mode did not prune stale remote ref.' }

  # The upstream is already gone after the preview's fetch; cleanup still works.
  # Also verify deletion for an upstream pruned during this invocation's fetch.
  Invoke-TestGit --git-dir=../remote.git update-ref -d refs/heads/fresh-gone
  & $scriptPath -Sync
  Assert-Branch gone $false
  Assert-Branch gone-renamed $false
  Assert-Branch fresh-gone $false
  Assert-Branch renamed $true
  Assert-Branch local-only $true
  Assert-Branch other-remote $true

  # Explicit -Sync only processes missing upstreams.
  Invoke-TestGit branch legacy-sync
  Invoke-TestGit config branch.legacy-sync.remote origin
  Invoke-TestGit config branch.legacy-sync.merge refs/heads/gone
  & $scriptPath -Sync
  Assert-Branch legacy-sync $false

  & $scriptPath -All -Force -WhatIf
  Assert-Branch local-only $true
  Assert-Branch unmerged $true
  $script:pruneAnswers.Enqueue('No')
  $PSNativeCommandUseErrorActionPreference = $true
  Invoke-TestGit branch z-last-merged
  $log = (& $scriptPath 3>&1 6>&1 | Out-String)
  if ($log.IndexOf('z-last-merged') -lt 0 -or $log.IndexOf('[FAILED]') -le $log.IndexOf('z-last-merged')) {
    throw "Expected failures after the last successful deletion. $log"
  }
  Assert-Branch z-last-merged $false
  $PSNativeCommandUseErrorActionPreference = $false
  if ($script:pruneAnswers.Count -ne 0) { throw 'Failed deletion did not prompt.' }
  Assert-Branch local-only $false
  Assert-Branch renamed $false
  Assert-Branch unmerged $true
  Assert-Branch held $true
  Assert-Branch main $true
  Assert-Branch feature/present $true

  # Yes deletes only the selected branch; No and Quit retain the others.
  Invoke-TestGit branch unmerged-no unmerged
  Invoke-TestGit branch unmerged-quit unmerged
  Invoke-TestGit branch unmerged-z unmerged
  $script:pruneAnswers.Enqueue('invalid')
  $script:pruneAnswers.Enqueue('Yes')
  $script:pruneAnswers.Enqueue('No')
  $script:pruneAnswers.Enqueue('Quit')
  & $scriptPath -All
  if ($script:pruneAnswers.Count -ne 0) { throw 'Expected Yes/No/Quit prompts were not consumed.' }
  Assert-Branch unmerged $false
  Assert-Branch unmerged-no $true
  Assert-Branch unmerged-quit $true
  Assert-Branch unmerged-z $true

  # WhatIf and explicit Force never ask these custom questions.
  & $scriptPath -All -WhatIf
  Assert-Branch unmerged-no $true
  & $scriptPath -All -Force
  Assert-Branch unmerged $false
  Assert-Branch unmerged-no $false
  Assert-Branch unmerged-quit $false
  Assert-Branch unmerged-z $false
  Assert-Branch held $true
  Assert-Branch main $true

  # Selected remote, even when empty, and an absent current branch.
  Invoke-TestGit init --bare ../empty.git
  Invoke-TestGit remote add empty ../empty.git
  Invoke-TestGit branch empty-candidate
  & $scriptPath -All -Remote empty -Force
  Assert-Branch empty-candidate $false
  Assert-Branch main $true
  Assert-Branch held $true

  Invoke-TestGit branch fetch-failure-survivor
  Invoke-TestGit remote set-url origin ../does-not-exist.git
  Assert-Fails { & $scriptPath -Force }
  Assert-Branch fetch-failure-survivor $true
  Assert-Fails { & $scriptPath -All -Remote missing }
  Write-Host 'All GitPrune integration checks passed.' -ForegroundColor Green
} finally {
  Pop-Location
  Write-Host "Disposable test repositories: $testRoot"
}
