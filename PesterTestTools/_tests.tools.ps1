<#
.SYNOPSIS
	Generic Pester test utilities for binary PowerShell modules.

.DESCRIPTION
	Provides common test helpers: environment initialization, temp file management,
	command parameter assertions, and ParameterSet coverage reporting.

	Designed to be dot-sourced from a consumer project's own _tests.tools.ps1 shim.

.NOTES
	Source: https://github.com/jul-m/Dev.Tools/tree/main/PesterTestTools
	License: MIT
#>

Set-StrictMode -Off

$global:ProgressPreference = 'SilentlyContinue' # Suppress progress bars during tests
$global:ConfirmPreference = 'None'               # Disable confirmation prompts during tests

# Configuration stored globally so it survives Pester V5 container scope boundaries.
# Using a prefixed global variable to avoid collisions.
if (-not $global:_PesterTestToolsConfig) {
	$global:_PesterTestToolsConfig = @{
		ModuleName           = ''       # e.g. 'KCL.PowerShell'
		DefaultFileExtension = '.txt'
		DefaultTempPrefix    = 'tests'
		Initialized          = $false
	}
}

##############################
# CONFIGURATION
##############################

function Set-PesterTestToolsConfig {
	<#
	.SYNOPSIS
		Configures defaults for the PesterTestTools helpers.
	#>
	[CmdletBinding()]
	param(
		[Parameter()]
		[string]$ModuleName,

		[Parameter()]
		[string]$DefaultFileExtension,

		[Parameter()]
		[string]$DefaultTempPrefix
	)

	if ($ModuleName) { $global:_PesterTestToolsConfig.ModuleName = $ModuleName }
	if ($DefaultFileExtension) { $global:_PesterTestToolsConfig.DefaultFileExtension = $DefaultFileExtension }
	if ($DefaultTempPrefix) { $global:_PesterTestToolsConfig.DefaultTempPrefix = $DefaultTempPrefix }
}

##############################
# ENVIRONMENT INITIALIZATION
##############################

function Initialize-TestEnvironment {
	<#
	.SYNOPSIS
		Imports the binary module under test.
	#>
	[CmdletBinding()]
	param(
		[Parameter()]
		[string]$ProjectRoot,

		[Parameter()]
		[string]$ModulePath,

		[Parameter()]
		[string]$ModuleName
	)

	$cfg = $global:_PesterTestToolsConfig
	if (-not $cfg) {
		# Safety: re-create config if the global was cleared
		$global:_PesterTestToolsConfig = @{
			ModuleName           = ''
			DefaultFileExtension = '.txt'
			DefaultTempPrefix    = 'tests'
			Initialized          = $false
		}
		$cfg = $global:_PesterTestToolsConfig
	}

	if ($cfg.Initialized) {
		return
	}

	if ($ModuleName) {
		$cfg.ModuleName = $ModuleName
	}

	$resolvedModuleName = $cfg.ModuleName
	if (-not $resolvedModuleName) {
		throw "ModuleName is required. Call Set-PesterTestToolsConfig -ModuleName '<name>' or pass -ModuleName to Initialize-TestEnvironment."
	}

	# Compute defaults from the calling script location (tests/)
	if (-not $ProjectRoot) {
		$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
	}

	if (-not $ModulePath) {
		$ModulePath = Join-Path $ProjectRoot "out/publish/$resolvedModuleName"
	}

	# Import the module under test (binary module is expected to be packaged)
	if (-not (Test-Path $ModulePath)) {
		throw "Packaged module not found: '$ModulePath'. Run './run.ps1 -Mode Package' then re-run tests."
	}

	try {
		Import-Module $ModulePath -Force -ErrorAction Stop
	}
	catch {
		throw "Unable to import module from '$ModulePath'. Details: $($_.Exception.Message)"
	}

	$env:PESTER_TEST_TOOLS_INITIALIZED = '1'
	$cfg.Initialized = $true
}

##############################
# TEMP FILE UTILITIES
##############################

function Get-TestsTempRoot {
	<#
	.SYNOPSIS
		Returns the temp root (Pester TestDrive if available, otherwise system temp).
	#>
	[CmdletBinding()]
	param()

	$testDriveVar = Get-Variable -Name TestDrive -Scope Global -ErrorAction SilentlyContinue
	if ($testDriveVar -and $testDriveVar.Value) {
		return [string]$testDriveVar.Value
	}

	return [System.IO.Path]::GetTempPath()
}

function Get-PesterTestToolsConfig {
	<#
	.SYNOPSIS
		Returns the current PesterTestTools configuration hashtable.
	#>
	[CmdletBinding()]
	param()
	return $global:_PesterTestToolsConfig
}

function New-TestsTempDirectory {
	<#
	.SYNOPSIS
		Creates a uniquely-named temp directory.
	#>
	[CmdletBinding()]
	param(
		[Parameter()]
		[string]$Prefix
	)

	if (-not $Prefix) { $Prefix = $global:_PesterTestToolsConfig.DefaultTempPrefix }

	$root = Get-TestsTempRoot
	$path = Join-Path $root ("{0}_{1}" -f $Prefix, ([guid]::NewGuid().ToString('N')))
	return (New-Item -ItemType Directory -Path $path -Force)
}

function New-TestsTempFile {
	<#
	.SYNOPSIS
		Creates a uniquely-named temp file with the given content.
	#>
	[CmdletBinding()]
	param(
		[Parameter(Mandatory)]
		[string]$Content,

		[Parameter()]
		[string]$Extension,

		[Parameter()]
		[string]$Prefix = 'tmpfile',

		[Parameter()]
		[string]$Directory
	)

	if (-not $Extension) { $Extension = $global:_PesterTestToolsConfig.DefaultFileExtension }

	if (-not $Directory) {
		$Directory = Get-TestsTempRoot
	}

	if ($Extension -and -not $Extension.StartsWith('.')) {
		$Extension = ".$Extension"
	}

	$fileName = "{0}_{1}{2}" -f $Prefix, ([guid]::NewGuid().ToString('N')), $Extension
	$filePath = Join-Path $Directory $fileName

	$file = New-Item -ItemType File -Path $filePath -Force
	Set-Content -Path $file.FullName -Value $Content
	return $file
}

function Remove-TestsItemSafe {
	<#
	.SYNOPSIS
		Safely removes files or directories (ignores errors).
	#>
	[CmdletBinding()]
	param(
		[Parameter(Mandatory, ValueFromPipeline)]
		[string[]]$Path
	)

	process {
		foreach ($p in $Path) {
			if ([string]::IsNullOrWhiteSpace($p)) { continue }
			Remove-Item -Path $p -Recurse -Force -ErrorAction SilentlyContinue
		}
	}
}

##############################
# ASSERTION HELPERS
##############################

function Assert-CommandParameterMandatoryInAllSets {
	<#
	.SYNOPSIS
		Asserts that a parameter is mandatory in every ParameterSet of a command.
	#>
	[CmdletBinding()]
	param(
		[Parameter(Mandatory)]
		[string]$CommandName,

		[Parameter(Mandatory)]
		[string]$ParameterName
	)

	$cmd = Get-Command -Name $CommandName -ErrorAction Stop
	$cmd | Should -Not -BeNullOrEmpty

	foreach ($set in $cmd.ParameterSets) {
		$param = $set.Parameters | Where-Object Name -EQ $ParameterName | Select-Object -First 1
		$param | Should -Not -BeNullOrEmpty
		$param.IsMandatory | Should -BeTrue
	}
}

function Assert-CommandParameterSetRequiresAnyOf {
	<#
	.SYNOPSIS
		Asserts that at least one of the given parameters is mandatory in every ParameterSet.
	#>
	[CmdletBinding()]
	param(
		[Parameter(Mandatory)]
		[string]$CommandName,

		[Parameter(Mandatory)]
		[string[]]$ParameterNames
	)

	$cmd = Get-Command -Name $CommandName -ErrorAction Stop
	$cmd | Should -Not -BeNullOrEmpty

	foreach ($set in $cmd.ParameterSets) {
		$anyMandatory = $false
		foreach ($name in $ParameterNames) {
			$param = $set.Parameters | Where-Object Name -EQ $name | Select-Object -First 1
			if ($param -and $param.IsMandatory) {
				$anyMandatory = $true
				break
			}
		}

		$anyMandatory | Should -BeTrue
	}
}

##############################
# COVERAGE REPORT
##############################

function New-TestsCoverageReport {
	<#
	.SYNOPSIS
		Generates a ParameterSet coverage report from Pester NUnitXml test results.
	#>
	[CmdletBinding()]
	param(
		[Parameter()]
		[string]$ProjectRoot,

		[Parameter()]
		[string]$OutTestsDir,

		[Parameter()]
		[string]$ModuleName
	)

	if (-not $ModuleName) {
		$ModuleName = $global:_PesterTestToolsConfig.ModuleName
	}
	if (-not $ModuleName) {
		throw "ModuleName is required for coverage report generation."
	}

	if (-not $ProjectRoot) {
		$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
	}

	if (-not $OutTestsDir) {
		$OutTestsDir = Join-Path $ProjectRoot 'out/tests'
	}

	New-Item -ItemType Directory -Path $OutTestsDir -Force | Out-Null

	$testResultsXmlPath = Join-Path $OutTestsDir 'test-results.xml'
	$cmdletsParameterSetsJsonPath = Join-Path $OutTestsDir 'cmdlets.parametersets.json'
	$reportMdPath = Join-Path $OutTestsDir 'coverage-report.md'
	$summaryJsonPath = Join-Path $OutTestsDir 'coverage-summary.json'

	$now = Get-Date

	# --------------------------
	# Load/generate cmdlets ParameterSets inventory
	# --------------------------
	$cmdletsInventory = $null
	if (Test-Path -LiteralPath $cmdletsParameterSetsJsonPath) {
		$cmdletsInventory = Get-Content -LiteralPath $cmdletsParameterSetsJsonPath -Raw | ConvertFrom-Json
	}
	else {
		$cmdletsInventory = @(
			Get-Command -Module $ModuleName -CommandType Cmdlet -ErrorAction Stop |
			Sort-Object Name |
			ForEach-Object {
				[pscustomobject]@{
					Name          = $_.Name
					ParameterSets = @($_.ParameterSets | ForEach-Object Name | Sort-Object -Unique)
				}
			}
		)

		$cmdletsInventory |
			ConvertTo-Json -Depth 10 |
			Set-Content -LiteralPath $cmdletsParameterSetsJsonPath
	}

	$cmdletNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
	foreach ($c in @($cmdletsInventory)) {
		if ($c -and $c.Name) {
			$cmdletNames.Add([string]$c.Name) | Out-Null
		}
	}

	# --------------------------
	# Parse Pester NUnitXml test results (test-case level)
	# --------------------------
	$testResults = $null
	$cmdletsWithAnyTests = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
	$parameterSetsCoveredByCmdlet = @{} # cmdlet => HashSet[set]
	$cmdletTotals = @{}                 # cmdlet => stats
	$cmdletParameterSetTotals = @{}     # cmdlet => (set => stats)
	$testResultSummary = $null

	function New-StatsObject {
		[CmdletBinding()]
		param()
		return [pscustomobject]@{
			Total        = 0
			Passed       = 0
			Failed       = 0
			Skipped      = 0
			Inconclusive = 0
			Other        = 0
		}
	}

	function Add-Stats {
		[CmdletBinding()]
		param(
			[Parameter(Mandatory)]
			[psobject]$Stats,
			[Parameter(Mandatory)]
			[string]$Result
		)
		$Stats.Total += 1
		switch -Regex ($Result) {
			'^Success$' { $Stats.Passed += 1; break }
			'^Failure$' { $Stats.Failed += 1; break }
			'^(Skipped|Ignored|NotRun)$' { $Stats.Skipped += 1; break }
			'^Inconclusive$' { $Stats.Inconclusive += 1; break }
			default { $Stats.Other += 1; break }
		}
	}

	function Get-TestNameMapping {
		[CmdletBinding()]
		param(
			[Parameter(Mandatory)]
			[string]$TestCaseName
		)

		function Normalize-ParameterSetName {
			[CmdletBinding()]
			param(
				[Parameter(Mandatory)]
				[string]$Name
			)
			# Allow describe names like: "RawOutput (Default)" but match the real ParameterSet "RawOutput".
			$normalized = [regex]::Replace($Name, '\s*\([^\)]*\)\s*$', '')
			return $normalized.Trim()
		}

		# Supported naming conventions:
		# - Describe "CmdletName" { ... }
		# - Describe "CmdletName ParameterSetName" { ... }
		# - Legacy: Describe "CmdletName.ParameterSet: ParameterSetName" { ... }
		# Pester NUnitXml test-case names look like: "<Describe>.<It>"

		$m = [regex]::Match($TestCaseName, '^(?<Cmdlet>[^.]+)\.ParameterSet:\s*(?<Set>[^.]+)\.')
		if ($m.Success) {
			$set = Normalize-ParameterSetName -Name $m.Groups['Set'].Value
			return [pscustomobject]@{ Cmdlet = $m.Groups['Cmdlet'].Value.Trim(); ParameterSet = $set }
		}

		$m = [regex]::Match($TestCaseName, '^(?<Cmdlet>[^.]+?)\s+(?<Set>[^.]+)\.')
		if ($m.Success) {
			$set = Normalize-ParameterSetName -Name $m.Groups['Set'].Value
			return [pscustomobject]@{ Cmdlet = $m.Groups['Cmdlet'].Value.Trim(); ParameterSet = $set }
		}

		$m = [regex]::Match($TestCaseName, '^(?<Cmdlet>[^.]+)\.')
		if ($m.Success) {
			return [pscustomobject]@{ Cmdlet = $m.Groups['Cmdlet'].Value.Trim(); ParameterSet = $null }
		}

		return $null
	}

	if (Test-Path -LiteralPath $testResultsXmlPath) {
		[xml]$testResults = Get-Content -LiteralPath $testResultsXmlPath -Raw
		$root = $testResults.'test-results'

		$testResultSummary = [pscustomobject]@{
			Total        = [int]$root.total
			Errors       = [int]$root.errors
			Failures     = [int]$root.failures
			Skipped      = [int]$root.skipped
			NotRun       = [int]$root.'not-run'
			Inconclusive = [int]$root.inconclusive
			Date         = [string]$root.date
			Time         = [string]$root.time
		}

		$allCases = $testResults.SelectNodes('//test-case')
		foreach ($case in @($allCases)) {
			$caseName = [string]$case.name
			if ([string]::IsNullOrWhiteSpace($caseName)) { continue }

			$mapping = Get-TestNameMapping -TestCaseName $caseName
			if (-not $mapping) { continue }

			$cmdletName = [string]$mapping.Cmdlet
			if (-not $cmdletNames.Contains($cmdletName)) {
				continue
			}

			$cmdletsWithAnyTests.Add($cmdletName) | Out-Null

			if (-not $cmdletTotals.ContainsKey($cmdletName)) {
				$cmdletTotals[$cmdletName] = New-StatsObject
			}

			$result = [string]$case.result
			if ([string]::IsNullOrWhiteSpace($result)) { $result = 'Unknown' }
			Add-Stats -Stats $cmdletTotals[$cmdletName] -Result $result

			$setName = $null
			if ($mapping.ParameterSet) {
				$setName = [string]$mapping.ParameterSet
			}

			if ($setName) {
				if (-not $parameterSetsCoveredByCmdlet.ContainsKey($cmdletName)) {
					$parameterSetsCoveredByCmdlet[$cmdletName] = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
				}
				$parameterSetsCoveredByCmdlet[$cmdletName].Add($setName) | Out-Null
			}

			$setKey = if ($setName) { $setName } else { '__Cmdlet__' }
			if (-not $cmdletParameterSetTotals.ContainsKey($cmdletName)) {
				$cmdletParameterSetTotals[$cmdletName] = @{}
			}
			if (-not $cmdletParameterSetTotals[$cmdletName].ContainsKey($setKey)) {
				$cmdletParameterSetTotals[$cmdletName][$setKey] = New-StatsObject
			}
			Add-Stats -Stats $cmdletParameterSetTotals[$cmdletName][$setKey] -Result $result
		}
	}

	# --------------------------
	# ParameterSet coverage from out/tests data
	# --------------------------
	$parameterSetCoverageDetails = @()
	$expectedTotal = 0
	$coveredTotal = 0
	$missingTotal = 0

	foreach ($cmd in $cmdletsInventory) {
		$expected = @($cmd.ParameterSets)
		if (-not $expected) {
			$expected = @('__AllParameterSets')
		}

		$expectedNormalized = @($expected | ForEach-Object { [string]$_ } | Sort-Object -Unique)
		$coveredSets = @()
		$missingSets = @()
		$hasAnyTests = $cmdletsWithAnyTests.Contains([string]$cmd.Name)

		# Cmdlets sans ParameterSet explicite (fallback)
		if ($expectedNormalized.Count -eq 1 -and $expectedNormalized[0] -eq '__AllParameterSets') {
			$expectedTotal += 1
			if ($hasAnyTests) {
				$coveredTotal += 1
			}
			else {
				$missingTotal += 1
				$missingSets = @('__AllParameterSets')
			}
		}
		else {
			$expectedTotal += $expectedNormalized.Count
			$coveredHash = $null
			if ($parameterSetsCoveredByCmdlet.ContainsKey([string]$cmd.Name)) {
				$coveredHash = $parameterSetsCoveredByCmdlet[[string]$cmd.Name]
			}

			# Simple rule:
			# - Single ParameterSet expected: Describe "Cmdlet" is sufficient
			# - Multiple ParameterSets: need tests by set (Describe "Cmdlet Set")
			$singleSet = ($expectedNormalized.Count -eq 1)

			foreach ($setName in $expectedNormalized) {
				$covered = $false
				if ($coveredHash -and $coveredHash.Contains($setName)) {
					$covered = $true
				}
				elseif ($singleSet -and $hasAnyTests) {
					$covered = $true
				}

				if ($covered) {
					$coveredSets += $setName
					$coveredTotal += 1
				}
				else {
					$missingSets += $setName
					$missingTotal += 1
				}
			}
		}

		$parameterSetCoverageDetails += [pscustomobject]@{
			Name                  = [string]$cmd.Name
			ExpectedParameterSets = $expectedNormalized
			CoveredParameterSets  = @($coveredSets | Sort-Object -Unique)
			MissingParameterSets  = @($missingSets | Sort-Object -Unique)
			HasAnyTests           = [bool]$hasAnyTests
		}
	}

	$parameterSetCoveragePercent = if ($expectedTotal -gt 0) { [math]::Round(($coveredTotal * 100.0) / $expectedTotal, 2) } else { 0.0 }

	# --------------------------
	# Write artifacts
	# --------------------------
	# Build per-cmdlet stats for summary (including per-ParameterSet)
	$cmdletsStats = @()
	foreach ($cmd in @($cmdletsInventory | Sort-Object Name)) {
		$cmdletName = [string]$cmd.Name
		$expectedSets = @($cmd.ParameterSets)
		if (-not $expectedSets) {
			$expectedSets = @('__AllParameterSets')
		}

		$cmdStats = $null
		if ($cmdletTotals.ContainsKey($cmdletName)) {
			$cmdStats = $cmdletTotals[$cmdletName]
		}
		else {
			$cmdStats = New-StatsObject
		}

		$setStats = @()
		if ($cmdletParameterSetTotals.ContainsKey($cmdletName)) {
			foreach ($kv in $cmdletParameterSetTotals[$cmdletName].GetEnumerator() | Sort-Object Name) {
				$setStats += [pscustomobject]@{
					Name  = [string]$kv.Key
					Stats = $kv.Value
				}
			}
		}

		$coverageDetail = $parameterSetCoverageDetails | Where-Object Name -EQ $cmdletName | Select-Object -First 1
		$cmdletsStats += [pscustomobject]@{
			Name                  = $cmdletName
			ExpectedParameterSets = @($expectedSets | ForEach-Object { [string]$_ } | Sort-Object -Unique)
			CoveredParameterSets  = @($coverageDetail.CoveredParameterSets)
			MissingParameterSets  = @($coverageDetail.MissingParameterSets)
			HasAnyTests           = [bool]$coverageDetail.HasAnyTests
			Totals                = $cmdStats
			ByParameterSet        = $setStats
		}
	}

	$summary = [pscustomobject]@{
		GeneratedAt          = $now.ToString('o')
		ModuleName           = $ModuleName
		OutTestsDir          = $OutTestsDir
		TestResults          = $testResultSummary
		ParameterSetCoverage = [pscustomobject]@{
			ExpectedTotal = $expectedTotal
			CoveredTotal  = $coveredTotal
			MissingTotal  = $missingTotal
			Percent       = $parameterSetCoveragePercent
		}
		Cmdlets              = $cmdletsStats
	}

	$summary | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $summaryJsonPath

	$missingParameterSetsByCmdlet = @(
		$parameterSetCoverageDetails |
			Where-Object { $_.MissingParameterSets.Count -gt 0 } |
			Sort-Object Name
	)

	if ($missingParameterSetsByCmdlet.Count -gt 0) {
		$missingCmdlets = @($missingParameterSetsByCmdlet | ForEach-Object Name)
		Write-Warning ("ParameterSets manquants pour {0} cmdlet(s): {1}" -f $missingCmdlets.Count, ($missingCmdlets -join ', '))
	}

	$md = New-Object System.Text.StringBuilder
	[void]$md.AppendLine("# Coverage Report ($ModuleName)")
	[void]$md.AppendLine('')
	[void]$md.AppendLine("Generated: $($now.ToString('yyyy-MM-dd HH:mm:ss'))")
	[void]$md.AppendLine('')
	[void]$md.AppendLine('## Pester Results (NUnitXml)')
	if ($testResultSummary) {
		[void]$md.AppendLine("- Total: $($testResultSummary.Total)")
		[void]$md.AppendLine("- Failures: $($testResultSummary.Failures)")
		[void]$md.AppendLine("- Errors: $($testResultSummary.Errors)")
		[void]$md.AppendLine("- Skipped: $($testResultSummary.Skipped)")
		[void]$md.AppendLine("- Date/Time: $($testResultSummary.Date) $($testResultSummary.Time)")
	}
	else {
		[void]$md.AppendLine("- Missing file: $testResultsXmlPath")
	}
	[void]$md.AppendLine('')

	[void]$md.AppendLine('## ParameterSet Coverage (cmdlets)')
	[void]$md.AppendLine("- Covered: $coveredTotal/$expectedTotal ($parameterSetCoveragePercent%)")
	[void]$md.AppendLine("")
	if ($missingParameterSetsByCmdlet.Count -gt 0) {
		[void]$md.AppendLine('Missing ParameterSets:')
		foreach ($c in $missingParameterSetsByCmdlet) {
			$missingList = ($c.MissingParameterSets -join ', ')
			[void]$md.AppendLine("- $($c.Name): $missingList")
		}
		[void]$md.AppendLine('')
	}
	else {
		[void]$md.AppendLine("All expected ParameterSets are covered (based on test-results.xml).")
		[void]$md.AppendLine('')
	}

	[void]$md.AppendLine("## Results by Cmdlet / ParameterSet (from test-results.xml)")
	if ($cmdletsStats.Count -gt 0) {
		[void]$md.AppendLine('')
		[void]$md.AppendLine('| Cmdlet | ParameterSet | Total | Passed | Failed | Skipped |')
		[void]$md.AppendLine('|---|---|---:|---:|---:|---:|')
		foreach ($c in @($cmdletsStats)) {
			$hasPerSet = $false
			foreach ($ps in @($c.ByParameterSet)) {
				$hasPerSet = $true
				$setDisplay = if ($ps.Name -eq '__Cmdlet__') { '(cmdlet)' } else { $ps.Name }
				$s = $ps.Stats
				[void]$md.AppendLine("| $($c.Name) | $setDisplay | $($s.Total) | $($s.Passed) | $($s.Failed) | $($s.Skipped) |")
			}

			if (-not $hasPerSet) {
				$s = $c.Totals
				[void]$md.AppendLine("| $($c.Name) | (none) | $($s.Total) | $($s.Passed) | $($s.Failed) | $($s.Skipped) |")
			}
		}
		[void]$md.AppendLine('')
	}
	else {
		[void]$md.AppendLine('- No cmdlet statistics extracted from test-results.xml.')
		[void]$md.AppendLine('')
	}

	[void]$md.AppendLine('## Files')
	[void]$md.AppendLine("- test-results.xml: $testResultsXmlPath")
	[void]$md.AppendLine("- cmdlets.parametersets.json: $cmdletsParameterSetsJsonPath")
	[void]$md.AppendLine("- coverage-summary.json: $summaryJsonPath")

	Set-Content -LiteralPath $reportMdPath -Value $md.ToString()

	return $summary
}
