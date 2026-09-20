[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$RunId,
    [string]$VisualStudioRoot,
    [string]$WindowsSdkVersion = '10.0.26100.0'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (($RunId.Length -gt 64) -or ($RunId -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$') -or
    ($RunId -in @('.', '..')) -or $RunId.Contains(':') -or $RunId.EndsWith('.') -or
    $RunId.Contains([IO.Path]::DirectorySeparatorChar) -or $RunId.Contains([IO.Path]::AltDirectorySeparatorChar) -or
    [IO.Path]::IsPathRooted($RunId) -or
    ($RunId -match '^(?i:con|prn|aux|nul|com[1-9]|lpt[1-9])(?:\..*)?$')) {
    throw "RunId must be a single safe leaf name: $RunId"
}

$workspaceRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$outputBase = [IO.Path]::GetFullPath((Join-Path $workspaceRoot 'build/windows-arm64ec-exception-characterization'))
$outputRoot = [IO.Path]::GetFullPath((Join-Path $outputBase $RunId))
$sourceRoot = [IO.Path]::GetFullPath((Join-Path $workspaceRoot 'Qiling/examples/src/windows/arm64ec'))
$sharedBuilder = [IO.Path]::GetFullPath((Join-Path $workspaceRoot '.vscode/build-windows-arm64.ps1'))
$workspacePrefix = if ($workspaceRoot.EndsWith([IO.Path]::DirectorySeparatorChar)) { $workspaceRoot } else { $workspaceRoot + [IO.Path]::DirectorySeparatorChar }

foreach ($pathEntry in @($outputBase, $outputRoot, $sourceRoot, $sharedBuilder)) {
    if (($pathEntry -ne $workspaceRoot) -and -not $pathEntry.StartsWith($workspacePrefix, [StringComparison]::OrdinalIgnoreCase)) {
        throw "Path escapes workspace root: $pathEntry"
    }
}

if (Test-Path -LiteralPath $outputRoot) {
    throw "Output root already exists: $outputRoot"
}

if ($VisualStudioRoot -and -not (Test-Path -LiteralPath $VisualStudioRoot -PathType Container)) {
    throw "VisualStudioRoot not found: $VisualStudioRoot"
}

if (-not (Test-Path -LiteralPath $sharedBuilder -PathType Leaf)) {
    throw "Required file not found: $sharedBuilder"
}

$tokens = $null
$parseErrors = $null
$builderAst = [System.Management.Automation.Language.Parser]::ParseFile($sharedBuilder, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -ne 0) {
    throw "Shared builder parse errors: $($parseErrors.Count)"
}

$helperNames = @(
    'Test-VersionDirectory',
    'Get-ValidatedToolsetDirectory',
    'Get-ValidatedWindowsSdk',
    'Assert-File',
    'Assert-Directory',
    'Get-NormalizedPath',
    'Get-FileSha256',
    'Get-Arm64ECAbiSupportArchive',
    'Get-Arm64ECHeaderFacts',
    'Get-Arm64ECMapSymbols',
    'Get-Arm64ECMapOwnerParts',
    'Get-Arm64ECRuntimeSearchedLibraries',
    'Get-Arm64ECRuntimeLibraryProvenance',
    'Get-Arm64ECModuleFacts',
    'Invoke-Arm64ECCapturedTool'
)
foreach ($helperName in $helperNames) {
    $matches = @($builderAst.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $helperName
    }, $true))
    if ($matches.Count -ne 1) {
        throw "Expected exactly one helper definition for $helperName in $sharedBuilder"
    }
    . ([scriptblock]::Create($matches[0].Extent.Text))
}

$toolset = Get-ValidatedToolsetDirectory -RequestedRoot $VisualStudioRoot -RequiredTools @(
    'bin/Hostx64/arm64/cl.exe', 'bin/Hostx64/arm64/link.exe',
    'bin/Hostx64/x64/cl.exe', 'bin/Hostx64/x64/link.exe',
    'bin/Hostx64/x64/lib.exe', 'bin/Hostx64/x64/dumpbin.exe'
)
if ($toolset.Version -ne [version]'14.44.35207') {
    throw "Unsupported Visual Studio toolset version: $($toolset.Version)"
}

$sdk = Get-ValidatedWindowsSdk -RequestedVersion $WindowsSdkVersion -RequiredUmArchitectures @('x64')
if ($sdk.Version -ne '10.0.26100.0') {
    throw "Unsupported Windows SDK version: $($sdk.Version)"
}

$toolsetDirectory = Get-NormalizedPath -Path $toolset.Directory
foreach ($toolPath in @(
    (Join-Path $toolsetDirectory 'bin/Hostx64/arm64/cl.exe'),
    (Join-Path $toolsetDirectory 'bin/Hostx64/arm64/link.exe'),
    (Join-Path $toolsetDirectory 'bin/Hostx64/x64/cl.exe'),
    (Join-Path $toolsetDirectory 'bin/Hostx64/x64/link.exe'),
    (Join-Path $toolsetDirectory 'bin/Hostx64/x64/lib.exe'),
    (Join-Path $toolsetDirectory 'bin/Hostx64/x64/dumpbin.exe')
)) {
    Assert-File -Path (Get-NormalizedPath -Path $toolPath)
}

foreach ($sourceName in @('exception_probe.h', 'exception_probe_ec.cpp', 'exception_probe_x64.cpp')) {
    Assert-File -Path (Get-NormalizedPath -Path (Join-Path $sourceRoot $sourceName))
}

function Write-Utf8LfFile {
    param([Parameter(Mandatory = $true)][string]$Path, [AllowNull()][string]$Text)
    $encoding = [System.Text.UTF8Encoding]::new($false)
    $normalized = if ($null -eq $Text) { '' } else { $Text -replace "`r`n", "`n" -replace "`r", "`n" }
    $bytes = $encoding.GetBytes($normalized)
    $stream = [System.IO.FileStream]::new($Path, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
    try { $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }
}

function Get-RelativeOutputPath {
    param([Parameter(Mandatory = $true)][string]$Path)
    return ([System.IO.Path]::GetRelativePath($outputRoot, $Path)).Replace('\', '/')
}

$script:ownedOutputRoot = $null
$script:toolInvocations = [System.Collections.Generic.List[object]]::new()
$script:lastFailedRole = $null
$script:dumpRoleCounts = @{}

function Write-ProbeFailureManifest {
    param([Parameter(Mandatory = $true)][string]$Message, [string]$FailedRole)
    if (-not $script:ownedOutputRoot) { return }
    $failurePath = Join-Path $script:ownedOutputRoot 'failure.json'
    if (Test-Path -LiteralPath $failurePath -PathType Leaf) { return }
    $failure = [ordered]@{
        schema = 1
        runId = $RunId
        failedRole = $FailedRole
        message = $Message
        toolInvocations = @($script:toolInvocations)
    }
    try { Write-Utf8LfFile -Path $failurePath -Text (($failure | ConvertTo-Json -Depth 16) + "`n") } catch {}
}

function Invoke-ProbeTool {
    param(
        [Parameter(Mandatory = $true)][string]$Role,
        [Parameter(Mandatory = $true)][string]$FilePath,
        [Parameter(Mandatory = $true)][string[]]$Arguments,
        [Parameter(Mandatory = $true)][string]$WorkingDirectory
    )
    $script:lastFailedRole = $Role
    try {
        $result = Invoke-Arm64ECCapturedTool -FilePath $FilePath `
            -Arguments $Arguments -WorkingDirectory $WorkingDirectory `
            -TimeoutMilliseconds 60000 -MaximumCharacters 4194304
    } catch { throw "$Role failed: $($_.Exception.Message)" }
    $stdoutPath = Join-Path $logsDirectory "$Role.stdout.log"
    $stderrPath = Join-Path $logsDirectory "$Role.stderr.log"
    Write-Utf8LfFile -Path $stdoutPath -Text $result.StandardOutput
    Write-Utf8LfFile -Path $stderrPath -Text $result.StandardError
    $script:toolInvocations.Add([ordered]@{
        role = $Role
        commandArguments = @($result.Arguments)
        commandFilePath = $result.FilePath
        exitCode = $result.ExitCode
        standardOutputLog = Get-RelativeOutputPath -Path $stdoutPath
        standardErrorLog = Get-RelativeOutputPath -Path $stderrPath
        timeoutMilliseconds = $result.TimeoutMilliseconds
        maximumCharacters = $result.MaximumCharacters
    }) | Out-Null
    if ($result.ExitCode -ne 0) {
        throw "$Role failed with exit code $($result.ExitCode).$([Environment]::NewLine)$($result.StandardOutput)$($result.StandardError)"
    }
    return $result
}

function Invoke-ExceptionProbeDumpbin {
    param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Arguments)
    if ($Arguments.Count -lt 2) { throw 'dumpbin proxy requires flags and a module path' }
    $modulePath = Get-NormalizedPath -Path $Arguments[-1]
    $moduleStem = [System.IO.Path]::GetFileNameWithoutExtension($modulePath).ToLowerInvariant()
    $flagParts = @(
        $Arguments[0..($Arguments.Count - 2)] |
            Where-Object { $_ -like '/*' -and $_ -cne '/nologo' } |
            ForEach-Object { (($_ -replace '^/', '') -replace '[^A-Za-z0-9]+', '-').Trim('-').ToLowerInvariant() }
    )
    if ($flagParts.Count -eq 0) { $flagParts = @('query') }
    $baseRole = 'dump-' + $moduleStem + '-' + ($flagParts -join '-')
    if ($script:dumpRoleCounts.ContainsKey($baseRole)) { $script:dumpRoleCounts[$baseRole] += 1 }
    else { $script:dumpRoleCounts[$baseRole] = 1 }
    $role = if ($script:dumpRoleCounts[$baseRole] -eq 1) { $baseRole } else { "$baseRole-$($script:dumpRoleCounts[$baseRole])" }
    $result = Invoke-ProbeTool -Role $role -FilePath $toolPaths.dumpbin -Arguments $Arguments -WorkingDirectory $outputRoot
    if ([string]::IsNullOrEmpty($result.StandardOutput)) { return @() }
    $normalized = ($result.StandardOutput -replace "`r`n", "`n").TrimEnd("`n")
    if ([string]::IsNullOrEmpty($normalized)) { return @() }
    return @($normalized -split "`n")
}

function Get-ArtifactRecord {
    param([Parameter(Mandatory = $true)][string]$Path)
    Assert-File -Path $Path
    return [ordered]@{ path = Get-RelativeOutputPath -Path $Path; sha256 = Get-FileSha256 -Path $Path }
}

function Get-ProbeInvocationRecord {
    param([Parameter(Mandatory = $true)][string]$Role)

    $matches = @($script:toolInvocations | Where-Object { $_.role -eq $Role })
    if ($matches.Count -ne 1) {
        throw "Expected exactly one captured tool invocation for $Role, found $($matches.Count)"
    }
    return $matches[0]
}

function Get-ProbeCapturedTextRecord {
    param(
        [Parameter(Mandatory = $true)][string]$OutputRoot,
        [Parameter(Mandatory = $true)][string]$Role
    )

    $invocation = Get-ProbeInvocationRecord -Role $Role
    $stdoutPath = Get-NormalizedPath -Path (Join-Path $OutputRoot $invocation.standardOutputLog)
    $stderrPath = Get-NormalizedPath -Path (Join-Path $OutputRoot $invocation.standardErrorLog)
    Assert-File -Path $stdoutPath
    Assert-File -Path $stderrPath
    return [ordered]@{
        role = $Role
        text = [System.IO.File]::ReadAllText($stdoutPath)
        stdoutLog = Get-ArtifactRecord -Path $stdoutPath
        stderrLog = Get-ArtifactRecord -Path $stderrPath
    }
}

function Get-ExceptionProbeExportFacts {
    param(
        [Parameter(Mandatory = $true)][string]$OutputRoot,
        [Parameter(Mandatory = $true)][string]$Role,
        [Parameter(Mandatory = $true)][string]$ModuleName,
        [switch]$RequireTable
    )

    $textRecord = Get-ProbeCapturedTextRecord -OutputRoot $OutputRoot -Role $Role
    $lines = if ([string]::IsNullOrEmpty($textRecord.text)) {
        @()
    } else {
        @((($textRecord.text -replace "`r`n", "`n") -replace "`r", "`n").TrimEnd("`n") -split "`n")
    }

    $sectionSeen = $false
    $headerSeen = $false
    $expectedNamedCount = $null
    $exports = [System.Collections.Generic.List[object]]::new()
    foreach ($line in $lines) {
        if (-not $sectionSeen) {
            if ($line -match '^\s*Section contains the following exports\b') { $sectionSeen = $true }
            continue
        }
        if ($line -match '^\s*(\d+)\s+number of names\s*$') {
            $expectedNamedCount = [int]$Matches[1]
            continue
        }
        if (-not $headerSeen) {
            if ($line -match '^\s*ordinal\s+hint\s+RVA\s+name\s*$') {
                $headerSeen = $true
                continue
            }
            if ([string]::IsNullOrWhiteSpace($line) -or
                $line -match '^\s*[0-9A-Fa-f]+\s+(?:characteristics|time date stamp|ordinal base|number of functions)\s*$' -or
                $line -match '^\s*[0-9A-Fa-f]+\.[0-9A-Fa-f]+\s+version\s*$') {
                continue
            }
            if ($line -match '^\s*Summary\s*$') { break }
            throw "${ModuleName}: malformed dumpbin export metadata in ${Role}: $line"
        }
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        if ($line -match '^\s*Summary\s*$') { break }
        if ($line -notmatch '^\s*(?<ordinal>\d+)\s+[0-9A-Fa-f]+\s+(?<rva>[0-9A-Fa-f]{1,8})\s+(?<name>\S+)(?:\s+.*)?$') {
            throw "${ModuleName}: malformed dumpbin export row in ${Role}: $line"
        }
        $exports.Add([ordered]@{
            ordinal = [int]$Matches['ordinal']
            name = $Matches['name']
            rva = [uint32][Convert]::ToUInt32($Matches['rva'], 16)
        }) | Out-Null
    }

    if ($RequireTable -and -not $sectionSeen) {
        throw "${ModuleName}: missing dumpbin export table in $Role"
    }
    if ($RequireTable -and -not $headerSeen) {
        throw "${ModuleName}: malformed dumpbin export header in $Role"
    }
    if ($sectionSeen -and -not $headerSeen -and (($null -ne $expectedNamedCount -and $expectedNamedCount -gt 0) -or $exports.Count -gt 0)) {
        throw "${ModuleName}: malformed dumpbin export header in $Role"
    }
    if ($null -ne $expectedNamedCount -and $exports.Count -ne $expectedNamedCount) {
        throw "${ModuleName}: dumpbin named export count mismatch in $Role ($($exports.Count) != $expectedNamedCount)"
    }
    return @($exports | Sort-Object -Property ordinal, name, rva)
}

function Get-ExceptionProbeGeneratedOwnerMetadata {
    param(
        [Parameter(Mandatory = $true)][object[]]$Symbols,
        [Parameter(Mandatory = $true)][string]$ModuleName,
        [Parameter(Mandatory = $true)][string]$ObjectName,
        [Parameter(Mandatory = $true)][string]$OutputRoot
    )

    $knownGeneratedOwners = [ordered]@{
        'ecpeer.exp' = (Join-Path $OutputRoot 'ecpeer.exp')
        'ecpeer.a64n.exp' = (Join-Path $OutputRoot 'ecpeer.a64n.exp')
    }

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
        if (-not $knownGeneratedOwners.Contains($memberName)) {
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
    foreach ($owner in $knownGeneratedOwners.Keys) {
        $artifactPath = $knownGeneratedOwners[$owner]
        $observed = $bindingsByOwner.ContainsKey($owner)
        $produced = Test-Path -LiteralPath $artifactPath -PathType Leaf
        if (-not ($observed -or $produced)) { continue }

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

$toolPaths = [ordered]@{
    ecCompiler = (Get-NormalizedPath -Path (Join-Path $toolsetDirectory 'bin/Hostx64/arm64/cl.exe'))
    ecLinker = (Get-NormalizedPath -Path (Join-Path $toolsetDirectory 'bin/Hostx64/arm64/link.exe'))
    x64Compiler = (Get-NormalizedPath -Path (Join-Path $toolsetDirectory 'bin/Hostx64/x64/cl.exe'))
    x64Linker = (Get-NormalizedPath -Path (Join-Path $toolsetDirectory 'bin/Hostx64/x64/link.exe'))
    x64Librarian = (Get-NormalizedPath -Path (Join-Path $toolsetDirectory 'bin/Hostx64/x64/lib.exe'))
    dumpbin = (Get-NormalizedPath -Path (Join-Path $toolsetDirectory 'bin/Hostx64/x64/dumpbin.exe'))
}
foreach ($toolPath in $toolPaths.Values) { Assert-File -Path $toolPath }
$toolsetInclude = Get-NormalizedPath -Path (Join-Path $toolsetDirectory 'include')
$toolsetLibArm64 = Get-NormalizedPath -Path (Join-Path $toolsetDirectory 'lib/arm64')
$toolsetLibX64 = Get-NormalizedPath -Path (Join-Path $toolsetDirectory 'lib/x64')
$sdkUcrtLibArm64 = Get-NormalizedPath -Path $sdk.UcrtLib
$sdkUcrtLibX64 = Get-NormalizedPath -Path (Join-Path $sdk.Root "Lib/$($sdk.Version)/ucrt/x64")
$sdkUmLibArm64 = Get-NormalizedPath -Path $sdk.UmLib
$sdkUmLibX64 = Get-NormalizedPath -Path $sdk.UmLibByArchitecture['x64']
foreach ($directory in @(
    $toolsetInclude, $toolsetLibArm64, $toolsetLibX64, $sdkUcrtLibArm64,
    $sdkUcrtLibX64, $sdkUmLibArm64, $sdkUmLibX64,
    (Get-NormalizedPath -Path $sdk.UcrtInclude),
    (Get-NormalizedPath -Path $sdk.SharedInclude),
    (Get-NormalizedPath -Path $sdk.UmInclude)
)) { Assert-Directory -Path $directory }
$sourcePaths = [ordered]@{
    'exception_probe.h' = (Get-NormalizedPath -Path (Join-Path $sourceRoot 'exception_probe.h'))
    'exception_probe_ec.cpp' = (Get-NormalizedPath -Path (Join-Path $sourceRoot 'exception_probe_ec.cpp'))
    'exception_probe_x64.cpp' = (Get-NormalizedPath -Path (Join-Path $sourceRoot 'exception_probe_x64.cpp'))
}

try {
    New-Item -ItemType Directory -Path $outputRoot -ErrorAction Stop | Out-Null
    $outputRoot = Get-NormalizedPath -Path $outputRoot
    $script:ownedOutputRoot = $outputRoot
    $logsDirectory = Join-Path $outputRoot 'logs'
    New-Item -ItemType Directory -Path $logsDirectory -ErrorAction Stop | Out-Null
    $logsDirectory = Get-NormalizedPath -Path $logsDirectory
    $includeDirectories = @($sourceRoot, $toolsetInclude,
        (Get-NormalizedPath -Path $sdk.UcrtInclude),
        (Get-NormalizedPath -Path $sdk.SharedInclude),
        (Get-NormalizedPath -Path $sdk.UmInclude))
    $includeArguments = @($includeDirectories | ForEach-Object { "/I$_" })
    $sourceRecords = [ordered]@{}
    foreach ($name in $sourcePaths.Keys) {
        $sourceRecords[$name] = [ordered]@{ path = $sourcePaths[$name]; sha256 = Get-FileSha256 -Path $sourcePaths[$name] }
    }
    $toolRecords = [ordered]@{}
    foreach ($name in $toolPaths.Keys) {
        $toolRecords[$name] = [ordered]@{ path = $toolPaths[$name]; sha256 = Get-FileSha256 -Path $toolPaths[$name] }
    }
    $expectedAbiSupportArchive = Get-NormalizedPath -Path (Get-Arm64ECAbiSupportArchive -ToolsetDirectory $toolsetDirectory)
    Assert-File -Path $expectedAbiSupportArchive
    $ecObject = Join-Path $outputRoot 'exception_probe_ec.obj'
    $ecCompilerPdb = Join-Path $outputRoot 'exception_probe_ec-compiler.pdb'
    $ecDll = Join-Path $outputRoot 'ecpeer.dll'
    $ecImportLib = Join-Path $outputRoot 'ecpeer.lib'
    $ecExport = Join-Path $outputRoot 'ecpeer.exp'
    $ecNativeExport = Join-Path $outputRoot 'ecpeer.a64n.exp'
    $ecMap = Join-Path $outputRoot 'ecpeer.map'
    $ecPdb = Join-Path $outputRoot 'ecpeer.pdb'
    $ecDefinition = Join-Path $outputRoot 'ecpeer.def'
    $ecX64ImportLib = Join-Path $outputRoot 'ecpeer.x64.lib'
    $ecX64Export = Join-Path $outputRoot 'ecpeer.x64.exp'
    $x64Object = Join-Path $outputRoot 'exception_probe_x64.obj'
    $x64CompilerPdb = Join-Path $outputRoot 'exception_probe_x64-compiler.pdb'
    $x64Exe = Join-Path $outputRoot 'sample.exe'
    $x64Map = Join-Path $outputRoot 'sample.map'
    $x64Pdb = Join-Path $outputRoot 'sample.pdb'
    $ecCompileArguments = @('/nologo', '/W4', '/MD', '/EHsc', '/GR', '/GL-', '/Od', '/Ob0', '/TP', '/Zi', '/arm64EC')
    $ecCompileArguments += $includeArguments
    $ecCompileArguments += @("/Fo$ecObject", "/Fd$ecCompilerPdb", '/c', $sourcePaths['exception_probe_ec.cpp'])
    $ecLibraryDirectories = @($toolsetLibArm64, $sdkUcrtLibArm64, $sdkUmLibArm64)
    $ecLinkArguments = @('/nologo', '/DLL', '/MACHINE:ARM64EC', '/INCREMENTAL:NO', '/DEBUG:FULL', '/OPT:NOICF', '/VERBOSE:LIB')
    $ecLinkArguments += @("/MAP:$ecMap", "/PDB:$ecPdb", "/IMPLIB:$ecImportLib", "/OUT:$ecDll", $ecObject)
    foreach ($directory in $ecLibraryDirectories) { $ecLinkArguments += "/LIBPATH:$directory" }
    $x64CompileArguments = @('/nologo', '/W4', '/MD', '/EHsc', '/GR', '/GL-', '/Od', '/Ob0', '/TP', '/Zi')
    $x64CompileArguments += $includeArguments
    $x64CompileArguments += @("/Fo$x64Object", "/Fd$x64CompilerPdb", '/c', $sourcePaths['exception_probe_x64.cpp'])
    $x64LibraryDirectories = @($toolsetLibX64, $sdkUcrtLibX64, $sdkUmLibX64)
    $x64LinkArguments = @('/nologo', '/MACHINE:X64', '/SUBSYSTEM:CONSOLE', '/INCREMENTAL:NO', '/DEBUG:FULL', '/OPT:NOICF', '/VERBOSE:LIB')
    $x64LinkArguments += @("/MAP:$x64Map", "/PDB:$x64Pdb", "/OUT:$x64Exe", $x64Object, $ecX64ImportLib)
    foreach ($directory in $x64LibraryDirectories) { $x64LinkArguments += "/LIBPATH:$directory" }
    $environmentNames = @('CL', '_CL_', 'LINK', '_LINK_', 'INCLUDE', 'LIB', 'LIBPATH', 'PATH')
    $previousEnvironment = @{}
    foreach ($name in $environmentNames) { $previousEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process') }
    try {
        foreach ($name in @('CL', '_CL_', 'LINK', '_LINK_', 'INCLUDE', 'LIB', 'LIBPATH')) { [Environment]::SetEnvironmentVariable($name, $null, 'Process') }
        $pathPrefixes = @(
            (Split-Path -Parent $toolPaths.ecCompiler), (Split-Path -Parent $toolPaths.ecLinker),
            (Split-Path -Parent $toolPaths.x64Compiler), (Split-Path -Parent $toolPaths.x64Linker),
            (Split-Path -Parent $toolPaths.x64Librarian),
            (Split-Path -Parent $toolPaths.dumpbin)
        ) | Select-Object -Unique
        $env:PATH = (($pathPrefixes + @($previousEnvironment['PATH'])) -join ';')
        Invoke-ProbeTool -Role 'compile-ec' -FilePath $toolPaths.ecCompiler -Arguments $ecCompileArguments -WorkingDirectory $outputRoot | Out-Null
        foreach ($path in @($ecObject, $ecCompilerPdb)) { Assert-File -Path $path }
        $ecLinkResult = Invoke-ProbeTool -Role 'link-ec' -FilePath $toolPaths.ecLinker -Arguments $ecLinkArguments -WorkingDirectory $outputRoot
        foreach ($path in @($ecDll, $ecImportLib, $ecMap, $ecPdb)) { Assert-File -Path $path }
        $ecDefinitionLines = @(
            "LIBRARY $([System.IO.Path]::GetFileName($ecDll))"
            'EXPORTS'
            '    ql_probe_throw_from_ec'
            '    ql_ec_context_facts DATA'
        )
        $ecDefinitionText = ($ecDefinitionLines -join "`n") + "`n"
        Write-Utf8LfFile -Path $ecDefinition -Text $ecDefinitionText
        Assert-File -Path $ecDefinition
        $importLibArguments = @('/nologo', '/MACHINE:X64', "/DEF:$ecDefinition", "/OUT:$ecX64ImportLib")
        Invoke-ProbeTool -Role 'import-lib-x64' -FilePath $toolPaths.x64Librarian -Arguments $importLibArguments -WorkingDirectory $outputRoot | Out-Null
        foreach ($path in @($ecX64ImportLib, $ecX64Export)) { Assert-File -Path $path }
        Invoke-ProbeTool -Role 'compile-x64' -FilePath $toolPaths.x64Compiler -Arguments $x64CompileArguments -WorkingDirectory $outputRoot | Out-Null
        foreach ($path in @($x64Object, $x64CompilerPdb)) { Assert-File -Path $path }
        $x64LinkResult = Invoke-ProbeTool -Role 'link-x64' -FilePath $toolPaths.x64Linker -Arguments $x64LinkArguments -WorkingDirectory $outputRoot
        foreach ($path in @($x64Exe, $x64Map, $x64Pdb)) { Assert-File -Path $path }
        foreach ($dumpInvocation in @(
            [pscustomobject]@{ Role = 'dump-ecpeer-exports'; Arguments = @('/nologo', '/exports', $ecDll) }
            [pscustomobject]@{ Role = 'dump-ecpeer-loadconfig'; Arguments = @('/nologo', '/loadconfig', $ecDll) }
            [pscustomobject]@{ Role = 'dump-ecpeer-unwindinfo'; Arguments = @('/nologo', '/unwindinfo', $ecDll) }
            [pscustomobject]@{ Role = 'dump-sample-exports'; Arguments = @('/nologo', '/exports', $x64Exe) }
            [pscustomobject]@{ Role = 'dump-sample-loadconfig'; Arguments = @('/nologo', '/loadconfig', $x64Exe) }
            [pscustomobject]@{ Role = 'dump-sample-unwindinfo'; Arguments = @('/nologo', '/unwindinfo', $x64Exe) }
        )) {
            Invoke-ProbeTool -Role $dumpInvocation.Role -FilePath $toolPaths.dumpbin -Arguments $dumpInvocation.Arguments -WorkingDirectory $outputRoot | Out-Null
        }
        $ecSearchedLibraries = Get-Arm64ECRuntimeSearchedLibraries -LinkOutput $ecLinkResult.StandardOutput -ModuleName 'ecpeer.dll'
        $x64SearchedLibraries = Get-Arm64ECRuntimeSearchedLibraries -LinkOutput $x64LinkResult.StandardOutput -ModuleName 'sample.exe'
        $ecSymbols = Get-Arm64ECMapSymbols -MapPath $ecMap
        $x64Symbols = Get-Arm64ECMapSymbols -MapPath $x64Map
        $ecGeneratedOwnerMetadata = Get-ExceptionProbeGeneratedOwnerMetadata -Symbols $ecSymbols -ModuleName 'ecpeer.dll' -ObjectName 'exception_probe_ec.obj' -OutputRoot $outputRoot
        $ecLibraryProvenance = Get-Arm64ECRuntimeLibraryProvenance -SearchPaths $ecSearchedLibraries -Symbols $ecGeneratedOwnerMetadata.Symbols -ModuleName 'ecpeer.dll' -ObjectName 'exception_probe_ec.obj'
        $x64LibraryProvenance = Get-Arm64ECRuntimeLibraryProvenance -SearchPaths $x64SearchedLibraries -Symbols $x64Symbols -ModuleName 'sample.exe' -ObjectName 'exception_probe_x64.obj'
        $ecHeaderFacts = Get-Arm64ECHeaderFacts -ModulePath $ecDll
        $x64HeaderFacts = Get-Arm64ECHeaderFacts -ModulePath $x64Exe
        $ecModuleFacts = Get-Arm64ECModuleFacts -Dumpbin 'Invoke-ExceptionProbeDumpbin' -ModulePath $ecDll
        $x64ModuleFacts = Get-Arm64ECModuleFacts -Dumpbin 'Invoke-ExceptionProbeDumpbin' -ModulePath $x64Exe
        $knownSupportAbiMembers = @('adjthunk_helper.obj', 'chkstk_arm64ec.obj', 'chpev2_support.obj', 'guard_check_arm64ec.obj', 'icall_helper_arm64ec.obj')
        $supportAbiProviders = @()
        foreach ($library in $ecLibraryProvenance.Libraries) {
            $selected = @($library.selectedMembers | Where-Object { $knownSupportAbiMembers -contains $_ } | Sort-Object -Unique)
            if ($selected.Count -gt 0) { $supportAbiProviders += [pscustomobject]@{ Library = $library; Members = $selected } }
        }
        if ($supportAbiProviders.Count -ne 1) { throw "Expected exactly one EC support-ABI provider, found $($supportAbiProviders.Count)" }
        $supportAbiLibrary = $supportAbiProviders[0].Library
        $supportAbiMembers = @($supportAbiProviders[0].Members)
        $artifactRecords = [ordered]@{}
        $artifactPaths = @(
            $ecObject, $ecCompilerPdb, $ecDll, $ecImportLib, $ecMap, $ecPdb,
            $ecDefinition, $ecX64ImportLib, $ecX64Export,
            $x64Object, $x64CompilerPdb, $x64Exe, $x64Map, $x64Pdb
        )
        foreach ($optionalArtifact in @($ecExport, $ecNativeExport)) {
            if (Test-Path -LiteralPath $optionalArtifact -PathType Leaf) {
                $artifactPaths += $optionalArtifact
            }
        }
        foreach ($artifactPath in $artifactPaths) {
            $artifactRecords[[System.IO.Path]::GetFileName($artifactPath)] = Get-ArtifactRecord -Path $artifactPath
        }
        $moduleRecords = [ordered]@{
            'sample.exe' = [ordered]@{
                path = 'sample.exe'
                sha256 = (Get-FileSha256 -Path $x64Exe)
                header = $x64HeaderFacts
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
                path = 'ecpeer.dll'
                sha256 = (Get-FileSha256 -Path $ecDll)
                header = $ecHeaderFacts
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
        $manifest = [ordered]@{
            schema = 1
            identity = 'MD/Od/x64-exe-ec-dll'
            mode = 'compile-only'
            toolsetVersion = $toolset.Version.ToString()
            windowsSdkVersion = $sdk.Version
            sources = $sourceRecords
            tools = $toolRecords
            libraries = [ordered]@{
                'ecpeer.dll' = [ordered]@{
                    searchDirectories = $ecLibraryDirectories
                    searched = $ecLibraryProvenance.Libraries
                    linkerOwners = @($ecLibraryProvenance.LinkerOwners)
                    generatedOwners = $ecGeneratedOwnerMetadata.GeneratedOwners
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
            supportAbi = [ordered]@{ path = $supportAbiLibrary.path; sha256 = $supportAbiLibrary.sha256; selectedMembers = $supportAbiMembers }
            modules = $moduleRecords
            artifacts = $artifactRecords
            headers = [ordered]@{ 'sample.exe' = $x64HeaderFacts; 'ecpeer.dll' = $ecHeaderFacts }
            imports = [ordered]@{
                'sample.exe' = [ordered]@{ machine = $x64ModuleFacts.Machine; imports = @($x64ModuleFacts.Imports); importNames = $x64ModuleFacts.ImportNames }
                'ecpeer.dll' = [ordered]@{ machine = $ecModuleFacts.Machine; imports = @($ecModuleFacts.Imports); importNames = $ecModuleFacts.ImportNames }
            }
            toolInvocations = @($script:toolInvocations)
        }
        Write-Utf8LfFile -Path (Join-Path $outputRoot 'build.json') -Text (($manifest | ConvertTo-Json -Depth 16) + "`n")
    } finally {
        foreach ($name in $environmentNames) { [Environment]::SetEnvironmentVariable($name, $previousEnvironment[$name], 'Process') }
    }
} catch {
    Write-ProbeFailureManifest -Message $_.Exception.Message -FailedRole $script:lastFailedRole
    throw
}