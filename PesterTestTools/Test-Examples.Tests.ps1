BeforeAll {
    if (-not (Get-Command Initialize-TestEnvironment -ErrorAction SilentlyContinue)) {
        . "$PSScriptRoot/_pwsh.tests.tools.ps1"
    }
    Initialize-TestEnvironment -SkipIfInitialized
}

Describe 'Cmdlet Test-ExempleNoParameterSet' {
	Context 'Test-ExempleNoParameterSet' {
		It 'My test 1' {
			"Hello" | Should -BeExactly 'Hello'
		}
	}
}

Describe 'Cmdlet Test-ExempleWithParameterSet' {
	Context 'Test-ExempleWithParameterSet/ParameterSet=Set1' {
		It 'My test 2' {
			"Hello" | Should -BeExactly 'Hello'
		}
	}

	Context 'Test-ExempleWithParameterSet/ParameterSet=Set2' {
		It 'My test 3' {
			"Hello" | Should -BeExactly 'Hello'
		}
	}
}