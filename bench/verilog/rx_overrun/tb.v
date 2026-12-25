// Standalone reproducer: 17 characters arrive with nobody reading, one more than the 16-byte
// receive FIFO holds. PC16550D section 8.4 (LSR bit 1, FIFO mode): the overrun character in the
// shift register "is overwritten, but it is not transferred to the FIFO". So OE is set and the
// FIFO still holds the first 16 characters. Characters are driven on srx_pad_i and read back
// over WISHBONE (8-bit bus option).
`timescale 1ns/1ps

module tb;
  reg clk = 0, rst = 1;
  always #8 clk = ~clk;

  reg [2:0] adr = 0; reg [7:0] dat = 0; reg cyc = 0, we = 0, srx = 1;
  wire [7:0] q; wire ack;
  uart_top dut(.wb_clk_i(clk), .wb_rst_i(rst), .wb_adr_i(adr), .wb_dat_i(dat), .wb_dat_o(q),
               .wb_we_i(we), .wb_stb_i(cyc), .wb_cyc_i(cyc), .wb_sel_i(4'b1), .wb_ack_o(ack),
               .int_o(), .stx_pad_o(), .srx_pad_i(srx), .rts_pad_o(), .cts_pad_i(1'b1),
               .dtr_pad_o(), .dsr_pad_i(1'b1), .ri_pad_i(1'b1), .dcd_pad_i(1'b1));

  task wbw(input [2:0] a, input [7:0] d);   // one WISHBONE write
    begin
      @(posedge clk); adr <= a; dat <= d; we <= 1; cyc <= 1;
      @(posedge clk); while (!ack) @(posedge clk);
      cyc <= 0; we <= 0;
      repeat (3) @(posedge clk);
    end
  endtask
  task wbr(input [2:0] a, output [7:0] d);  // one WISHBONE read
    begin
      @(posedge clk); adr <= a; we <= 0; cyc <= 1;
      @(posedge clk); while (!ack) @(posedge clk);
      d = q; cyc <= 0;
      repeat (3) @(posedge clk);
    end
  endtask

  // one character on srx_pad_i at 64 clocks a bit: 8 data bits, a parity bit if par < 2, 1 stop
  task char(input [7:0] v, input integer par);
    integer k;
    begin
      srx = 0; repeat (64) @(posedge clk);
      for (k = 0; k < 8; k = k + 1) begin srx = v[k]; repeat (64) @(posedge clk); end
      if (par < 2) begin srx = par; repeat (64) @(posedge clk); end
      srx = 1; repeat (64) @(posedge clk);
    end
  endtask

  task setup(input [7:0] lcr);              // divisor 4, FIFO on and cleared
    begin
      wbw(3, 8'h80 | lcr); wbw(0, 4); wbw(1, 0); wbw(3, lcr); wbw(2, 8'h07);
    end
  endtask

  integer i, bad;
  reg [7:0] lsr, v, e;
  initial begin
    repeat (4) @(posedge clk); rst <= 0;
    setup(8'h03);                                        // 8N1
    for (i = 0; i < 17; i = i + 1) char(8'h30 + i, 2);   // 30..40
    repeat (200) @(posedge clk);
    wbr(5, lsr);
    $display("17 characters 30..40 into the 16-byte FIFO: OE %0d", lsr[1]);
    bad = 0;
    for (i = 0; i < 16; i = i + 1) begin
      wbr(0, v); e = 8'h30 + i;
      if (v != e) bad = bad + 1;
      if (i == 0 || v != e) $display("  character %0d read %h, expected %h", i, v, e);
    end
    $display("%0d of 16 characters wrong%0s", bad, bad ? "  OVERWRITTEN" : "");
    $finish;
  end
endmodule
