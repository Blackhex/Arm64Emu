[CmdletBinding()]
param(
    [ValidateSet('Release', 'Debug')]
    [string]$Backend = 'Release',
    [ValidateSet('smoke', 'deep', 'certification')]
    [string]$Tier = 'deep',
    [string]$Domain,
    [string[]]$Node = @(),
    [switch]$LastFailed,
    [int]$WorkerBudget = 4,
    [switch]$PlanOnly,
    [switch]$MigrationCompat,
    [switch]$CleanEvidence,
    [string]$WindowsManifestPath,
    [string]$WslManifestPath,
    [string]$WindowsCapabilitiesPath,
    [string]$WslCapabilitiesPath,
    [string]$PlanPath,
    [string]$WorkspaceRoot = (Split-Path -Parent $PSScriptRoot)
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$evidenceRoot = Join-Path $WorkspaceRoot 'build/test-runs'

function Get-DirectoryBytes {
    param([string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        return 0
    }
    $measure = Get-ChildItem -LiteralPath $Path -Recurse -Force -File | Measure-Object -Property Length -Sum
    return [int64]($measure.Sum ?? 0)
}

function Format-DirectoryAge {
    param([datetime]$Timestamp)

    $age = (Get-Date) - $Timestamp
    return '{0:0}d {1:00}h {2:00}m' -f [math]::Floor($age.TotalDays), $age.Hours, $age.Minutes
}

function Invoke-CleanEvidence {
    if (-not (Test-Path -LiteralPath $evidenceRoot)) {
        Write-Host 'No retained Qiling pytest evidence roots were found.'
        return
    }
    $directories = Get-ChildItem -LiteralPath $evidenceRoot -Directory | Sort-Object LastWriteTimeUtc
    if (-not $directories) {
        Write-Host 'No retained Qiling pytest evidence roots were found.'
        return
    }
    foreach ($directory in $directories) {
        $bytes = Get-DirectoryBytes -Path $directory.FullName
        Write-Host ($directory.FullName + ' age=' + (Format-DirectoryAge -Timestamp $directory.LastWriteTimeUtc) + ' size=' + $bytes + 'B')
    }
    foreach ($directory in $directories) {
        Remove-Item -LiteralPath $directory.FullName -Recurse -Force
    }
}

function Read-JsonObject {
    param([string]$Path)

    if (-not $Path) {
        return $null
    }
    return Get-Content -LiteralPath $Path -Raw -Encoding utf8 | ConvertFrom-Json
}

function Get-ManifestItems {
    param(
        [object]$Document,
        [string]$Label
    )

    if ($null -eq $Document) {
        return @()
    }
    if ($Document.schema -ne 1) {
        throw "$Label manifest schema must be 1."
    }
    $seen = New-Object 'System.Collections.Generic.HashSet[string]'
    $items = @()
    foreach ($item in @($Document.items)) {
        if (-not $item.node_id) {
            throw "$Label manifest contains a node without node_id."
        }
        if (-not $seen.Add([string]$item.node_id)) {
            throw "$Label manifest contains a duplicate node_id: $($item.node_id)"
        }
        $items += [pscustomobject]@{
            node_id = [string]$item.node_id
            cost = [string]$item.cost
            host = [string]$item.host
            domain = [string]$item.domain
            tier = [string]$item.tier
            requires_r2 = [bool]($item.PSObject.Properties.Name -contains 'requires_r2' -and $item.requires_r2)
        }
    }
    return $items
}

function Get-Capabilities {
    param([object]$Document)

    if ($null -eq $Document) {
        return [pscustomobject]@{ requires_r2 = $false }
    }
    if ($Document.schema -ne 1) {
        throw 'Capability schema must be 1.'
    }
    return [pscustomobject]@{ requires_r2 = [bool]$Document.requires_r2 }
}

function Test-TierSelection {
    param([string]$SelectedTier, [object]$Item)

    switch ($SelectedTier) {
        'smoke' {
            if ($Item.tier -eq 'certification') {
                return $false
            }
            return ($Item.cost -eq 'fast' -or $Item.tier -eq 'smoke')
        }
        'deep' {
            return $Item.tier -ne 'certification'
        }
        'certification' {
            return $true
        }
        default {
            throw "Unknown tier: $SelectedTier"
        }
    }
}

function Merge-Manifests {
    param(
        [object[]]$WindowsItems,
        [object[]]$LinuxItems
    )

    $ordered = New-Object 'System.Collections.Generic.List[object]'
    $metadata = @{}
    foreach ($item in @($WindowsItems) + @($LinuxItems)) {
        $nodeId = [string]$item.node_id
        if ($metadata.ContainsKey($nodeId)) {
            $existing = $metadata[$nodeId]
            foreach ($field in @('cost', 'host', 'domain', 'tier', 'requires_r2')) {
                if ($existing.$field -ne $item.$field) {
                    throw "inconsistent manifest metadata for $nodeId"
                }
            }
            continue
        }
        $metadata[$nodeId] = $item
        $ordered.Add($item)
    }
    return ,($ordered.ToArray())
}

function New-Allocation {
    param(
        [object[]]$WindowsSelected,
        [object[]]$LinuxSelected
    )

    $windowsHeavy = @($WindowsSelected | Where-Object { $_.cost -ne 'fast' })
    $linuxHeavy = @($LinuxSelected | Where-Object { $_.cost -ne 'fast' })
    $windowsFast = @($WindowsSelected | Where-Object { $_.cost -eq 'fast' })
    $linuxFast = @($LinuxSelected | Where-Object { $_.cost -eq 'fast' })
    $heavyBudget = 2
    $windowsHeavyWorkers = 0
    $linuxHeavyWorkers = 0
    if ($windowsHeavy.Count -gt 0 -and $linuxHeavy.Count -gt 0) {
        $windowsHeavyWorkers = 1
        $linuxHeavyWorkers = 1
    } elseif ($windowsHeavy.Count -gt 0) {
        $windowsHeavyWorkers = $heavyBudget
    } elseif ($linuxHeavy.Count -gt 0) {
        $linuxHeavyWorkers = $heavyBudget
    }
    $activeLanes = @()
    if ($WindowsSelected.Count -gt 0) { $activeLanes += 'windows' }
    if ($LinuxSelected.Count -gt 0) { $activeLanes += 'linux' }
    $fastPerLane = if ($activeLanes.Count -gt 0) { [math]::Max(1, [math]::Floor($WorkerBudget / $activeLanes.Count)) } else { 0 }
    return [pscustomobject]@{
        windows = [pscustomobject]@{ fast_workers = $(if ($WindowsSelected.Count -gt 0) { $fastPerLane } else { 0 }); heavy_workers = $windowsHeavyWorkers }
        linux = [pscustomobject]@{ fast_workers = $(if ($LinuxSelected.Count -gt 0) { $fastPerLane } else { 0 }); heavy_workers = $linuxHeavyWorkers }
    }
}

function Get-SelectedPlan {
    param(
        [object[]]$WindowsItems,
        [object[]]$LinuxItems,
        [object]$WindowsCapabilities,
        [object]$LinuxCapabilities
    )

    $combined = Merge-Manifests -WindowsItems $WindowsItems -LinuxItems $LinuxItems
    $windowsIndex = @{}
    foreach ($item in @($WindowsItems)) { $windowsIndex[[string]$item.node_id] = $true }
    $linuxIndex = @{}
    foreach ($item in @($LinuxItems)) { $linuxIndex[[string]$item.node_id] = $true }
    $selected = New-Object 'System.Collections.Generic.List[object]'
    $windowsSelected = New-Object 'System.Collections.Generic.List[object]'
    $linuxSelected = New-Object 'System.Collections.Generic.List[object]'

    foreach ($item in @($combined)) {
        if ($Node.Count -gt 0 -and $Node -notcontains $item.node_id) {
            continue
        }
        if ($Domain -and $item.domain -ne $Domain) {
            continue
        }
        if (-not (Test-TierSelection -SelectedTier $Tier -Item $item)) {
            continue
        }

        $lane = $null
        switch ($item.host) {
            'windows' {
                if (-not $windowsIndex.ContainsKey($item.node_id)) {
                    throw "windows-routed node missing from windows manifest: $($item.node_id)"
                }
                $lane = 'windows'
            }
            'linux' {
                if (-not $linuxIndex.ContainsKey($item.node_id)) {
                    throw "linux-routed node missing from WSL manifest: $($item.node_id)"
                }
                $lane = 'linux'
            }
            'neutral' {
                if ($item.requires_r2) {
                    if ($windowsIndex.ContainsKey($item.node_id) -and $WindowsCapabilities.requires_r2) {
                        $lane = 'windows'
                    } elseif ($linuxIndex.ContainsKey($item.node_id) -and $LinuxCapabilities.requires_r2) {
                        $lane = 'linux'
                    } else {
                        throw "requires_r2 node has no capable host lane: $($item.node_id)"
                    }
                } else {
                    if (-not $windowsIndex.ContainsKey($item.node_id)) {
                        throw "neutral node missing from windows manifest: $($item.node_id)"
                    }
                    $lane = 'windows'
                }
            }
            default {
                throw "unsupported host classification: $($item.host)"
            }
        }

        $record = [pscustomobject]@{
            node_id = $item.node_id
            lane = $lane
            cost = $item.cost
            host = $item.host
            domain = $item.domain
            tier = $item.tier
            requires_r2 = $item.requires_r2
        }
        $selected.Add($record)
        if ($lane -eq 'windows') {
            $windowsSelected.Add($record)
        } else {
            $linuxSelected.Add($record)
        }
    }

    $allocation = New-Allocation -WindowsSelected $windowsSelected.ToArray() -LinuxSelected $linuxSelected.ToArray()
    return [pscustomobject]@{
        schema = 1
        backend = $Backend
        tier = $Tier
        domain = $Domain
        last_failed = [bool]$LastFailed
        migration_compat = [bool]$MigrationCompat
        selected = $selected.ToArray()
        lanes = [ordered]@{
            windows = [ordered]@{
                selected_node_ids = @($windowsSelected | ForEach-Object { $_.node_id })
                fast_workers = $allocation.windows.fast_workers
                heavy_workers = $allocation.windows.heavy_workers
            }
            linux = [ordered]@{
                selected_node_ids = @($linuxSelected | ForEach-Object { $_.node_id })
                fast_workers = $allocation.linux.fast_workers
                heavy_workers = $allocation.linux.heavy_workers
            }
        }
    }
}

if ($CleanEvidence) {
    Invoke-CleanEvidence
    exit 0
}

$windowsItems = @(Get-ManifestItems -Document (Read-JsonObject -Path $WindowsManifestPath) -Label 'windows')
$linuxItems = @(Get-ManifestItems -Document (Read-JsonObject -Path $WslManifestPath) -Label 'linux')
$windowsCapabilities = Get-Capabilities -Document (Read-JsonObject -Path $WindowsCapabilitiesPath)
$linuxCapabilities = Get-Capabilities -Document (Read-JsonObject -Path $WslCapabilitiesPath)

try {
    $plan = Get-SelectedPlan -WindowsItems $windowsItems -LinuxItems $linuxItems -WindowsCapabilities $windowsCapabilities -LinuxCapabilities $linuxCapabilities
} catch {
    Write-Error $_.Exception.Message
    exit 1
}

if ($PlanOnly) {
    if (-not $PlanPath) {
        throw 'PlanOnly requires -PlanPath.'
    }
    $directory = Split-Path -Parent $PlanPath
    if ($directory) {
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
    }
    $plan | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $PlanPath -Encoding utf8
    exit 0
}

throw 'Live controller execution is not enabled by Task 12. Use -PlanOnly or the explicit cleanup task.'