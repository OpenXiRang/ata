package Ata;

import Vector::*;
import ConfigReg::*;
import RegIf::*;
import AtaRegs::*;

typedef struct {
  Bool lba48;
} AtaCfg;

interface AtaIfc#(numeric type aw, numeric type dw, numeric type words);
  interface RegIf#(aw, dw) regs;
  (* always_ready *) method Bool irq;
endinterface

module mkAta#(AtaCfg cfg)(AtaIfc#(aw, dw, words))
    provisos (Mul#(TDiv#(dw, 8), 8, dw), Add#(_a, 8, aw),
              Add#(_w0, 1, dw), Add#(_w1, 8, dw), Add#(_w2, 24, dw), Add#(_w3, 32, dw),
              Add#(_idx, TLog#(words), 32));

  AtaRegsIfc#(aw, dw) r <- mkAtaRegs(AtaRegsCfg { lba48: cfg.lba48 });

  Integer nWords = valueOf(words);
  Vector#(words, Reg#(Bit#(32))) disk <- replicateM(mkConfigReg(0));

  Reg#(Bit#(8))  stsR    <- mkConfigReg(8'h50); // DRDY | DSC
  Reg#(Bit#(8))  errR    <- mkConfigReg(0);
  Reg#(Bit#(32)) doutR   <- mkConfigReg(0);
  Reg#(Bool)     irqR[2] <- mkCReg(2, False);

  Reg#(Bool)     cmdPend[2] <- mkCReg(2, False);
  Reg#(Bit#(8))  cmdOp[2]   <- mkCReg(2, 0);
  Reg#(Bool)     srstPend[2] <- mkCReg(2, False);

  (* no_implicit_conditions, fire_when_enabled *)
  rule drive_regs;
    Bit#(16) nw = fromInteger(nWords);
    r.arch_id_in(32'h0600_004E);
    r.cap_in({ 15'b0, pack(cfg.lba48), nw });
    r.version_in(32'h0001_0000);
    r.status_in({ 24'b0, stsR });
    r.err_reg_in({ 24'b0, errR });
    r.data_out_in(doutR);
    r.irq_sts_in({ 31'b0, pack(irqR[0]) });
  endrule

  rule step_core;
    if (srstPend[0]) begin
      srstPend[0] <= False;
      if (r.devctl_srst == 1'b1) begin
        stsR    <= 8'h50;
        errR    <= 8'h01;
        doutR   <= 32'h0000_0101;
        irqR[0] <= False;
      end
    end else if (cmdPend[0]) begin
      cmdPend[0] <= False;
      Bit#(8) op = cmdOp[0];
      Bit#(48) lbaFull = cfg.lba48
        ? { r.lba_hi, r.lba2, r.lba1, r.lba0 }
        : { 20'b0, r.dev_head[3:0], r.lba2, r.lba1, r.lba0 };
      Bit#(TLog#(words)) idx = truncate(lbaFull[31:0]);
      Bool ok = (lbaFull < zeroExtend(Bit#(32)'(fromInteger(nWords)))) && (r.seccnt != 0 || r.feat == 0);
      case (op)
        8'hEC: begin
          doutR <= 32'h4154_4131; // "ATA1"
          stsR  <= 8'h58; // DRDY | DSC | DRQ
          errR  <= 8'h00;
        end
        8'hE7: begin
          stsR <= 8'h50;
          errR <= 8'h00;
        end
        8'h20, 8'h24: begin
          Bool extOk = (op == 8'h20) || cfg.lba48;
          if (extOk && ok) begin
            doutR <= disk[idx];
            stsR  <= 8'h58;
            errR  <= 8'h00;
          end else begin
            stsR <= 8'h51; // ERR
            errR <= 8'h04; // ABRT
          end
        end
        8'h30, 8'h34: begin
          Bool extOk = (op == 8'h30) || cfg.lba48;
          if (extOk && ok) begin
            disk[idx] <= r.data_in;
            stsR      <= 8'h50;
            errR      <= 8'h00;
          end else begin
            stsR <= 8'h51;
            errR <= 8'h04;
          end
        end
        default: begin
          stsR <= 8'h51;
          errR <= 8'h04;
        end
      endcase
      irqR[0] <= True;
    end
  endrule

  rule catch_sw;
    if (r.irq_clr_wr && r.irq_clr_wr_val[0] == 1'b1) irqR[1] <= False;
    if (r.devctl_srst_wr) srstPend[1] <= True;
    if (r.cmd_wr) begin
      cmdPend[1] <= True;
      cmdOp[1]   <= truncate(r.cmd_wr_val);
    end
  endrule

  interface regs = r.regs;
  method Bool irq = irqR[0] && (r.devctl_nien == 1'b0);
endmodule

endpackage
