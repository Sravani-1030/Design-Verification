// Code your testbench here
// or browse Example
class transaction;
  bit newd;
  rand bit op;
  rand bit [7:0]din;
  rand bit [6:0]addr;
  bit [7:0] dout;
  bit done;
  bit busy;
  bit ack_err;
  
  constraint rd_wr_c  {op dist {1 :/ 50 ,  0 :/ 50};}
  constraint add { addr > 1; addr < 5; din > 1; din < 10;}
  
  
  function transaction copy();
    copy = new();
    copy.newd = this.newd;
    copy.op =  this.op;
    copy.addr = this.addr;
    copy.din = this.din;  
    copy.dout = this.dout; 
    copy.done = this.done;
    copy.busy = this.busy;
    copy.ack_err = this.ack_err;
  endfunction
endclass


class generator;
  transaction t;
  event done;
  event drvnext;
  event sconext;
  mailbox #(transaction) mbxgd;
  mailbox #(transaction) mbxgs;
  int count = 0;
  function new( mailbox #(transaction) mbxgd,  mailbox #(transaction) mbxgs);
    this.mbxgd = mbxgd;   
    this.mbxgs = mbxgs;
    t =new();
  endfunction
  
  task run();
  repeat (count) begin 
    assert(t.randomize()) else $error("Randomization failed");
    $display("Generated data is %0d, %0d, %0d", t.op, t.addr, t.din);
  mbxgd.put(t.copy());
      @(drvnext);
  mbxgs.put(t.copy());
        @(sconext);
  end
  
  ->done;
    
  endtask
endclass
 
interface dut_if;
  logic clk;
  logic reset;
  logic newd;
  logic op;
  logic [7:0]din;
  logic [7:0]dout;
  logic [6:0]addr;
  logic busy;
  logic ack_err;
  logic done;
endinterface

class driver;

 transaction t;
 mailbox #(transaction) mbxgd;
  virtual dut_if i2c;
  event drvnext;
  
  function new( mailbox #(transaction) mbxgd);
    this.mbxgd = mbxgd; 
    t =new();
  endfunction
  

  
  task reset();
  	i2c.reset <= 1'b1;
    i2c.newd <= 1'b0;
    i2c.din <= 8'b0;
    i2c.addr <= 7'b0;
    i2c.op <= 1'b0;
    repeat(10)@(posedge i2c.clk);
    i2c.reset <= 1'b0;
    $display("-------------Reset is done------------"); 
  endtask
  
  
  task write();
    i2c.reset = 0;
    i2c.newd <= 1;
    i2c.op <= 1'b0;
    i2c.addr <= t.addr;
    i2c.din = t.din;
    repeat (5) @(posedge i2c.clk);
    i2c.newd = 1'b0;
    @(posedge i2c.done);
     i2c.newd = 1'b0;
    $display("Driver Writing operation is done with data %0d, %0d, %0d", i2c.op, i2c.din, i2c.addr);    
  endtask
  
  task read();
    i2c.reset = 0;
    i2c.newd <= 1'b1;
    i2c.op <= 1'b1;
    i2c.addr <= t.addr;
    i2c.din <= 0;
     repeat (5) @(posedge i2c.clk);
     i2c.newd = 1'b0;
    @(posedge i2c.done);
    $display("driver Reading operation is done with data %0d, %0d, %0d", i2c.op, i2c.din, i2c.addr);    
  endtask
  
  
  task run();
    forever begin
      mbxgd.get(t);
    if (t.op == 1)
    read();
    else 
      write();
    -> drvnext;
    end
  endtask
endclass
    

class monitor;
  virtual dut_if i2c;
  transaction t;
  mailbox #(transaction) mbxms;
  event scnext;
  
  function new(mailbox #(transaction) mbxms);
    this.mbxms = mbxms;
    t = new();
  endfunction
  
  task run();
    forever begin
      @(posedge i2c.done);
  t.dout = i2c.dout;
     t.addr = i2c.addr;
  t.op = i2c.op;
  t.din = i2c.din;
  t.newd = i2c.newd;
  t.busy = i2c.busy;
  t.ack_err = i2c.ack_err;
  t.done = i2c.done;
       repeat (5) @(posedge i2c.clk);
      mbxms.put(t.copy());
  @(scnext);
      $display("Collected data from dut and sent to SC : %0d, %0d, %0d, %0d", t.op, t.din, t.dout, t.addr);
    end
  endtask
endclass

class scoreboard;
  transaction td;
  transaction tm;
  mailbox #(transaction) mbxms;
  mailbox #(transaction ) mbxgs;
  event sconext;
  event scnext;
  
  bit [7:0] mem_ref [128]; 
  
  function new(mailbox #(transaction) mbxms, mailbox #(transaction ) mbxgs);
    this.mbxms = mbxms;
    this.mbxgs = mbxgs;
    td= new();
    tm = new();
    foreach (mem_ref[i]) mem_ref[i] = i; 
  endfunction
  
  task run();
    forever begin
      mbxms.get(tm);
      mbxgs.get(td);
      
      if (td.op == 0) begin
      mem_ref[td.addr] = td.din;
        if (tm.ack_err == 1'b0)
          $display("[SCO] WRITE OK: mem[%0d] <= %0d", td.addr, td.din);
        else
          $display("[SCO] WRITE FAILED (no ACK) at addr %0d", td.addr);
      end
    else begin
      if (tm.dout == mem_ref[td.addr])
        $display("[SCO] READ MATCH: mem[%0d] = %0d", td.addr, tm.dout);
        else
          $display("[SCO] READ MISMATCH addr %0d: expected %0d, got %0d",
                   td.addr, mem_ref[td.addr], tm.dout);
    end
      ->sconext;
    ->scnext;
    end
  endtask
endclass


class env;
  generator g;
  driver d;
  monitor m;
  scoreboard s;
  
 event drvnext;
  event scnext;
  event sconext;
  
  mailbox #(transaction) mbxgd;
  mailbox #(transaction) mbxgs;
  mailbox #(transaction) mbxms;
  
  virtual dut_if i2c;
  
  function new(virtual dut_if i2c);
    this.i2c = i2c;
    mbxgd = new();
    mbxgs = new();
    mbxms = new();
    g = new(mbxgd, mbxgs);
    d = new(mbxgd);
    m = new(mbxms);
    s = new(mbxms, mbxgs);
    d.i2c = i2c;            
    m.i2c = i2c;
    g.drvnext = drvnext;  d.drvnext = drvnext;    
    g.sconext = sconext;  s.sconext = sconext;
    m.scnext  = scnext;   s.scnext  = scnext;
  endfunction
  
  task pre_test();
    d.reset();
  endtask
  
  
  task test();
    fork
    g.run();
    d.run();
    m.run();
    s.run();
    join_any
  endtask
  
  task post_test();
    wait(g.done.triggered);
    $finish();
  endtask


task run();
  pre_test();
  test();
  post_test();
endtask

endclass


module tb;
  dut_if i2c();
  i2c_top dut(i2c.clk, i2c.reset, i2c.newd, i2c.op, i2c.addr, i2c.din,
              i2c.dout, i2c.busy, i2c.ack_err, i2c.done);  
  
  initial i2c.clk <= 0;
  always #5 i2c.clk <= ~i2c.clk;
  env e;
  initial begin
    e = new(i2c);
    e.g.count = 10;
    e.run();
  end
  initial begin
    $dumpfile("dump.vcd");
    $dumpvars;
  end
endmodule
  
