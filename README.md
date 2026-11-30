# Tiny Tapeout - Pong vs Quantized AI

This submission package is derived from the VGA Playground preset workflow. It renders a live Pong match over a lightweight animated VGA background.

## Top module

- `tt_um_fc_pong_ai`

## AI

The right paddle uses a pre-trained, INT8-quantized neural perceptron at inference time:

- 2 inputs
- no hidden layer (2->1)
- 1 output
- Fixed constants in Verilog
- Sequential inference once per frame

## Controls

- `ui_in[0]`: Human UP
- `ui_in[1]`: Human DOWN
- `ui_in[2]`: AI ENABLE
- `ui_in[3]`: START
- `ui_in[4]`: PAUSE
- `ui_in[5]`: RESET
- `ui_in[6]`: SERVE
- `ui_in[7]`: ADAPTIVE difficulty

## Submission structure

- `src/project.v` - Pong, VGA rendering and AI inference
- `src/hvsync_generator.v` - VGA timing generator
- `info.yaml` - Tiny Tapeout metadata and pinout
- `docs/info.md` - submission documentation
- `test/` - Cocotb testbench

This package follows the advanced-workshop GDS flow: download the VGA Playground project, retain `src` and `test` folder structure, update the unique module name and `info.yaml`, and keep `hvsync_generator.v` in `PROJECT_SOURCES`.

The GDS workflow targets the `sky130A` PDK. After pushing changes, wait for the GDS workflow and precheck to succeed, then submit the new `tt_submission` artifact rather than an older GF180 build.
