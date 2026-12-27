param(
    [string]$OssCadSuite = "C:\Users\keert\Downloads\MAC\oss-cad-suite-windows-x64-20261206\oss-cad-suite",
    [string]$ProjectDir = "C:\Users\keert\Documents\MAC_EdgeAI"
)

$ErrorActionPreference = "Stop"
Set-Location $ProjectDir
$envBat = Join-Path $OssCadSuite "environment.bat"

$cases = @(
    @{Name="tb_integrated_approx_mac"; Top="tb_integrated_approx_mac"; Rtl=@("rtl/integrated_approx_mac.v")},
    @{Name="tb_mac_accumulator"; Top="tb_mac_accumulator"; Rtl=@("rtl/integrated_approx_mac.v","rtl/mac_accumulator.v")},
    @{Name="tb_conv3x3_engine"; Top="tb_conv3x3_engine"; Rtl=@("rtl/integrated_approx_mac.v","rtl/mac_accumulator.v","rtl/conv3x3_engine.v")},
    @{Name="tb_sliding_window"; Top="tb_sliding_window"; Rtl=@("rtl/image_memory.v","rtl/sliding_window.v")},
    @{Name="tb_image_conv_controller"; Top="tb_image_conv_controller"; Rtl=@("rtl/integrated_approx_mac.v","rtl/mac_accumulator.v","rtl/conv3x3_engine.v","rtl/image_memory.v","rtl/sliding_window.v","rtl/image_conv_controller.v")},
    @{Name="tb_two_filter_conv"; Top="tb_two_filter_conv"; Rtl=@("rtl/integrated_approx_mac.v","rtl/mac_accumulator.v","rtl/conv3x3_engine.v","rtl/image_memory.v","rtl/sliding_window.v","rtl/image_conv_controller.v","rtl/two_filter_conv_controller.v")},
    @{Name="tb_maxpool2x2"; Top="tb_maxpool2x2"; Rtl=@("rtl/maxpool2x2.v")},
    @{Name="tb_maxpool2x2_map"; Top="tb_maxpool2x2_map"; Rtl=@("rtl/maxpool2x2.v","rtl/maxpool2x2_map.v")},
    @{Name="tb_conv_maxpool_integration"; Top="tb_conv_maxpool_integration"; Rtl=@("rtl/integrated_approx_mac.v","rtl/mac_accumulator.v","rtl/conv3x3_engine.v","rtl/image_memory.v","rtl/sliding_window.v","rtl/image_conv_controller.v","rtl/maxpool2x2.v","rtl/maxpool2x2_map.v")},
    @{Name="tb_two_filter_maxpool"; Top="tb_two_filter_maxpool"; Rtl=@("rtl/integrated_approx_mac.v","rtl/mac_accumulator.v","rtl/conv3x3_engine.v","rtl/image_memory.v","rtl/sliding_window.v","rtl/image_conv_controller.v","rtl/two_filter_conv_controller.v","rtl/maxpool2x2.v","rtl/maxpool2x2_map.v","rtl/two_filter_maxpool.v")},
    @{Name="tb_feature_extraction"; Top="tb_feature_extraction"; Rtl=@("rtl/feature_extraction.v")},
    @{Name="tb_feature_extraction_seq_divider"; Top="tb_feature_extraction_seq_divider"; Rtl=@("rtl/feature_extraction_seq_iterative.v","rtl/feature_seq_top.v")},
    @{Name="tb_feature_extraction_stream"; Top="tb_feature_extraction_stream"; Rtl=@("rtl/feature_extraction_stream.v")},
    @{Name="tb_full_feature_pipeline"; Top="tb_full_feature_pipeline"; Rtl=@("rtl/integrated_approx_mac.v","rtl/mac_accumulator.v","rtl/conv3x3_engine.v","rtl/image_memory.v","rtl/sliding_window.v","rtl/image_conv_controller.v","rtl/two_filter_conv_controller.v","rtl/maxpool2x2.v","rtl/maxpool2x2_map.v","rtl/two_filter_maxpool.v","rtl/feature_extraction.v")},
    @{Name="tb_seq_feature_pipeline"; Top="tb_seq_feature_pipeline"; Rtl=@("rtl/integrated_approx_mac.v","rtl/mac_accumulator.v","rtl/conv3x3_engine.v","rtl/image_memory.v","rtl/sliding_window.v","rtl/image_conv_controller.v","rtl/two_filter_conv_controller.v","rtl/maxpool2x2.v","rtl/maxpool2x2_map.v","rtl/two_filter_maxpool.v","rtl/feature_extraction.v","rtl/feature_extraction_seq.v")},
    @{Name="tb_full_edge_ai_stream"; Top="tb_full_edge_ai_stream"; Rtl=@("rtl/integrated_approx_mac.v","rtl/mac_accumulator.v","rtl/conv3x3_engine.v","rtl/image_memory.v","rtl/sliding_window.v","rtl/image_conv_controller.v","rtl/two_filter_conv_controller.v","rtl/maxpool2x2.v","rtl/maxpool2x2_map.v","rtl/two_filter_maxpool.v","rtl/feature_extraction.v","rtl/feature_extraction_stream.v","rtl/full_edge_ai_stream_top.v")},
    @{Name="phase2_randomized_tb"; Top="phase2_randomized_tb"; Rtl=@("rtl/feature_extraction_stream.v")},
    @{Name="phase2_latency_tb"; Top="phase2_latency_tb"; Rtl=@("rtl/feature_extraction_stream.v")},
    @{Name="phase4_stream_activity_tb"; Top="phase4_stream_activity_tb"; Rtl=@("rtl/feature_extraction_stream.v")}
)

$rows = @()

$rows += "testbench,status,log"
foreach ($case in $cases) {
    $tb = "testbench/$($case.Name).v"
    $vvp = "simulation/phase5_$($case.Name).vvp"
    $log = "reports/phase5_$($case.Name).log"
    $rtlArgs = ($case.Rtl -join " ")
    $cmd = "call `"$envBat`" && cd /d `"$ProjectDir`" && iverilog -g2012 -s $($case.Top) -o $vvp $rtlArgs $tb && vvp $vvp > $log 2>&1"
    & $env:ComSpec /c $cmd
    $rc = $LASTEXITCODE
    $status = "FAIL"
    if ($rc -eq 0 -and (Test-Path $log)) {
        $text = Get-Content $log -Raw
        if (($text -match "PASSED|TEST PASSED|PASS|ORIGINAL_DONE_AT_CYCLE|ITERATIVE_DONE_STATE_CYCLES|PHASE4") -and
            $text -notmatch "FAILED|FAIL|TIMEOUT|error:|Unknown module") {
            $status = "PASS"
        }
    }
    $rows += "$($case.Name),$status,$log"
    "$($case.Name): $status"
}

$rows -join "`n" | Set-Content "reports/final_verification_matrix.csv"
