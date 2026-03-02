# PesterTestTools

Generic Pester test utilities for binary PowerShell modules.

---

## Overview

`_pwsh.tests.tools.ps1` provides:

- **Test Environment configuration** — Create default test configuration and auto-import the module from output directory, even when running tests from individual test files (for example, using IDE test runners).
- **Easy run all tests** — Provides a functions to run all tests in the project (`*.Tests.ps1` file by default) with options to override Pester configuration. `Invoke-TestsInJob` runs tests in a dedicated PowerShell job to force import the newly built module DLL.
- **Temp file/directory helpers** — Integrates with Pester's `TestDrive` when available.
- **Coverage report** — Generates a coverage report for every Cmdlet and ParameterSet from Pester NUnitXml output, for ensuring test coverage of all code paths in the module.
- **Custom should operators** — Provides additional Should operators for Pester assertions: `Should -TranscriptExecutionMatch`, `Should -HaveSameItems` and `Should -HaveItems`.

---

## Basic setup

### 1. Files structure

```
MyModule/
├── out/
│   └── publish/
│       └── MyModule/
│           ├── MyModule.psd1
│           ├── MyModule.dll
│           └── (...)
├── src/
│   └── C# source files
├── tests/
│   ├── _pwsh.tests.tools.ps1
│   ├── _pester.config.psd1
│   ├── Get-MyThing.Tests.ps1
│   └── [*].Tests.ps1
├── run.ps1
└── // other project files
```

### 2. Copy scripts in your project
- Copy [PesterTestTools/_pwsh.tests.tools.ps1](./_pwsh.tests.tools.ps1) of this repo to `tests/_pwsh.tests.tools.ps1` in your project.
- Copy [PesterTestTools/_pester.config.psd1](./_pester.config.psd1) of this repo to `tests/_pester.config.psd1` in your project.


### 3. Edit  `tests/_pester.config.psd1`

Edit base Pester configuration as needed, but make sure to keep compatibility with the `tests/_pwsh.tests.tools.ps1` script.

Minimal changes :
- `<ModuleName>` -> your module name (used to compute the default path to the built .psd1 file)

```powershell
# [...]

@{
	# Default configuration for `_pwsh.tests.tools.ps1`, not used by Pester directly
	TestsToolsDefaultConfig = @{
		# Path to the built module .psd1 file, used for tests initialization.
		ModulePSD1Path = './out/publish/<ModuleName>/<ModuleName>.psd1'
	}

    # [...]
}
```


### 4. Include init block in all tests files

If you want the ability to run tests directly from test files (for example, to run tests using your IDE tools), you must include this code block in all your test files to import `_pwsh.tests.tools.ps1` if it is not already imported, and to initialize the test environment with default values ​​if it is not already initialized in your PowerShell session.

`tests/<Cmdlet-Name>.Tests.ps1` :
```powershell
BeforeAll {
    if (-not (Get-Command Initialize-TestEnvironment -ErrorAction SilentlyContinue)) {
        . "$PSScriptRoot/_pwsh.tests.tools.ps1"
    }
    Initialize-TestEnvironment -SkipIfInitialized
}

# [...]
```


### 5. Integrate run tests function in your build/test script

```powershell
# Example: `run.ps1` in the root of your project
[CmdletBinding()]
param(
	# Mode to run the script
	[Parameter()][ValidateSet('Package', 'Tests', 'Documentation')]
    [string]$Mode = 'Package',

	# The verbosity of output for `-Mode Tests`, options are: 'None', 'Normal', 'Detailed' and 'Diagnostic'.
	# If not specified, value defined in `_pester.config.psd1` will be used.
	[Parameter()][ValidateSet('None', 'Normal', 'Detailed', 'Diagnostic', '')]
    [string]$Verbosity,

	# The verbosity of stacktrace output for `-Mode Tests`, options are: 'None', 'FirstLine', 'Filtered' and 'Full'.
	# If not specified, value defined in `_pester.config.psd1` will be used.
	[Parameter()][ValidateSet('None', 'FirstLine', 'Filtered', 'Full', '')]
    [string]$StackTraceVerbosity,

	# Override Pester configuration (advanced usage, only for `-Mode Tests`).
	[Parameter()]   [hashtable]$PesterConfig
)

$BuildedPSD1Path = Join-Path $PSScriptRoot "out/publish/$ModuleName/$ModuleName.psd1"

# [...]

function Invoke-Tests {
	Write-Host '=== Tests Mode ==='

	# Load tests tools functions
	. "$PSScriptRoot/tests/_pwsh.tests.tools.ps1"

	# Run tests in a dedicated PowerShell job to force import new builded DLL
	Invoke-TestsInJob `
		-ProjectRoot $PSScriptRoot `
		-ModulePSD1Path $BuildedPSD1Path `
		-Verbosity $Verbosity `
		-StackTraceVerbosity $StackTraceVerbosity `
		-PesterConfig $PesterConfig `
		-CoverageReport
}

if ($Mode -eq 'Tests') {
    Invoke-Tests
}

# [...]
```

---

## Tests naming for Cmdlet/ParameterSet coverage tracking

Pester tests on PowerShell modules can't generate coverage reports to C# source code for binary modules. For ensuring tests to all Cmdlets and ParameterSets, a system with naming conventions define how to name `Describe` blocks in Pester tests so that the tool can **automatically map tests to cmdlets and their ParameterSets**. Accurate naming is essential for the coverage report to correctly track test coverage across all code paths. Coverage report is generated by the `New-TestsCoverageReport` function, called by `Test-PowerShellModule` when the `-CoverageReport` switch is used.

### Naming requirements for `Describe` and `Context` blocks

All tests **MUST** be placed within a `Describe` block named `Cmdlet <CmdletName>` containing `Context` blocks. The Context block names follow two patterns to map tests to cmdlet ParameterSets. Comments can be added after a space and are ignored by the mapping logic. This requirement ensures tests are correctly mapped to cmdlets in the coverage report.

| Describe | Context | Use case |
|---------|---------|----------|
| `Cmdlet <CmdletName>` | `<CmdletName>` | `Describe 'Cmdlet Get-MyThing' { Context 'Get-MyThing' { ... } }` — Cmdlet with single or default ParameterSet |
| `Cmdlet <CmdletName>` | `<CmdletName>/ParameterSet=<ParameterSetName>` | `Describe 'Cmdlet Get-MyThing' { Context 'Get-MyThing/ParameterSet=ByName' { ... } }` — To target a specific ParameterSet |

Optional comments can be added after a space, for example: `Get-MyThing/ParameterSet=ByName (default)` or `Get-MyThing find by path`.

### How the mapping works

When `New-TestsCoverageReport` analyzes Pester NUnitXml test results:

1. **Extracts `Describe`, `Context`, and `It` names** — Pester generates test-case names in the form `<Describe>.<Context>.<It>`, so the tool extracts these portions
2. **Validates Describe** — Checks that Describe matches the pattern `Cmdlet <CmdletName>`
3. **Applies mapping rules in order** (first match wins on the Context portion):
   - Explicit pattern: `CmdletName/ParameterSet=ParameterSetName`
   - Fallback context: `CmdletName` (maps to cmdlet with no explicit ParameterSet)
4. **Validates cmdlet names** — The `<CmdletName>` extracted from the Context must match the `<CmdletName>` in the Describe block
5. **Extracts ParameterSet names** — ParameterSet names are extracted from the explicit pattern and used as-is (no normalization needed with the new format)

### Practical examples

For a cmdlet `Get-MyThing` with three ParameterSets (`Default`, `ByName`, `ByPath`):

```powershell
# Single-set cmdlet or default parameter set
Describe 'Cmdlet Get-MyThing' { 
    Context 'Get-MyThing' {
        It 'returns all items' { ... }
    }
}  # Maps to: Get-MyThing (no explicit ParameterSet)

# Named parameter set
Describe 'Cmdlet Get-MyThing' { 
    Context 'Get-MyThing/ParameterSet=ByName' {
        It 'finds by name' { ... }
    }
}  # Maps to: Get-MyThing -> ParameterSet: ByName

# With comment (comment is ignored)
Describe 'Cmdlet Get-MyThing' { 
    Context 'Get-MyThing/ParameterSet=ByPath finding by path' {
        It 'finds by path' { ... }
    }
}  # Maps to: Get-MyThing -> ParameterSet: ByPath (comment ignored)

# Simple with comment
Describe 'Cmdlet Get-MyThing' {
    Context 'Get-MyThing returning all items' {
        It 'returns all' { ... }
    }
}  # Maps to: Get-MyThing (no explicit ParameterSet, comment ignored)
```

### Coverage report outputs

The tool generates three artifacts in the tests output folder (default: `out/tests/`):

- **`cmdlets.parametersets.json`** — Machine-readable inventory of all cmdlets and their ParameterSets
- **`coverage-summary.json`** — Per-cmdlet and per-ParameterSet statistics in JSON format
- **`coverage-report.md`** — Human-readable markdown report with:
  - Pester result summary
  - Overall ParameterSet coverage percentage
  - List of missing (untested) ParameterSets
  - Detailed table with per-cmdlet / per-ParameterSet test counts and results

### Important naming guidelines

To ensure accurate coverage mapping:

1. **Always use Describe block named `Cmdlet <CmdletName>`** — This is required; tests without proper Describe structure will be ignored
2. **Cmdlet name in Context must match the Describe block** — The `<CmdletName>` in `Context '<CmdletName>...'` must exactly match the cmdlet name in the Describe block
3. **Use slash-notation for ParameterSets** — Use `<CmdletName>/ParameterSet=<ParameterSetName>` format, not spaces or dots
4. **Comments are optional and separated by a single space** — Any text after the first space in the Context name is treated as a comment and ignored by the mapping
5. **Keep names simple and unambiguous** — Complex or creative names may not map correctly
6. **Avoid extra spaces or special characters** (except `/` and `=` for ParameterSet syntax) — Stick to alphanumeric, hyphens, and underscores
7. **Use consistent naming** — Similar cmdlets should use similar naming patterns

### Limitations and edge cases

- **Tests must follow naming conventions** — Describe must be `Cmdlet <CmdletName>` and Context must follow one of the two patterns
- **Slash-notation required for ParameterSets** — Use `CmdletName/ParameterSet=SetName` format; old dot-notation or space-separated formats are not supported
- **Unknown cmdlets** — If a Describe doesn't match the pattern `Cmdlet <CmdletName>` or Context cmdlet name doesn't match, the test is ignored
- **Synthetic parameter sets** — Cmdlets with no explicit ParameterSets in runtime metadata are represented by a single synthetic set in the inventory
- **Case sensitivity** — ParameterSet names are case-sensitive; ensure they match exactly

---

## Custom should operators

Three custom Should operators are provided to enhance test assertions:
- `Should -TranscriptExecutionMatch`: For validating command output via transcript capture.
- `Should -HaveSameItems`: For comparing collections regardless of order.
- `Should -HaveItems`: For verifying a collection contains at least specified items.

---

### `Should -TranscriptExecutionMatch`

Executes a ScriptBlock under transcript capture and verifies the output matches a regular expression.

**Syntax:**
```powershell
{ Some-Command -Option Value } | Should -TranscriptExecutionMatch 'pattern'
```

**Parameters:**
- `ActualValue` — A ScriptBlock to execute (received via pipeline)
- `ExpectedPattern` — Regular expression pattern to match against transcript output (supports multiline / dot-all)
- `-Because` — Optional justification message
- `-Not` — Negate the expectation

**Behavior:**
- Starts a transcript in the current `TestDrive` (if available) or a temp folder
- Executes the ScriptBlock
- Evaluates transcript content against the regex pattern
- Automatically cleans up transcript files
- Compatible with native Should semantics including `-Not`

**Example:**
```powershell
{ Get-Item -Path 'nonexistent' -WhatIf } | Should -TranscriptExecutionMatch 'What if'
{ Get-Process } | Should -Not -TranscriptExecutionMatch 'Error|Warning'
```

---

### `Should -HaveSameItems`

Compares two collections for equivalence regardless of order using `Compare-Object`.

**Syntax:**
```powershell
$actual | Should -HaveSameItems $expected
```

**Parameters:**
- `ActualValue` — The actual collection to compare (supports null)
- `ExpectedValue` — The expected collection to compare against (supports null)
- `-Because` — Optional justification message
- `-Not` — Negate the expectation

**Behavior:**
- Succeeds if both collections contain the same elements, regardless of order
- Handles null cases (both null = success, one null = failure)
- Uses `Compare-Object` internally
- Works with arrays and single values

**Example:**
```powershell
$actual = @('a', 'b', 'c')
$expected = @('c', 'a', 'b')
$actual | Should -HaveSameItems $expected  # ✓ Pass (same elements, different order)

$actual | Should -Not -HaveSameItems @('x', 'y', 'z')  # ✓ Pass (different items)
```

---

### `Should -HaveItems`

Verifies that a collection contains at least all specified items (extra items allowed).

**Syntax:**
```powershell
$actual | Should -HaveItems $expectedItems
```

**Parameters:**
- `ActualValue` — The actual collection to check
- `ExpectedValue` — Items that must be present in the actual collection
- `-Because` — Optional justification message
- `-Not` — Negate the expectation

**Behavior:**
- Succeeds if the actual collection contains all expected items
- Extra items in the actual collection are allowed
- Uses `Compare-Object` with `IncludeEqual` internally
- Reports which items are missing on failure

**Example:**
```powershell
$actual = @('a', 'b', 'c', 'd')
$expected = @('b', 'a')
$actual | Should -HaveItems $expected  # ✓ Pass (has all required items 'a' and 'b')

$actual | Should -Not -HaveItems @('x', 'y')  # ✓ Pass (missing items 'x' and 'y')
```

---

## Available functions

### Initialization

| Function | Description |
|---|---|
| `Initialize-TestEnvironment` | Initializes the test environment and imports the packaged module (idempotent). It loads base Pester config, computes defaults and imports the built module PSD1 for testing. |

Parameters of `Initialize-TestEnvironment`:
- `-ModulePSD1Path` — Path to the built module `.psd1` to import for testing. Defaults to the `TestsToolsDefaultConfig.ModulePSD1Path` value from `_pester.config.psd1` (typically `./out/publish/<ModuleName>/<ModuleName>.psd1`).
- `-ProjectRoot` — Root directory of the project (default: parent of the `tests/` script directory).
- `-PesterConfigPath` — Path to the Pester base configuration PSD1 file (default: `./_pester.config.psd1` under the tests folder).
- `-SkipIfInitialized` — Switch to skip re-initialization when the environment is already initialized in the session.

### Configuration

| Function | Description |
|---|---|
| `Get-PesterTestToolsConfig` | Returns the current test tools configuration hashtable (throws if the environment is not initialized). |


### Run tests

| Function | Description | Recommended use |
|---|---|---|
| **`Invoke-TestsInJob`** | **Runs tests in a dedicated PowerShell job to avoid DLL caching issues.** Launches test execution in an isolated process with real-time output streaming. | ✅ **Production environments & CI/CD pipelines** |
| `Test-PowerShellModule` | Runs Pester tests using the loaded test configuration and optionally generates a coverage report. Internally merges any provided Pester configuration overrides and calls `Invoke-Pester`. After the run, test results are copied with a timestamped filename for historical tracking. | IDE test runners, interactive debugging |

#### `Invoke-TestsInJob` (Recommended)

Executes tests in a dedicated PowerShell job to prevent issues when a previous version of a DLL has been imported in the current session.

**Parameters:**
- `-ModulePSD1Path` — Path to the built module `.psd1` to import for testing. Defaults to parent directory of script.
- `-ProjectRoot` — Root directory of the project (default: parent of `_pwsh.tests.tools.ps1`). Defaults value computed from `$PSScriptRoot`.
- `-Verbosity` — Output verbosity; one of `None`, `Normal`, `Detailed`, `Diagnostic`. If empty, uses Pester config value.
- `-StackTraceVerbosity` — Stack trace verbosity; one of `None`, `FirstLine`, `Filtered`, `Full`. If empty, uses Pester config value.
- `-PesterConfig` — Hashtable of Pester configuration overrides (advanced usage).
- `-CoverageReport` — Switch to generate a ParameterSet coverage report after tests complete.

#### `Test-PowerShellModule`

Parameters:
- `-Verbosity` — Output verbosity; one of `None`, `Normal`, `Detailed`, `Diagnostic`. If omitted, the value from the Pester base config is used.
- `-StackTraceVerbosity` — Stack trace verbosity; one of `None`, `FirstLine`, `Filtered`, `Full`. If omitted, the value from the Pester base config is used.
- `-PesterConfig` — Hashtable of Pester configuration overrides (merged with the loaded base config).
- `-CoverageReport` — Switch to generate a ParameterSet coverage report after tests (invokes `New-TestsCoverageReport`).

### Temp file utilities

| Function | Description |
|---|---|
| `Get-TestsTempRoot` | Returns `$TestDrive` when available (Pester TestDrive) or `[System.IO.Path]::GetTempPath()` as fallback. |
| `New-TestsTempDirectory [-Prefix]` | Creates a uniquely-named temporary directory. `-Prefix` defaults to the configured `DefaultTempPrefix` from the test tools config. |
| `New-TestsTempFile -Content <string> [-Extension] [-Prefix] [-Directory]` | Creates a uniquely-named temporary file containing the provided content. Defaults: `-Extension` = `.txt`, `-Prefix` = `tmpfile`, `-Directory` = temp root. |
| `Remove-TestsItemSafe -Path <string[]>` | Safely removes files or directories (ignores errors and missing items). |

### Coverage report

| Function | Description |
|---|---|
| `New-TestsCoverageReport [-PesterConfig <PesterConfiguration>]` | Generates a ParameterSet coverage report from Pester NUnitXml test results. Produces `coverage-report.md` and `coverage-summary.json` in the configured tests output folder (default: `out/tests/`). Requires Pester test results to be enabled and in `NUnitXml` format. |

Reads the test results file configured by `_pester.config.psd1` (typically `out/tests/test-results.xml`) and the generated `cmdlets.parametersets.json` inventory. The function parses Pester NUnitXml `test-case` entries to map tests to cmdlet ParameterSets and produces per-cmdlet / per-ParameterSet statistics.

Detailed behaviour and naming conventions

- Prerequisites: `New-TestsCoverageReport` requires the project's Pester configuration to have `TestResult.Enabled` set and `TestResult.OutputFormat` set to `NUnitXml`. The path used is the `TestResult.OutputPath` value from the loaded Pester config.

- Cmdlets inventory: the function builds an inventory by calling `Get-Command -Module $ModuleName -CommandType Cmdlet` and collecting each cmdlet's `ParameterSets` (unique names). This inventory is written to `cmdlets.parametersets.json` in the tests output folder.

- Parsing test results: the function reads the NUnitXml `test-case` nodes and inspects the `name` attribute. Pester produces test-case names in the form `<Describe>.<Context>.<It>`, so the tool extracts the `Describe` and `Context` portions, validates that Describe matches the pattern `Cmdlet <CmdletName>`, and then applies mapping rules to the Context portion. Comments in the Context (separated by a single space) are ignored.

- Mapping rules (applied in order, on the Context portion):
  1. Describe validation: Describe must be in the form `Cmdlet <CmdletName>` (required)
  2. Explicit pattern: `CmdletName/ParameterSet=ParameterSetName`
  3. Fallback context: `CmdletName` (maps test to cmdlet with no explicit ParameterSet)

- Normalization: the new slash-notation format (`CmdletName/ParameterSet=SetName`) makes ParameterSet names unambiguous and does not require additional normalization. Comments can be included after the first space and are automatically ignored during mapping.

- Statistics aggregation: for each mapped test-case the tool updates counters per-cmdlet and per-ParameterSet. Result mapping rules are: `Success` → Passed, `Failure` → Failed, `Skipped|Ignored|NotRun` → Skipped, `Inconclusive` → Inconclusive, otherwise counted as Other.

- Outputs: the tool writes three main artifacts in the tests output folder (by default `out/tests/`):
	- `cmdlets.parametersets.json` — generated inventory of cmdlets and their ParameterSets.
	- `coverage-summary.json` — machine-readable summary with per-cmdlet and per-ParameterSet stats.
	- `coverage-report.md` — human-readable markdown report containing Pester result summary, overall ParameterSet coverage percentage, a list of missing ParameterSets (if any) and a table with per-cmdlet / per-ParameterSet totals.

- Naming guidelines for tests: to ensure accurate mapping, structure your tests with `Describe` and `Context` blocks and both must follow naming conventions. The Describe MUST be named `Cmdlet <CmdletName>` and the Context must follow one of the two patterns. Comments are optional and separated by a space. Examples:
	- `Describe 'Cmdlet Get-MyThing' { Context 'Get-MyThing' { ... } }` — single-set cmdlet (no ParameterSet in context)
	- `Describe 'Cmdlet Get-MyThing' { Context 'Get-MyThing returning all items' { ... } }` — single-set cmdlet with comment
	- `Describe 'Cmdlet Get-MyThing' { Context 'Get-MyThing/ParameterSet=ByName' { ... } }` — targets the `ByName` ParameterSet
	- `Describe 'Cmdlet Get-MyThing' { Context 'Get-MyThing/ParameterSet=ByPath finding by path' { ... } }` — `ByPath` ParameterSet with comment

- Limitations: 
	- Tests must be in a Describe block named `Cmdlet <CmdletName>` with a Context block following the two naming patterns; tests without proper structure will be ignored for coverage mapping
	- Context names must use the slash-notation (`CmdletName/ParameterSet=SetName`) for ParameterSet targeting; old dot-notation or space-separated formats are no longer supported
	- If a test Describe does not match the pattern `Cmdlet <CmdletName>` or the Context cmdlet name does not match, the test is ignored for coverage mapping
	- Cmdlets with no explicit ParameterSets in the runtime metadata will be represented by a single synthetic set in the inventory


