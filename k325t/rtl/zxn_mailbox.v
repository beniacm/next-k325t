//`default_nettype none
// zxn_mailbox.v (next-k325t) -- frames from the Linux module into the Next-compatible core.
//
// Slot RAM, slot toggles and the byte pipeline are those of x16_mailbox.v (x16-k325t, same authors,
// GPL-3.0): rk_bridge command 0x90 CORE_PUT writes a frame (<= 2047 bytes) into one of two 2 KB slots
// of a dual-clock block RAM (clkbr side); the machine side (CLK_28 here) parses a full slot byte by
// byte and frees it.  Send only while STATUS 61 (slots free) > 0.
//
// Frame = sub-command byte + payload (doc/bridge-zxn.md):
//   02 KEYS   PS/2 set-2 scancode bytes (with E0 / F0 prefixes) -> the PS/2 keyboard device; waits
//             while its FIFO is full (the slot stays occupied)
//   03 MOUSE  groups of 4 bytes: buttons (b0 left, b1 right, b2 middle), dx, dy (two's complement,
//             PS/2 sense: up > 0), dz (low 4 bits, two's complement) -> one mouse packet per group
//   05 PADS   present mask, then 2 x 2 bytes little endian, bits 0..11 = R L D U B C A START Y Z X MODE
//             (the core's joystick order, 1 = pressed) -> joy_left / joy_right (levels)
//   06 DIAG   one byte: b0 = HDMI audio DC blocker bypassed (diagnosis; 0 after configuration)
//   other     ignored (counted in dropped)
module zxn_mailbox (
    input  wire        clkbr,
    input  wire        rx_we,
    input  wire [10:0] rx_waddr,
    input  wire  [7:0] rx_wdata,
    input  wire        rx_push,
    input  wire [10:0] rx_len,
    output reg   [3:0] rx_free = 4'd2,

    input  wire        clk,
    output reg         kbd_valid = 1'b0,
    output reg   [7:0] kbd_byte = 8'd0,
    input  wire        kbd_full,
    output reg         mse_valid = 1'b0,
    output reg   [2:0] mse_buttons = 3'd0,
    output reg   [7:0] mse_dx = 8'd0,
    output reg   [7:0] mse_dy = 8'd0,
    output reg   [3:0] mse_dz = 4'd0,
    output reg  [11:0] joy_left = 12'd0,
    output reg  [11:0] joy_right = 12'd0,
    output reg   [7:0] diag = 8'd0,
    output reg   [7:0] frames = 8'd0,
    output reg   [7:0] dropped = 8'd0);

    (* ram_style = "block" *) reg [7:0] mem [0:4095];
    reg        wslot = 1'b0;
    always @(posedge clkbr) if (rx_we) mem[{wslot, rx_waddr}] <= rx_wdata;

    reg  [1:0] full_tgl = 2'b00;
    reg [10:0] len0 = 11'd0, len1 = 11'd0;
    reg  [1:0] free_tgl = 2'b00;
    (* ASYNC_REG = "TRUE" *) reg [1:0] free_s1 = 2'b00, free_s2 = 2'b00;
    always @(posedge clkbr) begin
        free_s1 <= free_tgl; free_s2 <= free_s1;
        if (rx_push && rx_free != 4'd0) begin
            full_tgl[wslot] <= !full_tgl[wslot];
            if (wslot) len1 <= rx_len; else len0 <= rx_len;
            wslot <= !wslot;
        end
        rx_free <= 4'd2 - {3'd0, (full_tgl[0] != free_s2[0])} - {3'd0, (full_tgl[1] != free_s2[1])}
                        - {3'd0, (rx_push && rx_free != 4'd0)};
    end

    (* ASYNC_REG = "TRUE" *) reg [1:0] full_s1 = 2'b00, full_s2 = 2'b00;
    reg        rslot = 1'b0;
    reg        busy = 1'b0;
    reg [10:0] ridx = 11'd0, rlen = 11'd0;
    reg  [7:0] q = 8'd0;
    reg        q_ok = 1'b0;
    reg  [7:0] sub = 8'd0;
    reg  [3:0] hdr = 4'd0;
    reg  [7:0] lo = 8'd0;
    reg  [7:0] m0 = 8'd0, m1 = 8'd0, m2 = 8'd0;
    // a key byte waits while the keyboard FIFO is full; kbd_valid of the clock before is not yet
    // counted in kbd_full, so wait one clock after each byte as well
    wire       stall = q_ok && ridx != 11'd1 && sub == 8'h02 && (kbd_full || kbd_valid);

    always @(posedge clk) begin
        full_s1 <= full_tgl; full_s2 <= full_s1;
        kbd_valid <= 1'b0; mse_valid <= 1'b0;
        if (!busy) begin
            q_ok <= 1'b0;
            if (full_s2[rslot] != free_tgl[rslot]) begin
                busy <= 1'b1; ridx <= 11'd0; rlen <= rslot ? len1 : len0; hdr <= 4'd0;
            end
        end else if (!stall) begin
            q    <= mem[{rslot, ridx}];
            q_ok <= (ridx < rlen);
            if (ridx < rlen) ridx <= ridx + 11'd1;
            if (q_ok) begin
                if (ridx == 11'd1) begin
                    sub <= q; frames <= frames + 8'd1; hdr <= 4'd0;
                    if (q != 8'h02 && q != 8'h03 && q != 8'h05 && q != 8'h06) dropped <= dropped + 8'd1;
                end else case (sub)
                    8'h02: begin kbd_valid <= 1'b1; kbd_byte <= q; end
                    8'h03: begin
                               hdr <= (hdr == 4'd3) ? 4'd0 : hdr + 4'd1;
                               case (hdr)
                                   4'd0: m0 <= q;
                                   4'd1: m1 <= q;
                                   4'd2: m2 <= q;
                                   default: begin
                                       mse_buttons <= m0[2:0]; mse_dx <= m1; mse_dy <= m2; mse_dz <= q[3:0];
                                       mse_valid <= 1'b1;
                                   end
                               endcase
                           end
                    8'h05: begin
                               hdr <= hdr + 4'd1;
                               case (hdr)
                                   4'd1, 4'd3: lo <= q;
                                   4'd2: joy_left  <= {q[3:0], lo};
                                   4'd4: joy_right <= {q[3:0], lo};
                                   default: ;          // 0: present mask (pads absent send zeros)
                               endcase
                           end
                    8'h06: begin
                               if (hdr == 4'd0) diag <= q;
                               hdr <= 4'd1;
                           end
                    default: ;
                endcase
            end
            if (!q_ok && ridx >= rlen) begin
                busy <= 1'b0; free_tgl[rslot] <= !free_tgl[rslot]; rslot <= !rslot;
            end
        end
    end
endmodule
