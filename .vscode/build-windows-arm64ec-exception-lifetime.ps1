[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$RunId,
    [string]$VisualStudioRoot,
    [string]$WindowsSdkVersion = '10.0.26100.0'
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

if (($RunId.Length -gt 64) -or ($RunId -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$') -or
    ($RunId -in @('.', '..')) -or $RunId.Contains(':') -or $RunId.EndsWith('.') -or
    $RunId.Contains([IO.Path]::DirectorySeparatorChar) -or $RunId.Contains([IO.Path]::AltDirectorySeparatorChar) -or
    [IO.Path]::IsPathRooted($RunId) -or
    ($RunId -match '^(?i:con|prn|aux|nul|com[1-9]|lpt[1-9])(?:\..*)?$')) {
    throw "RunId must be a single safe leaf name: $RunId"
}

$workspaceRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$outputBase = [IO.Path]::GetFullPath((Join-Path $workspaceRoot 'build/windows-arm64ec-exception-lifetime'))
$outputRoot = [IO.Path]::GetFullPath((Join-Path $outputBase $RunId))
$sourceRoot = [IO.Path]::GetFullPath((Join-Path $workspaceRoot 'Qiling/examples/src/windows/arm64ec'))
$sharedBuilder = [IO.Path]::GetFullPath((Join-Path $workspaceRoot '.vscode/build-windows-arm64.ps1'))
$probeHelpers = [IO.Path]::GetFullPath((Join-Path $workspaceRoot '.vscode/build-windows-arm64ec-exception-probe.ps1'))
$workspacePrefix = if ($workspaceRoot.EndsWith([IO.Path]::DirectorySeparatorChar)) {
    $workspaceRoot
} else {
    $workspaceRoot + [IO.Path]::DirectorySeparatorChar
}

foreach ($pathEntry in @($outputBase, $outputRoot, $sourceRoot, $sharedBuilder, $probeHelpers)) {
    Assert-WorkspaceOwnedPath -Path $pathEntry -WorkspaceRoot $workspaceRoot -WorkspacePrefix $workspacePrefix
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
    'Write-ProbeFailureManifest',
    'Invoke-ProbeTool',
    'Invoke-ExceptionProbeDumpbin',
    'Get-ArtifactRecord',
    'Get-ProbeInvocationRecord',
    'Get-ProbeCapturedTextRecord',
    'Get-ExceptionProbeExportFacts',
    'Get-ExceptionProbeGeneratedOwnerMetadata'
)
. Import-AstFunctions -Ast $probeAst -SourcePath $probeHelpers -Names $probeHelperNames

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
    'exception_lifetime.h' = (Get-NormalizedPath -Path (Join-Path $sourceRoot 'exception_lifetime.h'))
    'exception_lifetime_ec.cpp' = (Get-NormalizedPath -Path (Join-Path $sourceRoot 'exception_lifetime_ec.cpp'))
    'exception_lifetime_x64.cpp' = (Get-NormalizedPath -Path (Join-Path $sourceRoot 'exception_lifetime_x64.cpp'))
}
foreach ($sourcePath in $sourcePaths.Values) {
    Assert-File -Path $sourcePath
}

$expectedAbiSupportArchive = Get-NormalizedPath -Path (Join-Path $toolsetLibArm64 'msvcrt.lib')
Assert-File -Path $expectedAbiSupportArchive

$helperInputs = [ordered]@{}
foreach ($entry in @(
    [pscustomobject]@{ Name = 'newWrapper'; Path = (Get-NormalizedPath -Path $PSCommandPath) }
    [pscustomobject]@{ Name = 'sharedBuilder'; Path = $sharedBuilder }
    [pscustomobject]@{ Name = 'oldProbeHelpers'; Path = $probeHelpers }
)) {
    Assert-File -Path $entry.Path
    $helperInputs[$entry.Name] = [ordered]@{
        path = $entry.Path
        sha256 = Get-FileSha256 -Path $entry.Path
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
$script:lastFailedRole = $null
$script:dumpRoleCounts = @{}

try {
    New-Item -ItemType Directory -Path $outputRoot -ErrorAction Stop | Out-Null
    $outputRoot = Get-NormalizedPath -Path $outputRoot
    $script:ownedOutputRoot = $outputRoot

    $logsDirectory = Join-Path $outputRoot 'logs'
    New-Item -ItemType Directory -Path $logsDirectory -ErrorAction Stop | Out-Null
    $logsDirectory = Get-NormalizedPath -Path $logsDirectory

    $includeDirectories = @(
        $sourceRoot,
        $toolsetInclude,
        (Get-NormalizedPath -Path $sdk.UcrtInclude),
        (Get-NormalizedPath -Path $sdk.SharedInclude),
        (Get-NormalizedPath -Path $sdk.UmInclude)
    )
    $includeArguments = @($includeDirectories | ForEach-Object { "/I$_" })

    $ecObject = Join-Path $outputRoot 'exception_lifetime_ec.obj'
    $ecCompilerPdb = Join-Path $outputRoot 'exception_lifetime_ec-compiler.pdb'
    $ecDll = Join-Path $outputRoot 'ecpeer.dll'
    $ecImportLib = Join-Path $outputRoot 'ecpeer.lib'
    $ecExport = Join-Path $outputRoot 'ecpeer.exp'
    $ecNativeExport = Join-Path $outputRoot 'ecpeer.a64n.exp'
    $ecMap = Join-Path $outputRoot 'ecpeer.map'
    $ecPdb = Join-Path $outputRoot 'ecpeer.pdb'
    $ecDefinition = Join-Path $outputRoot 'ecpeer.def'
    $ecX64ImportLib = Join-Path $outputRoot 'ecpeer.x64.lib'
    $ecX64Export = Join-Path $outputRoot 'ecpeer.x64.exp'
    $x64Object = Join-Path $outputRoot 'exception_lifetime_x64.obj'
    $x64CompilerPdb = Join-Path $outputRoot 'exception_lifetime_x64-compiler.pdb'
    $x64Exe = Join-Path $outputRoot 'sample.exe'
    $x64Map = Join-Path $outputRoot 'sample.map'
    $x64Pdb = Join-Path $outputRoot 'sample.pdb'

    $ecCompileArguments = @('/nologo', '/W4', '/MD', '/EHsc', '/GR', '/std:c++17', '/GL-', '/Od', '/Ob0', '/TP', '/Zi', '/arm64EC')
    $ecCompileArguments += $includeArguments
    $ecCompileArguments += @("/Fo$ecObject", "/Fd$ecCompilerPdb", '/c', $sourcePaths['exception_lifetime_ec.cpp'])

    $ecLibraryDirectories = @($toolsetLibArm64, $sdkUcrtLibArm64, $sdkUmLibArm64)
    $ecLinkArguments = @('/nologo', '/DLL', '/MACHINE:ARM64EC', '/INCREMENTAL:NO', '/DEBUG:FULL', '/OPT:NOICF', '/VERBOSE:LIB')
    $ecLinkArguments += @("/MAP:$ecMap", "/PDB:$ecPdb", "/IMPLIB:$ecImportLib", "/OUT:$ecDll", $ecObject)
    foreach ($directory in $ecLibraryDirectories) {
        $ecLinkArguments += "/LIBPATH:$directory"
    }

    $x64CompileArguments = @('/nologo', '/W4', '/MD', '/EHsc', '/GR', '/std:c++17', '/GL-', '/Od', '/Ob0', '/TP', '/Zi')
    $x64CompileArguments += $includeArguments
    $x64CompileArguments += @("/Fo$x64Object", "/Fd$x64CompilerPdb", '/c', $sourcePaths['exception_lifetime_x64.cpp'])

    $x64LibraryDirectories = @($toolsetLibX64, $sdkUcrtLibX64, $sdkUmLibX64)
    $x64LinkArguments = @('/nologo', '/MACHINE:X64', '/SUBSYSTEM:CONSOLE', '/INCREMENTAL:NO', '/DEBUG:FULL', '/OPT:NOICF', '/VERBOSE:LIB')
    $x64LinkArguments += @("/MAP:$x64Map", "/PDB:$x64Pdb", "/OUT:$x64Exe", $x64Object, $ecX64ImportLib)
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

        Invoke-ProbeTool -Role 'compile-ec' -FilePath $toolPaths.ecCompiler -Arguments $ecCompileArguments -WorkingDirectory $outputRoot | Out-Null
        foreach ($path in @($ecObject, $ecCompilerPdb)) {
            Assert-File -Path $path
        }

        $ecLinkResult = Invoke-ProbeTool -Role 'link-ec' -FilePath $toolPaths.ecLinker -Arguments $ecLinkArguments -WorkingDirectory $outputRoot
        foreach ($path in @($ecDll, $ecImportLib, $ecMap, $ecPdb)) {
            Assert-File -Path $path
        }

        $ecDefinitionLines = @(
            "LIBRARY $([System.IO.Path]::GetFileName($ecDll))"
            'EXPORTS'
            '    ql_exception_lifetime_throw_from_ec'
        )
        Write-Utf8LfFile -Path $ecDefinition -Text (($ecDefinitionLines -join "`n") + "`n")
        Assert-File -Path $ecDefinition

        $importLibArguments = @('/nologo', '/MACHINE:X64', "/DEF:$ecDefinition", "/OUT:$ecX64ImportLib")
        Invoke-ProbeTool -Role 'import-lib-x64' -FilePath $toolPaths.x64Librarian -Arguments $importLibArguments -WorkingDirectory $outputRoot | Out-Null
        foreach ($path in @($ecX64ImportLib, $ecX64Export)) {
            Assert-File -Path $path
        }

        Invoke-ProbeTool -Role 'compile-x64' -FilePath $toolPaths.x64Compiler -Arguments $x64CompileArguments -WorkingDirectory $outputRoot | Out-Null
        foreach ($path in @($x64Object, $x64CompilerPdb)) {
            Assert-File -Path $path
        }

        $x64LinkResult = Invoke-ProbeTool -Role 'link-x64' -FilePath $toolPaths.x64Linker -Arguments $x64LinkArguments -WorkingDirectory $outputRoot
        foreach ($path in @($x64Exe, $x64Map, $x64Pdb)) {
            Assert-File -Path $path
        }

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
        $ecGeneratedOwnerMetadata = Get-ExceptionProbeGeneratedOwnerMetadata -Symbols $ecSymbols -ModuleName 'ecpeer.dll' -ObjectName 'exception_lifetime_ec.obj' -OutputRoot $outputRoot
        $ecLibraryProvenance = Get-Arm64ECRuntimeLibraryProvenance -SearchPaths $ecSearchedLibraries -Symbols $ecGeneratedOwnerMetadata.Symbols -ModuleName 'ecpeer.dll' -ObjectName 'exception_lifetime_ec.obj'
        $x64LibraryProvenance = Get-Arm64ECRuntimeLibraryProvenance -SearchPaths $x64SearchedLibraries -Symbols $x64Symbols -ModuleName 'sample.exe' -ObjectName 'exception_lifetime_x64.obj'
        $ecHeaderFacts = Get-Arm64ECHeaderFacts -ModulePath $ecDll
        $x64HeaderFacts = Get-Arm64ECHeaderFacts -ModulePath $x64Exe
        $ecModuleFacts = Get-Arm64ECModuleFacts -Dumpbin 'Invoke-ExceptionProbeDumpbin' -ModulePath $ecDll
        $x64ModuleFacts = Get-Arm64ECModuleFacts -Dumpbin 'Invoke-ExceptionProbeDumpbin' -ModulePath $x64Exe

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
            sample_set = 'arm64ec-exception-lifetime'
            identity = 'MD/Od/x64-exe-ec-dll'
            mode = 'compile-only'
            toolsetVersion = $toolset.Version.ToString()
            windowsSdkVersion = $sdk.Version
            helperInputs = $helperInputs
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
            supportAbi = [ordered]@{
                path = $supportAbiLibrary.path
                sha256 = $supportAbiLibrary.sha256
                selectedMembers = $supportAbiMembers
            }
            modules = $moduleRecords
            artifacts = $artifactRecords
            toolInvocations = @($toolInvocationRecords)
        }

        Write-Utf8LfFile -Path (Join-Path $outputRoot 'build.json') -Text (($manifest | ConvertTo-Json -Depth 16) + "`n")
    } finally {
        foreach ($name in $environmentNames) {
            [Environment]::SetEnvironmentVariable($name, $previousEnvironment[$name], 'Process')
        }
    }
} catch {
    Write-ProbeFailureManifest -Message $_.Exception.Message -FailedRole $script:lastFailedRole
    throw
}