# Phase 11 Power Reference

## Datasheet static core baseline

The Lattice iCE40 LP/HX Family Data Sheet (FPGA-DS-02029-4.3), Table 4.7,
lists a typical static core current of **1.14 mA** for the iCE40HX8K. Using the
nominal 1.2 V core supply gives:

```text
P = V x I = 1.2 V x 1.14 mA = 1.368 mW, approximately 1.37 mW
```

The datasheet's static-current conditions are a blank pattern at 0 MHz, 25 °C,
with the PLL off and outputs tri-stated. This is a device baseline, not an
estimate of the TinyMNIST CNN while it is running. It excludes dynamic logic
and memory switching, I/O activity, and board-level power.

## Estimator versus physical measurement

Correction to earlier wording: Lattice iCEcube2 includes a power estimator
with support for iCE40HX8K. It estimates static and dynamic power from design,
clock, I/O, and activity assumptions; it does not measure current on a board.
The project currently uses Yosys/nextpnr and has no iCEcube2 power report. No
HX8K board or rail-current measurement is documented in this workspace.

## CNN power status

The CNN implementation has no design-specific power estimate. The current
design needs 33 block RAMs on a device with 32, so placement fails before
routing. An iCEcube2 estimate cannot establish CNN power for this current
implementation because placement failed, and RTL VCD toggle counts alone do
not provide the cell and routing capacitances needed for an active-power
estimate. Therefore report **CNN inference power as not measured / unavailable**
and use 1.37 mW only as the clearly labeled datasheet static reference above.

## How to obtain a project-specific estimate

For an estimate, implement the design in Lattice iCEcube2 Power Estimator,
enter the HX8K operating voltage, clocks, I/O loads, and activity assumptions,
and save its static/dynamic breakdown. Label the result as an estimate. The
existing isolated MAC has a successful place-and-route result in the project
reports and is the sensible first design to estimate. The full TinyMNIST CNN
cannot be estimated as a placed design on this HX8K because it uses 33 of 32
block RAMs.

## How to measure actual board power

Program a board with the isolated MAC, measure current on the FPGA core supply
rail with an accessible current monitor/shunt, and record the rail voltage.
Compute rail power as `Vcore * Icore`; repeat with the same clock, input pattern,
board, and measurement setup for modes 00, 01, 10, and 11. Measure an idle or
clock-disabled baseline too, and report both total core-rail power and the
baseline-subtracted change. A USB input current reading includes board losses
and other components, so it is not an FPGA-core-only measurement. No such board
measurements are present yet.

Sources: [Lattice iCE40 LP/HX Family Data Sheet, FPGA-DS-02029-4.3](https://www.latticesemi.com/api/document/download?id=49312), Table 4.7 and notes in Section 4.9; [Lattice iCEcube2](https://www.latticesemi.com/en/Products/DesignSoftwareAndIP/FPGAandLDS/iCEcube2?ActiveTab=Tutorials), which lists HX8K power-estimation support; and the [iCEcube2 tutorial power-analysis section](https://www.latticesemi.com/api/document/download?id=51400#page=19).
