param(
    [string]$OssCadSuite = "C:\Users\keert\Downloads\MAC\oss-cad-suite-windows-x64-20261206\oss-cad-suite",
    [string]$ProjectDir = "C:\Users\keert\Documents\MAC_EdgeAI"
)

$ErrorActionPreference = "Stop"
Set-Location $ProjectDir
$envBat = Join-Path $OssCadSuite "environment.bat"
$precisionEvaluation = Join-Path $ProjectDir "model/scripts/evaluate_precision_modes.py"

python $precisionEvaluation
if ($LASTEXITCODE -ne 0) {
    throw "Full-dataset precision-mode evaluation or RTL test-vector generation failed."
}

$duplicateModules = @(
    (Join-Path $ProjectDir "rtl/feature_extraction_seq.v"),
    (Join-Path $ProjectDir "rtl/feature_extraction_seq_iterative.v")
)
$rtlFiles = @(Get-ChildItem "rtl" -Recurse -Filter "*.v" |
    Where-Object { $_.FullName -notin $duplicateModules } |
    ForEach-Object { $_.FullName })
$testFiles = @(Get-ChildItem "testbench" -Filter "*.v" | Sort-Object Name)
$rows = @("testbench,status,compile_exit,simulation_exit,compile_log,simulation_log,note")
$failed = 0

foreach ($tbFile in $testFiles) {
    $top = [IO.Path]::GetFileNameWithoutExtension($tbFile.Name)
    $vvp = "simulation/full_$top.vvp"
    $compileLog = "reports/full_$top.compile.log"
    $log = "reports/full_$top.log"
    $caseRtl = @($rtlFiles)
    if ($top -eq "tb_feature_extraction_seq_divider") {
        $caseRtl += Join-Path $ProjectDir "rtl/feature_extraction_seq_iterative.v"
    } elseif ($top -eq "tb_seq_feature_pipeline") {
        $caseRtl += Join-Path $ProjectDir "rtl/feature_extraction_seq.v"
    }
    $sourceArgs = (($caseRtl + $tbFile.FullName) | ForEach-Object { '"' + $_ + '"' }) -join " "
    $compileCmd = "call `"$envBat`" && cd /d `"$ProjectDir`" && iverilog -g2012 -I . -s $top -o `"$vvp`" $sourceArgs > `"$compileLog`" 2>&1"
    & $env:ComSpec /c $compileCmd
    $compileRc = $LASTEXITCODE
    $simRc = "NA"
    $status = "FAIL"
    if ($compileRc -eq 0 -and (Test-Path $vvp)) {
        $simCmd = "call `"$envBat`" && cd /d `"$ProjectDir`" && vvp `"$vvp`" > `"$log`" 2>&1"
        & $env:ComSpec /c $simCmd
        $simRc = $LASTEXITCODE
    }
    if ($compileRc -eq 0 -and $simRc -eq 0 -and (Test-Path $log)) {
        $text = Get-Content $log -Raw
        if (($text -match "PASSED|TEST PASSED|PASS|DONE_AT_CYCLE|DONE_STATE_CYCLES|PHASE4") -and
            $text -notmatch "FAILED|TEST FAILED|TIMEOUT|error:|Unknown module") {
            $status = "PASS"
        }
    }
    if ($status -eq "FAIL") { $failed += 1 }
    $rows += "$top,$status,$compileRc,$simRc,$compileLog,$log,Separate compiler and simulator process exit codes recorded."
    "$top`: $status"
}

$rows -join "`n" | Set-Content "reports/phase11_regression_results.csv"
$passed = $testFiles.Count - $failed
"Regression summary: $passed/$($testFiles.Count) passed; $failed failed."
if ($failed -ne 0) {
    throw "$failed testbench run(s) failed. See reports/phase9_regression.csv."
}
