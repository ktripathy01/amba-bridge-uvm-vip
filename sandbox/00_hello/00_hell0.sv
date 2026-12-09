module hello;
  logic clk = 1'b0;
  int   cycles = 0;

  always #5ns clk = ~clk;              // toggle every 5 ns: a 10 ns period

  always @(posedge clk) begin
    cycles++;
    if (cycles == 3) begin
      $display("Hello from SystemVerilog after %0d clock edges at %0d ns", cycles, $time);
      $finish;
    end
  end
endmodule