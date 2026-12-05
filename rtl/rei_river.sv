// REI River: an original, in-order, RV32I-subset research core.
// Unified little-endian word bus. Requests complete on valid && ready.
module rei_river #(parameter [31:0] RESET_PC = 32'h0) (
    input wire clk, reset,
    output reg mem_valid, output reg [31:0] mem_addr, mem_wdata,
    output reg [3:0] mem_wstrb, input wire mem_ready,
    input wire [31:0] mem_rdata,
    output reg halted, output reg [3:0] halt_cause,
    output reg retire_valid, output reg [31:0] retire_pc, retire_insn,
    output reg retire_rd_we, output reg [4:0] retire_rd,
    output reg [31:0] retire_wdata
);
    localparam FETCH=2'd0, EXEC=2'd1, MEMORY=2'd2, STOP=2'd3;
    reg [1:0] state;
    reg [31:0] pc, insn;
    reg [31:0] x [0:31];
    reg [31:0] pending_addr, pending_data;
    reg [3:0] pending_strb;
    reg [2:0] pending_kind;
    reg pending_load;
    integer i;

    wire [4:0] rd=insn[11:7], rs1=insn[19:15], rs2=insn[24:20];
    wire [2:0] f3=insn[14:12];
    wire [6:0] f7=insn[31:25], op=insn[6:0];
    wire [31:0] a=rs1==0?32'b0:x[rs1], b=rs2==0?32'b0:x[rs2];
    wire [31:0] imm_i={{20{insn[31]}},insn[31:20]};
    wire [31:0] imm_s={{20{insn[31]}},insn[31:25],insn[11:7]};
    wire [31:0] imm_b={{19{insn[31]}},insn[31],insn[7],insn[30:25],insn[11:8],1'b0};
    wire [31:0] imm_j={{11{insn[31]}},insn[31],insn[19:12],insn[20],insn[30:21],1'b0};
    wire [31:0] imm_u={insn[31:12],12'b0};
    wire [31:0] rhs=op==7'h13 ? imm_i : b;
    reg [31:0] result, next_pc, addr, data, load_value;
    reg [3:0] strb, cause;
    reg write_rd, taken, access_mem, is_load;
    wire [31:0] lane=mem_rdata >> {pending_addr[1:0],3'b000};

    always @* begin
        case (pending_kind)
            3'd0: load_value={{24{lane[7]}},lane[7:0]};
            3'd1: load_value={{16{lane[15]}},lane[15:0]};
            3'd2: load_value=lane;
            3'd4: load_value={24'b0,lane[7:0]};
            3'd5: load_value={16'b0,lane[15:0]};
            default: load_value=0;
        endcase
    end

    always @* begin
        mem_valid=0; mem_addr=0; mem_wstrb=0; mem_wdata=0;
        if (!reset && state==FETCH && pc[1:0]==0) begin
            mem_valid=1; mem_addr=pc;
        end else if (!reset && state==MEMORY) begin
            mem_valid=1; mem_addr={pending_addr[31:2],2'b00};
            mem_wstrb=pending_strb; mem_wdata=pending_data;
        end
    end

    // Halt codes are board-independent debug outputs, not privileged CSRs.
    always @* begin
        result=0; next_pc=pc+32'd4; write_rd=0; taken=0; cause=0;
        access_mem=0; is_load=0; addr=0; strb=0; data=0;
        case (op)
            7'h37: begin write_rd=1; result=imm_u; end
            7'h17: begin write_rd=1; result=pc+imm_u; end
            7'h6f: begin write_rd=1; result=next_pc; next_pc=pc+imm_j; end
            7'h67: begin
                write_rd=1; result=next_pc; next_pc=(a+imm_i)&32'hfffffffe;
                if (f3!=0) cause=2;
            end
            7'h63: begin
                case (f3)
                    0: taken=a==b;
                    1: taken=a!=b;
                    4: taken=$signed(a)<$signed(b);
                    5: taken=$signed(a)>=$signed(b);
                    6: taken=a<b;
                    7: taken=a>=b;
                    default: cause=2;
                endcase
                if (taken) next_pc=pc+imm_b;
            end
            7'h13,7'h33: begin
                write_rd=1;
                if (op==7'h33 && f7!=0 && !(f7==7'h20 && (f3==0 || f3==5))) cause=2;
                if (op==7'h13 && ((f3==1 && f7!=0) || (f3==5 && f7!=0 && f7!=7'h20))) cause=2;
                case (f3)
                    0: result=(op==7'h33 && f7==7'h20)?a-rhs:a+rhs;
                    1: result=a<<rhs[4:0];
                    2: result={31'b0,$signed(a)<$signed(rhs)};
                    3: result={31'b0,a<rhs};
                    4: result=a^rhs;
                    5: begin
                        if (f7==7'h20) result=$signed(a)>>>rhs[4:0];
                        else result=a>>rhs[4:0];
                    end
                    6: result=a|rhs;
                    7: result=a&rhs;
                    default: cause=2;
                endcase
            end
            7'h03,7'h23: begin
                access_mem=1; is_load=op==7'h03; addr=a+(is_load?imm_i:imm_s);
                if (is_load) begin
                    case (f3)
                        0,4: begin end
                        1,5: if (addr[0]) cause=4;
                        2: if (addr[1:0]!=0) cause=4;
                        default: cause=2;
                    endcase
                end else begin
                    data=b << {addr[1:0],3'b000};
                    case (f3)
                        0: strb=4'b0001<<addr[1:0];
                        1: begin strb=4'b0011<<addr[1:0]; if (addr[0]) cause=5; end
                        2: begin strb=4'b1111; if (addr[1:0]!=0) cause=5; end
                        default: cause=2;
                    endcase
                end
            end
            7'h0f: if (f3!=0) cause=2; // FENCE: transactions already complete in order.
            7'h73: begin
                if (insn==32'h00100073) cause=3;      // EBREAK
                else if (insn==32'h00000073) cause=6; // ECALL
                else cause=2;
            end
            default: cause=2;
        endcase
        if (cause==0 && next_pc[1:0]!=0) cause=1;
    end

    task automatic commit_insn(input [31:0] dest_pc, input do_write, input [31:0] value);
        begin
            retire_valid<=1; retire_pc<=pc; retire_insn<=insn;
            retire_rd_we<=do_write && rd!=0;
            retire_rd<=(do_write && rd!=0)?rd:5'b0;
            retire_wdata<=(do_write && rd!=0)?value:32'b0;
            if (do_write && rd!=0) x[rd]<=value;
            pc<=dest_pc; state<=FETCH;
        end
    endtask

    always @(posedge clk) begin
        if (reset) begin
            state<=FETCH; pc<=RESET_PC; insn<=0;
            pending_addr<=0; pending_data<=0; pending_strb<=0;
            pending_kind<=0; pending_load<=0;
            halted<=0; halt_cause<=0; retire_valid<=0; retire_pc<=0;
            retire_insn<=0; retire_rd_we<=0; retire_rd<=0; retire_wdata<=0;
            for (i=0;i<32;i=i+1) x[i]<=0;
        end else begin
            retire_valid<=0;
            case (state)
                FETCH: if (pc[1:0]!=0) begin
                    halted<=1; halt_cause<=1; state<=STOP;
                end else if (mem_ready) begin insn<=mem_rdata; state<=EXEC; end
                EXEC: if (cause!=0) begin
                    halted<=1; halt_cause<=cause; state<=STOP;
                end else if (access_mem) begin
                    pending_addr<=addr; pending_data<=data; pending_strb<=strb;
                    pending_kind<=f3; pending_load<=is_load; state<=MEMORY;
                end else commit_insn(next_pc, write_rd, result);
                MEMORY: if (mem_ready) commit_insn(pc+32'd4, pending_load, load_value);
                default: begin end
            endcase
        end
    end
endmodule
