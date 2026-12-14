`default_nettype none

module tt_um_uart (
    input  wire [7:0] ui_in,    // Dedicated inputs: 8-bit TX data byte
    output wire [7:0] uo_out,   // Dedicated outputs: 8-bit RX received byte
    input  wire [7:0] uio_in,   // IOs: Input path
    output wire [7:0] uio_out,  // IOs: Output path
    output wire [7:0] uio_oe,   // IOs: Enable path (active high: 0=input, 1=output)
    input  wire       ena,      // Always 1 when the design is powered
    input  wire       clk,      // System clock (default 50 MHz on Tiny Tapeout)
    input  wire       rst_n     // Active-low synchronous/asynchronous reset
);

    // -------------------------------------------------------------------------
    // Baud Rate Configuration
    // CLKS_PER_BIT = Clock Frequency / Baud Rate
    // Example: 50,000,000 Hz / 115,200 baud = 434
    // -------------------------------------------------------------------------
    localparam integer CLKS_PER_BIT = 434;

    // Control & Data Signals
    wire       tx_start = uio_in[0];
    wire       rx_in    = uio_in[1];
    wire       tx_out;
    wire       tx_busy;
    wire       rx_ready;
    wire [7:0] rx_data;

    // Configure uio pin directions: uio[4:2] = outputs, uio[7:5] & uio[1:0] = inputs
    assign uio_oe  = 8'b0001_1100;
    assign uio_out = {3'b000, rx_ready, tx_busy, tx_out, 2'b00};
    assign uo_out  = rx_data;

    // Prevent unused signal warnings
    wire _unused = &{ena, uio_in[7:2], 1'b0};

    // Instantiate UART Transmitter
    uart_tx #(
        .CLKS_PER_BIT(CLKS_PER_BIT)
    ) tx_inst (
        .clk      (clk),
        .rst_n    (rst_n),
        .tx_start (tx_start),
        .tx_data  (ui_in),
        .tx       (tx_out),
        .tx_busy  (tx_busy)
    );

    // Instantiate UART Receiver
    uart_rx #(
        .CLKS_PER_BIT(CLKS_PER_BIT)
    ) rx_inst (
        .clk      (clk),
        .rst_n    (rst_n),
        .rx       (rx_in),
        .rx_data  (rx_data),
        .rx_ready (rx_ready)
    );

endmodule

// =============================================================================
// UART Transmitter (8N1)
// =============================================================================
module uart_tx #(
    parameter integer CLKS_PER_BIT = 434
) (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       tx_start,
    input  wire [7:0] tx_data,
    output reg        tx,
    output wire       tx_busy
);

    localparam [1:0] S_IDLE  = 2'd0,
                     S_START = 2'd1,
                     S_DATA  = 2'd2,
                     S_STOP  = 2'd3;

    reg [1:0]  state;
    reg [15:0] clk_cnt;
    reg [2:0]  bit_idx;
    reg [7:0]  shift_reg;

    assign tx_busy = (state != S_IDLE);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state     <= S_IDLE;
            tx        <= 1'b1; // UART idle line is high
            clk_cnt   <= 16'd0;
            bit_idx   <= 3'd0;
            shift_reg <= 8'd0;
        end else begin
            case (state)
                S_IDLE: begin
                    tx      <= 1'b1;
                    clk_cnt <= 16'd0;
                    bit_idx <= 3'd0;
                    if (tx_start) begin
                        shift_reg <= tx_data;
                        state     <= S_START;
                    end
                end

                S_START: begin
                    tx <= 1'b0; // Start bit (low)
                    if (clk_cnt < CLKS_PER_BIT - 1) begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end else begin
                        clk_cnt <= 16'd0;
                        state   <= S_DATA;
                    end
                end

                S_DATA: begin
                    tx <= shift_reg[bit_idx]; // LSB first
                    if (clk_cnt < CLKS_PER_BIT - 1) begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end else begin
                        clk_cnt <= 16'd0;
                        if (bit_idx < 3'd7) begin
                            bit_idx <= bit_idx + 3'd1;
                        end else begin
                            bit_idx <= 3'd0;
                            state   <= S_STOP;
                        end
                    end
                end

                S_STOP: begin
                    tx <= 1'b1; // Stop bit (high)
                    if (clk_cnt < CLKS_PER_BIT - 1) begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end else begin
                        clk_cnt <= 16'd0;
                        state   <= S_IDLE;
                    end
                end

                default: state <= S_IDLE;
            endcase
        end
    end
endmodule

// =============================================================================
// UART Receiver (8N1 with Mid-Bit Sampling & 2-FF Synchronizer)
// =============================================================================
module uart_rx #(
    parameter integer CLKS_PER_BIT = 434
) (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       rx,
    output reg  [7:0] rx_data,
    output reg        rx_ready
);

    localparam [1:0] S_IDLE  = 2'd0,
                     S_START = 2'd1,
                     S_DATA  = 2'd2,
                     S_STOP  = 2'd3;

    reg [1:0]  state;
    reg [15:0] clk_cnt;
    reg [2:0]  bit_idx;
    reg [7:0]  shift_reg;

    // 2-stage synchronizer to prevent metastability on asynchronous RX input
    reg rx_sync_0, rx_sync_1;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_sync_0 <= 1'b1;
            rx_sync_1 <= 1'b1;
        end else begin
            rx_sync_0 <= rx;
            rx_sync_1 <= rx_sync_0;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state     <= S_IDLE;
            clk_cnt   <= 16'd0;
            bit_idx   <= 3'd0;
            shift_reg <= 8'd0;
            rx_data   <= 8'd0;
            rx_ready  <= 1'b0;
        end else begin
            rx_ready <= 1'b0; // Default single-cycle pulse

            case (state)
                S_IDLE: begin
                    clk_cnt <= 16'd0;
                    bit_idx <= 3'd0;
                    if (rx_sync_1 == 1'b0) begin // Falling edge detects potential start bit
                        state <= S_START;
                    end
                end

                S_START: begin
                    // Sample at the middle of the start bit to verify it isn't noise
                    if (clk_cnt == (CLKS_PER_BIT - 1) / 2) begin
                        if (rx_sync_1 == 1'b0) begin
                            clk_cnt <= 16'd0;
                            state   <= S_DATA;
                        end else begin
                            state   <= S_IDLE; // False glitch
                        end
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end

                S_DATA: begin
                    if (clk_cnt < CLKS_PER_BIT - 1) begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end else begin
                        clk_cnt            <= 16'd0;
                        shift_reg[bit_idx] <= rx_sync_1; // Sample center of data bit
                        if (bit_idx < 3'd7) begin
                            bit_idx <= bit_idx + 3'd1;
                        end else begin
                            bit_idx <= 3'd0;
                            state   <= S_STOP;
                        end
                    end
                end

                S_STOP: begin
                    if (clk_cnt < CLKS_PER_BIT - 1) begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end else begin
                        clk_cnt  <= 16'd0;
                        state    <= S_IDLE;
                        if (rx_sync_1 == 1'b1) begin // Valid stop bit
                            rx_data  <= shift_reg;
                            rx_ready <= 1'b1;
                        end
                    end
                end

                default: state <= S_IDLE;
            endcase
        end
    end
endmodule
