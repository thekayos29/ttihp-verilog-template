import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, RisingEdge

CLKS_PER_BIT = 434


async def uart_loopback_transfer(dut, byte_val):
    """Drives tx_start with byte_val while continuously looping uio_out[2] (TX) into uio_in[1] (RX)."""
    # Set data byte on ui_in and pulse tx_start (uio_in[0] = 1), keeping RX idle high (uio_in[1] = 1)
    dut.ui_in.value = byte_val
    dut.uio_in.value = 0b0000_0011  # bit 1 (rx) = 1, bit 0 (tx_start) = 1
    await ClockCycles(dut.clk, 2)

    # Clear tx_start; begin loopback forwarding
    rx_done = False
    # Total frame = 1 start + 8 data + 1 stop = 10 bits; allow ~12 bit periods max
    max_cycles = CLKS_PER_BIT * 12

    for _ in range(max_cycles):
        # Sample current tx_out (uio_out[2]) and feed back to rx_in (uio_in[1])
        uio_out_val = int(dut.uio_out.value)
        tx_bit = (uio_out_val >> 2) & 1
        rx_ready = (uio_out_val >> 4) & 1

        dut.uio_in.value = (tx_bit << 1)
        await RisingEdge(dut.clk)

        if rx_ready == 1:
            rx_done = True
            break

    assert rx_done, f"Timed out waiting for rx_ready on byte 0x{byte_val:02X}"
    received = int(dut.uo_out.value)
    assert received == byte_val, f"UART mismatch: sent 0x{byte_val:02X}, received 0x{received:02X}"


@cocotb.test()
async def test_uart_loopback(dut):
    dut._log.info("Start UART 8N1 Loopback Test")

    # Start 50 MHz clock (20 ns period)
    clock = Clock(dut.clk, 20, unit="ns")
    cocotb.start_soon(clock.start())

    # Reset sequence
    dut.ena.value = 1
    dut.ui_in.value = 0
    dut.uio_in.value = 0b0000_0010  # Keep RX line high (idle)
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 10)
    dut.rst_n.value = 1
    await ClockCycles(dut.clk, 10)

    # Verify uio_oe sets uio[4:2] as outputs (0b0001_1100 = 0x1C)
    assert int(dut.uio_oe.value) == 0x1C, f"Expected uio_oe=0x1C, got 0x{int(dut.uio_oe.value):02X}"

    # Test alternating, zero, and all-ones byte patterns
    test_bytes = [0x55, 0xA3, 0x00, 0xFF, 0x42]
    for b in test_bytes:
        dut._log.info(f"Testing loopback transfer of 0x{b:02X}")
        await uart_loopback_transfer(dut, b)
        await ClockCycles(dut.clk, CLKS_PER_BIT)

    dut._log.info("All UART loopback tests passed!")
