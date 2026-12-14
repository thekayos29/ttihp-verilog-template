<!---

This file is used to generate your project datasheet. Please fill in the information below and delete any unused
sections.

You can also include images in this folder and reference them in the markdown. Each image must be less than
512 kb in size, and the resolution should not exceed 640x480 pixels.

-->

## How it works

This design implements a full-duplex 8N1 (8 data bits, no parity, 1 stop bit) Universal Asynchronous Receiver-Transmitter (UART) operating at 115,200 baud with a 50 MHz system clock (`CLKS_PER_BIT = 434`).

* **Transmitter (`uart_tx`)**: Reads an 8-bit parallel byte from `ui_in[7:0]` when `tx_start` (`uio_in[0]`) is asserted high, serializes it LSB-first with a low start bit and high stop bit onto `tx` (`uio_out[2]`), and asserts `tx_busy` (`uio_out[3]`) during transmission.
* **Receiver (`uart_rx`)**: Passes incoming serial data from `rx` (`uio_in[1]`) through a 2-stage flip-flop synchronizer, validates the start bit at mid-bit, samples all 8 data bits at their centers, outputs the received byte on `uo_out[7:0]`, and pulses `rx_ready` (`uio_out[4]`) for one clock cycle upon receiving a valid stop bit.

## How to test

1. Apply a 50 MHz clock on `clk` and release reset (`rst_n = 1`).
2. For loopback testing, connect `uio_out[2]` (`tx`) externally to `uio_in[1]` (`rx`).
3. Place a test byte on `ui_in[7:0]` and pulse `uio_in[0]` (`tx_start`) high for at least one clock cycle.
4. Wait for `uio_out[4]` (`rx_ready`) to pulse high and read the received byte from `uo_out[7:0]`.

## External hardware

None required for basic loopback testing. To communicate with a PC or microcontroller, connect a 3.3V USB-to-UART TTL adapter to `uio[1]` (RX) and `uio[2]` (TX) with a common ground.
