@{
  # All paths are relative to the repository root.
  GlobalJson = 'global.json'
  VersionProps = 'Directory.Build.props'
  Solution = 'Example.slnx'

  # Set to $false to version and build an app without packing or publishing.
  PublishNuGet = $true

  # Record successful builds as Git tags such as v1.5.1.14-pre.
  SaveGitTag = $false

  # Optional full SHA on develop that the base revision already accounts for.
  # Leave empty to count merged PRs from the start of develop's history.
  RevisionBaselineCommit = ''

  # Install extra SDKs if tests need runtimes older than the SDK in global.json.
  AdditionalSdks = @('10.0.x')

  # Optional environment variables for this repo's build commands.
  BuildEnvironment = @{}

  # Optional PowerShell script to prepare dependencies before building.
  PrepareScript = ''

  TestProjects = @(
    'tests/Example.Tests/Example.Tests.csproj'
  )

  PackProjects = @(
    'source/Example/Example.csproj'
  )
}
