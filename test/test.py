import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles


@cocotb.test()
async def test_smoke_pong_ai_outputs(dut):
    """Basic smoke test for reset/start/serve, AI and VGA sync activity."""
    cocotb.start_soon(Clock(dut.clk, 40, unit="ns").start())  # 25 MHz

    dut.ena.value = 1
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 10)
    dut.rst_n.value = 1

    # START pulse
    dut.ui_in.value = (1 << 3)
    await ClockCycles(dut.clk, 2)
    dut.ui_in.value = 0

    # Enable the quantized AI and SERVE pulse
    dut.ui_in.value = (1 << 2) | (1 << 6)
    await ClockCycles(dut.clk, 2)
    dut.ui_in.value = (1 << 2)

    # Observe one full horizontal line for hsync pulse and stable outputs
    seen_hsync_low = False
    for _ in range(900):
        val = int(dut.uo_out.value)
        assert 0 <= val <= 255
        if ((val >> 7) & 1) == 0:
            seen_hsync_low = True
        await ClockCycles(dut.clk, 1)

    assert seen_hsync_low, "Expected at least one HSYNC low pulse in ~1 line"
