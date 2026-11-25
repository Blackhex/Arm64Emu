function Get-TsvcBuildDescriptors {
    $cpuModel = 'ARM64_A72'
    $variants = @(
        [pscustomobject]@{ Id = 'arm64-mt-precise'; Architecture = 'arm64'; RuntimeLibrary = 'MT'; FloatingPoint = 'precise' },
        [pscustomobject]@{ Id = 'arm64-mt-fast'; Architecture = 'arm64'; RuntimeLibrary = 'MT'; FloatingPoint = 'fast' },
        [pscustomobject]@{ Id = 'arm64-md-precise'; Architecture = 'arm64'; RuntimeLibrary = 'MD'; FloatingPoint = 'precise' },
        [pscustomobject]@{ Id = 'arm64-md-fast'; Architecture = 'arm64'; RuntimeLibrary = 'MD'; FloatingPoint = 'fast' },
        [pscustomobject]@{ Id = 'arm64ec-mt-precise'; Architecture = 'arm64ec'; RuntimeLibrary = 'MT'; FloatingPoint = 'precise' },
        [pscustomobject]@{ Id = 'arm64ec-mt-fast'; Architecture = 'arm64ec'; RuntimeLibrary = 'MT'; FloatingPoint = 'fast' },
        [pscustomobject]@{ Id = 'arm64ec-md-precise'; Architecture = 'arm64ec'; RuntimeLibrary = 'MD'; FloatingPoint = 'precise' },
        [pscustomobject]@{ Id = 'arm64ec-md-fast'; Architecture = 'arm64ec'; RuntimeLibrary = 'MD'; FloatingPoint = 'fast' }
    )

    foreach ($sizeMode in @('reduced', 'full')) {
        foreach ($variant in $variants) {
            [pscustomobject][ordered]@{
                Id = if ($sizeMode -eq 'full') { "full/$($variant.Id)" } else { $variant.Id }
                Architecture = $variant.Architecture
                RuntimeLibrary = $variant.RuntimeLibrary
                FloatingPoint = $variant.FloatingPoint
                SizeMode = $sizeMode
                CpuModel = $cpuModel
            }
        }
    }

    [pscustomobject][ordered]@{
        Id = 'host-x64'
        Architecture = 'x64'
        RuntimeLibrary = 'MT'
        FloatingPoint = 'precise'
        SizeMode = 'reduced'
        CpuModel = $cpuModel
}
}

function New-TsvcBuildRecipePlan {
            param(
                [Parameter(Mandatory = $true)][object]$Build,
                [Parameter(Mandatory = $true)][string]$WorkspaceRoot,
                [Parameter(Mandatory = $true)][System.Collections.IDictionary]$Builder,
                [Parameter(Mandatory = $true)][System.Collections.IDictionary]$DescriptorHelper,
                [Parameter(Mandatory = $true)][object[]]$InputRecords,
                [Parameter(Mandatory = $true)][string]$ToolsetDirectory,
                [Parameter(Mandatory = $true)][string]$ToolsetVersion,
                [Parameter(Mandatory = $true)][string]$WindowsSdkRoot,
                [Parameter(Mandatory = $true)][string]$WindowsSdkVersion,
                [Parameter(Mandatory = $true)][object[]]$ToolRecords,
                [Parameter(Mandatory = $true)][string[]]$IncludeDirectories,
                [Parameter(Mandatory = $true)][string[]]$LibraryDirectories,
                [Parameter(Mandatory = $true)][string]$SourceDirectory,
                [Parameter(Mandatory = $true)][string]$ConfigPath,
                [Parameter(Mandatory = $true)][string]$IdentityDirectory,
                [Parameter(Mandatory = $true)][string]$WorkDirectory
            )

            $compiler = [string]$ToolRecords[0].path
            $linker = [string]$ToolRecords[1].path
            $commonCompilerArguments = @(
                '/nologo', '/W4', '/O2', '/GL-', '/Zi', '/TC', '/std:c17', '/Brepro',
                "/fp:$($Build.FloatingPoint)", "/$($Build.RuntimeLibrary)",
                "/pathmap:$WorkspaceRoot=."
            )
            if ($Build.Architecture -eq 'arm64ec') {
                $commonCompilerArguments += @('/arm64EC', '/arch:armv8.0')
            } elseif ($Build.Architecture -eq 'arm64') {
                $commonCompilerArguments += '/arch:armv8.0'
            }
            foreach ($directory in $IncludeDirectories) {
                $commonCompilerArguments += "/I$directory"
            }
            if ($Build.SizeMode -eq 'reduced') {
                $commonCompilerArguments += "/DTSVC_CONFIG=`"$ConfigPath`""
            }

            $plannedObjects = @()
            foreach ($sourceName in @('tsc.c', 'dummy.c')) {
                $baseName = [System.IO.Path]::GetFileNameWithoutExtension($sourceName)
                $sourcePath = Join-Path $SourceDirectory $sourceName
                $objectPath = Join-Path $WorkDirectory "$baseName.obj"
                $compilerPdb = Join-Path $WorkDirectory "$baseName.pdb"
                $arguments = @($commonCompilerArguments) + @(
                    "/Fo$objectPath", "/Fd$compilerPdb", '/c', $sourcePath)
                $plannedObjects += [pscustomobject]@{
                    Name = $baseName
                    Source = $sourceName
                    Path = $objectPath
                    CompilerPdb = $compilerPdb
                    Arguments = $arguments
                }
            }

            $machine = @{
                arm64 = 'ARM64'
                arm64ec = 'ARM64EC'
                x64 = 'X64'
            }[$Build.Architecture]
            if (-not $machine) {
                throw "Unsupported TSVC architecture: $($Build.Architecture)"
            }
            $executable = Join-Path $IdentityDirectory 'tsvc.exe'
            $mapFile = Join-Path $IdentityDirectory 'tsvc.map'
            $programPdb = Join-Path $IdentityDirectory 'tsvc.pdb'
            $linkArguments = @(
                '/nologo', "/MACHINE:$machine", '/SUBSYSTEM:CONSOLE', '/INCREMENTAL:NO',
                '/DEBUG:FULL', '/OPT:NOICF', '/Brepro', '/PDBALTPATH:%_PDB%', '/VERBOSE:LIB',
                "/MAP:$mapFile", "/PDB:$programPdb", "/OUT:$executable"
            )
            $linkArguments += @($plannedObjects | ForEach-Object { $_.Path })
            foreach ($directory in $LibraryDirectories) {
                $linkArguments += "/LIBPATH:$directory"
            }

            $fingerprintInputs = @($InputRecords | ForEach-Object {
                [ordered]@{
                    name = $_.name
                    path = $_.path
                    sha256 = $_.sha256
                    consumed = $(if ($_.name -eq 'tsvc_size_min.h') {
                        $Build.SizeMode -eq 'reduced'
                    } else { $true })
                }
            })
            $recipe = [ordered]@{
                schema = 1
                builder = $Builder
                descriptorHelper = $DescriptorHelper
                id = $Build.Id
                architecture = $Build.Architecture
                runtimeLibrary = $Build.RuntimeLibrary
                floatingPoint = $Build.FloatingPoint
                sizeMode = $Build.SizeMode
                cpuModel = $Build.CpuModel
                inputs = $fingerprintInputs
                toolsetDirectory = $ToolsetDirectory
                toolsetVersion = $ToolsetVersion
                windowsSdkRoot = $WindowsSdkRoot
                windowsSdkVersion = $WindowsSdkVersion
                tools = $ToolRecords
                includeDirectories = $IncludeDirectories
                libraryDirectories = $LibraryDirectories
                artifacts = @('tsvc.exe', 'tsvc.map', 'tsvc.pdb')
                objects = @($plannedObjects | ForEach-Object {
                    [ordered]@{
                        name = $_.Name
                        source = $_.Source
                        compiler = $compiler
                        arguments = $_.Arguments
                    }
                })
                module = [ordered]@{ linker = $linker; arguments = $linkArguments }
            }
            return [pscustomobject]@{
                PlannedObjects = $plannedObjects
                LinkArguments = $linkArguments
                FingerprintInputs = $fingerprintInputs
                Recipe = $recipe
                FingerprintText = $recipe | ConvertTo-Json -Depth 16 -Compress
            }
}
