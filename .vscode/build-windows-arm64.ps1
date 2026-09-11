param(
    [string]$VisualStudioRoot,
    [string]$WindowsSdkVersion,
    [ValidateSet('MT', 'MD')]
    [string]$RuntimeLibrary = 'MT',
    [ValidateSet('C', 'Cpp')]
    [string]$SampleSet = 'C'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Test-VersionDirectory {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name,

        [ref]$ParsedVersion
    )

    $candidate = $null
    if ([version]::TryParse($Name, [ref]$candidate)) {
        $ParsedVersion.Value = $candidate
        return $true
    }

    return $false
}

function Get-ValidatedToolsetDirectory {
    param(
        [string]$RequestedRoot,
        [string]$CrtLibraryName,
        [string[]]$RequiredLibraries = @()
    )

    if ($RequestedRoot) {
        if (-not (Test-Path -LiteralPath $RequestedRoot -PathType Container)) {
            throw "Visual Studio root not found: $RequestedRoot"
        }
        $visualStudioDirectories = @((Resolve-Path -LiteralPath $RequestedRoot).Path)
    } else {
        $baseRoot = Join-Path ${env:ProgramFiles} 'Microsoft Visual Studio'
        if (-not (Test-Path -LiteralPath $baseRoot -PathType Container)) {
            throw "Visual Studio installation root not found: $baseRoot"
        }

        $visualStudioDirectories = Get-ChildItem -LiteralPath $baseRoot -Directory -ErrorAction Stop |
            ForEach-Object {
                Get-ChildItem -LiteralPath $_.FullName -Directory -ErrorAction SilentlyContinue
            } |
            Where-Object {
                Test-Path -LiteralPath (Join-Path $_.FullName 'VC/Tools/MSVC') -PathType Container
            } |
            Select-Object -ExpandProperty FullName
    }

    if (-not $visualStudioDirectories) {
        throw 'No Visual Studio installation with VC/Tools/MSVC was found.'
    }

    $toolsets = foreach ($visualStudioDirectory in $visualStudioDirectories) {
        $msvcRoot = Join-Path $visualStudioDirectory 'VC/Tools/MSVC'
        foreach ($directory in Get-ChildItem -LiteralPath $msvcRoot -Directory -ErrorAction Stop) {
            $version = $null
            if (-not (Test-VersionDirectory -Name $directory.Name -ParsedVersion ([ref]$version))) {
                continue
            }

            $compilerPath = Join-Path $directory.FullName 'bin/Hostx64/arm64/cl.exe'
            $includePath = Join-Path $directory.FullName 'include'
            $libraryNames = if ($RequiredLibraries.Count) { $RequiredLibraries } else { @($CrtLibraryName) }
            $missingLibraries = @($libraryNames | Where-Object {
                -not (Test-Path -LiteralPath (Join-Path $directory.FullName "lib/arm64/$_") -PathType Leaf)
            })
            if ((Test-Path -LiteralPath $compilerPath -PathType Leaf) -and
                (Test-Path -LiteralPath $includePath -PathType Container) -and
                ($missingLibraries.Count -eq 0)) {
                [pscustomobject]@{
                    Version = $version
                    Directory = $directory.FullName
                    VisualStudioDirectory = $visualStudioDirectory
                }
            }
        }
    }

    $selected = $toolsets | Sort-Object Version -Descending | Select-Object -First 1
    if (-not $selected) {
        if ($RequestedRoot) {
            throw "No ARM64 MSVC toolset with cl.exe and $CrtLibraryName was found under $(Join-Path $RequestedRoot 'VC/Tools/MSVC')"
        }

        throw "No ARM64 MSVC toolset with cl.exe and $CrtLibraryName was found in the installed Visual Studio roots."
    }

    return $selected
}

function Get-ValidatedWindowsSdk {
    param(
        [string]$RequestedVersion
    )

    $sdkRoot = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits/10'
    if (-not (Test-Path -LiteralPath $sdkRoot -PathType Container)) {
        throw "Windows SDK root not found: $sdkRoot"
    }

    $includeRoot = Join-Path $sdkRoot 'Include'
    $libRoot = Join-Path $sdkRoot 'Lib'
    if (-not (Test-Path -LiteralPath $includeRoot -PathType Container)) {
        throw "Windows SDK include root not found: $includeRoot"
    }
    if (-not (Test-Path -LiteralPath $libRoot -PathType Container)) {
        throw "Windows SDK library root not found: $libRoot"
    }

    $versions = if ($RequestedVersion) {
        @($RequestedVersion)
    } else {
        Get-ChildItem -LiteralPath $includeRoot -Directory -ErrorAction Stop |
            ForEach-Object {
                $version = $null
                if (Test-VersionDirectory -Name $_.Name -ParsedVersion ([ref]$version)) {
                    [pscustomobject]@{
                        Name = $_.Name
                        Version = $version
                    }
                }
            } |
            Sort-Object Version -Descending |
            Select-Object -ExpandProperty Name
    }

    foreach ($sdkVersion in $versions) {
        $ucrtInclude = Join-Path $includeRoot "$sdkVersion/ucrt"
        $sharedInclude = Join-Path $includeRoot "$sdkVersion/shared"
        $umInclude = Join-Path $includeRoot "$sdkVersion/um"
        $ucrtLib = Join-Path $libRoot "$sdkVersion/ucrt/arm64"
        $umLib = Join-Path $libRoot "$sdkVersion/um/arm64"
        if ((Test-Path -LiteralPath $ucrtInclude -PathType Container) -and
            (Test-Path -LiteralPath $sharedInclude -PathType Container) -and
            (Test-Path -LiteralPath $umInclude -PathType Container) -and
            (Test-Path -LiteralPath $ucrtLib -PathType Container) -and
            (Test-Path -LiteralPath $umLib -PathType Container)) {
            return [pscustomobject]@{
                Root = $sdkRoot
                Version = $sdkVersion
                UcrtInclude = $ucrtInclude
                SharedInclude = $sharedInclude
                UmInclude = $umInclude
                UcrtLib = $ucrtLib
                UmLib = $umLib
            }
        }
    }

    if ($RequestedVersion) {
        throw "Windows SDK version $RequestedVersion is missing required ARM64 include or library directories under $sdkRoot"
    }

    throw "No Windows SDK with ARM64 UCRT and UM libraries was found under $sdkRoot"
}

function Assert-Directory {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        throw "Required directory not found: $Path"
    }
}

function Assert-File {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Required file not found: $Path"
    }
}

# Guard: Cpp mode rejects a single RuntimeLibrary override
$workspaceRoot = Split-Path -Parent $PSScriptRoot
if ($SampleSet -eq 'Cpp' -and $PSBoundParameters.ContainsKey('RuntimeLibrary')) {
    throw 'Cpp builds both MT and MD; RuntimeLibrary applies only to the C sample.'
}

# Build descriptor setup
$cppRoot = Join-Path $workspaceRoot 'build/guests/arm64_windows_cpp'
$builds = if ($SampleSet -eq 'Cpp') {
    $items = @()
    foreach ($linkage in @('MT','MD')) {
        foreach ($sample in @(
            @{ Name = 'hello'; BaseName = 'CppHelloWorld'; Optimization = 'Od' },
            @{ Name = 'types'; BaseName = 'TestCppTypes'; Optimization = 'Od' },
            @{ Name = 'exceptions-od'; BaseName = 'TestCppEx'; Optimization = 'Od' },
            @{ Name = 'exceptions-o2'; BaseName = 'TestCppEx'; Optimization = 'O2' }
        )) {
            $items += [pscustomobject]@{
                Id = "$linkage/$($sample.Name)"
                Sample = $sample.Name
                BaseName = $sample.BaseName
                Optimization = $sample.Optimization
                RuntimeLibrary = $linkage
                SourceFile = Join-Path $workspaceRoot "Qiling/examples/src/windows/except/$($sample.BaseName).cpp"
                OutputDirectory = Join-Path $cppRoot "$linkage/$($sample.Name)"
                IsCpp = $true
            }
        }
    }
    $items
} else {
    $outputLeaf = if ($RuntimeLibrary -eq 'MD') { 'arm64_windows_md' } else { 'arm64_windows' }
    @([pscustomobject]@{
        Id = 'hello'
        Sample = 'hello'
        BaseName = 'hello'
        Optimization = 'Od'
        RuntimeLibrary = $RuntimeLibrary
        SourceFile = Join-Path $workspaceRoot 'Qiling/examples/src/windows/hello.c'
        OutputDirectory = Join-Path $workspaceRoot "build/guests/$outputLeaf"
        IsCpp = $false
    })
}

$crtLibraryName = $null
$requiredLibsArr = @()
if ($SampleSet -eq 'Cpp') {
    $requiredLibsArr = @('libcmt.lib','msvcrt.lib','libcpmt.lib','msvcprt.lib')
    $crtLibraryName = $requiredLibsArr[0]
} else {
    $single = @{ MT = 'libcmt.lib'; MD = 'msvcrt.lib' }[$RuntimeLibrary]
    $crtLibraryName = $single
    $requiredLibsArr = @($single)
}

$toolset = Get-ValidatedToolsetDirectory -RequestedRoot $VisualStudioRoot -CrtLibraryName $crtLibraryName -RequiredLibraries $requiredLibsArr
$visualStudioDirectory = $toolset.VisualStudioDirectory
$toolsetDirectory = $toolset.Directory
$sdk = Get-ValidatedWindowsSdk -RequestedVersion $WindowsSdkVersion
$sdkDirectory = $sdk.Root
$sdkVersion = $sdk.Version
$compiler = Join-Path $toolsetDirectory 'bin/Hostx64/arm64/cl.exe'
$toolsetInclude = Join-Path $toolsetDirectory 'include'
$toolsetLib = Join-Path $toolsetDirectory 'lib/arm64'

Assert-Directory -Path $toolsetInclude
Assert-Directory -Path $sdk.UcrtInclude
Assert-Directory -Path $sdk.SharedInclude
Assert-Directory -Path $sdk.UmInclude
Assert-Directory -Path $toolsetLib
Assert-Directory -Path $sdk.UcrtLib
Assert-Directory -Path $sdk.UmLib
Assert-File -Path $compiler

foreach ($build in $builds) {
    Assert-File -Path $build.SourceFile
    New-Item -ItemType Directory -Path $build.OutputDirectory -Force | Out-Null

    $objectFile = Join-Path $build.OutputDirectory ($build.BaseName + '.obj')
    $compilerPdb = Join-Path $build.OutputDirectory ($build.BaseName + '-compiler.pdb')
    $executable = Join-Path $build.OutputDirectory ($build.BaseName + '.exe')
    $mapFile = Join-Path $build.OutputDirectory ($build.BaseName + '.map')
    $programPdb = Join-Path $build.OutputDirectory ($build.BaseName + '.pdb')
    $manifestFile = Join-Path $build.OutputDirectory 'build.json'

    $compilerArguments = @('/nologo', '/W4', "/$($build.RuntimeLibrary)", '/GL-', '/Zi')
    if ($build.IsCpp) {
        $compilerArguments += @('/TP', '/EHsc', '/GR', '/arch:armv8.0', "/$($build.Optimization)", '/DQL_CPP_ACCEPTANCE=1')
        if ($build.Optimization -eq 'Od') { $compilerArguments += '/Ob0' }
    } else {
        $compilerArguments += @('/TC', '/Od', '/Ob0')
        if ($build.RuntimeLibrary -eq 'MD') { $compilerArguments += '/arch:armv8.0' }
    }

    $compilerArguments += @(
        "/I$toolsetInclude",
        "/I$($sdk.UcrtInclude)",
        "/I$($sdk.SharedInclude)",
        "/I$($sdk.UmInclude)",
        "/Fo$objectFile",
        "/Fd$compilerPdb",
        "/Fe$executable",
        $build.SourceFile
    )

    $compilerArguments += @(
        '/link', '/MACHINE:ARM64', '/SUBSYSTEM:CONSOLE', '/INCREMENTAL:NO',
        '/DEBUG:FULL', '/OPT:NOICF', "/MAP:$mapFile",
        "/PDB:$programPdb",
        "/LIBPATH:$toolsetLib",
        "/LIBPATH:$($sdk.UcrtLib)",
        "/LIBPATH:$($sdk.UmLib)"
    )

    $originalPath = $env:PATH
    try {
        $env:PATH = "$(Split-Path -Parent $compiler);$originalPath"
        & $compiler @compilerArguments
        if ($LASTEXITCODE -ne 0) {
            throw "Building the ARM64 /$($build.RuntimeLibrary) sample '$($build.Id)' failed."
        }
    } finally {
        $env:PATH = $originalPath
    }

    Assert-File -Path $executable
    Assert-File -Path $mapFile
    Assert-File -Path $objectFile
    Assert-File -Path $compilerPdb
    Assert-File -Path $programPdb

    $manifest = [ordered]@{
        runtimeLibrary = $build.RuntimeLibrary
        source = [ordered]@{
            path = $build.SourceFile
            sha256 = (Get-FileHash -LiteralPath $build.SourceFile -Algorithm SHA256).Hash
        }
        compiler = [ordered]@{
            path = $compiler
            toolsetVersion = $toolset.Version.ToString()
            toolsetDirectory = $toolsetDirectory
            arguments = $compilerArguments
        }
        windowsSdk = [ordered]@{
            root = $sdkDirectory
            version = $sdkVersion
        }
        outputs = [ordered]@{
            executable = $executable
            executableSha256 = (Get-FileHash -LiteralPath $executable -Algorithm SHA256).Hash
            map = $mapFile
            object = $objectFile
            compilerPdb = $compilerPdb
            programPdb = $programPdb
        }
    }

    if ($build.IsCpp) {
        $manifest.id = $build.Id
        $manifest.sample = $build.Sample
        $manifest.optimization = $build.Optimization
        $manifest.language = 'C++'
        $inputPaths = @($build.SourceFile)
        $eventHeader = Join-Path (Split-Path -Parent $build.SourceFile) 'CppTestEvents.h'
        if (Test-Path -LiteralPath $eventHeader -PathType Leaf) { $inputPaths += $eventHeader }
        $manifest.inputs = @($inputPaths | ForEach-Object {
            [ordered]@{ path = $_; sha256 = (Get-FileHash -LiteralPath $_ -Algorithm SHA256).Hash }
        })
        $manifest.outputs.mapSha256 = (Get-FileHash -LiteralPath $mapFile -Algorithm SHA256).Hash
    }

    $manifest | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $manifestFile -Encoding utf8
}

if ($SampleSet -eq 'Cpp') {
    $index = [ordered]@{
        schema = 1
        architecture = 'arm64'
        samples = @($builds | ForEach-Object {
            [ordered]@{
                id = $_.Id
                sample = $_.Sample
                runtimeLibrary = $_.RuntimeLibrary
                optimization = $_.Optimization
                manifest = "$($_.Id)/build.json"
            }
        })
    }
    New-Item -ItemType Directory -Path $cppRoot -Force | Out-Null
    $index | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $cppRoot 'samples.json') -Encoding utf8
}