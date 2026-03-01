# PesterTestTools

Generic Pester test utilities for binary PowerShell modules.

Source: [github.com/jul-m/Dev.Tools/tree/main/PesterTestTools](https://github.com/jul-m/Dev.Tools/tree/main/PesterTestTools)

## Overview

`_tests.tools.ps1` provides:

- **Environment init** — imports the binary module under test from `out/publish/<ModuleName>`
- **Temp file/directory helpers** — integrates with Pester's `TestDrive` when available
- **Assertion helpers** — ParameterSet completeness assertions
- **Coverage report** — generates a ParameterSet coverage report from Pester NUnitXml output

Designed to be dot-sourced from a per-project shim that configures the module name and project-specific defaults. Each consumer keeps its own `tests/_tests.tools.ps1` shim (see [Consumer setup](#consumer-setup) below).

## Consumer setup

### 1. Create `tests/_tests.tools.ps1` in your project

Minimal shim:

```powershell
# tests/_tests.tools.ps1
# Source: https://github.com/jul-m/Dev.Tools/tree/main/PesterTestTools

$script:_DevToolsTestScript = $null
if ($env:DEV_TOOLS_PATH) {
    $script:_DevToolsTestScript = Join-Path $env:DEV_TOOLS_PATH 'PesterTestTools/_tests.tools.ps1'
}
if (-not $script:_DevToolsTestScript -or -not (Test-Path $script:_DevToolsTestScript)) {
    $script:_DevToolsTestScript = Join-Path $PSScriptRoot '../../Dev.Tools/PesterTestTools/_tests.tools.ps1'
}
if (-not (Test-Path $script:_DevToolsTestScript)) {
    throw "Dev.Tools PesterTestTools not found at '$($script:_DevToolsTestScript)'. " +
          "Clone https://github.com/jul-m/Dev.Tools as a sibling directory, or set `$env:DEV_TOOLS_PATH."
}

. $script:_DevToolsTestScript

Set-PesterTestToolsConfig -ModuleName 'My.Module' -DefaultFileExtension '.ext' -DefaultTempPrefix 'mytests'
```

### 2. Dot-source it in each test file

```powershell
BeforeAll {
    $toolsPath = Join-Path $PSScriptRoot '_tests.tools.ps1'
    if (-not (Get-Command Initialize-TestEnvironment -ErrorAction SilentlyContinue)) {
        . $toolsPath
    }
    Initialize-TestEnvironment
}
```

### 3. Create `tests/_pester.config.psd1`

See [_pester.config.example.psd1](./_pester.config.example.psd1) for a ready-to-use template.

### 4. Wire up `run.ps1 -Mode Tests`

```powershell
function Invoke-Tests {
    $testsToolsPath = Join-Path $ProjectRoot 'tests/_tests.tools.ps1'
    if (Test-Path $testsToolsPath) { . $testsToolsPath }

    Initialize-TestEnvironment -ProjectRoot $ProjectRoot -ModulePath $ModulePath

    Import-Module Pester
    $config = [PesterConfiguration]::new((Import-PowerShellDataFile $PesterDefaultConfigPath))
    $result  = Invoke-Pester -Configuration $config

    try {
        New-TestsCoverageReport -ProjectRoot $ProjectRoot | Out-Null
    } catch {
        Write-Warning "Coverage report failed: $($_.Exception.Message)"
    }

    if ($result.FailedCount -gt 0) { Write-Error "$($result.FailedCount) test(s) failed." }
}
```

## Available functions

### Configuration

| Function | Description |
|---|---|
| `Set-PesterTestToolsConfig` | Sets module name, default file extension and temp prefix |
| `Get-PesterTestToolsConfig` | Returns the current configuration hashtable |

### Initialization

| Function | Description |
|---|---|
| `Initialize-TestEnvironment` | Imports the module from `out/publish/<ModuleName>` (idempotent) |

Parameters of `Initialize-TestEnvironment`:
- `-ModuleName` — overrides the configured module name
- `-ProjectRoot` — root directory of the project (default: parent of `tests/`)
- `-ModulePath` — explicit path to the published module (overrides the computed default)

### Temp file utilities

| Function | Description |
|---|---|
| `Get-TestsTempRoot` | Returns `$TestDrive` or `[IO.Path]::GetTempPath()` |
| `New-TestsTempDirectory [-Prefix]` | Creates a uniquely-named temp directory |
| `New-TestsTempFile -Content [...] [-Extension] [-Prefix] [-Directory]` | Creates a uniquely-named temp file |
| `Remove-TestsItemSafe -Path` | Removes files/directories silently (no error on missing) |

### Assertion helpers

| Function | Description |
|---|---|
| `Assert-CommandParameterMandatoryInAllSets -CommandName -ParameterName` | Fails if the parameter is not mandatory in every ParameterSet |
| `Assert-CommandParameterSetRequiresAnyOf -CommandName -ParameterNames` | Fails if none of the listed parameters is mandatory in any ParameterSet |

### Coverage report

| Function | Description |
|---|---|
| `New-TestsCoverageReport [-ProjectRoot] [-OutTestsDir] [-ModuleName]` | Generates `coverage-report.md` and `coverage-summary.json` in `out/tests/` |

Reads `out/tests/test-results.xml` (NUnitXml) and `out/tests/cmdlets.parametersets.json` (auto-generated on first run).

#### Test naming conventions for ParameterSet tracking

```powershell
Describe 'Get-MyThing'                 { ... }  # single-set cmdlet
Describe 'Get-MyThing ByName'          { ... }  # targets the 'ByName' ParameterSet
Describe 'Get-MyThing ByPath (Default)'{ ... }  # suffix in parens is stripped
```

## Path resolution

The shim looks for Dev.Tools in this order:

1. `$env:DEV_TOOLS_PATH/PesterTestTools/_tests.tools.ps1` — useful in CI
2. `../../Dev.Tools/PesterTestTools/_tests.tools.ps1` relative to `tests/` — works when repos are siblings

## Scope notes

Configuration is stored in `$global:_PesterTestToolsConfig` to survive Pester V5 container scope boundaries. The `Initialized` flag prevents re-importing the module across test files.
