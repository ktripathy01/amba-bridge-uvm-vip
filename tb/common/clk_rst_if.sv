interface clk_rst_if;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    always #5ns clk = ~clk;

    task automatic release_reset();
    endtask

    task automatic apply_reset(int cycles);
        #($urandom_range(1, 9) * 1ns);
        rst_n = 1'b0;
        wait_cycles(cycles);
        rst_n <= 1'b1;
    endtask

    task automatic wait_cycles(int n = 1);
        repeat (n) @(posedge clk);
    endtask
endinterface
