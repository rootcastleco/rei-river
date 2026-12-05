module tb;
    reg clk=0, reset=1;
    always #5 clk=~clk;
    wire valid, halted, retire, rd_we;
    wire [31:0] addr, wdata, pc, insn, result;
    wire [3:0] strb, cause;
    wire [4:0] rd;
    reg [31:0] mem [0:1023];
    integer cycles=0, seed, wait_cycles;
    integer stalls=0;
    reg held=0;
    reg [67:0] held_payload;
    reg [4095:0] image;
    wire ready=valid && ((cycles+seed)%wait_cycles==0);
    wire [31:0] rdata=mem[addr[11:2]];

    rei_river dut(.clk(clk),.reset(reset),.mem_valid(valid),.mem_addr(addr),
      .mem_wdata(wdata),.mem_wstrb(strb),.mem_ready(ready),.mem_rdata(rdata),
      .halted(halted),.halt_cause(cause),.retire_valid(retire),.retire_pc(pc),
      .retire_insn(insn),.retire_rd_we(rd_we),.retire_rd(rd),.retire_wdata(result));

    initial begin
        if (!$value$plusargs("image=%s",image)) $fatal(1,"missing image");
        if (!$value$plusargs("seed=%d",seed)) seed=0;
        if (!$value$plusargs("period=%d",wait_cycles)) wait_cycles=1;
        $readmemh(image,mem);
        repeat(3) @(negedge clk);
        reset=0;
    end

    always @(posedge clk) if (!reset) begin
        cycles<=cycles+1;
        if (cycles>=12000) $fatal(1,"cycle budget exceeded");
        if (held && (!valid || {addr,wdata,strb}!==held_payload))
            $fatal(1,"changed request during backpressure");
        held<=valid && !ready;
        if (valid && !ready) begin
            held_payload<={addr,wdata,strb}; stalls<=stalls+1;
        end
        if (valid && (addr[31:12]!=0 || addr[1:0]!=0))
            $fatal(1,"bus address outside test RAM");
        if (ready && strb!=0) begin
            $display("STORE %08h %01h %08h",addr,strb,wdata);
            if (strb[0]) mem[addr[11:2]][7:0]<=wdata[7:0];
            if (strb[1]) mem[addr[11:2]][15:8]<=wdata[15:8];
            if (strb[2]) mem[addr[11:2]][23:16]<=wdata[23:16];
            if (strb[3]) mem[addr[11:2]][31:24]<=wdata[31:24];
        end
        if (retire) $display("RET %08h %08h %01d %02d %08h",pc,insn,rd_we,rd,result);
        if (halted) begin
            if (valid) $fatal(1,"request while halted");
            $display("HALT %01d %0d",cause,stalls);
            $finish;
        end
    end
endmodule
