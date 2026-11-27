# Copyright (c) Microsoft Corporation.
# Licensed under the MIT License.

param(
    [string] $ModulePath,
    [string] $SourcePath,
    [string] $DestinationPath,
    [string] $CompressionLevel = 'Optimal'
)
$ErrorActionPreference = 'Stop'
$importTimer = [Diagnostics.Stopwatch]::StartNew()
Import-Module $ModulePath -Force
$importTimer.Stop()
$timer = [Diagnostics.Stopwatch]::StartNew()
$output = Compress-Archive -LiteralPath $SourcePath -DestinationPath $DestinationPath -CompressionLevel $CompressionLevel -PassThru
$timer.Stop()
if ($output.FullName -ne $DestinationPath) { throw 'Incorrect PassThru output' }
[pscustomobject]@{
    create_ms = $timer.Elapsed.TotalMilliseconds
    import_ms = $importTimer.Elapsed.TotalMilliseconds
    output_type = $output.GetType().FullName
    version = $PSVersionTable.PSVersion.ToString()
    runtime = [System.Runtime.InteropServices.RuntimeInformation]::FrameworkDescription
} | ConvertTo-Json -Compress
