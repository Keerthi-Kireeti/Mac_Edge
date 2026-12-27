param(
    [string]$OssCadSuite = "C:\Users\keert\Downloads\MAC\oss-cad-suite-windows-x64-20261206\oss-cad-suite",
    [string]$ProjectDir = "C:\Users\keert\Documents\MAC_EdgeAI",
    [int]$Seed = 1,
    [double]$FrequencyMHz = 12.0
)

$ErrorActionPreference = "Stop"
Set-Location $ProjectDir

$envBat = Join-Path $OssCadSuite "environment.bat"
if (-not (Test-Path $envBat)) {
    throw "OSS CAD Suite environment.bat not found: $envBat"
}

$cmd = @(
    "call `"$envBat`"",
    "cd /d `"$ProjectDir`"",
    "nextpnr-ice40 --hx8k --package ct256 --json feature_stream_original.json --asc synthesis\phase1_stream_original.asc --freq $FrequencyMHz --seed $Seed --pcf-allow-unconstrained --timing-allow-fail --log reports\phase1_original_timing.log",
    "nextpnr-ice40 --hx8k --package ct256 --json feature_stream_iterative.json --asc synthesis\phase1_stream_iterative.asc --freq $FrequencyMHz --seed $Seed --pcf-allow-unconstrained --timing-allow-fail --log reports\phase1_iterative_timing.log"
) -join " && "

& $env:ComSpec /c $cmd
if ($LASTEXITCODE -ne 0) {
    throw "Phase 1 nextpnr run failed"
}
