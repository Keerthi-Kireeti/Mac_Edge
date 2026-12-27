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

New-Item -ItemType Directory -Force -Path (Join-Path $ProjectDir "reports") | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $ProjectDir "synthesis") | Out-Null

$cmd = @(
    "call `"$envBat`"",
    "cd /d `"$ProjectDir`"",
    "yosys -Q -p `"read_verilog rtl/feature_extraction_seq.v rtl/feature_seq_top.v rtl/feature_seq_runtime_top.v; hierarchy -check -top FEATURE_SEQ_RUNTIME_TOP; synth_ice40 -top FEATURE_SEQ_RUNTIME_TOP -json feature_seq_original_runtime.json; stat`" > reports\phase1_original_synthesis.log 2>&1",
    "if errorlevel 1 exit /b 1",
    "yosys -Q -p `"read_verilog rtl/feature_extraction_seq_iterative.v rtl/feature_seq_top.v rtl/feature_seq_runtime_top.v; hierarchy -check -top FEATURE_SEQ_RUNTIME_TOP; synth_ice40 -top FEATURE_SEQ_RUNTIME_TOP -json feature_seq_iterative_runtime.json; stat`" > reports\phase1_iterative_synthesis.log 2>&1",
    "if errorlevel 1 exit /b 1",
    "iverilog -s tb_feature_extraction_seq_divider -o simulation\phase1_original_tb.vvp rtl\feature_extraction_seq.v rtl\feature_seq_top.v testbench\tb_feature_extraction_seq_divider.v",
    "vvp simulation\phase1_original_tb.vvp > reports\phase1_original_simulation.log 2>&1",
    "iverilog -s tb_feature_extraction_seq_divider -o simulation\phase1_iterative_tb.vvp rtl\feature_extraction_seq_iterative.v rtl\feature_seq_top.v testbench\tb_feature_extraction_seq_divider.v",
    "vvp simulation\phase1_iterative_tb.vvp > reports\phase1_iterative_simulation.log 2>&1",
    "nextpnr-ice40 --hx8k --package ct256 --json feature_seq_original_runtime.json --asc synthesis\phase1_original.asc --freq $FrequencyMHz --seed $Seed --pcf-allow-unconstrained --timing-allow-fail --log reports\phase1_original_nextpnr.log",
    "set ORIGINAL_RC=%ERRORLEVEL%",
    "nextpnr-ice40 --hx8k --package ct256 --json feature_seq_iterative_runtime.json --asc synthesis\phase1_iterative.asc --freq $FrequencyMHz --seed $Seed --pcf-allow-unconstrained --timing-allow-fail --log reports\phase1_iterative_nextpnr.log",
    "set ITERATIVE_RC=%ERRORLEVEL%",
    "exit /b 0"
) -join " && "

& $env:ComSpec /c $cmd
if ($LASTEXITCODE -ne 0) {
    throw "Phase 1 synthesis or placement command failed"
}
