# Automatic build versions and optional NuGet publishing

Use this setup for .NET apps and NuGet packages built from `develop` and
released from `master`. The installer copies the same workflow and PowerShell
scripts into each repo and fills in its configuration file.

When a PR merges into `develop`, the workflow increments the revision and
builds a prerelease by default. A PR from `develop` into `master` builds a
stable release with the revision from the promoted `develop` commit. Both runs
build the solution and run the tests you listed. You can independently
choose to save a Git tag and publish packages to NuGet.org. NuGet Trusted
Publishing gives the publish job a temporary API key. Keep the PR requirement
enabled. The workflow can create a tag without pushing a commit to `develop`.

## 1. Install the template

Open PowerShell 7.4 or newer in the target repo with Git and its .NET SDK
installed. Run this command.

```powershell
devops -get gitautopub
```

The command finds the repo root, even from a subfolder. It detects the solution
or project, the SDK and version files, and the test and package projects. It
recognizes package projects from explicit packaging settings, so check the
generated `PackProjects` list before merging. If it finds no package projects,
it configures a build-only app. The installer uses the local `origin/develop`
reference as the starting point for revision counting when available, then tries
the local `develop` branch. Fetch `develop` first if that reference is out of date.

Use `-GitAutoPublishSettings` to give it an exact value when a repo needs one.
For example, this picks a solution in a repo with more than one and saves tags
for an app that builds without publishing NuGet packages.

```powershell
devops -get gitautopub -GitAutoPublishSettings @{
  Solution = 'src/MyApp.slnx'
  PublishNuGet = $false
  SaveGitTag = $true
}
```

Use `-RepositoryPath` to point at another checkout. Rerunning keeps an existing
configuration unless you pass settings to update it. If a shared file differs
from the template, the installer stops before writing. Use `-Force` after
reviewing the differences to replace those shared files. The installer leaves
`global.json` and `Directory.Build.props` for you to update if needed.

For a manual install, copy the [`.github` directory](.github/) into the root of
the target repo and fill in the sample configuration.

| Template file | What to do |
| --- | --- |
| [`.github/workflows/publish-nuget.yml`](.github/workflows/publish-nuget.yml) | Keep the filename and contents the same in every repo. |
| [`.github/scripts/Get-MergedPackageVersion.ps1`](.github/scripts/Get-MergedPackageVersion.ps1) | Keep the script the same. It finds the merged PR and chooses the package version. |
| [`.github/scripts/Build-NuGetPackages.ps1`](.github/scripts/Build-NuGetPackages.ps1) | Keep the script the same. It builds and tests using your configuration, and packs if enabled. |
| [`.github/nuget-publish-config.psd1`](.github/nuget-publish-config.psd1) | Replace the sample settings with your repo's settings. If upgrading, rename your existing config and keep its settings. |

Disable the old upload job when you switch so only one workflow publishes each
package. Keep any build or test checks you still want on open PRs. This publishing
workflow looks for a merged PR at the tip of a push to `develop` or `master`.
For `master`, it also checks that the PR came from this repo's `develop` branch.
If the repo uses a merge queue, configure it to merge one PR per group.

In GitHub, check **Settings → Actions → General** to make sure Actions are
enabled. If the organization limits allowed actions, it needs to allow the
`actions/*` actions used by the workflow, plus `NuGet/login` if publishing is
enabled. [GitHub Actions settings](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/enabling-features-for-your-repository/managing-github-actions-settings-for-a-repository)

## 2. Set the build paths and base version

Open `.github/nuget-publish-config.psd1`. All paths are relative to the repo root.

* **`GlobalJson`** points to the `global.json` that pins the .NET SDK used to build. A repo with its solution under `src/` can use `src/global.json`.
* **`VersionProps`** points to the `Directory.Build.props` where you store the base version.
* **`Solution`** points to the `.sln`, `.slnx`, or single .NET project file to build. Include the projects you plan to test and pack in the solution's Release configuration.
* **`PublishNuGet`** uses `$true` for NuGet packages and `$false` for a build-only app. With `$false`, the workflow passes the version as MSBuild's `Version` and skips packaging, package upload, NuGet sign-in, and publishing. Older config files default to `$true`.
* **`SaveGitTag`** uses `$true` to save the build version on the merged commit as a Git tag, such as `v1.5.1.14-pre`. This works in either mode. It defaults to `$false`.
* **`RevisionBaselineCommit`** is the full commit SHA on `develop` that the base revision already covers. To start counting with the next merge, copy the current tip of `develop` before merging the setup PR. Leave it empty to count from the start of `develop`'s history.
* **`AdditionalSdks`** lists any extra SDKs to install for the test runtimes. Use `@()` when the build SDK is enough. Lite.Addins uses `'10.0.x'` for its .NET 10 tests alongside its .NET 11 build SDK.
* **`BuildEnvironment`** holds optional environment variables for the build. Use `@{}` if there are none. Lite.Addins uses `@{ SkipGtkInstall = 'True' }` so GtkSharp skips downloading the native GTK runtime during CI.
* **`PrepareScript`** is optional. Use it for a PowerShell script the repo already needs before building, such as a dependency setup script. The workflow runs it from the repo root. Use `''` if there is no setup script.
* **`TestProjects`** lists each test project to run. Use `@()` only for a repo with no test projects.
* **`PackProjects`** lists each project to publish when `PublishNuGet` is `$true`. A repo that ships five packages should list the five projects. Use `@()` for a build-only app.

For an app that should save its versions as tags, use these settings in the
configuration file's `@{ ... }` block.

```powershell
PublishNuGet = $false
SaveGitTag = $true
PackProjects = @()
```

Add this property inside an existing `<PropertyGroup>` in the chosen
`Directory.Build.props`. Keep your current build properties.

```xml
<NuGetBaseVersion>1.5.1.13</NuGetBaseVersion>
```

Use the repo's actual `Major.Minor.Build.Revision` value. When migrating a repo,
choose a base revision at least as high as the latest version already published
or tagged in that series. Set `RevisionBaselineCommit` at the same time so you
start counting after a known commit. If the repo currently uses three numbers,
add `.0` as the base revision unless that series already has a higher revision.
For local packs, you can have your existing package props read
`$(NuGetBaseVersion)` as `PackageVersion`. The workflow supplies the calculated
`PackageVersion` to MSBuild for all projects in the run.

## 3. Add the three GitHub labels

In the repo, open **Issues → Labels → New label**. If the repo has Issues turned
off, open **Pull requests → Labels**. Make each label with the exact name in the
table. On a PR, use the **Labels** section in the right sidebar to pick one
before merging. [GitHub label setup](https://docs.github.com/en/issues/using-labels-and-milestones-to-track-work/managing-labels)

| PR label | What version is built on `develop` | First merge after base `1.5.1.13` |
| --- | --- | --- |
| No release label | Prerelease with `-pre` | `1.5.1.14-pre` |
| `release:revision` | Stable package with only the revision increased | `1.5.1.14` |
| `release:minor` | Stable package with minor increased and build reset to zero | `1.6.0.14` |
| `release:major` | Stable package with major increased and minor and build reset to zero | `2.0.0.14` |

The workflow adds one for each PR merged into `develop` after the baseline. The
second merge uses revision `15` in this example. Open PR builds, direct pushes,
and retries add zero. A merged PR counts even if the build fails. Retrying that
merge uses the same revision because it reads the history through that commit.
If several release labels are present, `release:major` wins over `release:minor`,
which wins over `release:revision`. Labels apply to that build. To start a new
series for future PRs, update `NuGetBaseVersion` and the baseline in a PR.

### Promote a stable release to `master`

Open a PR from `develop` to `master` in the same repo, then merge it. For
example, if the promoted `develop` commit built `1.5.1.14-pre` with no release
label, the unlabeled promotion builds stable `1.5.1.14`. The release uses the
revision of the `develop` commit in that PR, even if `develop` has moved on.
Use `release:major` or `release:minor` on the promotion PR if you also want a
major or minor bump. Every qualifying `master` build is stable.

If you already published a stable version straight from `develop`, use a fresh
version for a separate `master` release. NuGet preserves versions that already
exist, and the tag step keeps an existing tag on its original commit.

With `SaveGitTag = $true`, a successful build creates a tag on the merged
commit. The tag format is `vMajor.Minor.Build.Revision`, with `-pre` appended
for prereleases. A retry accepts the same tag on the same commit. The tag records
the build version even if NuGet publishing is turned off or fails. You can find it
under **Tags** on GitHub or with `git tag --list 'v*'`. The `tag` job uses
the built-in GitHub token with `contents: write`. Tag rules for `v*` must
allow it to create a tag. [GitHub tag rules](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets)

## 4. Tell NuGet.org to trust the workflow

For `PublishNuGet = $false`, skip steps 4 and 5 and go to step 6.

1. Sign in to NuGet.org using the account that will create the policy. Click your profile name → **Trusted Publishing** and add a policy for **GitHub Actions**.
2. Set **Repository Owner** to the GitHub account or organization, such as `SuessLabs`. Set **Repository** to the repo name, such as `Lite.Addins`.
3. Set **Workflow File** to `publish-nuget.yml`. Enter the filename alone. Leave **Environment** blank for this template.
4. Choose the policy owner that owns the packages on NuGet.org. If the packages belong to a NuGet organization, choose that organization. Give the policy push access to every package listed in `PackProjects`. Use the new-version scope for existing packages, or include new-package pushes if the workflow needs to publish a package for the first time.
5. Save the policy. The policy tells NuGet.org which workflow it can trust and does not produce a value to copy. [NuGet Trusted Publishing setup](https://learn.microsoft.com/en-us/nuget/nuget-org/trusted-publishing#github-actions-setup)

## 5. Set `NUGET_USER` in GitHub

1. While signed in to NuGet.org with the same account that created the policy, copy the **profile username displayed in the top-right account menu**. Use that display username, **not the email address you use to sign in**. If you created the policy for a NuGet organization, use your own creator username even though the organization owns the policy.
2. In the GitHub repo, open **Settings → Secrets and variables → Actions → Variables → New repository variable**.
3. Set **Name** to `NUGET_USER` and **Value** to that NuGet profile username. Click **Add variable**. The workflow reads it from the **Variables** tab. [GitHub Actions variables](https://docs.github.com/en/actions/how-tos/write-workflows/choose-what-workflows-do/use-variables#creating-configuration-variables-for-a-repository)

`NUGET_API_KEY` is supplied by the NuGet login step when the job runs.
See [Where NUGET_API_KEY comes from](#where-nuget_api_key-comes-from) for how
the YAML passes it to the upload step.

## 6. Check your first run

Open a PR with the copied files targeting `develop`. In publish mode, the setup
PR itself can publish when it merges, so finish the NuGet policy and GitHub
variable first.
Leave the PR without a release label for a first prerelease. After merging,
open **Actions → Version and build on merge** and confirm that `build` passes.
If you enabled tagging, check `tag` and look for the tag on GitHub. If you
enabled publishing, check `publish` and look for the new version on NuGet.org.
The first promotion PR from `develop` to `master` should run the same workflow
and produce the stable version. Use the same Trusted Publishing policy for both
branches.

To check the build before merging, run this from the repo root with PowerShell 7
and the configured .NET SDKs installed. With `PublishNuGet = $true`, the script
creates packages locally. Choose an empty package output folder if you rerun it.

```powershell
./.github/scripts/Build-NuGetPackages.ps1 -Version 1.5.1.14-pre -OutputDirectory (Join-Path $env:TEMP 'nuget-package-check')
```

| What you see | What to check |
| --- | --- |
| **Waiting for a runner** | GitHub has queued the job. If no step has started, check [GitHub Actions status](https://www.githubstatus.com/). |
| **No merged pull request matches** | Check that `develop` or `master` received the merge of a PR. A direct push or a PR closed without merging does not advance the revision. |
| **Master releases require a pull request from develop** | Check the release PR's source branch and repository. Direct pushes and PRs from other branches or forks skip the release. |
| The tag already points to another commit | Check the base version, baseline commit, and existing tags before retrying. The workflow keeps the existing tag. |
| **Authenticate to NuGet.org** fails with `401` or “No matching trust policy” | Check that `NUGET_USER` is the policy creator's profile username, then check the owner, repo, filename, and blank environment on the policy. |
| NuGet login succeeds but a package push gets `403` | Check that the policy owner owns that package and that the policy scope covers its ID and the type of push. |
| The build passed and you fixed a publish setting | Choose **Re-run failed jobs**. The publish job downloads the same packages and requests a fresh temporary key. [Rerunning jobs](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/re-run-workflows-and-jobs) |

## How to read `publish-nuget.yml`

The [workflow template](.github/workflows/publish-nuget.yml) is the
instruction sheet GitHub Actions follows. `on` tells GitHub when to start it.
Here, a push to `develop` or `master` starts the workflow. The version step
matches the pushed commit to a merged PR and checks the source branch for
`master` releases. `runs-on` chooses the type of machine that does the work.
`needs` makes a job wait for the earlier job to succeed.

| Job | What it does | What it passes along |
| --- | --- | --- |
| `build` | Looks up the merged PR and calculates the version, then builds and tests. It packs only if `PublishNuGet` is enabled. | The build version and, in publish mode, the `nuget-packages` artifact. |
| `tag` | Runs after a successful build if `SaveGitTag` is enabled. | A `v...` tag on the merged commit. |
| `publish` | Runs after a successful build if `PublishNuGet` is enabled. Downloads the packages, signs in, and uploads them. | The new package versions on NuGet.org. |

`uses` runs an existing action, and `with` supplies its settings. `run` executes
commands, and `run: |` starts a block of several commands. `env` passes values
to one step so PowerShell can read them, for example as `$env:NUGET_AUTH_TOKEN`.
Expressions inside `${{ }}` tell GitHub to fill in a value. `vars` reads your
Actions variables, `needs` reads outputs from earlier jobs, and `steps` reads
outputs from earlier steps in the same job. The version script writes its
outputs to the file GitHub provides in `$env:GITHUB_OUTPUT`.

The jobs use separate runners. Keeping NuGet sign-in in `publish` and GitHub
write permission in `tag` keeps those permissions away from build and test commands.

### Where `NUGET_API_KEY` comes from

| Name in the workflow | Where it comes from | Who sets it |
| --- | --- | --- |
| `NUGET_USER` | The NuGet.org profile name displayed for the account that created the Trusted Publishing policy. Use the profile name instead of the sign-in email. | You add it under **Settings → Secrets and variables → Actions → Variables**. |
| `NUGET_API_KEY` | A temporary API key NuGet.org returns after it verifies the workflow against your Trusted Publishing policy. `NuGet/login@v1` exposes it as a step output. | NuGet.org issues it at run time. There is no `NUGET_API_KEY` GitHub secret to add. |
| `NUGET_AUTH_TOKEN` | The environment variable that carries that same key to `dotnet nuget push` in the upload step. | The YAML sets it automatically. |

The `publish` job's `id-token: write` permission lets GitHub issue a short-lived
identity token that identifies the workflow to NuGet.org. The login step
exchanges that identity token for `NUGET_API_KEY`. The key is valid for one hour,
so the login runs just before the upload. This permission applies to the
`publish` job and leaves branch protection in place. [NuGet Trusted Publishing](https://learn.microsoft.com/en-us/nuget/nuget-org/trusted-publishing#github-actions-setup)

Here is the part that passes the key from the login step to the upload step.
`nuget-login` is the `id` of the login step, so `steps.nuget-login.outputs` is
where the next step looks for its result.

```yaml
- name: Authenticate to NuGet.org
  id: nuget-login
  uses: NuGet/login@v1
  with:
    user: ${{ vars.NUGET_USER }}

- name: Publish to NuGet.org
  env:
    NUGET_AUTH_TOKEN: ${{ steps.nuget-login.outputs.NUGET_API_KEY }}
```

The full template uses `--api-key $env:NUGET_AUTH_TOKEN` to upload each package.
`--skip-duplicate` lets a retry continue past versions that already uploaded.
Keep the template filename and code the same across repos. The project list and
SDK settings come from `.github/nuget-publish-config.psd1`.

## How the existing repositories compare

| Repository | How it chooses the version today | How it publishes today |
| --- | --- | --- |
| [Lite.Addins](https://github.com/SuessLabs/Lite.Addins/blob/develop/.github/workflows/publish-nuget.yml) | Adds the workflow run number to the fourth version number in `Directory.Build.props`. The PR label chooses stable or `-pre`. | Publishes merged `develop` PRs with NuGet Trusted Publishing. It calculates the version during CI and leaves the base version file alone. |
| [Lite.EventIpc](https://github.com/SuessLabs/Lite.EventIpc/blob/develop/.github/workflows/bump-version.yml) | Increments the fourth number on `develop`. On `master`, it increments minor and resets the third and fourth numbers. It commits the updated `AssemblyVersion` back to the branch. | Publishes after PR merges to `develop` (`-pre`) and `master` (stable), using NuGet Trusted Publishing. |
| [Lite.StateMachine](https://github.com/SuessLabs/Lite.StateMachine/blob/develop/.github/workflows/build-github.yml) | Adds `-pre.<run>.<attempt>` on `develop`. A `master` release uses the `AssemblyVersion` from `Directory.Build.props` and creates a Git tag. | Publishes on pushes to `develop` and `master`, using the stored `NUGET_AUTH_TOKEN` secret. Open PRs get build artifacts. |

The shared template counts `develop` merges, supports stable promotions to
`master`, and uses Trusted Publishing when package publishing is enabled.
When you adopt it in Lite.EventIpc, retire the old version-bump workflow and
choose a release label when you want a major or minor bump. When you adopt it
in Lite.StateMachine, set up its Trusted Publishing policy and use `SaveGitTag`
if you want the shared workflow to write its version tags. Keep any existing
PR checks you still need in both repositories.

The repo-specific setup is mostly paths and SDKs. Lite.Addins uses a root
solution and the GTK setting shown above. Lite.EventIpc keeps its solution,
`global.json`, and `Directory.Build.props` under `src/`. Lite.StateMachine
needs a `global.json` to pin its SDK and can use `PrepareScript = 'ud.ps1'`
for its existing dependency setup. Confirm each repo's `PackProjects` and
`TestProjects` before adopting the template.

### Installing the same files in another repo

Keep this folder as the source for the workflow and shared scripts.
[The installer](Install-GitHubAutoPublish.ps1) copies those three files as-is
and fills in `.github/nuget-publish-config.psd1`. The base version still lives
in the repo's `Directory.Build.props`. Repos that publish packages also need
their `NUGET_USER` Actions variable and NuGet.org trust policy. Set up those
account settings in GitHub and NuGet.org.
