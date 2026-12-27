param(
    [string]$OssCadSuite = "C:\Users\keert\Downloads\MAC\oss-cad-suite-windows-x64-20261206\oss-cad-suite",
    [string]$ProjectDir = "C:\Users\keert\Documents\MAC_EdgeAI"
)

$ErrorActionPreference = "Stop"
Set-Location $ProjectDir
$envBat = Join-Path $OssCadSuite "environment.bat"

python model/scripts/export_hardware.py
if ($LASTEXITCODE -ne 0) { throw "Hardware parameter export failed." }
python model/scripts/hardware_reference.py
if ($LASTEXITCODE -ne 0) { throw "Integer golden-reference generation failed." }

$readFiles = @(
    "rtl/ai_approx_mac.v",
    "rtl/ai_requantization.v",
    "rtl/ai_activation.v",
    "rtl/ai_pooling.v",
    "rtl/ai_conv_layer.v",
    "rtl/ai_fully_connected.v",
    "rtl/ai_inference_controller.v",
    "rtl/mac_edgeai_inference_top.v"
) -join " "
$yosysScript = "read_verilog -I . $readFiles; synth_ice40 -top MAC_EDGEAI_INFERENCE_TOP -json synthesis/phase9_inference.json; tee -o reports/phase9_yosys_stat.json stat -json"
$synthCmd = "call `"$envBat`" && cd /d `"$ProjectDir`" && yosys -Q -q -p `"$yosysScript`" > reports/phase9_synthesis.log 2>&1"
& $env:ComSpec /c $synthCmd
if ($LASTEXITCODE -ne 0) {
    Get-Content "reports/phase9_synthesis.log" -Tail 80
    throw "Yosys synthesis failed; see reports/phase9_synthesis.log."
}

$pnrCmd = "call `"$envBat`" && cd /d `"$ProjectDir`" && nextpnr-ice40 --hx8k --package ct256 --json synthesis/phase9_inference.json --asc synthesis/phase9_inference.asc --freq 12 --seed 1 --pcf-allow-unconstrained --timing-allow-fail > reports/phase9_placement.log 2>&1"
& $env:ComSpec /c $pnrCmd
$placementExit = $LASTEXITCODE
python model/scripts/write_resource_report.py
if ($LASTEXITCODE -ne 0) { throw "Resource report generation failed." }

if ($placementExit -eq 0) {
    "Synthesis and placement completed. See reports/phase9_resource_utilization.csv."
} else {
    "Synthesis completed; placement failed or did not complete. See reports/phase9_placement.log and reports/phase9_resource_utilization.csv."
}
