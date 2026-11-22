// fpu_decode: classification of the x87 instructions (P2i Lab FPU, option C).
//
// Input: the 11-bit FOP of the x87 (low 3 bits of the ESC opcode D8h-DFh, then
// the ModR/M byte). Output: what the control unit does with the instruction.
// The register forms include the undocumented aliases that a 387 or a 486
// executes as the named operation on ST(i):
//   D9 D8+i FSTP1, DF D0+i FSTP8, DF D8+i FSTP9 = FSTP ST(i)
//   DD C8+i FXCH4, DF C8+i FXCH7               = FXCH ST(i)
//   DC D0+i FCOM2                              = FCOM ST(i)
//   DC D8+i FCOMP3, DE D0+i FCOMP5             = FCOMP ST(i)
//   DF C0+i FFREEP                             = FFREE ST(i), then pop
// The 387 and 486 run DB E0 (FNENI), DB E1 (FNDISI) and DB E4 (FNSETPM) as
// FNOP. The other reserved encodings are treated as FNOP too, and the reserved
// memory forms do not access memory (as in the 486SX phase of CMD_fpu); what a
// real 486 does with them is not documented.

module fpu_decode (
    input      [10:0] fop,
    output reg [3:0]  cls,       // CLS_* below
    output reg [3:0]  sub,       // operation within the class
    output reg [2:0]  mfmt,      // memory operand format (MF_*); MF_NONE for a register form
    output reg        dest_sti,  // ARITH: the result goes to ST(i) (else ST(0))
    output reg        rev,       // ARITH: reversed operands (a = ST(i) or memory, b = ST(0))
    output reg [1:0]  pops,      // number of pops at the end
    output reg        nowait,    // does not check pending exceptions (FN* control instructions)
    output reg        ctrl       // control instruction: FIP, FDP and FOP keep their values
);

// classes
localparam [3:0] CLS_NOP    = 4'd0;   // FNOP and reserved encodings
localparam [3:0] CLS_ARITH  = 4'd1;   // sub: 0 add, 1 mul, 4 sub, 5 subr, 6 div, 7 divr (the reg field)
localparam [3:0] CLS_CMP    = 4'd2;   // sub: 0 FCOM (signaling), 1 FUCOM (quiet), 2 FTST
localparam [3:0] CLS_LOAD   = 4'd3;   // push from memory (mfmt) or from ST(i) (mfmt = MF_NONE)
localparam [3:0] CLS_CONST  = 4'd4;   // sub: 0 FLD1, 1 FLDL2T, 2 FLDL2E, 3 FLDPI, 4 FLDLG2, 5 FLDLN2, 6 FLDZ
localparam [3:0] CLS_STORE  = 4'd5;   // ST(0) to memory (mfmt) or to ST(i) (mfmt = MF_NONE)
localparam [3:0] CLS_XCH    = 4'd6;   // FXCH ST(i)
localparam [3:0] CLS_FREE   = 4'd7;   // FFREE ST(i) (FFREEP: pops = 1)
localparam [3:0] CLS_UNARY  = 4'd8;   // sub: 0 FCHS, 1 FABS, 2 FXAM, 3 FSQRT, 4 FRNDINT, 5 F2XM1,
                                      //      6 FSIN, 7 FCOS, 8 FSINCOS, 9 FPTAN, 10 FXTRACT
localparam [3:0] CLS_BINARY = 4'd9;   // ST(0) with ST(1); sub: 0 FPREM, 1 FPREM1, 2 FSCALE,
                                      //      3 FYL2X, 4 FYL2XP1, 5 FPATAN
localparam [3:0] CLS_STACK  = 4'd10;  // sub: 0 FINCSTP, 1 FDECSTP
localparam [3:0] CLS_CTRL   = 4'd11;  // sub: 0 FNINIT, 1 FNCLEX, 2 FLDCW, 3 FNSTCW, 4 FNSTSW m16,
                                      //      5 FNSTSW AX, 6 FLDENV, 7 FNSTENV, 8 FRSTOR, 9 FNSAVE

// memory formats
localparam [2:0] MF_NONE = 3'd0;
localparam [2:0] MF_F32  = 3'd1;
localparam [2:0] MF_F64  = 3'd2;
localparam [2:0] MF_F80  = 3'd3;
localparam [2:0] MF_I16  = 3'd4;
localparam [2:0] MF_I32  = 3'd5;
localparam [2:0] MF_I64  = 3'd6;
localparam [2:0] MF_BCD  = 3'd7;

wire [2:0] esc = fop[10:8];
wire [1:0] mo  = fop[7:6];
wire [2:0] rg  = fop[5:3];
wire [2:0] rm  = fop[2:0];
wire       mem = (mo != 2'b11);

always @(*) begin
    cls      = CLS_NOP;
    sub      = 4'd0;
    mfmt     = MF_NONE;
    dest_sti = 1'b0;
    rev      = 1'b0;
    pops     = 2'd0;
    nowait   = 1'b0;
    ctrl     = 1'b0;

    if (mem) begin
        case (esc)
        // D8, DA, DC, DE: arithmetic and compares with a memory operand
        3'd0, 3'd2, 3'd4, 3'd6: begin
            mfmt = (esc == 3'd0) ? MF_F32 : (esc == 3'd2) ? MF_I32 : (esc == 3'd4) ? MF_F64 : MF_I16;
            if (rg == 3'd2 || rg == 3'd3) begin
                cls  = CLS_CMP;            // FCOM, FCOMP, FICOM, FICOMP
                pops = (rg == 3'd3) ? 2'd1 : 2'd0;
            end else begin
                cls = CLS_ARITH;
                sub = { 1'b0, rg };
                rev = (rg == 3'd5) || (rg == 3'd7);
            end
        end
        3'd1: case (rg)                    // D9
            3'd0: begin cls = CLS_LOAD;  mfmt = MF_F32; end
            3'd2: begin cls = CLS_STORE; mfmt = MF_F32; end
            3'd3: begin cls = CLS_STORE; mfmt = MF_F32; pops = 2'd1; end
            3'd4: begin cls = CLS_CTRL;  sub = 4'd6; ctrl = 1'b1; end                 // FLDENV
            3'd5: begin cls = CLS_CTRL;  sub = 4'd2; ctrl = 1'b1; end                 // FLDCW
            3'd6: begin cls = CLS_CTRL;  sub = 4'd7; ctrl = 1'b1; nowait = 1'b1; end  // FNSTENV
            3'd7: begin cls = CLS_CTRL;  sub = 4'd3; ctrl = 1'b1; nowait = 1'b1; end  // FNSTCW
            default: ;
        endcase
        3'd3: case (rg)                    // DB
            3'd0: begin cls = CLS_LOAD;  mfmt = MF_I32; end
            3'd2: begin cls = CLS_STORE; mfmt = MF_I32; end
            3'd3: begin cls = CLS_STORE; mfmt = MF_I32; pops = 2'd1; end
            3'd5: begin cls = CLS_LOAD;  mfmt = MF_F80; end
            3'd7: begin cls = CLS_STORE; mfmt = MF_F80; pops = 2'd1; end
            default: ;
        endcase
        3'd5: case (rg)                    // DD
            3'd0: begin cls = CLS_LOAD;  mfmt = MF_F64; end
            3'd2: begin cls = CLS_STORE; mfmt = MF_F64; end
            3'd3: begin cls = CLS_STORE; mfmt = MF_F64; pops = 2'd1; end
            3'd4: begin cls = CLS_CTRL;  sub = 4'd8; ctrl = 1'b1; end                 // FRSTOR
            3'd6: begin cls = CLS_CTRL;  sub = 4'd9; ctrl = 1'b1; nowait = 1'b1; end  // FNSAVE
            3'd7: begin cls = CLS_CTRL;  sub = 4'd4; ctrl = 1'b1; nowait = 1'b1; end  // FNSTSW m16
            default: ;
        endcase
        default: case (rg)                 // DF
            3'd0: begin cls = CLS_LOAD;  mfmt = MF_I16; end
            3'd2: begin cls = CLS_STORE; mfmt = MF_I16; end
            3'd3: begin cls = CLS_STORE; mfmt = MF_I16; pops = 2'd1; end
            3'd4: begin cls = CLS_LOAD;  mfmt = MF_BCD; end
            3'd5: begin cls = CLS_LOAD;  mfmt = MF_I64; end
            3'd6: begin cls = CLS_STORE; mfmt = MF_BCD; pops = 2'd1; end
            3'd7: begin cls = CLS_STORE; mfmt = MF_I64; pops = 2'd1; end
            default: ;
        endcase
        endcase
    end else begin
        case (esc)
        3'd0: begin                        // D8: ST(0) = ST(0) op ST(i)
            if (rg == 3'd2 || rg == 3'd3) begin
                cls  = CLS_CMP;
                pops = (rg == 3'd3) ? 2'd1 : 2'd0;
            end else begin
                cls = CLS_ARITH;
                sub = { 1'b0, rg };
                rev = (rg == 3'd5) || (rg == 3'd7);
            end
        end
        3'd1: begin                        // D9
            case (rg)
            3'd0: cls = CLS_LOAD;                                   // FLD ST(i)
            3'd1: cls = CLS_XCH;                                    // FXCH ST(i)
            3'd2: ;                                                 // D0 FNOP, D1-D7 reserved
            3'd3: begin cls = CLS_STORE; pops = 2'd1; end           // FSTP1 (alias)
            3'd4: case (rm)
                3'd0: begin cls = CLS_UNARY; sub = 4'd0; end        // FCHS
                3'd1: begin cls = CLS_UNARY; sub = 4'd1; end        // FABS
                3'd4: begin cls = CLS_CMP;   sub = 4'd2; end        // FTST
                3'd5: begin cls = CLS_UNARY; sub = 4'd2; end        // FXAM
                default: ;
            endcase
            3'd5: if (rm != 3'd7) begin cls = CLS_CONST; sub = { 1'b0, rm }; end   // FLD1 ... FLDZ
            3'd6: case (rm)
                3'd0: begin cls = CLS_UNARY;  sub = 4'd5;  end      // F2XM1
                3'd1: begin cls = CLS_BINARY; sub = 4'd3;  pops = 2'd1; end   // FYL2X
                3'd2: begin cls = CLS_UNARY;  sub = 4'd9;  end      // FPTAN
                3'd3: begin cls = CLS_BINARY; sub = 4'd5;  pops = 2'd1; end   // FPATAN
                3'd4: begin cls = CLS_UNARY;  sub = 4'd10; end      // FXTRACT
                3'd5: begin cls = CLS_BINARY; sub = 4'd1;  end      // FPREM1
                3'd6: begin cls = CLS_STACK;  sub = 4'd1;  end      // FDECSTP
                default: begin cls = CLS_STACK; sub = 4'd0; end     // FINCSTP
            endcase
            default: case (rm)
                3'd0: begin cls = CLS_BINARY; sub = 4'd0; end       // FPREM
                3'd1: begin cls = CLS_BINARY; sub = 4'd4; pops = 2'd1; end    // FYL2XP1
                3'd2: begin cls = CLS_UNARY;  sub = 4'd3; end       // FSQRT
                3'd3: begin cls = CLS_UNARY;  sub = 4'd8; end       // FSINCOS
                3'd4: begin cls = CLS_UNARY;  sub = 4'd4; end       // FRNDINT
                3'd5: begin cls = CLS_BINARY; sub = 4'd2; end       // FSCALE
                3'd6: begin cls = CLS_UNARY;  sub = 4'd6; end       // FSIN
                default: begin cls = CLS_UNARY; sub = 4'd7; end     // FCOS
            endcase
            endcase
        end
        3'd2: begin                        // DA
            if (fop[7:0] == 8'hE9) begin cls = CLS_CMP; sub = 4'd1; pops = 2'd2; end   // FUCOMPP
        end
        3'd3: begin                        // DB
            case (fop[7:0])
            8'hE0, 8'hE1, 8'hE4: begin nowait = 1'b1; ctrl = 1'b1; end      // FNENI, FNDISI, FNSETPM: FNOP
            8'hE2: begin cls = CLS_CTRL; sub = 4'd1; nowait = 1'b1; ctrl = 1'b1; end   // FNCLEX
            8'hE3: begin cls = CLS_CTRL; sub = 4'd0; nowait = 1'b1; ctrl = 1'b1; end   // FNINIT
            default: ;
            endcase
        end
        3'd4, 3'd6: begin                  // DC: ST(i) = ST(i) op ST(0); DE: the same, then pop
            if (rg == 3'd2) begin
                // DC D0+i FCOM2 = FCOM; DE D0+i FCOMP5 = FCOMP
                cls  = CLS_CMP;
                pops = (esc == 3'd6) ? 2'd1 : 2'd0;
            end else if (rg == 3'd3) begin
                if (esc == 3'd4) begin cls = CLS_CMP; pops = 2'd1; end            // DC D8+i FCOMP3
                else if (rm == 3'd1) begin cls = CLS_CMP; pops = 2'd2; end        // DE D9 FCOMPP
            end else begin
                cls      = CLS_ARITH;
                sub      = { 1'b0, rg };
                rev      = (rg == 3'd5) || (rg == 3'd7);
                dest_sti = 1'b1;
                pops     = (esc == 3'd6) ? 2'd1 : 2'd0;
            end
        end
        3'd5: begin                        // DD
            case (rg)
            3'd0: cls = CLS_FREE;                                   // FFREE ST(i)
            3'd1: cls = CLS_XCH;                                    // FXCH4 (alias)
            3'd2: cls = CLS_STORE;                                  // FST ST(i)
            3'd3: begin cls = CLS_STORE; pops = 2'd1; end           // FSTP ST(i)
            3'd4: begin cls = CLS_CMP; sub = 4'd1; end              // FUCOM ST(i)
            3'd5: begin cls = CLS_CMP; sub = 4'd1; pops = 2'd1; end // FUCOMP ST(i)
            default: ;
            endcase
        end
        default: begin                     // DF
            case (rg)
            3'd0: begin cls = CLS_FREE; pops = 2'd1; end            // FFREEP (undocumented)
            3'd1: cls = CLS_XCH;                                    // FXCH7 (alias)
            3'd2, 3'd3: begin cls = CLS_STORE; pops = 2'd1; end     // FSTP8, FSTP9 (aliases)
            3'd4: if (rm == 3'd0) begin cls = CLS_CTRL; sub = 4'd5; nowait = 1'b1; ctrl = 1'b1; end  // FNSTSW AX
            default: ;
            endcase
        end
        endcase
    end
end

endmodule
