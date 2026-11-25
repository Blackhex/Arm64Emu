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
