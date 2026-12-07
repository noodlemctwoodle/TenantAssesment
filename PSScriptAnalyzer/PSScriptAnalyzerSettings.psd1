<#
    PSScriptAnalyzer profile for every PowerShell file in this repository, taken from the Cartographer repository.
    PSScriptAnalyzer/Invoke-Lint.ps1 runs every file through it, and CI runs that on every push and pull request.
    Every built-in rule runs at every severity, plus the opt-in rules the coding standard needs: OTBS braces,
    consistent whitespace and indentation, aligned hashtables, lowercase keywords and operators, single-quoted
    constant strings, no semicolon line terminators, named parameters and comment-based help on every function.
    PSUseCorrectCasing checks keywords and operators here. Command casing is checked in a second pass with
    PSScriptAnalyzerFormatting.psd1, because mixed with every other rule its command lookup can crash
    PSScriptAnalyzer 1.25 (PSScriptAnalyzer issue 1708).
#>
@{
    IncludeDefaultRules = $true
    Severity            = @('Error', 'Warning', 'Information', 'ParseError')
    Rules               = @{
        PSAvoidSemicolonsAsLineTerminators        = @{
            Enable = $true
        }
        PSAvoidUsingDoubleQuotesForConstantString = @{
            Enable = $true
        }
        PSAvoidUsingPositionalParameters          = @{
            Enable           = $true
            CommandAllowList = @()
        }
        PSProvideCommentHelp                      = @{
            Enable                  = $true
            ExportedOnly            = $false
            BlockComment            = $true
            VSCodeSnippetCorrection = $false
            Placement               = 'begin'
        }
        PSUseSingularNouns                        = @{
            Enable = $true
        }
        <# OTBS: the opening brace on the same line, and else, elseif, catch and finally on the closing brace line. #>
        PSPlaceOpenBrace                          = @{
            Enable             = $true
            OnSameLine         = $true
            NewLineAfter       = $true
            IgnoreOneLineBlock = $true
        }
        PSPlaceCloseBrace                         = @{
            Enable             = $true
            NewLineAfter       = $false
            IgnoreOneLineBlock = $true
            NoEmptyLineBefore  = $false
        }
        PSUseConsistentIndentation                = @{
            Enable              = $true
            Kind                = 'space'
            PipelineIndentation = 'IncreaseIndentationForFirstPipeline'
            IndentationSize     = 4
        }
        PSUseConsistentWhitespace                 = @{
            Enable                                  = $true
            CheckInnerBrace                         = $true
            CheckOpenBrace                          = $true
            CheckOpenParen                          = $true
            CheckOperator                           = $true
            CheckPipe                               = $true
            CheckPipeForRedundantWhitespace         = $true
            CheckSeparator                          = $true
            CheckParameter                          = $true
            IgnoreAssignmentOperatorInsideHashTable = $true
        }
        PSAlignAssignmentStatement                = @{
            Enable         = $true
            CheckHashtable = $true
        }
        PSUseCorrectCasing                        = @{
            Enable        = $true
            CheckCommands = $false
            CheckKeyword  = $true
            CheckOperator = $true
        }
    }
}
