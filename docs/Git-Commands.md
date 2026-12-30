# DevOps - Git Commands

## Feature Requests
The following are feature requests, which necessarily won't always get in.

### Link branches
2019-04-01
Consider creating a shortcut command which links our current branch to one on the server with the same name. This comes handy when we forget to set upstream tracking on branches such as ``develop``

Example:
```
git branch --set-upstream-to=origin/develop
```

## Commands

### GitSync
Synchronizes your current branch with ``develop`` branch.

``Check-out develop >> Pull latest >> Check-out branch >> Merge with develop``
_NOTE: You must have a "develop" branch_

#### Usage:
```
GitSync
```

### GitCommit
Commits changes with provided message. Optionally ``push``es up branch.

#### Usage
```
GitCommit "My message" -push
```

#### Usage
* ``GitCheckIn "This is a commit message"`` - Commits and pushes
* ``GitCheckIn "This is a commit message" -a`` - Not working currently

### GitPrune
Fetch and prune the selected remote, then delete local branches whose names are
missing from it. This includes branches that were never pushed.

#### Usage

```powershell
GitPrune                   # Compare local branch names against origin
GitPrune -WhatIf           # Preview local deletions
GitPrune -All              # Same as the default
GitPrune -Sync             # Only clean up branches whose configured upstream is gone
GitPrune -Remote upstream  # Compare against another remote
GitPrune -Force            # Allow unmerged branch deletion without retry prompts
```

Names are case-sensitive. Branches checked out in any worktree are skipped.
`-WhatIf` still fetches and prunes remote-tracking refs. A failed fetch stops
cleanup. No branches are deleted on the server.

After all safe deletion attempts, GitPrune lists `[FAILED]` branches with Git's
diagnostics. Answer Yes to retry that branch with `git branch -D`, No to keep it
(the default), or Quit to stop the prompts. Any remaining failures appear last.

### GitPush
Pushes your branch to ``origin`` without the annoying prompt when you're not tracking

#### Usage
* ``GitPush`` - Pushes your branch without tracking current branch
* ``GitPush -track`` Pushes up branch and sets to track your branch, giving accessibility to ``git push`` in the future.


### GitStatus
Report stats about your current branch

#### Usage
```
GitStatus

Results ===========================================
Name                           Value
----                           -----
Branch-Name:                   feature/VsTemplates
Ahead-Count:                   0
Ahead:                         False
Untracked:                     False
Added-Files:                   0
Modified-Files:                0
Deleted:                       1
GitStatus completed.
```
