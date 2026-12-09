# Phase 4: Register model

Result when done: the UVM register model of the seven registers (`bridge_reg_block` with `id_reg`, `ctrl_reg`, `config_reg`, `scratch_reg`, `int_en_reg`, `int_status_reg`), the adapters `apb_reg_adapter` and `axi4l_reg_adapter`, the project's predictor `bridge_reg_predictor` fed by the APB monitor (explicit prediction), `bridge_env` and `bridge_base_test` wired for it, the three register tests `bridge_reg_hw_reset_test`, `bridge_reg_bitbash_test` and `bridge_reg_access_test` passing on `tb_axi4l_bridge` with and without wait states, every Phase 3 test still passing while the register layer now checks every register read against its mirror, the register checker seen failing on deliberate mistakes in the completer model, in the test and in the predictor; tag `v0.3.0`.

Estimate: two weeks.

Naming reminder: the spec (`docs/architecture.md`) section 3 fixes every name below. The APB agent of Phase 2 and the AXI4-Lite agent of Phase 3 are reused as they are: no file under `tb/apb/`, `tb/axi4l/` or `rtl/` changes in this phase. Everything new lives in `tb/env/` and `tb/tests/`, and `flist/tb_axi4l_bridge.f` does not change, because `bridge_env_pkg.sv` includes the new files.

Four words you will read in every step. The **mirror** is what the register model believes the hardware holds. The **desired** value is what the test wants it to hold (`set()` changes it without touching the bus). **Predicting** means updating the mirror; in this project only the predictor does it, from what the APB monitor observed on the far side of the bridge, never from the request the test made. The **frontdoor** is the bus path: `regmodel.CTRL.write(...)` becomes an AXI4-Lite transaction on the upstream sequencer.

---

### Step 4.1: Branch and read

**Goal:** start the phase branch; have the register layer's four pieces and the offset-versus-address rule clear in your head before typing anything.

**Read:** UVM note, the register layer sections (registers and fields; the block, the map and the offset trap; adapters; the predictor; access by name; built-in sequences); spec sections 5, 7.1 (the `bridge_reg_block` row of the reset table), 7.2 and 8.7.

**Do:**

1. ```bash
   git switch main
   ```
   ```bash
   git pull
   ```
   ```bash
   git switch -c feat/phase4-register-model
   ```
2. On paper, fill this table for all seven registers of spec section 5. The first row is done:

   | Register | offset given to `add_reg` | address the APB monitor sees on `PADDR` | `addr[11:0]` | `addr[31:12]` |
   |----------|---------------------------|------------------------------------------|--------------|---------------|
   | `ID` | `0x000` | `0x4000_0000` | `0x000` | `0x40000` |
   | `CTRL` | | | | |
   | `CONFIG` | | | | |
   | `SCRATCH0` | | | | |
   | `SCRATCH1` | | | | |
   | `INT_EN` | | | | |
   | `INT_STATUS` | | | | |

3. Answer in writing, one or two sentences each:
   1. Which column goes into `create_map`, and which into `add_reg`?
   2. The APB monitor publishes an item with `addr = 32'h4000_0010`. Which register is that, and with which number does the predictor call `get_reg_by_offset`?
   3. The map is created with base `0` by mistake. What does `get_reg_by_offset(32'h4000_0010)` return, what does the log show at the default verbosity, and what happens to the first `mirror(status, UVM_CHECK)`?
   4. Someone writes `add_reg(CTRL, 32'h4000_0004, "RW")` while the base is already `0x4000_0000`. At which address does the map now expect `CTRL`?

**Check:** `git branch --show-current` prints `feat/phase4-register-model`; the table has `0x4000_0018` and `0x018` in the last row; your answers say: the base goes into `create_map` once and the byte offsets into `add_reg`; `SCRATCH1`, looked up with the full address `0x4000_0010` unchanged (the adapter adds and subtracts nothing); with base `0` the lookup returns `null`, the log says nothing at `UVM_MEDIUM` (the library reports `REG_PREDICT_NOT_FOR_ME` only at `UVM_FULL`), the mirror never changes, and the frontdoor read that `mirror()` makes goes to base plus offset, `0x0000_0010`, outside the window: the completer answers PSLVERR, the status is `UVM_NOT_OK` and `mirror()` returns before comparing, so the failure shows up as a status error (`Status was UVM_NOT_OK when reading reset value of register ...` from the hw reset sequence, or a status check in your own test), never as a `RegModel` mismatch; `0x8000_0004`.

**Report:** the table and the four answers.

- [ ] 4.1 done

---

### Step 4.2: The register block

**Goal:** `tb/env/bridge_reg_block.sv`: one class per register, one block, one map, built from the same constants `bridge_apb_model` uses, so that the mirror and the completer model agree by construction.

**Read:** spec section 5 (the table and the six rules); UVM note, the sections on registers and fields and on the block, the map and the offset trap.

**Do:**

1. Create `tb/env/bridge_reg_block.sv`. Every field is configured with the exact nine arguments of spec section 5: `volatile = 0` (nothing changes a register by itself, so the compare on read is meaningful), `has_reset = 1`, `is_rand = 0`, `individually_accessible = 1`. The register layer's own types are wider than the bus (`uvm_reg_addr_t` and `uvm_reg_data_t` are 64 bits), and the casts such as `uvm_reg_data_t'(RST_ID)` make that width change explicit so that Verilator does not warn about it:
   ```systemverilog
   // The register model of docs/architecture.md section 5: one class per register, one block, one map.
   // Every offset, reset value and mask comes from the constants at the top of bridge_env_pkg.sv, the same
   // ones bridge_apb_model uses, so the register model and the completer model agree by construction.
   //
   // Each register class has a build() function. That is a project convention, not a UVM phase: it creates
   // and configures the fields, and the block calls it once for every register.

   // ID at 0x000: the whole word is one read-only field.
   class id_reg extends uvm_reg;
     `uvm_object_utils(id_reg)

     uvm_reg_field VALUE;

     function new(string name = "id_reg");
       super.new(name, 32, UVM_NO_COVERAGE);     // name, width in bits, no coverage model
     endfunction

     virtual function void build();
       VALUE = uvm_reg_field::type_id::create("VALUE");
       //              parent size lsb access volatile reset                    has_reset is_rand individually_accessible
       VALUE.configure(this,  32,  0,  "RO",  0,       uvm_reg_data_t'(RST_ID), 1,        0,      1);
     endfunction
   endclass

   // CTRL at 0x004: EN[0] and MODE[2:1]; bits 31:3 belong to no field and read as 0.
   class ctrl_reg extends uvm_reg;
     `uvm_object_utils(ctrl_reg)

     uvm_reg_field EN;
     uvm_reg_field MODE;

     function new(string name = "ctrl_reg");
       super.new(name, 32, UVM_NO_COVERAGE);
     endfunction

     virtual function void build();
       EN   = uvm_reg_field::type_id::create("EN");
       MODE = uvm_reg_field::type_id::create("MODE");
       EN.configure  (this, 1, 0, "RW", 0, uvm_reg_data_t'(RST_CTRL[0]),   1, 0, 1);
       MODE.configure(this, 2, 1, "RW", 0, uvm_reg_data_t'(RST_CTRL[2:1]), 1, 0, 1);
     endfunction
   endclass

   // CONFIG at 0x008: THRESH[15:8] resets to 0xFF, PRESCALE[7:0] to 0x00; bits 31:16 are not implemented.
   class config_reg extends uvm_reg;
     `uvm_object_utils(config_reg)

     uvm_reg_field THRESH;
     uvm_reg_field PRESCALE;

     function new(string name = "config_reg");
       super.new(name, 32, UVM_NO_COVERAGE);
     endfunction

     virtual function void build();
       THRESH   = uvm_reg_field::type_id::create("THRESH");
       PRESCALE = uvm_reg_field::type_id::create("PRESCALE");
       THRESH.configure  (this, 8, 8, "RW", 0, uvm_reg_data_t'(RST_CONFIG[15:8]), 1, 0, 1);
       PRESCALE.configure(this, 8, 0, "RW", 0, uvm_reg_data_t'(RST_CONFIG[7:0]),  1, 0, 1);
     endfunction
   endclass

   // SCRATCH0 at 0x00C and SCRATCH1 at 0x010: the same class, instantiated twice; all 32 bits are one field.
   class scratch_reg extends uvm_reg;
     `uvm_object_utils(scratch_reg)

     uvm_reg_field DATA;

     function new(string name = "scratch_reg");
       super.new(name, 32, UVM_NO_COVERAGE);
     endfunction

     virtual function void build();
       DATA = uvm_reg_field::type_id::create("DATA");
       DATA.configure(this, 32, 0, "RW", 0, uvm_reg_data_t'(RST_SCRATCH), 1, 0, 1);
     endfunction
   endclass

   // INT_EN at 0x014: EN[3:0].
   class int_en_reg extends uvm_reg;
     `uvm_object_utils(int_en_reg)

     uvm_reg_field EN;

     function new(string name = "int_en_reg");
       super.new(name, 32, UVM_NO_COVERAGE);
     endfunction

     virtual function void build();
       EN = uvm_reg_field::type_id::create("EN");
       EN.configure(this, 4, 0, "RW", 0, uvm_reg_data_t'(RST_INT_EN[3:0]), 1, 0, 1);
     endfunction
   endclass

   // INT_STATUS at 0x018: PENDING[3:0], write-one-to-clear, all four bits set after reset.
   class int_status_reg extends uvm_reg;
     `uvm_object_utils(int_status_reg)

     uvm_reg_field PENDING;

     function new(string name = "int_status_reg");
       super.new(name, 32, UVM_NO_COVERAGE);
     endfunction

     virtual function void build();
       PENDING = uvm_reg_field::type_id::create("PENDING");
       PENDING.configure(this, 4, 0, "W1C", 0, uvm_reg_data_t'(RST_INT_STATUS[3:0]), 1, 0, 1);
     endfunction
   endclass

   // The block: seven registers in one map whose base is the APB window. The map keys its lookup table
   // by base plus offset, and the predictor looks registers up by the full address the APB monitor saw,
   // so the base must be APB_BASE and the offsets must be the bare 12-bit offsets of section 5.
   class bridge_reg_block extends uvm_reg_block;
     `uvm_object_utils(bridge_reg_block)

     id_reg         ID;
     ctrl_reg       CTRL;
     config_reg     CONFIG;
     scratch_reg    SCRATCH0;
     scratch_reg    SCRATCH1;
     int_en_reg     INT_EN;
     int_status_reg INT_STATUS;

     function new(string name = "bridge_reg_block");
       super.new(name, UVM_NO_COVERAGE);
     endfunction

     virtual function void build();
       ID         = id_reg::type_id::create("ID");
       CTRL       = ctrl_reg::type_id::create("CTRL");
       CONFIG     = config_reg::type_id::create("CONFIG");
       SCRATCH0   = scratch_reg::type_id::create("SCRATCH0");
       SCRATCH1   = scratch_reg::type_id::create("SCRATCH1");
       INT_EN     = int_en_reg::type_id::create("INT_EN");
       INT_STATUS = int_status_reg::type_id::create("INT_STATUS");

       // configure(parent) makes this block the register's parent; build() creates the fields
       ID.configure(this);         ID.build();
       CTRL.configure(this);       CTRL.build();
       CONFIG.configure(this);     CONFIG.build();
       SCRATCH0.configure(this);   SCRATCH0.build();
       SCRATCH1.configure(this);   SCRATCH1.build();
       INT_EN.configure(this);     INT_EN.build();
       INT_STATUS.configure(this); INT_STATUS.build();

       // name, base address, bus width in bytes, endianness, byte addressing (consecutive addresses one byte apart)
       default_map = create_map("default_map", uvm_reg_addr_t'(APB_BASE), 4, UVM_LITTLE_ENDIAN, 1);

       // The third argument is the map-level right: "RO", "RW" or "WO" only. INT_STATUS gets "RW" here;
       // its write-one-to-clear behavior is the field's access policy, configured above.
       default_map.add_reg(ID,         uvm_reg_addr_t'(OFF_ID),         "RO");
       default_map.add_reg(CTRL,       uvm_reg_addr_t'(OFF_CTRL),       "RW");
       default_map.add_reg(CONFIG,     uvm_reg_addr_t'(OFF_CONFIG),     "RW");
       default_map.add_reg(SCRATCH0,   uvm_reg_addr_t'(OFF_SCRATCH0),   "RW");
       default_map.add_reg(SCRATCH1,   uvm_reg_addr_t'(OFF_SCRATCH1),   "RW");
       default_map.add_reg(INT_EN,     uvm_reg_addr_t'(OFF_INT_EN),     "RW");
       default_map.add_reg(INT_STATUS, uvm_reg_addr_t'(OFF_INT_STATUS), "RW");

       lock_model();      // freezes the structure and builds the address lookup table the predictor needs
     endfunction
   endclass
   ```
   Two things to notice while typing. First, `configure` stores the reset value but does not load the mirror: until someone calls `reset()` on the block, every mirror is 0, including `ID`'s. Step 4.4 puts that call into the base test, and step 4.8 shows what happens without it. Second, a field is never randomized here (`is_rand = 0`) and the registers are not `rand` members; the register layer is used to drive and check, never to generate random register contents.
2. In `tb/env/bridge_env_pkg.sv` uncomment the line `// Phase 4: `` `include "bridge_reg_block.sv" `` (remove the `// Phase 4: ` prefix, keep the position: after `bridge_scoreboard.sv`, before the adapter lines).
3. ```bash
   make compile TOP=tb_axi4l_bridge
   ```
4. See the access policies the library knows, in the library's own source. The register classes above use three of them:
   ```bash
   grep -n '"W1C":' uvm/uvm-core/src/reg/uvm_reg_field.svh | head -5
   ```
   The lines are from the functions that apply the policy on `set()`, on a predicted write and on `update()`; step 4.6 relies on exactly these.

**Check:** the build succeeds; `grep -c add_reg tb/env/bridge_reg_block.sv` prints `7`; you can say in one sentence why `INT_STATUS` gets `"RW"` in `add_reg` although the spec table says W1C (the map right only restricts; the policy that makes a write-one clear a bit is the field's `"W1C"`).

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add bridge_reg_block: the seven registers and their map"
```

**Report:** the last 15 lines of the build output, the `grep` output of item 4, and your one sentence.

- [ ] 4.2 done

---

### Step 4.3: Adapters and the predictor

**Goal:** the two translators between the register layer's generic operation and the bus items (`apb_reg_adapter`, `axi4l_reg_adapter`), and the project's predictor `bridge_reg_predictor`, which adds two rules the library does not have.

**Read:** spec section 8.7 (adapters and predictor paragraphs) and 7.2 (the register predictor drops errored transfers); UVM note, the sections on adapters and on the predictor.

**Do:**

1. Before writing the predictor, read the two library rules it must live with, in the library's own source. The first one: a predicted write updates a field only when the byte enable of the field's lowest byte is set, and then it updates the whole field:
   ```bash
   grep -n "be\[0\]" uvm/uvm-core/src/reg/uvm_reg_field.svh
   ```
   ```bash
   grep -n "get_lsb_pos()/8" uvm/uvm-core/src/reg/uvm_reg.svh
   ```
   The first grep shows `if (!be[0])` followed by `return;` inside `do_predict`; the second shows the register shifting the byte enables by the field's byte position before handing them to the field. So for a field that lives inside one byte lane the rule is exact, and for a 32-bit field a write with `PSTRB = 4'b0011` would either overwrite all four mirrored bytes or, with `PSTRB = 4'b1100`, do nothing. The second rule: the predictor never looks at the status of the observed transfer:
   ```bash
   grep -n "rw.status\|do_predict(reg_item" uvm/uvm-core/src/reg/uvm_reg_predictor.svh
   ```
   Only the `do_predict` call appears; `rw.status`, which the adapter fills from `PSLVERR`, is not used in that file. An errored write would update the mirror, and an errored read would compare `0xDEAD_BEEF` against the mirror and then store it.
2. Create `tb/env/apb_reg_adapter.sv`:
   ```systemverilog
   // Translates between the register layer's generic operation (the uvm_reg_bus_op struct: kind, addr,
   // data, n_bits, byte_en, status) and an apb_seq_item. In this project only bus2reg is ever called:
   // the predictor uses it to understand what the APB monitor saw. reg2bus must exist because the base
   // class declares it pure virtual; it would drive an APB requester agent, which no bridge testbench does.
   class apb_reg_adapter extends uvm_reg_adapter;
     `uvm_object_utils(apb_reg_adapter)

     function new(string name = "apb_reg_adapter");
       super.new(name);
       supports_byte_enable = 1;   // APB4 has PSTRB, so rw.byte_en carries real information
       provides_responses   = 0;   // a response comes back inside the request item, not as a second object
     endfunction

     // register operation to bus item (unused in version 1, kept complete)
     virtual function uvm_sequence_item reg2bus(const ref uvm_reg_bus_op rw);
       apb_seq_item t = apb_seq_item::type_id::create("reg2bus_item");
       t.write       = (rw.kind == UVM_WRITE);
       t.addr        = rw.addr[31:0];
       t.wdata       = t.write ? rw.data[31:0]    : 32'h0;
       t.strb        = t.write ? rw.byte_en[3:0] : 4'b0000;   // APB rule: all strobes low on a read
       t.prot        = 3'b000;
       t.idle_cycles = 0;
       return t;
     endfunction

     // bus item to register operation: what the APB monitor observed, in the register layer's words
     virtual function void bus2reg(uvm_sequence_item bus_item, ref uvm_reg_bus_op rw);
       apb_seq_item t;
       if (!$cast(t, bus_item)) begin
         `uvm_fatal("APB_ADAPTER", "bus2reg: bus_item is not an apb_seq_item")
         return;
       end
       rw.kind    = t.write ? UVM_WRITE : UVM_READ;
       rw.addr    = uvm_reg_addr_t'(t.addr);                       // the full address, nothing added or subtracted
       rw.data    = uvm_reg_data_t'(t.write ? t.wdata : t.rdata);
       // PSTRB is zero on a read, but a read returns every lane. The predictor hands byte_en to the mirror
       // update, and a zero would make the library skip the register (see item 1), so a read enables all lanes.
       rw.byte_en = uvm_reg_byte_en_t'(t.write ? t.strb : 4'b1111);
       rw.n_bits  = 32;
       rw.status  = t.slverr ? UVM_NOT_OK : UVM_IS_OK;
     endfunction
   endclass
   ```
   `supports_byte_enable = 1` tells the map that this bus can express which bytes a write touches, so `rw.byte_en` is meaningful in both directions. `provides_responses = 0` tells the map how a frontdoor access gets its answer: after `finish_item` returns, the map calls `bus2reg` on the very item it sent. That works only because every driver in this project writes `rdata` and the response into the request item before `item_done` (the Phase 3 driver has a comment saying Phase 4 relies on it). With `provides_responses = 1` the map would instead wait for a separate response object from the driver, which these drivers never produce, and the first register access would hang.
3. Create `tb/env/axi4l_reg_adapter.sv`:
   ```systemverilog
   // The frontdoor adapter of the AXI4-Lite testbench: the register layer calls reg2bus before every
   // regmodel.X.write() or read(), sends the item to the AXI agent's sequencer, and calls bus2reg on the same
   // item when the driver is done with it.
   class axi4l_reg_adapter extends uvm_reg_adapter;
     `uvm_object_utils(axi4l_reg_adapter)

     function new(string name = "axi4l_reg_adapter");
       super.new(name);
       supports_byte_enable = 1;   // WSTRB exists, so the register layer may pass byte enables through
       provides_responses   = 0;   // the Manager driver writes rdata and resp into the request before item_done
     endfunction

     virtual function uvm_sequence_item reg2bus(const ref uvm_reg_bus_op rw);
       axi4l_seq_item t = axi4l_seq_item::type_id::create("reg2bus_item");
       t.write        = (rw.kind == UVM_WRITE);
       t.addr         = rw.addr[31:0];
       t.wdata        = t.write ? rw.data[31:0]    : 32'h0;
       t.strb         = t.write ? rw.byte_en[3:0] : 4'b0000;
       t.prot         = 3'b000;
       t.aw_delay     = 0;          // register accesses are plain: no request delay, no back-pressure
       t.w_delay      = 0;
       t.ar_delay     = 0;
       t.bready_delay = 0;
       t.rready_delay = 0;
       return t;
     endfunction

     virtual function void bus2reg(uvm_sequence_item bus_item, ref uvm_reg_bus_op rw);
       axi4l_seq_item t;
       if (!$cast(t, bus_item)) begin
         `uvm_fatal("AXI4L_ADAPTER", "bus2reg: bus_item is not an axi4l_seq_item")
         return;
       end
       rw.kind    = t.write ? UVM_WRITE : UVM_READ;
       rw.addr    = uvm_reg_addr_t'(t.addr);
       rw.data    = uvm_reg_data_t'(t.write ? t.wdata : t.rdata);
       rw.byte_en = uvm_reg_byte_en_t'(t.write ? t.strb : 4'b1111);
       rw.n_bits  = 32;
       // OKAY is the only good answer; SLVERR (and DECERR, never generated here) are UVM_NOT_OK.
       // An item cut short by a reset never completed, so it is not OK either.
       rw.status  = (t.resp == 2'b00 && !t.aborted) ? UVM_IS_OK : UVM_NOT_OK;
     endfunction
   endclass
   ```
   The item is not randomized by the register layer; the driver gets exactly the fields set here. Zero delays give the plainest possible transaction, and `bready_delay = 0` means the Phase 3 driver raises `BREADY` right after the request handshakes.
4. Create `tb/env/bridge_reg_predictor.sv`:
   ```systemverilog
   // The library predictor with two project rules on top.
   //
   // 1. A transfer that completed with PSLVERR is dropped. The completer changed nothing (spec 7.2), so the
   //    mirror must not change either, and an errored read returns err_rdata, not the register. The library
   //    predictor would update and compare anyway: it never looks at rw.status.
   //
   // 2. A write with partial byte strobes is rewritten before the library sees it. uvm_reg_field::do_predict
   //    updates a WHOLE field when the strobe of the field's lowest byte is 1 and skips the whole field when
   //    it is 0 ("if (!be[0]) return;" after uvm_reg::do_predict shifted the strobes by the field's byte
   //    position). For a field inside one byte lane (every CTRL, CONFIG, INT_EN and INT_STATUS field) that is
   //    exactly right. For a field spanning several lanes (SCRATCH0.DATA, SCRATCH1.DATA, ID.VALUE) a partial
   //    write would either overwrite the untouched bytes of the mirror or be ignored completely, while the
   //    completer model updates exactly the strobed bytes. The repair: fill the unstrobed lanes of such a
   //    field with the bytes the mirror already holds and mark those lanes as written. Writing a field's own
   //    current value is a no-op for RW and RO fields, the only multi-lane policies in this map; a multi-lane
   //    W1C field would need zeros instead, and merge_unstrobed_lanes refuses what it does not know.
   class bridge_reg_predictor extends uvm_reg_predictor #(apb_seq_item);
     `uvm_component_utils(bridge_reg_predictor)

     function new(string name, uvm_component parent);
       super.new(name, parent);
     endfunction

     virtual function void write(apb_seq_item t);
       uvm_reg      rg;
       apb_seq_item c;
       // rule 1
       if (t.slverr) begin
         `uvm_info("REG_PREDICT_DROP", {"errored transfer not predicted: ", t.convert2string()}, UVM_HIGH)
         return;
       end
       // reads and full-word writes: the library's rule is exact
       if (!t.write || t.strb == 4'b1111) begin
         super.write(t);
         return;
       end
       // rule 2: a partial write; is it a register at all?
       rg = map.get_reg_by_offset(uvm_reg_addr_t'(t.addr), 0);
       if (rg == null) begin
         super.write(t);                 // memory, hole or reserved: the library says REG_PREDICT_NOT_FOR_ME at UVM_FULL
         return;
       end
       c = apb_seq_item::type_id::create("c");   // a copy, because the monitor's object is shared with the scoreboard
       c.copy(t);
       merge_unstrobed_lanes(rg, c);
       super.write(c);
     endfunction

     // For every field of rg that spans more than one byte lane and is only partly strobed in c: copy the
     // mirrored bytes into the unstrobed lanes of that field and set those strobes.
     function void merge_unstrobed_lanes(uvm_reg rg, apb_seq_item c);
       uvm_reg_field  flds[$];
       uvm_reg_data_t mir       = rg.get_mirrored_value();
       bit [3:0]      orig_strb = c.strb;
       rg.get_fields(flds);
       foreach (flds[k]) begin
         int    lsb     = flds[k].get_lsb_pos();
         int    msb     = lsb + flds[k].get_n_bits() - 1;
         int    lo_lane = lsb / 8;
         int    hi_lane = msb / 8;
         string acc     = flds[k].get_access(map);
         if (lo_lane == hi_lane) continue;                       // one lane: be[0] is this lane's strobe, correct as is
         if (acc != "RW" && acc != "RO")
           `uvm_fatal("REG_PREDICT_STRB", {"field ", flds[k].get_name(), " of ", rg.get_full_name(), " spans several lanes with policy ",
                                           acc, "; merge_unstrobed_lanes only handles RW and RO"})
         for (int lane = lo_lane; lane <= hi_lane; lane++) begin
           if (!c.strb[lane]) begin
             c.wdata[8*lane +: 8] = mir[8*lane +: 8];
             c.strb[lane]         = 1'b1;
           end
         end
       end
       `uvm_info("REG_PREDICT_STRB", $sformatf("partial write to %s: strb %b rewritten as %b, wdata 0x%08h", rg.get_name(),
                                               orig_strb, c.strb, c.wdata), UVM_HIGH)
     endfunction
   endclass
   ```
   Why a subclass and not a replacement: the library predictor still does the lookup, the compare on read, the mirror update and the `REG_PREDICT` messages; the two rules only decide what it gets to see. Why rule 2 is correct: the completer model stores exactly the strobed bytes (spec section 5 rule 2); after the rewrite the library predicts the strobed bytes from the write and the unstrobed bytes from the mirror, which is the same thing as long as the mirror was right before. Rule 1 and rule 2 together are what makes `set_check_on_read(1)` survivable in the random tests of step 4.9.
5. In `tb/env/bridge_env_pkg.sv` uncomment the three lines `// Phase 4: `` `include "apb_reg_adapter.sv" ``, `// Phase 4: `` `include "axi4l_reg_adapter.sv" `` and `// Phase 4: `` `include "bridge_reg_predictor.sv" `` (remove the `// Phase 4: ` prefix; leave the `// Phase 5:` line for `ahb_reg_adapter.sv` as it is).
6. ```bash
   make compile TOP=tb_axi4l_bridge
   ```
   This is the first build that specializes the library's `uvm_reg_predictor` with a type of yours. If the build fails inside `uvm/uvm-core/src/reg/uvm_reg_predictor.svh` rather than in your files, stop and report the first error line; the fallback is to copy that file's `write` function into `bridge_reg_predictor` without the `%p` message and call your copy instead of `super.write`, but do not do that unless the error says so.

**Check:** the build succeeds; the two greps of item 1 printed the `be[0]` line and the `get_lsb_pos()/8` line; you can answer: which adapter function does the predictor call, and which does the map call before and after a frontdoor access (bus2reg; reg2bus before, bus2reg after).

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add apb_reg_adapter, axi4l_reg_adapter and bridge_reg_predictor"
```

**Report:** the output of the three greps of item 1, the last 15 lines of the build output, and your answer.

- [ ] 4.3 done

---

### Step 4.4: Wire the register model into the environment and the base test

**Goal:** `bridge_env` builds the block, the adapters and the predictor and connects them for explicit prediction; `bridge_base_test` resets the mirror while the DUT is in reset; the smoke test runs with the predictor watching.

**Read:** spec section 8.7 (the environment wiring paragraph) and 7.1 (the `bridge_reg_block` row); UVM note, the section on the environment (the register layer part) and on the predictor.

**Do:**

1. In `tb/env/bridge_env.sv`, among the members, replace the two lines
   ```systemverilog
     // Phase 4: register model
     //   bridge_reg_block regmodel; axi4l_reg_adapter axi4l_adapter; apb_reg_adapter apb_adapter; bridge_reg_predictor predictor;
   ```
   with
   ```systemverilog
     // register model: the block and the adapters are plain objects, the predictor is a component
     bridge_reg_block     regmodel;
     axi4l_reg_adapter    axi4l_adapter;
     // Phase 5: ahb_reg_adapter ahb_adapter;
     apb_reg_adapter      apb_adapter;
     bridge_reg_predictor predictor;
   ```
2. In the same file, inside `build_phase`, replace the line `// Phase 4: register model` (the one directly above that function's `endfunction`, after `scoreboard.default_byte = cfg.apb_cfg.default_byte;`) with
   ```systemverilog
       // register model: build it (registers, fields, map, lock_model), then set the two map policies
       regmodel = bridge_reg_block::type_id::create("regmodel");
       regmodel.build();
       regmodel.default_map.set_auto_predict(0);     // the mirror follows the APB monitor, never the request
       regmodel.default_map.set_check_on_read(1);    // every observed read is compared with the mirror
       axi4l_adapter = axi4l_reg_adapter::type_id::create("axi4l_adapter");
       // Phase 5: ahb_adapter = ahb_reg_adapter::type_id::create("ahb_adapter");
       apb_adapter   = apb_reg_adapter::type_id::create("apb_adapter");
       predictor     = bridge_reg_predictor::type_id::create("predictor", this);
   ```
   `set_auto_predict(0)` is already the library's default; the call is there so that the intent is written down where the next reader looks. With auto prediction the mirror would be updated from the request's own value as soon as the access returned, whatever the bridge put on the APB side, and the bridge would be invisible to the register layer.
3. In the same file, inside `connect_phase`, replace the line `// Phase 4: register model` (the one after `// Phase 5: AHB branch`) with
   ```systemverilog
       // register model: frontdoor accesses go through the upstream agent, the mirror is fed by the APB monitor
       if (cfg.upstream_kind == UPSTREAM_AXI4L)
         regmodel.default_map.set_sequencer(axi4l_agt.sequencer, axi4l_adapter);
       // Phase 5: else regmodel.default_map.set_sequencer(ahb_agt.sequencer, ahb_adapter);
       predictor.map     = regmodel.default_map;
       predictor.adapter = apb_adapter;
       apb_agt.monitor.ap.connect(predictor.bus_in);
   ```
   The APB monitor's port now has three listeners: the scoreboard, the APB coverage (inside the agent) and the predictor. Each gets the same object, which is why the predictor copies before it rewrites strobes.
4. In `tb/tests/bridge_base_test.sv`, inside `run_phase`, replace the line
   ```systemverilog
       // Phase 4: regmodel.reset() goes here, while reset is still asserted
   ```
   with
   ```systemverilog
       env.regmodel.reset();          // every mirror and desired value to the reset column of spec section 5
   ```
   Why this works as "while reset is asserted": `apply_reset` ends with `rst_n <= 1'b1`, a nonblocking assignment made in the time step of the fifth rising edge, and returns at once. The assignment takes effect later in that same time step, so when `env.regmodel.reset()` runs, `rst_n` still reads 0 and the DUT is still in reset. Even a moment later nothing could have reached the APB monitor: the bridge needs an edge after reset release before it can issue a transfer, and the base test waits one more clock (`clk_rst_vif.wait_cycles(1)`, inserted in Phase 3 step 3.10 right after this comment line) before `main_seq()`, so no VALID can rise before the mirrors are loaded. Why the call is needed at all: `configure()` only stores a field's reset value; the mirror itself stays 0 until `reset()` loads it. Step 4.8 shows the failure without this line.
5. ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_smoke_test
   ```
6. Run it again at `UVM_HIGH`. The Makefile's `VERB` variable sets the verbosity; a `+UVM_VERBOSITY` inside `PLUSARGS` would come after the Makefile's own `+UVM_VERBOSITY=$(VERB)` on the command line, and `$value$plusargs` takes the first match, so always use `VERB=`:
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_smoke_test VERB=UVM_HIGH
   ```
   ```bash
   grep "\[REG_PREDICT\]" sim/runs/tb_axi4l_bridge/bridge_smoke_test/seed_1/sim.log
   ```
   Exactly one line: `[REG_PREDICT] Observed READ transaction to register regmodel.ID: value='ha5b50001`. The two memory transfers of the smoke test produce nothing at this verbosity.
7. Once more at `UVM_FULL`, to see what the library says about the memory transfers:
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_smoke_test VERB=UVM_FULL
   ```
   ```bash
   grep -c "REG_PREDICT_NOT_FOR_ME" sim/runs/tb_axi4l_bridge/bridge_smoke_test/seed_1/sim.log
   ```
   `2`: the memory write and the memory read. Each line says `Observed transaction does not target a register:` followed by the simulator's printout of the item (the library uses `%p`; its exact shape does not matter). This is why the predictor can watch the whole APB bus: it ignores every address that is not a register, and says so only when asked at the highest verbosity.
8. One random run, to confirm that register-region traffic with random strobes passes through the predictor without complaint (step 4.9 does this properly):
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_rand_test PLUSARGS="+n_items=200"
   ```

**Check:** the smoke log of item 5 shows, in the topology table, `predictor` indented under `env`, of type `bridge_reg_predictor`, with `bus_in` and `reg_ap` under it (the block `regmodel` is an object, not a component, so it is not listed); `SB_SUMMARY ... upstream=3 apb=3 matches=3 mismatches=0`; `UVM_ERROR :    0`; `=== TEST PASSED ===`. Item 6 printed exactly one `REG_PREDICT` line, item 7 printed `2`, and item 8 passed with `mismatches=0` and no line with the id `RegModel`.

If the smoke run dies at the first APB transfer with a `UVM_FATAL` whose id is `REG/WRITE/NULL`, `predictor.adapter` was not set; if the first register access dies with a `UVM_FATAL` whose id is `SEQ` (`neither the item's sequencer nor dedicated sequencer has been supplied`) or with `RegModel` errors about a missing adapter or sequencer, `set_sequencer` is missing or in the wrong branch; if the `REG_PREDICT` line of item 6 is missing while the run passes, the map base or an offset is wrong and the lookup finds nothing (step 4.1 question 3).

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Wire the register model, adapters and predictor into bridge_env; reset the mirror in bridge_base_test"
```

**Report:** the topology table of the smoke run, the `REG_PREDICT` line of item 6, the two `REG_PREDICT_NOT_FOR_ME` lines of item 7, and the `SB_SUMMARY` and banner lines of items 5 and 8.

- [ ] 4.4 done

---

### Step 4.5: The hardware reset test

**Goal:** `bridge_reg_hw_reset_test`: the library's `uvm_reg_hw_reset_seq` reads every register through the bridge right after reset and compares it with the mirror; passing with zero and with four wait states.

**Read:** UVM note, the section on built-in sequences; spec section 10 (the `bridge_reg_hw_reset_test` row) and 7.2 (register tests run with `slverr_pct = 0`).

**Do:**

1. Create `tb/tests/bridge_reg_hw_reset_test.sv`:
   ```systemverilog
   // The library's hardware reset check: regmodel.reset(), then every register with a reset value is read
   // through the bridge and compared with its mirror (mirror with UVM_CHECK). In one sequence it proves that
   // the completer model and the register model agree on all seven reset values, and that the bridge
   // delivers a register read unchanged.
   class bridge_reg_hw_reset_test extends bridge_base_test;
     `uvm_component_utils(bridge_reg_hw_reset_test)

     function new(string name, uvm_component parent);
       super.new(name, parent);
     endfunction

     // Spec 7.2: register tests run without PSLVERR, whatever the command line says. The knob is forced after
     // super.build_phase, which is where the plusarg was read; the completer driver reads cfg.slverr_pct at
     // every transfer, so changing the shared config object here is enough. Wait states stay as requested.
     function void build_phase(uvm_phase phase);
       super.build_phase(phase);
       if (apb_cfg.slverr_pct != 0)
         `uvm_warning("TEST", $sformatf("+slverr_pct=%0d ignored: register tests run without PSLVERR", apb_cfg.slverr_pct))
       slverr_pct         = 0;
       apb_cfg.slverr_pct = 0;
     endfunction

     virtual task main_seq();
       uvm_reg_hw_reset_seq seq = uvm_reg_hw_reset_seq::type_id::create("seq");
       seq.model = env.regmodel;
       seq.start(null);     // null sequencer: the register operations use the map's sequencer (set_sequencer in the env)
     endtask
   endclass
   ```
   What the sequence does, from its source: it calls `model.reset()` itself, then for every register of the block that has a reset value, in every map, prints `Verifying reset value of register ... in map "..."` and calls `mirror(status, UVM_CHECK, UVM_FRONTDOOR, map, this)`. Its hook for resetting the DUT is empty, so it must run right after the test's own reset, when the completer model also holds its reset values; `main_seq` is called right after `apply_reset`, `env.regmodel.reset()` and the one-clock `wait_cycles(1)`, which is exactly that moment. The sequence is frontdoor only, honors the `NO_REG_TESTS` and `NO_REG_HW_RESET_TEST` resources of spec section 13 rule 6 (none are set in this project), and skips a register whose fields all lack a reset or are excluded. Each read is compared twice: by the predictor when the APB monitor sees it, and by `mirror` itself when the AXI read returns.
2. In `tb/tests/bridge_test_pkg.sv` uncomment the line `// Phase 4:   `` `include "bridge_reg_hw_reset_test.sv" `` (remove the `// Phase 4:   ` prefix).
3. ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_reg_hw_reset_test
   ```
4. The same with four wait states on every APB transfer, and at `UVM_HIGH` to see the predictor at work. `make run` reuses the binary that `make sim` just built for this top, so only the run happens:
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_reg_hw_reset_test SEED=2 PLUSARGS="+max_wait=4" VERB=UVM_HIGH
   ```
   ```bash
   grep "REG_PREDICT\]\|APB_MON" sim/runs/tb_axi4l_bridge/bridge_reg_hw_reset_test/seed_2/sim.log
   ```
   Seven `APB_MON` lines with `RD`, the seven addresses `0x40000000` to `0x40000018` and `waits=` somewhere between 0 and 4 (the completer picks a value in `min_wait..max_wait` for every transfer), each followed by a `[REG_PREDICT] Observed READ transaction to register regmodel.<NAME>: value='h<reset value>` line.
5. Prove the `slverr_pct` guard works:
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_reg_hw_reset_test SEED=3 PLUSARGS="+slverr_pct=50"
   ```
   The log has the `UVM_WARNING` from the test naming `+slverr_pct=50`, and the run still passes.

**Check:** the log of item 3 contains `[STARTING_SEQ]` with `Starting seq sequence...`, seven lines `[uvm_reg_hw_reset_seq] Verifying reset value of register regmodel.<NAME> in map "regmodel.default_map"...` (one per register, in whatever order the map lists them), no line with the id `RegModel`, `SB_SUMMARY ... upstream=7 apb=7 matches=7 mismatches=0`, `UVM_ERROR :    0` and `=== TEST PASSED ===`; items 4 and 5 pass too, item 4 with the fourteen lines described, item 5 with the warning. `UVM_WARNING :    1` in item 5 does not fail the banner (only errors and fatals count).

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add bridge_reg_hw_reset_test"
```

**Report:** the complete `sim.log` of item 3, the fourteen grep lines of item 4, and the warning line plus the banner of item 5.

- [ ] 4.5 done

---

### Step 4.6: The bit bash test

**Goal:** `bridge_reg_bitbash_test`: the library's `uvm_reg_bit_bash_seq` flips every bit of every register through the bridge, twice, and compares each read-back with what the field's access policy predicts.

**Read:** UVM note, the section on built-in sequences; spec section 5 rules 2 to 4 (what the completer model does with unimplemented bits, RO registers and W1C).

**Do:**

1. Create `tb/tests/bridge_reg_bitbash_test.sv`:
   ```systemverilog
   // The library's bit bash: for every register and every one of its 32 bits, twice: take the desired value,
   // flip that bit, write it through the bridge, read back, compare with the value the field's access policy
   // predicts. 7 registers x 32 bits x 2 = 448 writes and 448 reads, all with full byte strobes.
   class bridge_reg_bitbash_test extends bridge_base_test;
     `uvm_component_utils(bridge_reg_bitbash_test)

     function new(string name, uvm_component parent);
       super.new(name, parent);
     endfunction

     function void build_phase(uvm_phase phase);
       super.build_phase(phase);
       if (apb_cfg.slverr_pct != 0)
         `uvm_warning("TEST", $sformatf("+slverr_pct=%0d ignored: register tests run without PSLVERR", apb_cfg.slverr_pct))
       slverr_pct         = 0;
       apb_cfg.slverr_pct = 0;
     endfunction

     virtual task main_seq();
       uvm_reg_bit_bash_seq seq = uvm_reg_bit_bash_seq::type_id::create("seq");
       seq.model = env.regmodel;
       seq.start(null);
     endtask
   endclass
   ```
   What happens per bit, from the sequence's source. For bit `k` of a register: `val = rg.get()` (the desired value), flip bit `k`, `rg.write(status, val)`, then `exp = rg.get()` and `rg.read(status, val)`, and error if `val != exp` (bits of fields excluded from compare are masked out; none here). The trick is in `write`: before the bus moves it calls `set(val)`, and `set` applies the field's policy to the desired value: an RW field takes the value, an RO field keeps what it had, a W1C field computes `desired & ~written`. So the expected value is computed by the policy, and the completer model must do the same thing on the bus for the compare to pass. Walk through `INT_STATUS` bit 0 with the register at its reset value `0xF`: the sequence writes `0xE` (bit 0 flipped), the policy predicts `0xF & ~0xE = 0x1`, the model clears bits 3, 2 and 1 and keeps bit 0, the read returns `0x1`. The second time it writes `0x0` (bit 0 flipped back), the policy predicts `0x1 & ~0x0 = 0x1`, the model changes nothing, the read returns `0x1`. For `ID` every write is predicted as "unchanged" and the model ignores it. Bits that belong to no field, such as `CTRL[31:3]`, are bashed as read-only bits: `get()` never shows them, so the expected value has them at 0, and the model masks them on write (spec section 5 rule 2). Meanwhile the predictor updates the mirror from the APB side with the same policies (a predicted W1C write is `mirror & ~written`) and compares every read-back against it, so a disagreement between model and policy is reported twice: once with the id `uvm_reg_bit_bash_seq` (`Writing a 0 in bit #0 of register "regmodel.INT_STATUS" with initial value 'h000000000000000f yielded ...`) and once with `RegModel`.
2. In `tb/tests/bridge_test_pkg.sv` uncomment the line `// Phase 4:   `` `include "bridge_reg_bitbash_test.sv" ``.
3. ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_reg_bitbash_test
   ```
4. ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_reg_bitbash_test SEED=2 PLUSARGS="+max_wait=4"
   ```
5. Look at the per-bit messages once:
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_reg_bitbash_test SEED=3 VERB=UVM_HIGH
   ```
   ```bash
   grep -c "Bashing" sim/runs/tb_axi4l_bridge/bridge_reg_bitbash_test/seed_3/sim.log
   ```
   ```bash
   grep -o "Bashing [A-Z0-9]* bit" sim/runs/tb_axi4l_bridge/bridge_reg_bitbash_test/seed_3/sim.log | sort | uniq -c
   ```
   `224` lines in total (7 registers times 32 bits), and the second command counts the bits bashed in each mode: `133 Bashing RO bit` (`ID`'s 32 bits plus the 101 unimplemented bits of the other six registers), `87 Bashing RW bit` (3 in `CTRL`, 16 in `CONFIG`, 32 in each scratch register, 4 in `INT_EN`) and `4 Bashing W1C bit` (`INT_STATUS[3:0]`).

**Check:** the logs of items 3 and 4 contain `[STARTING_SEQ]`, seven lines `[uvm_reg_bit_bash_seq] Verifying bits in register regmodel.<NAME> in map "regmodel.default_map"...`, no `UVM_ERROR` with the id `uvm_reg_bit_bash_seq` or `RegModel`, `SB_SUMMARY ... upstream=896 apb=896 matches=896 mismatches=0`, and `=== TEST PASSED ===`; item 5 printed `224` and the three mode counts 133, 87 and 4. The run with `+max_wait=4` takes noticeably longer in simulated time; both finish well inside the 1 ms timeout.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add bridge_reg_bitbash_test"
```

**Report:** the seven `Verifying bits` lines, the `SB_SUMMARY` and banner lines of items 3 and 4, and the two grep outputs of item 5.

- [ ] 4.6 done

---

### Step 4.7: The register access test

**Goal:** `bridge_reg_access_test`: registers accessed by name, with every result checked through the register layer: the status of each access, the value of each read, `mirror(UVM_CHECK)` after every change, `set` plus `update`, the `CONFIG` reset value, the ignored write to `ID`, and the W1C arithmetic of `INT_STATUS`.

**Read:** UVM note, the section on access by name; spec section 5 (the table and rules 2 to 4) and 10 (the `bridge_reg_access_test` row).

**Do:**

1. Create `tb/tests/bridge_reg_access_test.sv`:
   ```systemverilog
   // Register accesses by name, every result checked through the register layer. Values handed to the layer
   // are 64 bits wide (uvm_reg_data_t), hence the casts on the 32-bit constants.
   class bridge_reg_access_test extends bridge_base_test;
     `uvm_component_utils(bridge_reg_access_test)

     function new(string name, uvm_component parent);
       super.new(name, parent);
     endfunction

     function void build_phase(uvm_phase phase);
       super.build_phase(phase);
       if (apb_cfg.slverr_pct != 0)
         `uvm_warning("TEST", $sformatf("+slverr_pct=%0d ignored: register tests run without PSLVERR", apb_cfg.slverr_pct))
       slverr_pct         = 0;
       apb_cfg.slverr_pct = 0;
     endfunction

     function void check_status(string what, uvm_status_e status);
       if (status != UVM_IS_OK)
         `uvm_error("REG_ACCESS", $sformatf("%s: status %s", what, status.name()))
     endfunction

     function void check_value(string what, uvm_reg_data_t got, bit [31:0] exp);
       if (got != uvm_reg_data_t'(exp))
         `uvm_error("REG_ACCESS", $sformatf("%s: read 0x%0h, expected 0x%08h", what, got, exp))
       else
         `uvm_info("REG_ACCESS", $sformatf("%s: 0x%08h as expected", what, exp), UVM_LOW)
     endfunction

     virtual task main_seq();
       uvm_status_e   status;
       uvm_reg_data_t value;

       // 1. SCRATCH0: write, read back, then mirror with a check (the read is compared with the mirror
       //    as it was before the read, which the predictor set when the APB monitor saw the write)
       env.regmodel.SCRATCH0.write(status, uvm_reg_data_t'(32'h1234_5678));
       check_status("SCRATCH0 write", status);
       env.regmodel.SCRATCH0.read(status, value);
       check_status("SCRATCH0 read", status);
       check_value("SCRATCH0 read-back", value, 32'h1234_5678);
       env.regmodel.SCRATCH0.mirror(status, UVM_CHECK);
       check_status("SCRATCH0 mirror", status);

       // 2. SCRATCH1: set() changes the desired value without any bus traffic; update() then writes it,
       //    because desired and mirrored differ; afterwards they agree again
       env.regmodel.SCRATCH1.set(uvm_reg_data_t'(32'hCAFE_0001));
       if (!env.regmodel.SCRATCH1.needs_update())
         `uvm_error("REG_ACCESS", "SCRATCH1 should need an update after set()")
       env.regmodel.SCRATCH1.update(status);
       check_status("SCRATCH1 update", status);
       if (env.regmodel.SCRATCH1.needs_update())
         `uvm_error("REG_ACCESS", "SCRATCH1 still needs an update after update()")
       env.regmodel.SCRATCH1.mirror(status, UVM_CHECK);
       check_status("SCRATCH1 mirror", status);
       check_value("SCRATCH1 mirrored value", env.regmodel.SCRATCH1.get_mirrored_value(), 32'hCAFE_0001);

       // 3. CONFIG: the reset value 0x0000_FF00, then a write that also sets the unimplemented bits 31:16,
       //    which the completer masks (spec 5 rule 2) and the register model never had as fields
       env.regmodel.CONFIG.read(status, value);
       check_status("CONFIG read", status);
       check_value("CONFIG reset value", value, RST_CONFIG);
       env.regmodel.CONFIG.write(status, uvm_reg_data_t'(32'hFFFF_1234));
       check_status("CONFIG write", status);
       env.regmodel.CONFIG.read(status, value);
       check_value("CONFIG after write", value, 32'h0000_1234);
       env.regmodel.CONFIG.mirror(status, UVM_CHECK);
       check_status("CONFIG mirror", status);

       // 4. ID: a write is accepted on the bus (OKAY) and ignored by the completer; the RO policy keeps the mirror
       env.regmodel.ID.write(status, uvm_reg_data_t'(32'hFFFF_FFFF));
       check_status("ID write (ignored by the completer)", status);
       env.regmodel.ID.read(status, value);
       check_status("ID read", status);
       check_value("ID after the write", value, RST_ID);
       env.regmodel.ID.mirror(status, UVM_CHECK);
       check_status("ID mirror", status);

       // 5. INT_STATUS: W1C. Reads 0xF after reset; writing 0x5 clears PENDING[0] and PENDING[2], leaving 0xA;
       //    writing 0 changes nothing
       env.regmodel.INT_STATUS.read(status, value);
       check_status("INT_STATUS read", status);
       check_value("INT_STATUS reset value", value, RST_INT_STATUS);
       env.regmodel.INT_STATUS.write(status, uvm_reg_data_t'(32'h0000_0005));
       check_status("INT_STATUS W1C write", status);
       env.regmodel.INT_STATUS.read(status, value);
       check_value("INT_STATUS after W1C of 0x5", value, 32'h0000_000A);
       env.regmodel.INT_STATUS.mirror(status, UVM_CHECK);
       check_status("INT_STATUS mirror", status);
       env.regmodel.INT_STATUS.write(status, uvm_reg_data_t'(32'h0000_0000));
       check_status("INT_STATUS write of 0", status);
       env.regmodel.INT_STATUS.read(status, value);
       check_value("INT_STATUS after writing 0", value, 32'h0000_000A);

       // 6. the whole block once more: seven reads, each compared with its mirror
       env.regmodel.mirror(status, UVM_CHECK);
       check_status("block mirror", status);
     endtask
   endclass
   ```
   Count the bus accesses while you type: 3 for `SCRATCH0`, 2 for `SCRATCH1` (`set` sends nothing), 4 for `CONFIG`, 3 for `ID`, 6 for `INT_STATUS`, 7 for the block mirror: 25 transactions, all through the bridge, all observed by the APB monitor, all predicted.
2. In `tb/tests/bridge_test_pkg.sv` uncomment the line `// Phase 4:   `` `include "bridge_reg_access_test.sv" ``.
3. ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_reg_access_test
   ```
4. ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_reg_access_test SEED=2 PLUSARGS="+max_wait=4" VERB=UVM_HIGH
   ```
   In this log find the `INT_STATUS` write of `0x5`: the `APB_MON` line `WR addr=0x40000018 wdata=0x00000005 ...`, the `[REG_PREDICT] Observed WRITE transaction to register regmodel.INT_STATUS: value='h5 : updated value = 'ha` line right after it, and a few lines later the `AXI4L_DRV` line of the same write. The order is the lesson: the W1C policy was applied to the mirror by the predictor, from the APB side, before the AXI write response had even been handed back to the test.

**Check:** both runs print eight `REG_ACCESS` lines ending in `as expected` (`SCRATCH0 read-back`, `SCRATCH1 mirrored value`, `CONFIG reset value: 0x0000ff00`, `CONFIG after write: 0x00001234`, `ID after the write: 0xa5b50001`, `INT_STATUS reset value: 0x0000000f`, `INT_STATUS after W1C of 0x5: 0x0000000a`, `INT_STATUS after writing 0: 0x0000000a`), no `UVM_ERROR` at all, `SB_SUMMARY ... upstream=25 apb=25 matches=25 mismatches=0` and `=== TEST PASSED ===`; you found the three lines of item 4.

**Commit:**
```bash
git add -A
```
```bash
git commit -m "Add bridge_reg_access_test"
```

**Report:** the eight `REG_ACCESS` lines and the `SB_SUMMARY` and banner lines of item 3, and the three log lines of item 4.

- [ ] 4.7 done

---

### Step 4.8: See the register checker fail

**Goal:** proof that the register layer catches what it is there for: a wrong reset value in the completer, a wrong access policy in the completer, and a testbench that forgets to reset the mirror. Each sabotage is one line, undone with `git checkout --`.

**Read:** spec section 3.3 (the `RegModel` id) and section 5 rules 1 and 4; `ROADMAP.md` section 6, point 8.

**Do:**

1. A wrong reset value in the completer model, not in the register block. In `tb/env/bridge_apb_model.sv`, inside `reset()`, change
   ```systemverilog
       super.write(APB_BASE + OFF_ID,         RST_ID,         4'b1111);
   ```
   to
   ```systemverilog
       super.write(APB_BASE + OFF_ID,         RST_ID + 1,     4'b1111);
   ```
   so that `ID` resets to `0xA5B5_0002` while the register model still expects `0xA5B5_0001`. Run:
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_reg_hw_reset_test
   ```
   Two `UVM_ERROR` lines with the id `RegModel`, both saying `Register "regmodel.ID" value read from DUT (0x00000000a5b50002) does not match mirrored value (0x00000000a5b50001) (valid bit mask = 0x00000000ffffffff)` (the register layer prints its 64-bit values in full), each followed by a `UVM_INFO ... [RegModel] Field VALUE (regmodel.ID[31:0]) mismatch read=32'ha5b50002 mirrored=32'ha5b50001` line. The first error is the predictor's compare on read when the APB monitor saw the transfer; the second is the sequence's own `mirror(UVM_CHECK)` when the AXI read returned. The summary says `UVM_ERROR :    2` and the banner says `=== TEST FAILED ===`. Before Phase 4, only the hand-written `ID` check of `bridge_smoke_test` could have noticed this; now any register's reset value is checked without a line of test code.
2. Undo and rerun:
   ```bash
   git checkout -- tb/env/bridge_apb_model.sv
   ```
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_reg_hw_reset_test
   ```
3. A wrong access policy in the completer model: W1C turned into plain RW. In `tb/env/bridge_apb_model.sv`, inside `write`, change
   ```systemverilog
         OFF_INT_STATUS: super.write(a, cur & ~(merge(32'h0, data, strb) & MASK_INT_STATUS), 4'b1111);  // W1C
   ```
   to
   ```systemverilog
         OFF_INT_STATUS: super.write(a, merge(cur, data, strb) & MASK_INT_STATUS, 4'b1111);
   ```
   Run:
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_reg_access_test
   ```
   Four `UVM_ERROR` lines: `RegModel` for `regmodel.INT_STATUS` (read `0x5`, mirrored `0xa`) and `REG_ACCESS` `INT_STATUS after W1C of 0x5: read 0x5, expected 0x0000000a`, then, after the write of 0, `RegModel` again (read `0x0`, mirrored `0x5`) and `REG_ACCESS` `INT_STATUS after writing 0: read 0x0, expected 0x0000000a`. Notice that the `mirror(UVM_CHECK)` between them does not complain: after a mismatch the predictor records the value the hardware actually returned, so the mirror re-synchronizes to the DUT and only the next wrong behavior is caught. That is why the test checks values itself as well. Then run the bit bash on the same sabotage:
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_reg_bitbash_test
   ```
   Once the sequence reaches `INT_STATUS` (the registers come in whatever order the map lists them), the errors arrive in pairs: a `RegModel` line from the predictor's compare on read, then `[uvm_reg_bit_bash_seq] Writing a 0 in bit #0 of register "regmodel.INT_STATUS" with initial value 'h000000000000000f yielded 'h000000000000000e instead of 'h0000000000000001` (the three values are 64-bit `uvm_reg_data_t`, so `'h%h` prints sixteen hex digits). After ten errors the quit count set by the base test stops the run: the UVM summary appears, with `UVM_ERROR :   10`, but no banner, because `report_phase` never ran. The Python runner of Phase 7 treats a missing banner as a failure too.
4. Undo and rerun both:
   ```bash
   git checkout -- tb/env/bridge_apb_model.sv
   ```
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_reg_access_test
   ```
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_reg_bitbash_test
   ```
5. A testbench mistake: the mirror is never reset. In `tb/tests/bridge_base_test.sv`, inside `run_phase`, delete the line
   ```systemverilog
       env.regmodel.reset();          // every mirror and desired value to the reset column of spec section 5
   ```
   and run the smoke test:
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_smoke_test
   ```
   One `RegModel` error on the `ID` read: `value read from DUT (0x00000000a5b50001) does not match mirrored value (0x0000000000000000)`. The hardware is right; the model never learned its own reset values. The hardware reset test would not have caught this (its sequence calls `model.reset()` itself), which is why the reset belongs in the base test and runs for every test.
6. Undo and rerun:
   ```bash
   git checkout -- tb/tests/bridge_base_test.sv
   ```
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_smoke_test
   ```

**Check:** after item 6 `git status --short` prints nothing (every sabotage undone, nothing new to commit); the three final reruns pass with `=== TEST PASSED ===`; you saw `UVM_ERROR` lines with the id `RegModel` in items 1, 3 and 5, with the id `REG_ACCESS` in item 3, and with the id `uvm_reg_bit_bash_seq` in item 3's second run.

**Commit:** nothing to commit; the sabotages leave no change. Tick the box only after `git status --short` is empty.

**Report:** the two `RegModel` error lines of item 1, the four `UVM_ERROR` lines of item 3's first run and the first three of its second run, the `RegModel` line of item 5, and the banner lines of the three final reruns.

- [ ] 4.8 done

---

### Step 4.9: The Phase 3 tests with the register layer watching

**Goal:** every random test of Phase 3 still passes, and the register region is now fully checked: every register read in random traffic is compared with the mirror. Then the two rules of `bridge_reg_predictor` are each seen failing when removed.

**Read:** spec section 8.6 (what the scoreboard does and does not check in the register region) and 8.7 (the last sentence of the wiring paragraph).

**Do:**

1. The random test over the whole window, three seeds, then with wait states, then with twenty percent random `PSLVERR` on top. The first command builds; the others reuse the binary:
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_rand_test PLUSARGS="+n_items=300"
   ```
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_rand_test SEED=2 PLUSARGS="+n_items=300"
   ```
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_rand_test SEED=3 PLUSARGS="+n_items=300"
   ```
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_rand_test SEED=4 PLUSARGS="+n_items=300 +max_wait=8"
   ```
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_rand_test SEED=5 PLUSARGS="+n_items=300 +slverr_pct=20"
   ```
   In the last run about one register transfer in five completes with `PSLVERR`; the scoreboard checks the response, the predictor drops the transfer (rule 1), and the mirror stays right.
2. Count what the predictor did in one run:
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_rand_test SEED=6 PLUSARGS="+n_items=300" VERB=UVM_HIGH
   ```
   ```bash
   grep -c "\[REG_PREDICT\]" sim/runs/tb_axi4l_bridge/bridge_rand_test/seed_6/sim.log
   ```
   ```bash
   grep -c "\[REG_PREDICT_STRB\]" sim/runs/tb_axi4l_bridge/bridge_rand_test/seed_6/sim.log
   ```
   The first count is the number of register-region transfers, around 60 (twenty percent of 300). The second is the number of register writes with partial strobes that went through rule 2, around 30; on the lines for `CTRL`, `CONFIG`, `INT_EN` and `INT_STATUS` the two strobe patterns are identical (single-lane fields, nothing to repair), on the lines for `SCRATCH0`, `SCRATCH1` and `ID` the second pattern is `1111`. Pick one `SCRATCH` line and the `REG_PREDICT` line after it, and check by hand that the `updated value` keeps, in the lanes the original strobes left out, the bytes of that register's previous `updated value` (or zeros if it was never written).
3. The other Phase 3 tests, one seed each (the passive test needs its own build because of the define):
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_wait_test PLUSARGS="+n_items=200"
   ```
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_err_test PLUSARGS="+n_items=200"
   ```
   ```bash
   make run TOP=tb_axi4l_bridge TEST=bridge_b2b_test PLUSARGS="+n_items=300"
   ```
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_passive_apb_test DEFINES=+define+USE_RTL_COMPLETER PLUSARGS="+n_items=200"
   ```
4. Remove rule 1 and watch. In `tb/env/bridge_reg_predictor.sv` change
   ```systemverilog
       if (t.slverr) begin
   ```
   to
   ```systemverilog
       if (1'b0) begin
   ```
   and run the errored random traffic again:
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_rand_test SEED=5 PLUSARGS="+n_items=300 +slverr_pct=20"
   ```
   `RegModel` errors: an errored register read compares `0xdeadbeef` against the mirror, and an errored register write updates the mirror although the completer changed nothing, so the next good read of that register mismatches. With enough errors the quit count stops the run without a banner; either way the summary shows a nonzero `UVM_ERROR` count. The scoreboard stays silent throughout: every error was correctly reported on the AXI side, which is all it checks.
5. Undo and rerun:
   ```bash
   git checkout -- tb/env/bridge_reg_predictor.sv
   ```
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_rand_test SEED=5 PLUSARGS="+n_items=300 +slverr_pct=20"
   ```
6. Remove rule 2 and watch. In the same file change
   ```systemverilog
       if (!t.write || t.strb == 4'b1111) begin
   ```
   to
   ```systemverilog
       if (1'b1) begin
   ```
   so that every transfer goes straight to the library, and run:
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_rand_test PLUSARGS="+n_items=300"
   ```
   `RegModel` errors naming `regmodel.SCRATCH0` or `regmodel.SCRATCH1`: a partial-strobe write to a 32-bit field was predicted as a whole-field write or not at all, and the next read of that register disagrees with the mirror. If seed 1 happens to pass (it needs a partial write to a scratch register followed by a read of it), run seeds 2 and 3 with `make run`. No error ever names `CTRL`, `CONFIG`, `INT_EN` or `INT_STATUS`: their fields sit inside one byte lane, where the library's rule is exact.
7. Undo and rerun:
   ```bash
   git checkout -- tb/env/bridge_reg_predictor.sv
   ```
   ```bash
   make sim TOP=tb_axi4l_bridge TEST=bridge_rand_test PLUSARGS="+n_items=300"
   ```

**Check:** the ten runs of items 1 to 3 print `=== TEST PASSED ===` with `mismatches=0` and no `RegModel` line; item 2 printed two counts and you verified one rewritten write by hand; items 4 and 6 produced `UVM_ERROR` lines with the id `RegModel`, item 6's naming a scratch register; after item 7 `git status --short` is empty and the last run passed.

**Commit:** nothing to commit; the sabotages leave no change.

**Report:** the `SB_SUMMARY` and banner lines of the ten passing runs, the two counts of item 2 with the `REG_PREDICT_STRB` and `REG_PREDICT` pair you checked, and the first two `RegModel` lines of items 4 and 6.

- [ ] 4.9 done

---

### Step 4.10: Changelog, pull request, tag v0.3.0

**Goal:** the phase is merged into `main` and released as `v0.3.0`.

**Read:** git note, the sections on pull requests, on tags and releases, and on the changelog.

**Do:**

1. Add to `CHANGELOG.md` under `## [Unreleased]` a `### Added` list with one line each: the register model `bridge_reg_block` with `id_reg`, `ctrl_reg`, `config_reg`, `scratch_reg`, `int_en_reg` and `int_status_reg`, mapped at the APB window base; the adapters `apb_reg_adapter` and `axi4l_reg_adapter`; `bridge_reg_predictor`, the library predictor fed by the APB monitor, which drops errored transfers and repairs the prediction of partial-strobe writes to multi-lane fields; explicit prediction wiring in `bridge_env` (`set_auto_predict(0)`, `set_check_on_read(1)`, `set_sequencer` on the AXI4-Lite agent); `env.regmodel.reset()` in `bridge_base_test` while reset is asserted; the tests `bridge_reg_hw_reset_test`, `bridge_reg_bitbash_test` and `bridge_reg_access_test`. Add a `### Changed` line: every Phase 3 test now also compares each register read with the register model's mirror.
2. Tick every box of this file, then:
   ```bash
   git add -A
   ```
   ```bash
   git commit -m "Update the changelog, tick Phase 4"
   ```
   ```bash
   git push -u origin feat/phase4-register-model
   ```
   ```bash
   gh pr create --fill
   ```
   ```bash
   gh pr view --web
   ```
   Read the diff once, top to bottom. Look especially at `bridge_reg_block.sv` next to `bridge_apb_model.sv`: every number in one must appear in the other. Then:
   ```bash
   gh pr merge --merge --delete-branch
   ```
   ```bash
   git switch main
   ```
   ```bash
   git pull
   ```
3. Tag and release:
   ```bash
   git tag -a v0.3.0 -m "Register model with explicit prediction on the AXI4-Lite bridge"
   ```
   ```bash
   git push origin v0.3.0
   ```
   ```bash
   gh release create v0.3.0 --generate-notes --title "v0.3.0 Register model"
   ```

**Check:** `git tag` lists `v0.1.0`, `v0.2.0` and `v0.3.0`; the GitHub page shows the release; `gh pr list` is empty; `git log --oneline | head -3` on `main` shows the merge commit.

**Report:** the release URL and one paragraph in your own words: what the register layer checks that the scoreboard cannot, why the mirror is updated from the APB side and not from the test's own request, and which two library behaviors `bridge_reg_predictor` corrects. Phase 5 reuses every file of this phase on the AHB bridge, adding only `ahb_reg_adapter` and one `set_sequencer` line.

- [ ] 4.10 done
