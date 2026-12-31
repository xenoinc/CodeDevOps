@{
  # All paths are relative to the repository root.
  GlobalJson = 'global.json'
  VersionProps = 'Directory.Build.props'
  Solution = 'Example.slnx'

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
