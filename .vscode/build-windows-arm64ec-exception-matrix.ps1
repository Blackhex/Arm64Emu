[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$RunId,
    [string]$VisualStudioRoot,
    [string]$WindowsSdkVersion = '10.0.26100.0',
    [ValidateSet('x64-exe-ec-dll', 'ec-exe-x64-dll', 'mixed-image', 'All')]
    [string]$Topology = 'x64-exe-ec-dll',
    [ValidateSet('MD', 'MT', 'All')]
    [string]$RuntimeLibrary = 'MD',
    [ValidateSet('Od', 'O2', 'All')]
    [string]$Optimization = 'Od'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Assert-WorkspaceOwnedPath {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$WorkspaceRoot,
        [Parameter(Mandatory = $true)][string]$WorkspacePrefix
    )

    if (($Path -ne $WorkspaceRoot) -and -not $Path.StartsWith($WorkspacePrefix, [StringComparison]::OrdinalIgnoreCase)) {
        throw "Path escapes workspace root: $Path"
    }

    $cursor = $Path
    while ($true) {
        if (Test-Path -LiteralPath $cursor) {
            $item = Get-Item -LiteralPath $cursor -Force -ErrorAction Stop
            if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
                throw "Workspace path uses a reparse-point ancestor: $cursor"
            }
        }

        if ($cursor -eq $WorkspaceRoot) {
            break
        }

        $parent = Split-Path -Path $cursor -Parent
        if ([string]::IsNullOrEmpty($parent) -or $parent -eq $cursor) {
            break
        }
        $cursor = $parent
    }
}

if (($RunId.Length -gt 64) -or
    ($RunId -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$') -or
    ($RunId -in @('.', '..')) -or
    $RunId.Contains(':') -or
    $RunId.EndsWith('.') -or
    $RunId.Contains([IO.Path]::DirectorySeparatorChar) -or
    $RunId.Contains([IO.Path]::AltDirectorySeparatorChar) -or
    [IO.Path]::IsPathRooted($RunId) -or
    ($RunId -match '^(?i:con|prn|aux|nul|com[1-9]|lpt[1-9])(?:\..*)?$')) {
    throw "RunId must be a single safe leaf name: $RunId"
}

$workspaceRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$workspacePrefix = if ($workspaceRoot.EndsWith([IO.Path]::DirectorySeparatorChar)) {
    $workspaceRoot
} else {
    $workspaceRoot + [IO.Path]::DirectorySeparatorChar
}
$outputBase = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../build/windows-arm64ec-exception-matrix'))
$outputRoot = [IO.Path]::GetFullPath((Join-Path $outputBase $RunId))

foreach ($pathEntry in @($outputBase, $outputRoot)) {
    Assert-WorkspaceOwnedPath -Path $pathEntry -WorkspaceRoot $workspaceRoot -WorkspacePrefix $workspacePrefix
}

if (Test-Path -LiteralPath $outputRoot) {
    throw "Output root already exists: $outputRoot"
}

if ($VisualStudioRoot -and -not (Test-Path -LiteralPath $VisualStudioRoot -PathType Container)) {
    throw "VisualStudioRoot not found: $VisualStudioRoot"
}

function Import-AstFunctions {
    param(
        [Parameter(Mandatory = $true)][System.Management.Automation.Language.Ast]$Ast,
        [Parameter(Mandatory = $true)][string]$SourcePath,
        [Parameter(Mandatory = $true)][string[]]$Names
    )

    foreach ($name in $Names) {
        $matches = @($Ast.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
        }, $true))
        if ($matches.Count -ne 1) {
            throw "Expected exactly one helper definition for $name in $SourcePath"
        }
        . ([scriptblock]::Create($matches[0].Extent.Text))
    }
}

function Get-MatrixCanonicalSelectorValue {
    param(
        [Parameter(Mandatory = $true)][string]$SelectorName,
        [Parameter(Mandatory = $true)][string]$Value
    )

    $canonicalBySelector = @{
        'Topology' = @{
            'x64-exe-ec-dll' = 'x64-exe-ec-dll'
            'ec-exe-x64-dll' = 'ec-exe-x64-dll'
            'mixed-image' = 'mixed-image'
            'all' = 'All'
        }
        'RuntimeLibrary' = @{
            'md' = 'MD'
            'mt' = 'MT'
            'all' = 'All'
        }
        'Optimization' = @{
            'od' = 'Od'
            'o2' = 'O2'
            'all' = 'All'
        }
    }

    $selectorTable = $canonicalBySelector[$SelectorName]
    if ($null -eq $selectorTable) {
        throw "Unknown selector $SelectorName"
    }

    $key = $Value.ToLowerInvariant()
    if (-not $selectorTable.ContainsKey($key)) {
        throw "Unsupported $SelectorName selector value: $Value"
    }

    return $selectorTable[$key]
}

function Get-MatrixBuildIdentity {
    param(
        [Parameter(Mandatory = $true)][string]$RuntimeLibraryValue,
        [Parameter(Mandatory = $true)][string]$OptimizationValue,
        [Parameter(Mandatory = $true)][string]$TopologyValue
    )

    return "$RuntimeLibraryValue/$OptimizationValue/$TopologyValue"
}

function Get-MatrixBuildVariant {
    param(
        [Parameter(Mandatory = $true)][string]$TopologyValue,
        [Parameter(Mandatory = $true)][string]$RuntimeLibraryValue,
        [Parameter(Mandatory = $true)][string]$OptimizationValue
    )

    if ($RuntimeLibraryValue -eq 'MD' -and $OptimizationValue -eq 'O2') {
        if ($TopologyValue -eq 'x64-exe-ec-dll') {
            return 'pilot'
        }
        if ($TopologyValue -eq 'ec-exe-x64-dll') {
            return 'reverse'
        }
        if ($TopologyValue -eq 'mixed-image') {
            return 'mixed'
        }
    }

    if ($RuntimeLibraryValue -eq 'MD' -and $OptimizationValue -eq 'Od') {
        if ($TopologyValue -eq 'x64-exe-ec-dll') {
            return 'pilot'
        }
        if ($TopologyValue -eq 'ec-exe-x64-dll') {
            return 'reverse'
        }
        if ($TopologyValue -eq 'mixed-image') {
            return 'mixed'
        }
    }
    if ($RuntimeLibraryValue -eq 'MT' -and $OptimizationValue -eq 'Od') {
        if ($TopologyValue -eq 'x64-exe-ec-dll') {
            return 'pilot'
        }
        if ($TopologyValue -eq 'ec-exe-x64-dll') {
            return 'reverse'
        }
        if ($TopologyValue -eq 'mixed-image') {
            return 'mixed'
        }
    }
    if ($RuntimeLibraryValue -eq 'MT' -and $OptimizationValue -eq 'O2') {
        if ($TopologyValue -eq 'x64-exe-ec-dll') {
            return 'pilot'
        }
        if ($TopologyValue -eq 'ec-exe-x64-dll') {
            return 'reverse'
        }
        if ($TopologyValue -eq 'mixed-image') {
            return 'mixed'
        }
    }

    $requested = Get-MatrixBuildIdentity -RuntimeLibraryValue $RuntimeLibraryValue -OptimizationValue $OptimizationValue -TopologyValue $TopologyValue
    throw "Unsupported matrix selector $requested (supported: MD/Od/x64-exe-ec-dll, MD/Od/ec-exe-x64-dll, MD/Od/mixed-image, MD/O2/x64-exe-ec-dll, MD/O2/ec-exe-x64-dll, MD/O2/mixed-image, MT/Od/x64-exe-ec-dll, MT/Od/ec-exe-x64-dll, MT/Od/mixed-image, MT/O2/x64-exe-ec-dll, MT/O2/ec-exe-x64-dll, MT/O2/mixed-image)"
}

function Get-MatrixDebugRsdsFromHeadersCapture {
    param(
        [Parameter(Mandatory = $true)][string]$Text,
        [Parameter(Mandatory = $true)][string]$ModuleName
    )

    $lines = if ([string]::IsNullOrEmpty($Text)) {
        @()
    } else {
        @((($Text -replace "`r`n", "`n") -replace "`r", "`n").TrimEnd("`n") -split "`n")
    }

    foreach ($line in $lines) {
        if ($line -match '^\s*[0-9A-Fa-f]+\s+cv\s+[0-9A-Fa-f]+\s+[0-9A-Fa-f]+\s+[0-9A-Fa-f]+\s+Format:\s*(?<format>RSDS),\s*\{(?<guid>[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12})\},\s*(?<age>[1-9]\d*),\s*(?<path>.+?)\s*$') {
            return [ordered]@{
                format = $Matches['format']
                guid = $Matches['guid'].ToUpperInvariant()
                age = [int]$Matches['age']
                path = $Matches['path']
            }
        }
    }

    throw "${ModuleName}: missing RSDS debug record in captured /headers output"
}

function Get-MatrixSampleProvenanceSymbols {
    param(
        [Parameter(Mandatory = $true)][object[]]$Symbols,
        [Parameter(Mandatory = $true)][string]$ModuleName,
        [string]$PrimaryOwner = 'exception_matrix_x64.obj',
        [string[]]$KnownExtraOwners = @('exception_matrix_main.obj')
    )

    $primaryAndArchive = [System.Collections.Generic.List[object]]::new()
    $excludedSymbols = [System.Collections.Generic.List[object]]::new()

    foreach ($symbol in $Symbols) {
        if ([string]::IsNullOrEmpty($symbol.Object) -or $symbol.Object -match '^<.+>$') {
            $primaryAndArchive.Add($symbol) | Out-Null
            continue
        }

        $parts = Get-Arm64ECMapOwnerParts -MapOwner $symbol.Object
        if ($parts.Archive) {
            $primaryAndArchive.Add($symbol) | Out-Null
            continue
        }

        if ($parts.Member -eq $PrimaryOwner) {
            $primaryAndArchive.Add($symbol) | Out-Null
            continue
        }

        if ($KnownExtraOwners -contains $parts.Member) {
            $excludedSymbols.Add([ordered]@{
                name = $symbol.Name
                rva = $symbol.Rva
                owner = $symbol.Object
            }) | Out-Null
            continue
        }

        throw "${ModuleName}: link map symbol $($symbol.Name) has unexpected owner $($symbol.Object)"
    }

    return [pscustomobject]@{
        LegacyCompatibleSymbols = @($primaryAndArchive)
        ExplicitExtraOwnerSymbols = @($excludedSymbols | Sort-Object -Property rva, name, owner)
    }
}

function Get-MatrixGeneratedOwnerMetadata {
    param(
        [Parameter(Mandatory = $true)][object[]]$Symbols,
        [Parameter(Mandatory = $true)][string]$ModuleName,
        [Parameter(Mandatory = $true)][string]$ObjectName,
        [Parameter(Mandatory = $true)][System.Collections.IDictionary]$KnownGeneratedOwners
    )

    $remainingSymbols = [System.Collections.Generic.List[object]]::new()
    $bindingsByOwner = @{}
    foreach ($symbol in $Symbols) {
        if ([string]::IsNullOrEmpty($symbol.Object) -or $symbol.Object -match '^<.+>$') {
            $remainingSymbols.Add($symbol) | Out-Null
            continue
        }

        $parts = Get-Arm64ECMapOwnerParts -MapOwner $symbol.Object
        if ($parts.Archive -or $parts.Member -eq $ObjectName) {
            $remainingSymbols.Add($symbol) | Out-Null
            continue
        }

        $memberName = $parts.Member.ToLowerInvariant()
        if (-not $KnownGeneratedOwners.Contains($memberName)) {
            throw "${ModuleName}: link map symbol $($symbol.Name) has unexpected owner $($symbol.Object)"
        }

        if (-not $bindingsByOwner.ContainsKey($memberName)) {
            $bindingsByOwner[$memberName] = [System.Collections.Generic.List[object]]::new()
        }
        $bindingsByOwner[$memberName].Add([pscustomobject]@{
            name = $symbol.Name
            rva = $symbol.Rva
            owner = $symbol.Object
        }) | Out-Null
    }

    $generatedOwners = [ordered]@{}
    foreach ($owner in @($KnownGeneratedOwners.Keys)) {
        $artifactPath = [string]$KnownGeneratedOwners[$owner]
        $observed = $bindingsByOwner.ContainsKey($owner)
        $produced = Test-Path -LiteralPath $artifactPath -PathType Leaf
        if (-not ($observed -or $produced)) {
            continue
        }

        $normalizedPath = Get-NormalizedPath -Path $artifactPath
        Assert-File -Path $normalizedPath
        $generatedOwners[$owner] = [ordered]@{
            artifact = Get-ArtifactRecord -Path $normalizedPath
            symbols = if ($observed) {
                @($bindingsByOwner[$owner] | Sort-Object -Property rva, name, owner)
            } else {
                @()
            }
        }
    }

    return [pscustomobject]@{
        Symbols = @($remainingSymbols)
        GeneratedOwners = $generatedOwners
    }
}

function Write-MatrixFailureManifest {
    param(
        [Parameter(Mandatory = $true)][string]$Message,
        [string]$FailedPhase,
        [string]$FailedRole
    )

    if (-not $script:ownedOutputRoot) {
        return
    }

    $failurePath = Join-Path $script:ownedOutputRoot 'failure.json'
    if (Test-Path -LiteralPath $failurePath -PathType Leaf) {
        return
    }

    $toolRecords = foreach ($entry in $script:toolInvocations) {
        $record = [ordered]@{
            phase = $entry.phase
            role = $entry.role
            status = 'completed'
            commandArguments = @($entry.commandArguments)
            commandFilePath = $entry.commandFilePath
            exitCode = $entry.exitCode
            standardOutputLog = $entry.standardOutputLog
            standardErrorLog = $entry.standardErrorLog
            timeoutMilliseconds = $entry.timeoutMilliseconds
            maximumCharacters = $entry.maximumCharacters
        }

        if ($entry.standardOutputLog) {
            $stdoutPath = Join-Path $script:ownedOutputRoot $entry.standardOutputLog
            if (Test-Path -LiteralPath $stdoutPath -PathType Leaf) {
                $record.standardOutputSha256 = Get-FileSha256 -Path $stdoutPath
            }
        }
        if ($entry.standardErrorLog) {
            $stderrPath = Join-Path $script:ownedOutputRoot $entry.standardErrorLog
            if (Test-Path -LiteralPath $stderrPath -PathType Leaf) {
                $record.standardErrorSha256 = Get-FileSha256 -Path $stderrPath
            }
        }

        $record
    }

    $failure = [ordered]@{
        schema = 1
        runId = $RunId
        failedPhase = $FailedPhase
        failedRole = $FailedRole
        message = $Message
        toolInvocations = @($toolRecords)
    }

    if ($null -ne $script:failedCapture) {
        $failure.failedOperation = [ordered]@{
            phase = $script:failedCapture.phase
            role = $script:failedCapture.role
            status = 'capture-failed'
            commandArguments = @($script:failedCapture.commandArguments)
            commandFilePath = $script:failedCapture.commandFilePath
            exitCode = $null
            standardOutputLog = $null
            standardErrorLog = $null
            timeoutMilliseconds = $script:failedCapture.timeoutMilliseconds
            maximumCharacters = $script:failedCapture.maximumCharacters
            error = $script:failedCapture.error
        }
    }

    Write-Utf8LfFile -Path $failurePath -Text (($failure | ConvertTo-Json -Depth 20) + "`n")
}

$Topology = Get-MatrixCanonicalSelectorValue -SelectorName 'Topology' -Value $Topology
$RuntimeLibrary = Get-MatrixCanonicalSelectorValue -SelectorName 'RuntimeLibrary' -Value $RuntimeLibrary
$Optimization = Get-MatrixCanonicalSelectorValue -SelectorName 'Optimization' -Value $Optimization
function Invoke-MatrixIdentityBuild {
    param(
        [Parameter(Mandatory = $true)][string]$Topology,
        [Parameter(Mandatory = $true)][string]$RuntimeLibrary,
        [Parameter(Mandatory = $true)][string]$Optimization,
        [switch]$Aggregate
    )

$buildVariant = Get-MatrixBuildVariant -TopologyValue $Topology -RuntimeLibraryValue $RuntimeLibrary -OptimizationValue $Optimization

$sharedBuilder = [IO.Path]::GetFullPath((Join-Path $workspaceRoot '.vscode/build-windows-arm64.ps1'))
$probeHelpers = [IO.Path]::GetFullPath((Join-Path $workspaceRoot '.vscode/build-windows-arm64ec-exception-probe.ps1'))
$sourceRoot = [IO.Path]::GetFullPath((Join-Path $workspaceRoot 'Qiling/examples/src/windows/arm64ec'))

foreach ($pathEntry in @($sharedBuilder, $probeHelpers, $sourceRoot)) {
    Assert-WorkspaceOwnedPath -Path $pathEntry -WorkspaceRoot $workspaceRoot -WorkspacePrefix $workspacePrefix
}

if (-not (Test-Path -LiteralPath $sharedBuilder -PathType Leaf)) {
    throw "Required file not found: $sharedBuilder"
}
if (-not (Test-Path -LiteralPath $probeHelpers -PathType Leaf)) {
    throw "Required file not found: $probeHelpers"
}
if (-not (Test-Path -LiteralPath $sourceRoot -PathType Container)) {
    throw "Required directory not found: $sourceRoot"
}

$builderTokens = $null
$builderParseErrors = $null
$builderAst = [System.Management.Automation.Language.Parser]::ParseFile($sharedBuilder, [ref]$builderTokens, [ref]$builderParseErrors)
if ($builderParseErrors.Count -ne 0) {
    throw "Shared builder parse errors: $($builderParseErrors.Count)"
}

$probeTokens = $null
$probeParseErrors = $null
$probeAst = [System.Management.Automation.Language.Parser]::ParseFile($probeHelpers, [ref]$probeTokens, [ref]$probeParseErrors)
if ($probeParseErrors.Count -ne 0) {
    throw "Probe helper parse errors: $($probeParseErrors.Count)"
}

$sharedHelperNames = @(
    'Test-VersionDirectory',
    'Get-ValidatedToolsetDirectory',
    'Get-ValidatedWindowsSdk',
    'Assert-File',
    'Assert-Directory',
    'Get-NormalizedPath',
    'Get-FileSha256',
    'Get-Arm64ECHeaderFacts',
    'Get-Arm64ECMapSymbols',
    'Get-Arm64ECMapOwnerParts',
    'Get-Arm64ECRuntimeSearchedLibraries',
    'Get-Arm64ECRuntimeLibraryProvenance',
    'Get-Arm64ECModuleFacts',
    'Invoke-Arm64ECCapturedTool'
)
. Import-AstFunctions -Ast $builderAst -SourcePath $sharedBuilder -Names $sharedHelperNames

$probeHelperNames = @(
    'Write-Utf8LfFile',
    'Get-RelativeOutputPath',
    'Get-ArtifactRecord',
    'Get-ProbeInvocationRecord',
    'Get-ProbeCapturedTextRecord',
    'Get-ExceptionProbeExportFacts',
    'Get-ExceptionProbeGeneratedOwnerMetadata'
)
. Import-AstFunctions -Ast $probeAst -SourcePath $probeHelpers -Names $probeHelperNames

Assert-File -Path $sharedBuilder
Assert-File -Path $probeHelpers
Assert-Directory -Path $sourceRoot

$toolset = Get-ValidatedToolsetDirectory -RequestedRoot $VisualStudioRoot -RequiredTools @(
    'bin/Hostx64/arm64/cl.exe',
    'bin/Hostx64/arm64/link.exe',
    'bin/Hostx64/x64/cl.exe',
    'bin/Hostx64/x64/link.exe',
    'bin/Hostx64/x64/lib.exe',
    'bin/Hostx64/x64/dumpbin.exe'
)
if ($toolset.Version -ne [version]'14.44.35207') {
    throw "Unsupported Visual Studio toolset version: $($toolset.Version)"
}

$sdk = Get-ValidatedWindowsSdk -RequestedVersion $WindowsSdkVersion -RequiredUmArchitectures @('x64')
if ($sdk.Version -ne '10.0.26100.0') {
    throw "Unsupported Windows SDK version: $($sdk.Version)"
}

$toolsetDirectory = Get-NormalizedPath -Path $toolset.Directory
$toolPaths = [ordered]@{
    ecCompiler = (Get-NormalizedPath -Path (Join-Path $toolsetDirectory 'bin/Hostx64/arm64/cl.exe'))
    ecLinker = (Get-NormalizedPath -Path (Join-Path $toolsetDirectory 'bin/Hostx64/arm64/link.exe'))
    x64Compiler = (Get-NormalizedPath -Path (Join-Path $toolsetDirectory 'bin/Hostx64/x64/cl.exe'))
    x64Linker = (Get-NormalizedPath -Path (Join-Path $toolsetDirectory 'bin/Hostx64/x64/link.exe'))
    x64Librarian = (Get-NormalizedPath -Path (Join-Path $toolsetDirectory 'bin/Hostx64/x64/lib.exe'))
    dumpbin = (Get-NormalizedPath -Path (Join-Path $toolsetDirectory 'bin/Hostx64/x64/dumpbin.exe'))
}
foreach ($toolPath in $toolPaths.Values) {
    Assert-File -Path $toolPath
}

$toolsetInclude = Get-NormalizedPath -Path (Join-Path $toolsetDirectory 'include')
$toolsetLibArm64 = Get-NormalizedPath -Path (Join-Path $toolsetDirectory 'lib/arm64')
$toolsetLibX64 = Get-NormalizedPath -Path (Join-Path $toolsetDirectory 'lib/x64')
$sdkUcrtLibArm64 = Get-NormalizedPath -Path $sdk.UcrtLib
$sdkUcrtLibX64 = Get-NormalizedPath -Path (Join-Path $sdk.Root "Lib/$($sdk.Version)/ucrt/x64")
$sdkUmLibArm64 = Get-NormalizedPath -Path $sdk.UmLib
$sdkUmLibX64 = Get-NormalizedPath -Path $sdk.UmLibByArchitecture['x64']
foreach ($directory in @(
    $toolsetInclude,
    $toolsetLibArm64,
    $toolsetLibX64,
    $sdkUcrtLibArm64,
    $sdkUcrtLibX64,
    $sdkUmLibArm64,
    $sdkUmLibX64,
    (Get-NormalizedPath -Path $sdk.UcrtInclude),
    (Get-NormalizedPath -Path $sdk.SharedInclude),
    (Get-NormalizedPath -Path $sdk.UmInclude)
)) {
    Assert-Directory -Path $directory
}

$sourcePaths = [ordered]@{
    'exception_matrix.h' = (Get-NormalizedPath -Path (Join-Path $sourceRoot 'exception_matrix.h'))
    'exception_matrix_ec.cpp' = (Get-NormalizedPath -Path (Join-Path $sourceRoot 'exception_matrix_ec.cpp'))
    'exception_matrix_x64.cpp' = (Get-NormalizedPath -Path (Join-Path $sourceRoot 'exception_matrix_x64.cpp'))
    'exception_matrix_main.cpp' = (Get-NormalizedPath -Path (Join-Path $sourceRoot 'exception_matrix_main.cpp'))
}
foreach ($sourcePath in $sourcePaths.Values) {
    Assert-File -Path $sourcePath
}

$identity = Get-MatrixBuildIdentity -RuntimeLibraryValue $RuntimeLibrary -OptimizationValue $Optimization -TopologyValue $Topology
$identityRoot = [IO.Path]::GetFullPath((Join-Path $outputRoot (Join-Path $RuntimeLibrary (Join-Path $Optimization $Topology))))
Assert-WorkspaceOwnedPath -Path $identityRoot -WorkspaceRoot $workspaceRoot -WorkspacePrefix $workspacePrefix

$supportArchiveName = if ($RuntimeLibrary -eq 'MT') { 'libcmt.lib' } else { 'msvcrt.lib' }
$expectedAbiSupportArchive = Get-NormalizedPath -Path (Join-Path $toolsetLibArm64 $supportArchiveName)
Assert-File -Path $expectedAbiSupportArchive

$helperInputs = [ordered]@{}
foreach ($entry in @(
    [pscustomobject]@{ Name = 'newWrapper'; Path = [IO.Path]::GetFullPath($PSCommandPath) }
    [pscustomobject]@{ Name = 'sharedBuilder'; Path = $sharedBuilder }
    [pscustomobject]@{ Name = 'probeHelpers'; Path = $probeHelpers }
)) {
    $normalizedPath = Get-NormalizedPath -Path $entry.Path
    Assert-File -Path $normalizedPath
    $helperInputs[$entry.Name] = [ordered]@{
        path = $normalizedPath
        sha256 = Get-FileSha256 -Path $normalizedPath
    }
}

$sourceRecords = [ordered]@{}
foreach ($name in $sourcePaths.Keys) {
    $sourceRecords[$name] = [ordered]@{
        path = $sourcePaths[$name]
        sha256 = Get-FileSha256 -Path $sourcePaths[$name]
    }
}

$toolRecords = [ordered]@{}
foreach ($name in $toolPaths.Keys) {
    $toolRecords[$name] = [ordered]@{
        path = $toolPaths[$name]
        sha256 = Get-FileSha256 -Path $toolPaths[$name]
    }
}

$script:ownedOutputRoot = $null
$script:toolInvocations = [System.Collections.Generic.List[object]]::new()
$script:lastFailedPhase = $null
$script:lastFailedRole = $null
$script:failedCapture = $null
$logsDirectory = $null

function Invoke-MatrixTool {
    param(
        [Parameter(Mandatory = $true)][string]$Phase,
        [Parameter(Mandatory = $true)][string]$Role,
        [Parameter(Mandatory = $true)][string]$FilePath,
        [Parameter(Mandatory = $true)][string[]]$Arguments,
        [Parameter(Mandatory = $true)][string]$WorkingDirectory
    )

    $timeoutMilliseconds = 60000
    $maximumCharacters = 4194304
    $script:lastFailedPhase = $Phase
    $script:lastFailedRole = $Role
    $script:failedCapture = $null

    try {
        $result = Invoke-Arm64ECCapturedTool -FilePath $FilePath `
            -Arguments $Arguments `
            -WorkingDirectory $WorkingDirectory `
            -TimeoutMilliseconds $timeoutMilliseconds `
            -MaximumCharacters $maximumCharacters
    } catch {
        $script:failedCapture = [ordered]@{
            phase = $Phase
            role = $Role
            commandArguments = @($Arguments)
            commandFilePath = $FilePath
            timeoutMilliseconds = $timeoutMilliseconds
            maximumCharacters = $maximumCharacters
            error = $_.Exception.Message
        }
        throw "${Phase}/${Role} failed: $($_.Exception.Message)"
    }

    $stdoutPath = Join-Path $logsDirectory "$Role.stdout.log"
    $stderrPath = Join-Path $logsDirectory "$Role.stderr.log"
    Write-Utf8LfFile -Path $stdoutPath -Text $result.StandardOutput
    Write-Utf8LfFile -Path $stderrPath -Text $result.StandardError
    $script:toolInvocations.Add([ordered]@{
        phase = $Phase
        role = $Role
        commandArguments = @($result.Arguments)
        commandFilePath = $result.FilePath
        exitCode = $result.ExitCode
        standardOutputLog = Get-RelativeOutputPath -Path $stdoutPath
        standardErrorLog = Get-RelativeOutputPath -Path $stderrPath
        timeoutMilliseconds = $result.TimeoutMilliseconds
        maximumCharacters = $result.MaximumCharacters
    }) | Out-Null
    $script:failedCapture = $null

    if ($result.ExitCode -ne 0) {
        throw "${Phase}/${Role} failed with exit code $($result.ExitCode).$([Environment]::NewLine)$($result.StandardOutput)$($result.StandardError)"
    }

    return $result
}

function Read-MatrixCapturedHeaders {
    param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Arguments)

    if ($Arguments.Count -ne 4) {
        throw "captured header proxy requires exactly four arguments"
    }
    if ($Arguments[0] -cne '/nologo' -or $Arguments[1] -cne '/headers' -or $Arguments[2] -cne '/imports') {
        throw "captured header proxy only supports '/nologo /headers /imports <module>'"
    }

    $modulePath = Get-NormalizedPath -Path $Arguments[3]
    $role = switch ([IO.Path]::GetFileName($modulePath).ToLowerInvariant()) {
        'ecpeer.dll' { 'dump-ecpeer-headers' }
        'x64peer.dll' { 'dump-x64peer-headers' }
        'sample.exe' { 'dump-sample-headers' }
        default { throw "Unsupported captured header module: $modulePath" }
    }

    $capture = Get-ProbeCapturedTextRecord -OutputRoot $outputRoot -Role $role
    if ([string]::IsNullOrEmpty($capture.text)) {
        return @()
    }

    $normalized = (($capture.text -replace "`r`n", "`n") -replace "`r", "`n").TrimEnd("`n")
    if ([string]::IsNullOrEmpty($normalized)) {
        return @()
    }

    return @($normalized -split "`n")
}

try {
    if (-not (Test-Path -LiteralPath $outputRoot)) {
        New-Item -ItemType Directory -Path $outputRoot -ErrorAction Stop | Out-Null
    }
    $outputRoot = Get-NormalizedPath -Path $outputRoot
    $script:ownedOutputRoot = $outputRoot

    if ($Aggregate -and -not (Test-Path -LiteralPath (Join-Path $outputRoot 'incomplete.json'))) {
        Write-Utf8LfFile -Path (Join-Path $outputRoot 'incomplete.json') -Text "{`"status`":`"building`"}`n"
    }
    $logsRelative = if ($Aggregate) { "logs/$RuntimeLibrary/$Optimization/$Topology" } else { 'logs' }
    $logsDirectory = Join-Path $outputRoot $logsRelative
    New-Item -ItemType Directory -Path $logsDirectory -ErrorAction Stop | Out-Null
    $logsDirectory = Get-NormalizedPath -Path $logsDirectory

    New-Item -ItemType Directory -Path $identityRoot -ErrorAction Stop | Out-Null
    $identityRoot = Get-NormalizedPath -Path $identityRoot

    $includeDirectories = @(
        $sourceRoot,
        $toolsetInclude,
        (Get-NormalizedPath -Path $sdk.UcrtInclude),
        (Get-NormalizedPath -Path $sdk.SharedInclude),
        (Get-NormalizedPath -Path $sdk.UmInclude)
    )
    $includeArguments = @($includeDirectories | ForEach-Object { "/I$_" })

    $ecObject = Join-Path $identityRoot 'exception_matrix_ec.obj'
    $ecCompilerPdb = Join-Path $identityRoot 'exception_matrix_ec-compiler.pdb'
    $ecDll = Join-Path $identityRoot 'ecpeer.dll'
    $ecImportLib = Join-Path $identityRoot 'ecpeer.lib'
    $ecExport = Join-Path $identityRoot 'ecpeer.exp'
    $ecNativeExport = Join-Path $identityRoot 'ecpeer.a64n.exp'
    $ecMap = Join-Path $identityRoot 'ecpeer.map'
    $ecPdb = Join-Path $identityRoot 'ecpeer.pdb'
    $ecDefinition = Join-Path $identityRoot 'ecpeer.def'
    $ecX64ImportLib = Join-Path $identityRoot 'ecpeer.x64.lib'
    $ecX64Export = Join-Path $identityRoot 'ecpeer.x64.exp'
    $x64Object = Join-Path $identityRoot 'exception_matrix_x64.obj'
    $x64CompilerPdb = Join-Path $identityRoot 'exception_matrix_x64-compiler.pdb'
    $mainObject = Join-Path $identityRoot 'exception_matrix_main.obj'
    $mainCompilerPdb = Join-Path $identityRoot 'exception_matrix_main-compiler.pdb'
    $x64Exe = Join-Path $identityRoot 'sample.exe'
    $x64Map = Join-Path $identityRoot 'sample.map'
    $x64Pdb = Join-Path $identityRoot 'sample.pdb'
    $buildManifestPath = Join-Path $identityRoot 'build.json'
    $optimizationFlags = if ($Optimization -eq 'O2') { @('/O2') } else { @('/Od', '/Ob0') }
    $runtimeFlag = if ($RuntimeLibrary -eq 'MT') { '/MT' } else { '/MD' }

    $ecCompileArguments = @(
        '/nologo', '/W4', $runtimeFlag, '/EHsc', '/GR', '/std:c++17', '/GL-'
    ) + $optimizationFlags + @(
        '/TP', '/Zi',
        '/arm64EC', '/DQL_MATRIX_EC_EXPORTS'
    )
    $ecCompileArguments += $includeArguments
    $ecCompileArguments += @("/Fo$ecObject", "/Fd$ecCompilerPdb", '/c', $sourcePaths['exception_matrix_ec.cpp'])

    $ecLibraryDirectories = @($toolsetLibArm64, $sdkUcrtLibArm64, $sdkUmLibArm64)
    $ecLinkArguments = @('/nologo', '/DLL', '/MACHINE:ARM64EC', '/INCREMENTAL:NO', '/DEBUG:FULL', '/OPT:NOICF', '/VERBOSE:LIB')
    $ecLinkArguments += @("/MAP:$ecMap", "/PDB:$ecPdb", "/IMPLIB:$ecImportLib", "/OUT:$ecDll", $ecObject)
    foreach ($directory in $ecLibraryDirectories) {
        $ecLinkArguments += "/LIBPATH:$directory"
    }

    $x64SharedCompileArguments = @(
        '/nologo', '/W4', $runtimeFlag, '/EHsc', '/GR', '/std:c++17', '/GL-'
    ) + $optimizationFlags + @(
        '/TP', '/Zi',
        '/DQL_MATRIX_EC_IMPORTS'
    )
    $x64SharedCompileArguments += $includeArguments
    $x64CompileArguments = @($x64SharedCompileArguments + @("/Fo$x64Object", "/Fd$x64CompilerPdb", '/c', $sourcePaths['exception_matrix_x64.cpp']))
    $mainCompileArguments = @($x64SharedCompileArguments + @("/Fo$mainObject", "/Fd$mainCompilerPdb", '/c', $sourcePaths['exception_matrix_main.cpp']))

    $x64LibraryDirectories = @($toolsetLibX64, $sdkUcrtLibX64, $sdkUmLibX64)
    $x64LinkArguments = @('/nologo', '/MACHINE:X64', '/SUBSYSTEM:CONSOLE', '/INCREMENTAL:NO', '/DEBUG:FULL', '/OPT:NOICF', '/VERBOSE:LIB')
    $x64LinkArguments += @("/MAP:$x64Map", "/PDB:$x64Pdb", "/OUT:$x64Exe", $x64Object, $mainObject, $ecX64ImportLib)
    foreach ($directory in $x64LibraryDirectories) {
        $x64LinkArguments += "/LIBPATH:$directory"
    }

    $environmentNames = @('CL', '_CL_', 'LINK', '_LINK_', 'INCLUDE', 'LIB', 'LIBPATH', 'PATH')
    $previousEnvironment = @{}
    foreach ($name in $environmentNames) {
        $previousEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
    }

    try {
        foreach ($name in @('CL', '_CL_', 'LINK', '_LINK_', 'INCLUDE', 'LIB', 'LIBPATH')) {
            [Environment]::SetEnvironmentVariable($name, $null, 'Process')
        }
        $pathPrefixes = @(
            (Split-Path -Parent $toolPaths.ecCompiler),
            (Split-Path -Parent $toolPaths.ecLinker),
            (Split-Path -Parent $toolPaths.x64Compiler),
            (Split-Path -Parent $toolPaths.x64Linker),
            (Split-Path -Parent $toolPaths.x64Librarian),
            (Split-Path -Parent $toolPaths.dumpbin)
        ) | Select-Object -Unique
        $env:PATH = (($pathPrefixes + @($previousEnvironment['PATH'])) -join ';')

        if ($buildVariant -eq 'mixed') {
            $mixedEcCompileArguments = @(
                '/nologo', '/W4', $runtimeFlag, '/EHsc', '/GR', '/std:c++17', '/GL-'
            ) + $optimizationFlags + @('/TP', '/Zi', '/arm64EC')
            $mixedEcCompileArguments += $includeArguments
            $mixedEcCompileArguments += @("/Fo$ecObject", "/Fd$ecCompilerPdb", '/c', $sourcePaths['exception_matrix_ec.cpp'])

            $mixedX64CompileArguments = @(
                '/nologo', '/W4', $runtimeFlag, '/EHsc', '/GR', '/std:c++17', '/GL-'
            ) + $optimizationFlags + @('/TP', '/Zi')
            $mixedX64CompileArguments += $includeArguments
            $mixedX64CompileArguments += @("/Fo$x64Object", "/Fd$x64CompilerPdb", '/c', $sourcePaths['exception_matrix_x64.cpp'])

            $mixedMainCompileArguments = @(
                '/nologo', '/W4', $runtimeFlag, '/EHsc', '/GR', '/std:c++17', '/GL-'
            ) + $optimizationFlags + @('/TP', '/Zi', '/arm64EC')
            $mixedMainCompileArguments += $includeArguments
            $mixedMainCompileArguments += @("/Fo$mainObject", "/Fd$mainCompilerPdb", '/c', $sourcePaths['exception_matrix_main.cpp'])

            $mixedLinkArguments = @('/nologo', '/MACHINE:ARM64EC', '/SUBSYSTEM:CONSOLE', '/INCREMENTAL:NO', '/DEBUG:FULL', '/OPT:NOICF', '/VERBOSE:LIB')
            $mixedLinkArguments += @("/MAP:$x64Map", "/PDB:$x64Pdb", "/OUT:$x64Exe", $ecObject, $x64Object, $mainObject)
            foreach ($directory in $ecLibraryDirectories) {
                $mixedLinkArguments += "/LIBPATH:$directory"
            }

            Invoke-MatrixTool -Phase 'compile' -Role 'compile-ec-mixed' -FilePath $toolPaths.ecCompiler -Arguments $mixedEcCompileArguments -WorkingDirectory $identityRoot | Out-Null
            foreach ($path in @($ecObject, $ecCompilerPdb)) {
                Assert-File -Path $path
            }

            Invoke-MatrixTool -Phase 'compile' -Role 'compile-x64-mixed' -FilePath $toolPaths.x64Compiler -Arguments $mixedX64CompileArguments -WorkingDirectory $identityRoot | Out-Null
            foreach ($path in @($x64Object, $x64CompilerPdb)) {
                Assert-File -Path $path
            }

            Invoke-MatrixTool -Phase 'compile' -Role 'compile-main-mixed' -FilePath $toolPaths.ecCompiler -Arguments $mixedMainCompileArguments -WorkingDirectory $identityRoot | Out-Null
            foreach ($path in @($mainObject, $mainCompilerPdb)) {
                Assert-File -Path $path
            }

            $mixedLinkResult = Invoke-MatrixTool -Phase 'link' -Role 'link-mixed' -FilePath $toolPaths.ecLinker -Arguments $mixedLinkArguments -WorkingDirectory $identityRoot
            foreach ($path in @($x64Exe, $x64Map, $x64Pdb)) {
                Assert-File -Path $path
            }

            foreach ($dumpInvocation in @(
                [pscustomobject]@{ Phase = 'characterize'; Role = 'dump-sample-headers'; Arguments = @('/nologo', '/headers', '/imports', $x64Exe) }
                [pscustomobject]@{ Phase = 'characterize'; Role = 'dump-sample-exports'; Arguments = @('/nologo', '/exports', $x64Exe) }
                [pscustomobject]@{ Phase = 'characterize'; Role = 'dump-sample-loadconfig'; Arguments = @('/nologo', '/loadconfig', $x64Exe) }
                [pscustomobject]@{ Phase = 'characterize'; Role = 'dump-sample-unwindinfo'; Arguments = @('/nologo', '/unwindinfo', $x64Exe) }
            )) {
                Invoke-MatrixTool -Phase $dumpInvocation.Phase -Role $dumpInvocation.Role -FilePath $toolPaths.dumpbin -Arguments $dumpInvocation.Arguments -WorkingDirectory $identityRoot | Out-Null
            }

            $mixedSearchedLibraries = Get-Arm64ECRuntimeSearchedLibraries -LinkOutput $mixedLinkResult.StandardOutput -ModuleName 'sample.exe'
            $mixedSymbols = Get-Arm64ECMapSymbols -MapPath $x64Map
            $mixedSampleOwnerFacts = Get-MatrixSampleProvenanceSymbols -Symbols $mixedSymbols -ModuleName 'sample.exe' -PrimaryOwner 'exception_matrix_ec.obj' -KnownExtraOwners @('exception_matrix_x64.obj', 'exception_matrix_main.obj')
            $mixedLibraryProvenance = Get-Arm64ECRuntimeLibraryProvenance -SearchPaths $mixedSearchedLibraries -Symbols $mixedSampleOwnerFacts.LegacyCompatibleSymbols -ModuleName 'sample.exe' -ObjectName 'exception_matrix_ec.obj'

            $mixedHeaderFacts = Get-Arm64ECHeaderFacts -ModulePath $x64Exe
            $mixedModuleFacts = Get-Arm64ECModuleFacts -Dumpbin 'Read-MatrixCapturedHeaders' -ModulePath $x64Exe
            $mixedHeadersCapture = Get-ProbeCapturedTextRecord -OutputRoot $outputRoot -Role 'dump-sample-headers'
            $mixedDebugRsds = Get-MatrixDebugRsdsFromHeadersCapture -Text $mixedHeadersCapture.text -ModuleName 'sample.exe'

            $knownSupportAbiMembers = @(
                'adjthunk_helper.obj',
                'chkstk_arm64ec.obj',
                'chpev2_support.obj',
                'guard_check_arm64ec.obj',
                'icall_helper_arm64ec.obj'
            )
            $mixedSupportAbiProviders = @()
            foreach ($library in $mixedLibraryProvenance.Libraries) {
                $selected = @($library.selectedMembers | Where-Object { $knownSupportAbiMembers -contains $_ } | Sort-Object -Unique)
                if ($selected.Count -gt 0) {
                    $mixedSupportAbiProviders += [pscustomobject]@{
                        Library = $library
                        Members = $selected
                    }
                }
            }
            if ($mixedSupportAbiProviders.Count -ne 1) {
                throw "Expected exactly one mixed-image support-ABI provider, found $($mixedSupportAbiProviders.Count)"
            }
            $mixedSupportAbiLibrary = $mixedSupportAbiProviders[0].Library
            $actualMixedSupportAbiPath = Get-NormalizedPath -Path $mixedSupportAbiLibrary.path
            if ($actualMixedSupportAbiPath -ne $expectedAbiSupportArchive) {
                throw "Expected mixed-image support-ABI provider $expectedAbiSupportArchive, found $actualMixedSupportAbiPath"
            }
            $mixedSupportAbiMembers = @($mixedSupportAbiProviders[0].Members)

            $mixedExcludedOwnerNames = @($mixedSampleOwnerFacts.ExplicitExtraOwnerSymbols | ForEach-Object { $_.owner } | Sort-Object -Unique)
            if (@($mixedExcludedOwnerNames).Count -ne 2 -or
                @($mixedExcludedOwnerNames | Where-Object { $_ -eq 'exception_matrix_x64.obj' }).Count -ne 1 -or
                @($mixedExcludedOwnerNames | Where-Object { $_ -eq 'exception_matrix_main.obj' }).Count -ne 1) {
                throw "sample.exe: expected mixed-image excluded owners exception_matrix_x64.obj and exception_matrix_main.obj"
            }

            $mixedArtifactRecords = [ordered]@{}
            foreach ($artifactPath in @(
                $ecObject,
                $ecCompilerPdb,
                $x64Object,
                $x64CompilerPdb,
                $mainObject,
                $mainCompilerPdb,
                $x64Exe,
                $x64Map,
                $x64Pdb
            )) {
                $mixedArtifactRecords[[System.IO.Path]::GetFileName($artifactPath)] = Get-ArtifactRecord -Path $artifactPath
            }

            $mixedToolInvocationRecords = foreach ($entry in $script:toolInvocations) {
                $stdoutPath = Get-NormalizedPath -Path (Join-Path $outputRoot $entry.standardOutputLog)
                $stderrPath = Get-NormalizedPath -Path (Join-Path $outputRoot $entry.standardErrorLog)
                [ordered]@{
                    role = $entry.role
                    commandArguments = @($entry.commandArguments)
                    commandFilePath = $entry.commandFilePath
                    exitCode = $entry.exitCode
                    standardOutputLog = $entry.standardOutputLog
                    standardOutputSha256 = Get-FileSha256 -Path $stdoutPath
                    standardErrorLog = $entry.standardErrorLog
                    standardErrorSha256 = Get-FileSha256 -Path $stderrPath
                    timeoutMilliseconds = $entry.timeoutMilliseconds
                    maximumCharacters = $entry.maximumCharacters
                }
            }

            $mixedModuleRecords = [ordered]@{
                'sample.exe' = [ordered]@{
                    path = Get-RelativeOutputPath -Path $x64Exe
                    sha256 = (Get-FileSha256 -Path $x64Exe)
                    header = $mixedHeaderFacts
                    headers = $mixedHeadersCapture
                    debugRsds = $mixedDebugRsds
                    imports = [ordered]@{
                        machine = $mixedModuleFacts.Machine
                        imports = @($mixedModuleFacts.Imports)
                        importNames = $mixedModuleFacts.ImportNames
                    }
                    exports = @(Get-ExceptionProbeExportFacts -OutputRoot $outputRoot -Role 'dump-sample-exports' -ModuleName 'sample.exe')
                    linkMap = [ordered]@{
                        artifact = Get-ArtifactRecord -Path $x64Map
                        symbols = @($mixedSymbols)
                    }
                    loadConfig = Get-ProbeCapturedTextRecord -OutputRoot $outputRoot -Role 'dump-sample-loadconfig'
                    unwindInfo = Get-ProbeCapturedTextRecord -OutputRoot $outputRoot -Role 'dump-sample-unwindinfo'
                }
            }

            $mixedCompiledObjectRecords = [ordered]@{
                'sample.exe' = [ordered]@{
                    primaryObject = 'exception_matrix_ec.obj'
                    extraObjects = @('exception_matrix_x64.obj', 'exception_matrix_main.obj')
                    records = [ordered]@{
                        'exception_matrix_ec.obj' = Get-ArtifactRecord -Path $ecObject
                        'exception_matrix_x64.obj' = Get-ArtifactRecord -Path $x64Object
                        'exception_matrix_main.obj' = Get-ArtifactRecord -Path $mainObject
                    }
                    excludedFromLegacyLibraryProvenance = [ordered]@{
                        objects = $mixedExcludedOwnerNames
                        symbols = @($mixedSampleOwnerFacts.ExplicitExtraOwnerSymbols)
                    }
                }
            }

            $mixedBuildManifest = [ordered]@{
                schema = 1
                sample_set = 'arm64ec-exception-matrix'
                identity = $identity
                mode = 'compile-only'
                toolsetVersion = $toolset.Version.ToString()
                windowsSdkVersion = $sdk.Version
                helperInputs = $helperInputs
                sources = $sourceRecords
                tools = $toolRecords
                compiledObjects = $mixedCompiledObjectRecords
                libraries = [ordered]@{
                    'sample.exe' = [ordered]@{
                        searchDirectories = $ecLibraryDirectories
                        searched = $mixedLibraryProvenance.Libraries
                        linkerOwners = @($mixedLibraryProvenance.LinkerOwners)
                        generatedInputs = [ordered]@{}
                    }
                }
                supportAbi = [ordered]@{
                    path = $mixedSupportAbiLibrary.path
                    sha256 = $mixedSupportAbiLibrary.sha256
                    selectedMembers = $mixedSupportAbiMembers
                }
                modules = $mixedModuleRecords
                artifacts = $mixedArtifactRecords
                toolInvocations = @($mixedToolInvocationRecords)
            }

            Write-Utf8LfFile -Path $buildManifestPath -Text (($mixedBuildManifest | ConvertTo-Json -Depth 24) + "`n")
            Assert-File -Path $buildManifestPath

            $buildRelativePath = Get-RelativeOutputPath -Path $buildManifestPath
            $mixedIndexManifest = [ordered]@{
                schema = 1
                sample_set = 'arm64ec-exception-matrix'
                selected_selectors = [ordered]@{
                    Topology = $Topology
                    RuntimeLibrary = $RuntimeLibrary
                    Optimization = $Optimization
                }
                helperInputs = $helperInputs
                sources = $sourceRecords
                tools = $toolRecords
                builds = @(
                    [ordered]@{
                        identity = $identity
                        build = $buildRelativePath
                        sha256 = Get-FileSha256 -Path $buildManifestPath
                    }
                )
            }
            if ($Aggregate) {
                return $mixedIndexManifest
            }
            Write-Utf8LfFile -Path (Join-Path $outputRoot 'index.json') -Text (($mixedIndexManifest | ConvertTo-Json -Depth 24) + "`n")
            return
        }

        if ($buildVariant -eq 'reverse') {
            $reverseX64Object = Join-Path $identityRoot 'exception_matrix_x64.obj'
            $reverseX64CompilerPdb = Join-Path $identityRoot 'exception_matrix_x64-compiler.pdb'
            $reverseX64Dll = Join-Path $identityRoot 'x64peer.dll'
            $reverseX64ImportLib = Join-Path $identityRoot 'x64peer.lib'
            $reverseX64Export = Join-Path $identityRoot 'x64peer.exp'
            $reverseX64Map = Join-Path $identityRoot 'x64peer.map'
            $reverseX64Pdb = Join-Path $identityRoot 'x64peer.pdb'
            $reverseEcObject = Join-Path $identityRoot 'exception_matrix_ec.obj'
            $reverseEcCompilerPdb = Join-Path $identityRoot 'exception_matrix_ec-compiler.pdb'
            $reverseMainObject = Join-Path $identityRoot 'exception_matrix_main.obj'
            $reverseMainCompilerPdb = Join-Path $identityRoot 'exception_matrix_main-compiler.pdb'
            $reverseSampleExe = Join-Path $identityRoot 'sample.exe'
            $reverseSampleMap = Join-Path $identityRoot 'sample.map'
            $reverseSamplePdb = Join-Path $identityRoot 'sample.pdb'

            $reverseX64CompileArguments = @(
                '/nologo', '/W4', $runtimeFlag, '/EHsc', '/GR', '/std:c++17', '/GL-'
            ) + $optimizationFlags + @('/TP', '/Zi', '/DQL_MATRIX_X64_EXPORTS')
            $reverseX64CompileArguments += $includeArguments
            $reverseX64CompileArguments += @("/Fo$reverseX64Object", "/Fd$reverseX64CompilerPdb", '/c', $sourcePaths['exception_matrix_x64.cpp'])

            $reverseX64LinkArguments = @('/nologo', '/DLL', '/MACHINE:X64', '/INCREMENTAL:NO', '/DEBUG:FULL', '/OPT:NOICF', '/VERBOSE:LIB')
            $reverseX64LinkArguments += @("/MAP:$reverseX64Map", "/PDB:$reverseX64Pdb", "/IMPLIB:$reverseX64ImportLib", "/OUT:$reverseX64Dll", $reverseX64Object)
            foreach ($directory in $x64LibraryDirectories) {
                $reverseX64LinkArguments += "/LIBPATH:$directory"
            }

            $reverseEcCompileArguments = @(
                '/nologo', '/W4', $runtimeFlag, '/EHsc', '/GR', '/std:c++17', '/GL-'
            ) + $optimizationFlags + @('/TP', '/Zi', '/arm64EC')
            $reverseEcCompileArguments += $includeArguments
            $reverseEcCompileArguments += @("/Fo$reverseEcObject", "/Fd$reverseEcCompilerPdb", '/c', $sourcePaths['exception_matrix_ec.cpp'])

            $reverseMainCompileArguments = @(
                '/nologo', '/W4', $runtimeFlag, '/EHsc', '/GR', '/std:c++17', '/GL-'
            ) + $optimizationFlags + @('/TP', '/Zi', '/arm64EC', '/DQL_MATRIX_X64_IMPORTS')
            $reverseMainCompileArguments += $includeArguments
            $reverseMainCompileArguments += @("/Fo$reverseMainObject", "/Fd$reverseMainCompilerPdb", '/c', $sourcePaths['exception_matrix_main.cpp'])

            $reverseEcLinkArguments = @('/nologo', '/MACHINE:ARM64EC', '/SUBSYSTEM:CONSOLE', '/INCREMENTAL:NO', '/DEBUG:FULL', '/OPT:NOICF', '/VERBOSE:LIB')
            $reverseEcLinkArguments += @("/MAP:$reverseSampleMap", "/PDB:$reverseSamplePdb", "/OUT:$reverseSampleExe", $reverseEcObject, $reverseMainObject, $reverseX64ImportLib)
            foreach ($directory in $ecLibraryDirectories) {
                $reverseEcLinkArguments += "/LIBPATH:$directory"
            }

            Invoke-MatrixTool -Phase 'compile' -Role 'compile-x64-reverse' -FilePath $toolPaths.x64Compiler -Arguments $reverseX64CompileArguments -WorkingDirectory $identityRoot | Out-Null
            foreach ($path in @($reverseX64Object, $reverseX64CompilerPdb)) {
                Assert-File -Path $path
            }

            $reverseX64LinkResult = Invoke-MatrixTool -Phase 'link' -Role 'link-x64-reverse' -FilePath $toolPaths.x64Linker -Arguments $reverseX64LinkArguments -WorkingDirectory $identityRoot
            foreach ($path in @($reverseX64Dll, $reverseX64ImportLib, $reverseX64Export, $reverseX64Map, $reverseX64Pdb)) {
                Assert-File -Path $path
            }

            Invoke-MatrixTool -Phase 'compile' -Role 'compile-ec-reverse' -FilePath $toolPaths.ecCompiler -Arguments $reverseEcCompileArguments -WorkingDirectory $identityRoot | Out-Null
            foreach ($path in @($reverseEcObject, $reverseEcCompilerPdb)) {
                Assert-File -Path $path
            }

            Invoke-MatrixTool -Phase 'compile' -Role 'compile-main-reverse' -FilePath $toolPaths.ecCompiler -Arguments $reverseMainCompileArguments -WorkingDirectory $identityRoot | Out-Null
            foreach ($path in @($reverseMainObject, $reverseMainCompilerPdb)) {
                Assert-File -Path $path
            }

            $reverseEcLinkResult = Invoke-MatrixTool -Phase 'link' -Role 'link-ec-reverse' -FilePath $toolPaths.ecLinker -Arguments $reverseEcLinkArguments -WorkingDirectory $identityRoot
            foreach ($path in @($reverseSampleExe, $reverseSampleMap, $reverseSamplePdb)) {
                Assert-File -Path $path
            }

            foreach ($dumpInvocation in @(
                [pscustomobject]@{ Phase = 'characterize'; Role = 'dump-x64peer-headers'; Arguments = @('/nologo', '/headers', '/imports', $reverseX64Dll) }
                [pscustomobject]@{ Phase = 'characterize'; Role = 'dump-x64peer-exports'; Arguments = @('/nologo', '/exports', $reverseX64Dll) }
                [pscustomobject]@{ Phase = 'characterize'; Role = 'dump-x64peer-loadconfig'; Arguments = @('/nologo', '/loadconfig', $reverseX64Dll) }
                [pscustomobject]@{ Phase = 'characterize'; Role = 'dump-x64peer-unwindinfo'; Arguments = @('/nologo', '/unwindinfo', $reverseX64Dll) }
                [pscustomobject]@{ Phase = 'characterize'; Role = 'dump-sample-headers'; Arguments = @('/nologo', '/headers', '/imports', $reverseSampleExe) }
                [pscustomobject]@{ Phase = 'characterize'; Role = 'dump-sample-exports'; Arguments = @('/nologo', '/exports', $reverseSampleExe) }
                [pscustomobject]@{ Phase = 'characterize'; Role = 'dump-sample-loadconfig'; Arguments = @('/nologo', '/loadconfig', $reverseSampleExe) }
                [pscustomobject]@{ Phase = 'characterize'; Role = 'dump-sample-unwindinfo'; Arguments = @('/nologo', '/unwindinfo', $reverseSampleExe) }
            )) {
                Invoke-MatrixTool -Phase $dumpInvocation.Phase -Role $dumpInvocation.Role -FilePath $toolPaths.dumpbin -Arguments $dumpInvocation.Arguments -WorkingDirectory $identityRoot | Out-Null
            }

            $reverseX64SearchedLibraries = Get-Arm64ECRuntimeSearchedLibraries -LinkOutput $reverseX64LinkResult.StandardOutput -ModuleName 'x64peer.dll'
            $reverseSampleSearchedLibraries = Get-Arm64ECRuntimeSearchedLibraries -LinkOutput $reverseEcLinkResult.StandardOutput -ModuleName 'sample.exe'
            $reverseX64Symbols = Get-Arm64ECMapSymbols -MapPath $reverseX64Map
            $reverseSampleSymbols = Get-Arm64ECMapSymbols -MapPath $reverseSampleMap
            $reverseSampleOwnerFacts = Get-MatrixSampleProvenanceSymbols -Symbols $reverseSampleSymbols -ModuleName 'sample.exe' -PrimaryOwner 'exception_matrix_ec.obj'
            $reverseX64GeneratedOwnerMetadata = Get-MatrixGeneratedOwnerMetadata -Symbols $reverseX64Symbols -ModuleName 'x64peer.dll' -ObjectName 'exception_matrix_x64.obj' -KnownGeneratedOwners ([ordered]@{
                'x64peer.exp' = $reverseX64Export
            })

            $reverseX64LibraryProvenance = Get-Arm64ECRuntimeLibraryProvenance -SearchPaths $reverseX64SearchedLibraries -Symbols $reverseX64GeneratedOwnerMetadata.Symbols -ModuleName 'x64peer.dll' -ObjectName 'exception_matrix_x64.obj'
            $reverseSampleLibraryProvenance = Get-Arm64ECRuntimeLibraryProvenance -SearchPaths $reverseSampleSearchedLibraries -Symbols $reverseSampleOwnerFacts.LegacyCompatibleSymbols -ModuleName 'sample.exe' -ObjectName 'exception_matrix_ec.obj'

            $reverseX64HeaderFacts = Get-Arm64ECHeaderFacts -ModulePath $reverseX64Dll
            $reverseSampleHeaderFacts = Get-Arm64ECHeaderFacts -ModulePath $reverseSampleExe
            $reverseX64ModuleFacts = Get-Arm64ECModuleFacts -Dumpbin 'Read-MatrixCapturedHeaders' -ModulePath $reverseX64Dll
            $reverseSampleModuleFacts = Get-Arm64ECModuleFacts -Dumpbin 'Read-MatrixCapturedHeaders' -ModulePath $reverseSampleExe

            $reverseX64HeadersCapture = Get-ProbeCapturedTextRecord -OutputRoot $outputRoot -Role 'dump-x64peer-headers'
            $reverseSampleHeadersCapture = Get-ProbeCapturedTextRecord -OutputRoot $outputRoot -Role 'dump-sample-headers'
            $reverseX64DebugRsds = Get-MatrixDebugRsdsFromHeadersCapture -Text $reverseX64HeadersCapture.text -ModuleName 'x64peer.dll'
            $reverseSampleDebugRsds = Get-MatrixDebugRsdsFromHeadersCapture -Text $reverseSampleHeadersCapture.text -ModuleName 'sample.exe'

            $knownSupportAbiMembers = @(
                'adjthunk_helper.obj',
                'chkstk_arm64ec.obj',
                'chpev2_support.obj',
                'guard_check_arm64ec.obj',
                'icall_helper_arm64ec.obj'
            )
            $reverseSupportAbiProviders = @()
            foreach ($library in $reverseSampleLibraryProvenance.Libraries) {
                $selected = @($library.selectedMembers | Where-Object { $knownSupportAbiMembers -contains $_ } | Sort-Object -Unique)
                if ($selected.Count -gt 0) {
                    $reverseSupportAbiProviders += [pscustomobject]@{
                        Library = $library
                        Members = $selected
                    }
                }
            }
            if ($reverseSupportAbiProviders.Count -ne 1) {
                throw "Expected exactly one reverse EC support-ABI provider, found $($reverseSupportAbiProviders.Count)"
            }
            $reverseSupportAbiLibrary = $reverseSupportAbiProviders[0].Library
            $actualReverseSupportAbiPath = Get-NormalizedPath -Path $reverseSupportAbiLibrary.path
            if ($actualReverseSupportAbiPath -ne $expectedAbiSupportArchive) {
                throw "Expected reverse EC support-ABI provider $expectedAbiSupportArchive, found $actualReverseSupportAbiPath"
            }
            $reverseSupportAbiMembers = @($reverseSupportAbiProviders[0].Members)

            $reverseArtifactRecords = [ordered]@{}
            foreach ($artifactPath in @(
                $reverseEcObject,
                $reverseEcCompilerPdb,
                $reverseMainObject,
                $reverseMainCompilerPdb,
                $reverseSampleExe,
                $reverseSampleMap,
                $reverseSamplePdb,
                $reverseX64Object,
                $reverseX64CompilerPdb,
                $reverseX64Dll,
                $reverseX64ImportLib,
                $reverseX64Export,
                $reverseX64Map,
                $reverseX64Pdb
            )) {
                $reverseArtifactRecords[[System.IO.Path]::GetFileName($artifactPath)] = Get-ArtifactRecord -Path $artifactPath
            }

            $reverseToolInvocationRecords = foreach ($entry in $script:toolInvocations) {
                $stdoutPath = Get-NormalizedPath -Path (Join-Path $outputRoot $entry.standardOutputLog)
                $stderrPath = Get-NormalizedPath -Path (Join-Path $outputRoot $entry.standardErrorLog)
                [ordered]@{
                    role = $entry.role
                    commandArguments = @($entry.commandArguments)
                    commandFilePath = $entry.commandFilePath
                    exitCode = $entry.exitCode
                    standardOutputLog = $entry.standardOutputLog
                    standardOutputSha256 = Get-FileSha256 -Path $stdoutPath
                    standardErrorLog = $entry.standardErrorLog
                    standardErrorSha256 = Get-FileSha256 -Path $stderrPath
                    timeoutMilliseconds = $entry.timeoutMilliseconds
                    maximumCharacters = $entry.maximumCharacters
                }
            }

            $reverseModuleRecords = [ordered]@{
                'sample.exe' = [ordered]@{
                    path = Get-RelativeOutputPath -Path $reverseSampleExe
                    sha256 = (Get-FileSha256 -Path $reverseSampleExe)
                    header = $reverseSampleHeaderFacts
                    headers = $reverseSampleHeadersCapture
                    debugRsds = $reverseSampleDebugRsds
                    imports = [ordered]@{
                        machine = $reverseSampleModuleFacts.Machine
                        imports = @($reverseSampleModuleFacts.Imports)
                        importNames = $reverseSampleModuleFacts.ImportNames
                    }
                    exports = @(Get-ExceptionProbeExportFacts -OutputRoot $outputRoot -Role 'dump-sample-exports' -ModuleName 'sample.exe')
                    linkMap = [ordered]@{
                        artifact = Get-ArtifactRecord -Path $reverseSampleMap
                        symbols = @($reverseSampleSymbols)
                    }
                    loadConfig = Get-ProbeCapturedTextRecord -OutputRoot $outputRoot -Role 'dump-sample-loadconfig'
                    unwindInfo = Get-ProbeCapturedTextRecord -OutputRoot $outputRoot -Role 'dump-sample-unwindinfo'
                }
                'x64peer.dll' = [ordered]@{
                    path = Get-RelativeOutputPath -Path $reverseX64Dll
                    sha256 = (Get-FileSha256 -Path $reverseX64Dll)
                    header = $reverseX64HeaderFacts
                    headers = $reverseX64HeadersCapture
                    debugRsds = $reverseX64DebugRsds
                    imports = [ordered]@{
                        machine = $reverseX64ModuleFacts.Machine
                        imports = @($reverseX64ModuleFacts.Imports)
                        importNames = $reverseX64ModuleFacts.ImportNames
                    }
                    exports = @(Get-ExceptionProbeExportFacts -OutputRoot $outputRoot -Role 'dump-x64peer-exports' -ModuleName 'x64peer.dll' -RequireTable)
                    linkMap = [ordered]@{
                        artifact = Get-ArtifactRecord -Path $reverseX64Map
                        symbols = @($reverseX64Symbols)
                    }
                    loadConfig = Get-ProbeCapturedTextRecord -OutputRoot $outputRoot -Role 'dump-x64peer-loadconfig'
                    unwindInfo = Get-ProbeCapturedTextRecord -OutputRoot $outputRoot -Role 'dump-x64peer-unwindinfo'
                }
            }

            $reverseCompiledObjectRecords = [ordered]@{
                'sample.exe' = [ordered]@{
                    primaryObject = 'exception_matrix_ec.obj'
                    extraObject = 'exception_matrix_main.obj'
                    records = [ordered]@{
                        'exception_matrix_ec.obj' = Get-ArtifactRecord -Path $reverseEcObject
                        'exception_matrix_main.obj' = Get-ArtifactRecord -Path $reverseMainObject
                    }
                    excludedFromLegacyLibraryProvenance = [ordered]@{
                        object = 'exception_matrix_main.obj'
                        symbols = @($reverseSampleOwnerFacts.ExplicitExtraOwnerSymbols)
                    }
                }
                'x64peer.dll' = [ordered]@{
                    primaryObject = 'exception_matrix_x64.obj'
                    records = [ordered]@{
                        'exception_matrix_x64.obj' = Get-ArtifactRecord -Path $reverseX64Object
                    }
                }
            }

            $reverseBuildManifest = [ordered]@{
                schema = 1
                sample_set = 'arm64ec-exception-matrix'
                identity = $identity
                mode = 'compile-only'
                toolsetVersion = $toolset.Version.ToString()
                windowsSdkVersion = $sdk.Version
                helperInputs = $helperInputs
                sources = $sourceRecords
                tools = $toolRecords
                compiledObjects = $reverseCompiledObjectRecords
                libraries = [ordered]@{
                    'sample.exe' = [ordered]@{
                        searchDirectories = $ecLibraryDirectories
                        searched = $reverseSampleLibraryProvenance.Libraries
                        linkerOwners = @($reverseSampleLibraryProvenance.LinkerOwners)
                        generatedInputs = [ordered]@{
                            'x64peer.lib' = Get-ArtifactRecord -Path $reverseX64ImportLib
                        }
                    }
                    'x64peer.dll' = [ordered]@{
                        searchDirectories = $x64LibraryDirectories
                        searched = $reverseX64LibraryProvenance.Libraries
                        linkerOwners = @($reverseX64LibraryProvenance.LinkerOwners)
                        generatedOwners = $reverseX64GeneratedOwnerMetadata.GeneratedOwners
                    }
                }
                supportAbi = [ordered]@{
                    path = $reverseSupportAbiLibrary.path
                    sha256 = $reverseSupportAbiLibrary.sha256
                    selectedMembers = $reverseSupportAbiMembers
                }
                modules = $reverseModuleRecords
                artifacts = $reverseArtifactRecords
                toolInvocations = @($reverseToolInvocationRecords)
            }

            Write-Utf8LfFile -Path $buildManifestPath -Text (($reverseBuildManifest | ConvertTo-Json -Depth 24) + "`n")
            Assert-File -Path $buildManifestPath

            $buildRelativePath = Get-RelativeOutputPath -Path $buildManifestPath
            $reverseIndexManifest = [ordered]@{
                schema = 1
                sample_set = 'arm64ec-exception-matrix'
                selected_selectors = [ordered]@{
                    Topology = $Topology
                    RuntimeLibrary = $RuntimeLibrary
                    Optimization = $Optimization
                }
                helperInputs = $helperInputs
                sources = $sourceRecords
                tools = $toolRecords
                builds = @(
                    [ordered]@{
                        identity = $identity
                        build = $buildRelativePath
                        sha256 = Get-FileSha256 -Path $buildManifestPath
                    }
                )
            }
            if ($Aggregate) {
                return $reverseIndexManifest
            }
            Write-Utf8LfFile -Path (Join-Path $outputRoot 'index.json') -Text (($reverseIndexManifest | ConvertTo-Json -Depth 24) + "`n")
            return
        }

        Invoke-MatrixTool -Phase 'compile' -Role 'compile-ec' -FilePath $toolPaths.ecCompiler -Arguments $ecCompileArguments -WorkingDirectory $identityRoot | Out-Null
        foreach ($path in @($ecObject, $ecCompilerPdb)) {
            Assert-File -Path $path
        }

        $ecLinkResult = Invoke-MatrixTool -Phase 'link' -Role 'link-ec' -FilePath $toolPaths.ecLinker -Arguments $ecLinkArguments -WorkingDirectory $identityRoot
        foreach ($path in @($ecDll, $ecImportLib, $ecMap, $ecPdb)) {
            Assert-File -Path $path
        }

        $ecDefinitionLines = @(
            "LIBRARY $([System.IO.Path]::GetFileName($ecDll))"
            'EXPORTS'
            '    ql_matrix_ec_functions'
        )
        Write-Utf8LfFile -Path $ecDefinition -Text (($ecDefinitionLines -join "`n") + "`n")
        Assert-File -Path $ecDefinition

        $importLibArguments = @('/nologo', '/MACHINE:X64', "/DEF:$ecDefinition", "/OUT:$ecX64ImportLib")
        Invoke-MatrixTool -Phase 'link' -Role 'import-lib-x64' -FilePath $toolPaths.x64Librarian -Arguments $importLibArguments -WorkingDirectory $identityRoot | Out-Null
        foreach ($path in @($ecX64ImportLib, $ecX64Export)) {
            Assert-File -Path $path
        }

        Invoke-MatrixTool -Phase 'compile' -Role 'compile-x64' -FilePath $toolPaths.x64Compiler -Arguments $x64CompileArguments -WorkingDirectory $identityRoot | Out-Null
        foreach ($path in @($x64Object, $x64CompilerPdb)) {
            Assert-File -Path $path
        }

        Invoke-MatrixTool -Phase 'compile' -Role 'compile-main' -FilePath $toolPaths.x64Compiler -Arguments $mainCompileArguments -WorkingDirectory $identityRoot | Out-Null
        foreach ($path in @($mainObject, $mainCompilerPdb)) {
            Assert-File -Path $path
        }

        $x64LinkResult = Invoke-MatrixTool -Phase 'link' -Role 'link-x64' -FilePath $toolPaths.x64Linker -Arguments $x64LinkArguments -WorkingDirectory $identityRoot
        foreach ($path in @($x64Exe, $x64Map, $x64Pdb)) {
            Assert-File -Path $path
        }

        foreach ($dumpInvocation in @(
            [pscustomobject]@{ Phase = 'characterize'; Role = 'dump-ecpeer-headers'; Arguments = @('/nologo', '/headers', '/imports', $ecDll) }
            [pscustomobject]@{ Phase = 'characterize'; Role = 'dump-ecpeer-exports'; Arguments = @('/nologo', '/exports', $ecDll) }
            [pscustomobject]@{ Phase = 'characterize'; Role = 'dump-ecpeer-loadconfig'; Arguments = @('/nologo', '/loadconfig', $ecDll) }
            [pscustomobject]@{ Phase = 'characterize'; Role = 'dump-ecpeer-unwindinfo'; Arguments = @('/nologo', '/unwindinfo', $ecDll) }
            [pscustomobject]@{ Phase = 'characterize'; Role = 'dump-sample-headers'; Arguments = @('/nologo', '/headers', '/imports', $x64Exe) }
            [pscustomobject]@{ Phase = 'characterize'; Role = 'dump-sample-exports'; Arguments = @('/nologo', '/exports', $x64Exe) }
            [pscustomobject]@{ Phase = 'characterize'; Role = 'dump-sample-loadconfig'; Arguments = @('/nologo', '/loadconfig', $x64Exe) }
            [pscustomobject]@{ Phase = 'characterize'; Role = 'dump-sample-unwindinfo'; Arguments = @('/nologo', '/unwindinfo', $x64Exe) }
        )) {
            Invoke-MatrixTool -Phase $dumpInvocation.Phase -Role $dumpInvocation.Role -FilePath $toolPaths.dumpbin -Arguments $dumpInvocation.Arguments -WorkingDirectory $identityRoot | Out-Null
        }

        $ecSearchedLibraries = Get-Arm64ECRuntimeSearchedLibraries -LinkOutput $ecLinkResult.StandardOutput -ModuleName 'ecpeer.dll'
        $x64SearchedLibraries = Get-Arm64ECRuntimeSearchedLibraries -LinkOutput $x64LinkResult.StandardOutput -ModuleName 'sample.exe'
        $ecSymbols = Get-Arm64ECMapSymbols -MapPath $ecMap
        $x64Symbols = Get-Arm64ECMapSymbols -MapPath $x64Map
        $sampleOwnerFacts = Get-MatrixSampleProvenanceSymbols -Symbols $x64Symbols -ModuleName 'sample.exe'

        $ecGeneratedOwnerMetadata = Get-ExceptionProbeGeneratedOwnerMetadata -Symbols $ecSymbols -ModuleName 'ecpeer.dll' -ObjectName 'exception_matrix_ec.obj' -OutputRoot $identityRoot
        $actualGeneratedOwners = $ecGeneratedOwnerMetadata.GeneratedOwners
        $expectedGeneratedOwnerNames = @('ecpeer.exp', 'ecpeer.a64n.exp')
        $actualGeneratedOwnerNames = @($actualGeneratedOwners.Keys)
        if ($actualGeneratedOwnerNames.Count -ne $expectedGeneratedOwnerNames.Count) {
            throw "ecpeer.dll: expected $($expectedGeneratedOwnerNames.Count) generated owners, found $($actualGeneratedOwnerNames.Count)"
        }
        foreach ($ownerName in $actualGeneratedOwnerNames) {
            if ($expectedGeneratedOwnerNames -notcontains $ownerName) {
                throw "ecpeer.dll: unexpected generated owner $ownerName"
            }

            $actualGeneratedOwner = $actualGeneratedOwners[$ownerName]
            if ([System.IO.Path]::GetFileName($actualGeneratedOwner.artifact.path) -ne $ownerName) {
                throw "ecpeer.dll: generated owner artifact path $($actualGeneratedOwner.artifact.path) does not match $ownerName"
            }

            $actualGeneratedOwner.artifact = Get-ArtifactRecord -Path (Join-Path $identityRoot $ownerName)
        }
        $ecLibraryProvenance = Get-Arm64ECRuntimeLibraryProvenance -SearchPaths $ecSearchedLibraries -Symbols $ecGeneratedOwnerMetadata.Symbols -ModuleName 'ecpeer.dll' -ObjectName 'exception_matrix_ec.obj'
        $x64LibraryProvenance = Get-Arm64ECRuntimeLibraryProvenance -SearchPaths $x64SearchedLibraries -Symbols $sampleOwnerFacts.LegacyCompatibleSymbols -ModuleName 'sample.exe' -ObjectName 'exception_matrix_x64.obj'

        $ecHeaderFacts = Get-Arm64ECHeaderFacts -ModulePath $ecDll
        $x64HeaderFacts = Get-Arm64ECHeaderFacts -ModulePath $x64Exe
        $ecModuleFacts = Get-Arm64ECModuleFacts -Dumpbin 'Read-MatrixCapturedHeaders' -ModulePath $ecDll
        $x64ModuleFacts = Get-Arm64ECModuleFacts -Dumpbin 'Read-MatrixCapturedHeaders' -ModulePath $x64Exe

        $ecHeadersCapture = Get-ProbeCapturedTextRecord -OutputRoot $outputRoot -Role 'dump-ecpeer-headers'
        $x64HeadersCapture = Get-ProbeCapturedTextRecord -OutputRoot $outputRoot -Role 'dump-sample-headers'
        $ecDebugRsds = Get-MatrixDebugRsdsFromHeadersCapture -Text $ecHeadersCapture.text -ModuleName 'ecpeer.dll'
        $x64DebugRsds = Get-MatrixDebugRsdsFromHeadersCapture -Text $x64HeadersCapture.text -ModuleName 'sample.exe'

        $knownSupportAbiMembers = @(
            'adjthunk_helper.obj',
            'chkstk_arm64ec.obj',
            'chpev2_support.obj',
            'guard_check_arm64ec.obj',
            'icall_helper_arm64ec.obj'
        )
        $supportAbiProviders = @()
        foreach ($library in $ecLibraryProvenance.Libraries) {
            $selected = @($library.selectedMembers | Where-Object { $knownSupportAbiMembers -contains $_ } | Sort-Object -Unique)
            if ($selected.Count -gt 0) {
                $supportAbiProviders += [pscustomobject]@{
                    Library = $library
                    Members = $selected
                }
            }
        }
        if ($supportAbiProviders.Count -ne 1) {
            throw "Expected exactly one EC support-ABI provider, found $($supportAbiProviders.Count)"
        }
        $supportAbiLibrary = $supportAbiProviders[0].Library
        $actualSupportAbiPath = Get-NormalizedPath -Path $supportAbiLibrary.path
        if ($actualSupportAbiPath -ne $expectedAbiSupportArchive) {
            throw "Expected EC support-ABI provider $expectedAbiSupportArchive, found $actualSupportAbiPath"
        }
        $supportAbiMembers = @($supportAbiProviders[0].Members)

        $artifactRecords = [ordered]@{}
        $artifactPaths = @(
            $ecObject,
            $ecCompilerPdb,
            $ecDll,
            $ecImportLib,
            $ecMap,
            $ecPdb,
            $ecDefinition,
            $ecX64ImportLib,
            $ecX64Export,
            $x64Object,
            $x64CompilerPdb,
            $mainObject,
            $mainCompilerPdb,
            $x64Exe,
            $x64Map,
            $x64Pdb
        )
        foreach ($optionalArtifact in @($ecExport, $ecNativeExport)) {
            if (Test-Path -LiteralPath $optionalArtifact -PathType Leaf) {
                $artifactPaths += $optionalArtifact
            }
        }
        foreach ($artifactPath in $artifactPaths) {
            $artifactRecords[[System.IO.Path]::GetFileName($artifactPath)] = Get-ArtifactRecord -Path $artifactPath
        }

        $toolInvocationRecords = foreach ($entry in $script:toolInvocations) {
            $stdoutPath = Get-NormalizedPath -Path (Join-Path $outputRoot $entry.standardOutputLog)
            $stderrPath = Get-NormalizedPath -Path (Join-Path $outputRoot $entry.standardErrorLog)
            [ordered]@{
                role = $entry.role
                commandArguments = @($entry.commandArguments)
                commandFilePath = $entry.commandFilePath
                exitCode = $entry.exitCode
                standardOutputLog = $entry.standardOutputLog
                standardOutputSha256 = Get-FileSha256 -Path $stdoutPath
                standardErrorLog = $entry.standardErrorLog
                standardErrorSha256 = Get-FileSha256 -Path $stderrPath
                timeoutMilliseconds = $entry.timeoutMilliseconds
                maximumCharacters = $entry.maximumCharacters
            }
        }

        $moduleRecords = [ordered]@{
            'sample.exe' = [ordered]@{
                path = Get-RelativeOutputPath -Path $x64Exe
                sha256 = (Get-FileSha256 -Path $x64Exe)
                header = $x64HeaderFacts
                headers = $x64HeadersCapture
                debugRsds = $x64DebugRsds
                imports = [ordered]@{
                    machine = $x64ModuleFacts.Machine
                    imports = @($x64ModuleFacts.Imports)
                    importNames = $x64ModuleFacts.ImportNames
                }
                exports = @(Get-ExceptionProbeExportFacts -OutputRoot $outputRoot -Role 'dump-sample-exports' -ModuleName 'sample.exe')
                linkMap = [ordered]@{
                    artifact = Get-ArtifactRecord -Path $x64Map
                    symbols = @($x64Symbols)
                }
                loadConfig = Get-ProbeCapturedTextRecord -OutputRoot $outputRoot -Role 'dump-sample-loadconfig'
                unwindInfo = Get-ProbeCapturedTextRecord -OutputRoot $outputRoot -Role 'dump-sample-unwindinfo'
            }
            'ecpeer.dll' = [ordered]@{
                path = Get-RelativeOutputPath -Path $ecDll
                sha256 = (Get-FileSha256 -Path $ecDll)
                header = $ecHeaderFacts
                headers = $ecHeadersCapture
                debugRsds = $ecDebugRsds
                imports = [ordered]@{
                    machine = $ecModuleFacts.Machine
                    imports = @($ecModuleFacts.Imports)
                    importNames = $ecModuleFacts.ImportNames
                }
                exports = @(Get-ExceptionProbeExportFacts -OutputRoot $outputRoot -Role 'dump-ecpeer-exports' -ModuleName 'ecpeer.dll' -RequireTable)
                linkMap = [ordered]@{
                    artifact = Get-ArtifactRecord -Path $ecMap
                    symbols = @($ecSymbols)
                }
                loadConfig = Get-ProbeCapturedTextRecord -OutputRoot $outputRoot -Role 'dump-ecpeer-loadconfig'
                unwindInfo = Get-ProbeCapturedTextRecord -OutputRoot $outputRoot -Role 'dump-ecpeer-unwindinfo'
            }
        }

        $compiledObjectRecords = [ordered]@{
            'ecpeer.dll' = [ordered]@{
                primaryObject = 'exception_matrix_ec.obj'
                records = [ordered]@{
                    'exception_matrix_ec.obj' = Get-ArtifactRecord -Path $ecObject
                }
            }
            'sample.exe' = [ordered]@{
                primaryObject = 'exception_matrix_x64.obj'
                extraObject = 'exception_matrix_main.obj'
                records = [ordered]@{
                    'exception_matrix_x64.obj' = Get-ArtifactRecord -Path $x64Object
                    'exception_matrix_main.obj' = Get-ArtifactRecord -Path $mainObject
                }
                excludedFromLegacyLibraryProvenance = [ordered]@{
                    object = 'exception_matrix_main.obj'
                    symbols = @($sampleOwnerFacts.ExplicitExtraOwnerSymbols)
                }
            }
        }

        $buildManifest = [ordered]@{
            schema = 1
            sample_set = 'arm64ec-exception-matrix'
            identity = $identity
            mode = 'compile-only'
            toolsetVersion = $toolset.Version.ToString()
            windowsSdkVersion = $sdk.Version
            helperInputs = $helperInputs
            sources = $sourceRecords
            tools = $toolRecords
            compiledObjects = $compiledObjectRecords
            libraries = [ordered]@{
                'ecpeer.dll' = [ordered]@{
                    searchDirectories = $ecLibraryDirectories
                    searched = $ecLibraryProvenance.Libraries
                    linkerOwners = @($ecLibraryProvenance.LinkerOwners)
                    generatedOwners = $actualGeneratedOwners
                }
                'sample.exe' = [ordered]@{
                    searchDirectories = $x64LibraryDirectories
                    searched = $x64LibraryProvenance.Libraries
                    linkerOwners = @($x64LibraryProvenance.LinkerOwners)
                    generatedInputs = [ordered]@{
                        'ecpeer.def' = Get-ArtifactRecord -Path $ecDefinition
                        'ecpeer.x64.exp' = Get-ArtifactRecord -Path $ecX64Export
                        'ecpeer.x64.lib' = Get-ArtifactRecord -Path $ecX64ImportLib
                    }
                }
            }
            supportAbi = [ordered]@{
                path = $supportAbiLibrary.path
                sha256 = $supportAbiLibrary.sha256
                selectedMembers = $supportAbiMembers
            }
            modules = $moduleRecords
            artifacts = $artifactRecords
            toolInvocations = @($toolInvocationRecords)
        }

        Write-Utf8LfFile -Path $buildManifestPath -Text (($buildManifest | ConvertTo-Json -Depth 24) + "`n")
        Assert-File -Path $buildManifestPath

        $buildRelativePath = Get-RelativeOutputPath -Path $buildManifestPath
        $indexManifest = [ordered]@{
            schema = 1
            sample_set = 'arm64ec-exception-matrix'
            selected_selectors = [ordered]@{
                Topology = $Topology
                RuntimeLibrary = $RuntimeLibrary
                Optimization = $Optimization
            }
            helperInputs = $helperInputs
            sources = $sourceRecords
            tools = $toolRecords
            builds = @(
                [ordered]@{
                    identity = $identity
                    build = $buildRelativePath
                    sha256 = Get-FileSha256 -Path $buildManifestPath
                }
            )
        }
        if (-not $Aggregate) {
            Write-Utf8LfFile -Path (Join-Path $outputRoot 'index.json') -Text (($indexManifest | ConvertTo-Json -Depth 24) + "`n")
        }
    } finally {
        foreach ($name in $environmentNames) {
            [Environment]::SetEnvironmentVariable($name, $previousEnvironment[$name], 'Process')
        }
    }
} catch {
    $primary = $_
    try {
        Write-MatrixFailureManifest -Message $primary.Exception.Message -FailedPhase $script:lastFailedPhase -FailedRole $script:lastFailedRole
    } catch {
        try {
            $primary.Exception.Data['matrixFailureManifestError'] = $_.Exception.Message
        } catch {
        }
    }
    throw $primary
}
if ($Aggregate) {
    return $indexManifest
}
}

$selectedSelectors = [ordered]@{
    Topology = $Topology
    RuntimeLibrary = $RuntimeLibrary
    Optimization = $Optimization
}
$linkages = if ($RuntimeLibrary -eq 'All') { @('MT', 'MD') } else { @($RuntimeLibrary) }
$optimizations = if ($Optimization -eq 'All') { @('Od', 'O2') } else { @($Optimization) }
$topologies = if ($Topology -eq 'All') { @('mixed-image', 'ec-exe-x64-dll', 'x64-exe-ec-dll') } else { @($Topology) }
$identities = @(
    foreach ($linkageValue in $linkages) {
        foreach ($optimizationValue in $optimizations) {
            foreach ($topologyValue in $topologies) {
                [pscustomobject]@{
                    Linkage = $linkageValue
                    Optimization = $optimizationValue
                    Topology = $topologyValue
                    Identity = "$linkageValue/$optimizationValue/$topologyValue"
                }
            }
        }
    }
)
$aggregate = $identities.Count -gt 1
$descriptors = [System.Collections.Generic.List[object]]::new()
$indexFacts = $null
try {
    foreach ($item in $identities) {
        $published = Invoke-MatrixIdentityBuild -Topology $item.Topology -RuntimeLibrary $item.Linkage -Optimization $item.Optimization -Aggregate:$aggregate
        if ($aggregate) {
            if ($published.builds.Count -ne 1 -or $published.builds[0].identity -ne $item.Identity) {
                throw "Aggregate identity index mismatch: $($item.Identity)"
            }
            if ($null -eq $indexFacts) {
                $indexFacts = $published
            } else {
                foreach ($section in @('helperInputs', 'sources', 'tools')) {
                    if (($published[$section] | ConvertTo-Json -Depth 24 -Compress) -cne
                        ($indexFacts[$section] | ConvertTo-Json -Depth 24 -Compress)) {
                        throw "Aggregate $section provenance changed at $($item.Identity)"
                    }
                }
            }
            $descriptors.Add($published.builds[0])
        }
    }
    if ($aggregate) {
        $indexFacts.selected_selectors = $selectedSelectors
        $indexFacts.builds = @($descriptors)
        $indexPath = Join-Path $outputRoot 'index.json'
        [System.IO.File]::WriteAllText($indexPath, ($indexFacts | ConvertTo-Json -Depth 24) + "`n", [System.Text.UTF8Encoding]::new($false))
        [System.IO.File]::Delete((Join-Path $outputRoot 'incomplete.json'))
    }
} catch {
    if ($aggregate) {
        Write-MatrixFailureManifest -Message $_.Exception.Message -FailedPhase 'aggregate' -FailedRole $script:lastFailedRole
    }
    throw
}