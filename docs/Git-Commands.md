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
Fetch and prune your repository, then delete local branches whose remote upstream is gone.

#### Usage
```
GitPrune                        # Fetch, prune, and delete locals whose upstream is gone
GitPrune -WhatIf                # Preview local branch deletion
GitPrune -Sync                  # Same as default; kept for compatibility
GitPrune -All -WhatIf  # Preview all local names absent from origin
GitPrune -All          # Delete those local branches with git branch -d
GitPrune -All -Remote upstream # Select another remote
GitPrune -All -Force   # Allow deletion of unmerged branches
```

`-All` includes branches that never had an upstream and compares names
case-sensitively. Default cleanup follows the configured upstream, even if its name
differs or it was pruned by an earlier fetch. Branches checked out in any worktree
are skipped. Deletion uses `git branch -d`; use `-Force` explicitly for unmerged
branches. `-WhatIf` still fetches
and prunes remote-tracking refs, but does not delete local branches. A failed fetch
stops cleanup. No branches are deleted on the remote server.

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
