<#
	Default Pester configuration for a binary PowerShell module project.

	Usage:
	  - Copy this file to `tests/_pester.config.psd1` in your project.
	  - Adjust the values as needed.
	  - Used by `./run.ps1 -Mode Tests` and overridable via `-PesterConfig`.
	  - All paths are relative to the root of the repository.

	Full option reference: Get-Help about_PesterConfiguration
	Source: https://github.com/jul-m/Dev.Tools/tree/main/PesterTestTools
#>
@{
	Run = @{
		Path     = './tests'  # Paths or files containing tests.
		Exit     = $false     # Exit with non-zero code when tests fail.
		PassThru = $true      # Return the result object to the pipeline.
	}

	TestResult = @{
		Enabled      = $true         # Required for New-TestsCoverageReport.
		OutputFormat = 'NUnitXml'    # NUnitXml is expected by New-TestsCoverageReport.
		OutputPath   = './out/tests/test-results.xml'
	}

	# Uncomment to enable JaCoCo code coverage (for PS script modules; not useful for binary modules).
	# CodeCoverage = @{
	# 	Enabled      = $true
	# 	OutputFormat = 'JaCoCo'
	# 	Path         = './src'
	# 	OutputPath   = './out/tests/coverage.xml'
	# }

	Should = @{
		ErrorAction = 'Continue'  # Continue running after a failed assertion.
	}

	Output = @{
		Verbosity            = 'Normal'     # None | Normal | Detailed | Diagnostic
		StackTraceVerbosity  = 'FirstLine'  # None | FirstLine | Filtered | Full
	}

	Debug = @{
		WriteDebugMessages = $false  # Set to $true to enable verbose Pester internals output.
	}
}
