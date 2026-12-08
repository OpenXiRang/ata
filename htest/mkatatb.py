"""ata behavior testbench: verifies IDENTIFY, READ/WRITE sectors, LBA48 EXT, SRST, and nIEN IRQ masking."""
import json
import pathlib
import sys

out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
out.mkdir(parents=True, exist_ok=True)
cfg = json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}
label = cfg.get("label", "")
k = cfg.get("knobs") or {}
words = int(k.get("words", 64))
lba48 = bool(k.get("lba48", False))

txt = f'''package Ata{label}Tb;

import ConfigReg::*;
import RegIf::*;
import Ata::*;

(* synthesize *)
module mkAta{label}Tb(Empty);
  AtaIfc#(8, 32, {words}) dut <- mkAta(AtaCfg {{ lba48: {str(lba48).title()} }});
  Reg#(Bit#(12)) cyc <- mkConfigReg(0);
  Reg#(Bool) bad <- mkReg(False);

  rule tick;
    cyc <= cyc + 1;
    if (cyc > 1000) begin $display("TIMEOUT"); $finish(1); end
  endrule

  rule step (cyc >= 2 && cyc[0] == 0);
    Bool failNow = False;
    case (cyc >> 1)
      1: begin
        let x <- dut.regs.access(RegReq {{ addr: 8'hF4, write: False, wdata: 0, wstrb: 4'hF }});
        if (x.rdata != 32'h0600_004E) begin $display("FAIL arch_id=%08h", x.rdata); failNow = True; end
      end
      2: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h1C, write: True, wdata: 32'hEC, wstrb: 4'hF }});
      end
      4: begin
        let x <- dut.regs.access(RegReq {{ addr: 8'h28, write: False, wdata: 0, wstrb: 4'hF }});
        if (x.rdata != 32'h4154_4131 || !dut.irq) begin $display("FAIL IDENTIFY=%08h", x.rdata); failNow = True; end
      end
      5: begin
        // Mask IRQ with nIEN
        let _ <- dut.regs.access(RegReq {{ addr: 8'h24, write: True, wdata: 32'h2, wstrb: 4'hF }});
      end
      6: begin
        if (dut.irq) begin $display("FAIL nIEN failed to mask"); failNow = True; end
        let _ <- dut.regs.access(RegReq {{ addr: 8'h24, write: True, wdata: 32'h0, wstrb: 4'hF }});
      end
      7: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h38, write: True, wdata: 32'h1, wstrb: 4'hF }});
      end
      8: begin
        if (dut.irq) begin $display("FAIL irq_clr"); failNow = True; end
        let _ <- dut.regs.access(RegReq {{ addr: 8'h0C, write: True, wdata: 32'd9, wstrb: 4'hF }});
      end
      9: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h00, write: True, wdata: 32'h5A5A_1234, wstrb: 4'hF }});
      end
      10: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h1C, write: True, wdata: {0x34 if lba48 else 0x30}, wstrb: 4'hF }});
      end
      12: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h1C, write: True, wdata: {0x24 if lba48 else 0x20}, wstrb: 4'hF }});
      end
      14: begin
        let d <- dut.regs.access(RegReq {{ addr: 8'h28, write: False, wdata: 0, wstrb: 4'hF }});
        if (d.rdata != 32'h5A5A_1234) begin $display("FAIL R/W=%08h", d.rdata); failNow = True; end
      end
      15: begin
        // Verify SRST resets status and clears pending irq
        let _ <- dut.regs.access(RegReq {{ addr: 8'h24, write: True, wdata: 32'h4, wstrb: 4'hF }});
      end
      17: begin
        let d <- dut.regs.access(RegReq {{ addr: 8'h20, write: False, wdata: 0, wstrb: 4'hF }});
        if (d.rdata != 32'h50 || dut.irq) begin $display("FAIL SRST sts=%08h", d.rdata); failNow = True; end
        if (bad || failNow) $finish(1);
        $display("PASS ata");
        $finish(0);
      end
    endcase
    if (failNow) bad <= True;
  endrule
endmodule
endpackage
'''
(out / f"Ata{label}Tb.bsv").write_text(txt, encoding="utf-8")
