# Copyright (c) Microsoft Corporation.
# Licensed under the MIT License.

param([string] $BaselinePath, [string] $CandidatePath, [string] $OutputPath)
$ErrorActionPreference = 'Stop'
$BaselinePath = (Resolve-Path $BaselinePath).ProviderPath
$CandidatePath = (Resolve-Path $CandidatePath).ProviderPath
$root = [IO.Path]::GetFullPath($OutputPath)
[IO.Directory]::CreateDirectory($root) | Out-Null
$source = Join-Path $root 'input'
[IO.Directory]::CreateDirectory($source) | Out-Null
[IO.Directory]::CreateDirectory((Join-Path $source 'empty')) | Out-Null
[IO.File]::WriteAllText((Join-Path $source 'normal.txt'), 'public regular content')
[IO.File]::WriteAllBytes((Join-Path $source 'partial[é].bin'), [byte[]](0..255) * 33)
$hidden = Join-Path $source 'hidden.txt'
[IO.File]::WriteAllText($hidden, 'public hidden content')
[IO.File]::SetAttributes($hidden, [IO.FileAttributes]::Hidden)
$readOnly = Join-Path $source 'readonly.txt'
[IO.File]::WriteAllText($readOnly, 'public read-only content')
[IO.File]::SetAttributes($readOnly, [IO.FileAttributes]::ReadOnly)
$old = Join-Path $source 'old.txt'
[IO.File]::WriteAllText($old, 'public old timestamp')
[IO.File]::SetLastWriteTime($old, [datetime]'1975-01-01')
$target = Join-Path $root 'junction-target'
[IO.Directory]::CreateDirectory($target) | Out-Null
[IO.File]::WriteAllText((Join-Path $target 'linked.txt'), 'public junction content')
$junction = Join-Path $source 'junction'
New-Item -ItemType Junction -Path $junction -Target $target | Out-Null
$destination = Join-Path $root 'output.zip'
$results = @()
function Invoke-Scenario {
    param([string] $ModulePath, [hashtable] $Parameter)
    $engine = [powershell]::Create()
    try {
        $null = $engine.AddCommand('Import-Module').AddParameter('Name', $ModulePath).AddParameter('Force')
        $null = $engine.Invoke()
        if ($engine.HadErrors) { throw $engine.Streams.Error[0] }
        $engine.Commands.Clear()
        $engine.Streams.ClearStreams()
        $null = $engine.AddCommand('Compress-Archive').AddParameters($Parameter)
        $caught = $null
        try { $output = @($engine.Invoke()) } catch { $caught = $_.Exception.Message; $output = @() }
        [pscustomobject]@{
            Output = @($output | ForEach-Object { @{ Type=$_.PSObject.BaseObject.GetType().FullName; Path=$_.FullName } })
            Error = @($engine.Streams.Error | ForEach-Object {
                @{ Id=$_.FullyQualifiedErrorId; Category=$_.CategoryInfo.Category.ToString()
                   Message=$_.Exception.Message; Detail=$_.ErrorDetails.Message; Target=[string]$_.TargetObject }
            })
            Warning = @($engine.Streams.Warning | ForEach-Object Message)
            Verbose = @($engine.Streams.Verbose | ForEach-Object Message)
            Information = @($engine.Streams.Information | ForEach-Object { [string]$_.MessageData })
            Progress = @($engine.Streams.Progress | Select-Object Activity,StatusDescription,PercentComplete,RecordType)
            Caught = $caught
            ArchiveExists = [IO.File]::Exists($destination)
        }
    } finally { $engine.Dispose() }
}
try {
    foreach ($scenario in @('normal', 'hidden-literal', 'existing', 'missing', 'locked', 'whatif', 'update')) {
        $pair = @()
        foreach ($arm in @('baseline', 'candidate')) {
            [IO.File]::Delete($destination)
            $module = if ($arm -eq 'baseline') { $BaselinePath } else { $CandidatePath }
            $parameters = @{ LiteralPath=$source; DestinationPath=$destination; PassThru=$true; Verbose=$true }
            $lock = $null
            switch ($scenario) {
                'hidden-literal' { $parameters.LiteralPath = $hidden }
                'existing' { [IO.File]::WriteAllText($destination, 'existing') }
                'missing' { $parameters.LiteralPath = Join-Path $source 'missing.txt' }
                'locked' {
                    $parameters.LiteralPath = Join-Path $source 'normal.txt'
                    $lock = [IO.File]::Open($parameters.LiteralPath, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::None)
                }
                'whatif' { $parameters.WhatIf = $true }
                'update' {
                    $null = Invoke-Scenario $module $parameters
                    $parameters.Update = $true
                }
            }
            try { $observed = Invoke-Scenario $module $parameters }
            finally { if ($lock) { $lock.Dispose() } }
            $pair += $observed
            $results += @{ Scenario=$scenario; Arm=$arm; Result=$observed }
            if ($scenario -in @('normal', 'update')) {
                Copy-Item $destination (Join-Path $root "$scenario-$arm.zip")
            }
        }
        # Compare parsed objects through canonical JSON in the Python oracle; Hashtable order is unspecified.
        if ($pair[0].Progress.Count -ne $pair[1].Progress.Count) { throw "Progress count differs: $scenario" }
    }
} finally {
    $results | ConvertTo-Json -Depth 12 | Set-Content (Join-Path $root 'semantics.json')
    [IO.File]::SetAttributes($hidden, [IO.FileAttributes]::Normal)
    [IO.File]::SetAttributes($readOnly, [IO.FileAttributes]::Normal)
    Remove-Item -LiteralPath $junction -Force
}
