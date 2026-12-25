// Standalone reproducer: three characters with parity errors arrive back to back, then are
// read one at a time, LSR before each RBR. PC16550D section 8.4 (LSR bits 2-4, FIFO mode):
// the error "is revealed to the CPU when its associated character is at the top of the FIFO".
// So PE should read 1 for each of the three. The same goes for FE with three bad stop bits.
// Characters are driven on srx_pad_i and read back over WISHBONE (8-bit bus option).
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

  // one character with a stop bit of 0 (framing error), then idle
  task badstop(input [7:0] v);
    integer k;
    begin
      srx = 0; repeat (64) @(posedge clk);
      for (k = 0; k < 8; k = k + 1) begin srx = v[k]; repeat (64) @(posedge clk); end
      srx = 0; repeat (64) @(posedge clk);
      srx = 1; repeat (128) @(posedge clk);
    end
  endtask

  integer i, n;
  reg [7:0] lsr, v;
  initial begin
    repeat (4) @(posedge clk); rst <= 0;
    setup(8'h1B);                                        // 8E1
    char(8'h01, 0); char(8'h03, 1); char(8'h07, 0);      // all three with odd parity
    repeat (200) @(posedge clk);
    n = 0;
    for (i = 0; i < 3; i = i + 1) begin
      wbr(5, lsr); wbr(0, v); n = n + lsr[2];
      $display("  character %h: LSR %h, PE %0d", v, lsr, lsr[2]);
    end
    $display("parity: PE on %0d of 3 bad characters%0s", n, n == 3 ? "" : "  MISSED");
    setup(8'h03);                                        // 8N1
    badstop(8'h11); badstop(8'h22); badstop(8'h33);
    repeat (200) @(posedge clk);
    n = 0;
    for (i = 0; i < 3; i = i + 1) begin
      wbr(5, lsr); wbr(0, v); n = n + lsr[3];
      $display("  character %h: LSR %h, FE %0d", v, lsr, lsr[3]);
    end
    $display("framing: FE on %0d of 3 bad characters%0s", n, n == 3 ? "" : "  MISSED");
    $finish;
  end
endmodule
