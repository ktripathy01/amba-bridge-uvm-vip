# Architecture and specification

This is the specification you implement. Every name in this file (files, modules, classes, signals, registers, states, message ids, macros) is used by the roadmap, the learning notes, the Python runner and later conversations. Keep the names exactly as written. When a learning note or a tutorial uses a different name, this file wins.

Frozen on 2026-11-06 after verifying the protocol facts against Arm IHI 0024E (APB), IHI 0022H.c chapter B1 (AXI4-Lite) and IHI 0033C (AHB), the UVM facts against the Accellera uvm-core source, and the tool facts against the Verilator 5.054 documentation and changelog.

---

## 0. Design decisions (and why)

| Decision | Choice | Why |
|----------|--------|-----|
| Simulator | Verilator 5.054 (Homebrew), the only simulator | Only free simulator that runs natively on an Apple Silicon Mac and supports UVM 2020, covergroups (since 5.050), SVA and `bind` (since 5.052/5.054). DSim's free license ended 2026-09-01; Questa Intel Starter blocks `randomize()` and covergroups; Vivado xsim is x86-only and its 2026 free tier drops UVM. EDA Playground (Riviera-PRO, UVM 1.2) is for spot checks only. |
| UVM library | Accellera uvm-core, tag `2020.3.1` (IEEE 1800.2-2020), compiled with `+define+UVM_NO_DPI` | The recipe proven by Antmicro on Verilator. Without DPI only `+UVM_TESTNAME` is read by UVM itself; the base test reads every other plusarg with `$value$plusargs`. |
| Pin driving | Nonblocking assignments at `@(posedge clk)` in drivers; sampling at `@(posedge clk)` in monitors; **no clocking blocks** | Verilator issue 7688 (clocking blocks through virtual interfaces) was still open on 2026-11-06. |
| Four-state checks | None (`$isunknown`, X-propagation) | Verilator is two-state; such checks pass vacuously. |
| APB requester RTL | One shared module `apb_requester`, instantiated by both bridges | APB-side bugs are written once and caught under both testbenches; the APB checker binds to one module name. |
| APB completer (slave) in the testbench | A knob-driven `apb_completer_driver` with a pluggable `apb_completer_model` (plain byte memory by default; the environment plugs in the register semantics) | Simplest correct reactive slave; keeps project-specific registers out of the reusable agent. A sequence-driven responder is a stretch goal. |
| Memory map | One 4 KB APB window at `0x4000_0000` | Arm's peripheral base; one page, 1 KB-aligned regions; non-zero base teaches the offset-versus-address lesson that breaks register models. |
| Out-of-window addresses | Not generated in version 1 (AXI DECERR and AHB not-selected are stretch goals) | Keeps the scoreboard's "every upstream transaction has exactly one APB transfer" invariant. |
| Error data | Completer returns `0xDEAD_BEEF` with PSLVERR; bridges pass PRDATA through unchanged; scoreboard skips the data compare on errors; errored writes never change memory | One policy everywhere; the APB spec leaves errored data unspecified. |
| Reset | Asynchronous assertion at a random time, synchronous release; completer memory and registers reload; scoreboard and register model reset; partial transfers dropped | Matches the AXI and AHB reset wording and keeps responder, scoreboard and register mirror consistent. |
| PASS/FAIL banner | `$display("=== TEST PASSED ===")` or `=== TEST FAILED ===` from the base test's `report_phase`, computed from the UVM report server counts | No regex metacharacters; the Python runner anchors on it and on the UVM summary lines. |
| SVA reporting | Action blocks call the `uvm_error` macro with ids `APB_SVA`, `AXI4L_SVA`, `AHB_SVA` | Failures count in the UVM summary, so they fail the banner and the runner can identify the checker. |
| Terminology | Requester/Completer (APB), Manager/Subordinate (AXI, AHB), as in Arm's current documents; README mentions master/slave once | Matches the specifications you will read. |

---

## 1. What gets built

Three testbench tops share one set of source files.

```mermaid
flowchart LR
  subgraph T1["tb_axi4l_bridge"]
    A1[axi4l_agent<br/>manager, active] -- AXI4-Lite --> D1[axi4l_to_apb_bridge<br/>contains apb_requester]
    D1 -- APB4 --> P1[apb_agent<br/>completer, active or passive]
    A1 -. monitor .-> C1[axi4l_to_bus_txn] -.-> S1[bridge_scoreboard]
    P1 -. monitor .-> S1
    P1 -. monitor .-> R1[bridge_reg_predictor<br/>bridge_reg_block]
  end
  subgraph T2["tb_ahb_bridge"]
    A2[ahb_agent<br/>manager, active] -- AHB-Lite --> D2[ahb_to_apb_bridge<br/>contains apb_requester]
    D2 -- APB4 --> P2[apb_agent<br/>completer, active or passive]
    A2 -. monitor .-> C2[ahb_to_bus_txn] -.-> S2[bridge_scoreboard]
    P2 -. monitor .-> S2
    P2 -. monitor .-> R2[bridge_reg_predictor<br/>bridge_reg_block]
  end
```

- `tb_apb_unit`: the APB agent in requester mode driving your own small RTL memory (`apb_mem_completer`), or (with `+define+USE_UVM_COMPLETER`) a second APB agent in completer role. Built first, to learn UVM on the simplest bus.
- `tb_axi4l_bridge`: the AXI4-Lite-to-APB bridge, verified by `bridge_env` with `upstream_kind = UPSTREAM_AXI4L`.
- `tb_ahb_bridge`: the AHB-Lite-to-APB bridge, verified by the same `bridge_env` with `upstream_kind = UPSTREAM_AHB`.

Shared by both bridge testbenches (same source, instantiated twice): `apb_agent` (as completer), `bridge_apb_model`, `bridge_scoreboard`, `bridge_reg_block` with its adapters and predictor, `apb_sva`, `clk_rst_if`, `bus_txn`, the test library, the Makefile and the Python runner.

---

## 2. Global parameters

| Parameter | Value |
|-----------|-------|
| Address width | 32 bits, byte addresses, on all three buses |
| Data width | 32 bits |
| Strobe width | 4 bits (APB `PSTRB`, AXI `WSTRB`; AHB derives lanes from `HSIZE` and `HADDR[1:0]`) |
| Clock | one clock `clk` (period 10 ns) drives both sides of a bridge (`PCLK = ACLK = HCLK`) |
| Reset | one active-low reset `rst_n` (`PRESETn = ARESETn = HRESETn`), asserted asynchronously, released synchronously |
| Endianness | little endian: byte 0 is bits [7:0]; strobe bit 0 covers byte 0 |
| Protocol versions | APB4 signal set as defined in IHI 0024E; AXI4-Lite as in IHI 0022H.c chapter B1; AHB-Lite subset as in IHI 0033C (no AHB5 additions) |
| Timescale | no `timescale` directives in any file; Verilator is run with `--timescale 1ns/1ps`; every delay literal carries a unit (`#10ns`) |

No module or interface takes parameters in version 1 (32-bit everywhere). Parameterizing widths is a stretch goal.

---

## 3. Canonical names

### 3.1 Signal spelling

Every AMBA signal is spelled in UPPERCASE exactly as Arm spells it (`PSEL`, `PENABLE`, `PRESETn`, `HREADYOUT`, `AWVALID`, `ARESETn`). Everything else (modules, classes, variables, files, ids) is lowercase with underscores. SystemVerilog is case-sensitive and the `bind ... (.*)` connections require exact spelling.

### 3.2 Files, modules, classes

| Thing | Name |
|-------|------|
| Repository | `amba-bridge-uvm-vip`, cloned at `~/dev/amba-bridge-uvm-vip` (never inside Google Drive, never a path with spaces) |
| RTL modules | `apb_requester`, `axi4l_to_apb_bridge`, `ahb_to_apb_bridge`, `apb_mem_completer` (one file each in `rtl/`, file name = module name + `.sv`) |
| Shared constants | package `bridge_map_pkg` (`tb/common/bridge_map_pkg.sv`), compiled first |
| Clock and reset | interface `clk_rst_if` (`tb/common/clk_rst_if.sv`), signals `clk`, `rst_n` |
| Bus interfaces | `apb_if`, `axi4l_if`, `ahb_if` (each carries its own clock and reset ports named per the protocol: `PCLK`/`PRESETn`, `ACLK`/`ARESETn`, `HCLK`/`HRESETn`) |
| VIP packages | `apb_pkg`, `axi4l_pkg`, `ahb_pkg` (each package `include`s its class files) |
| APB classes | `apb_seq_item`, `apb_config`, `apb_completer_model`, `apb_requester_driver`, `apb_completer_driver`, `apb_monitor`, `apb_sequencer` (typedef), `apb_coverage`, `apb_agent`; sequences `apb_base_seq`, `apb_write_seq`, `apb_read_seq`, `apb_rand_seq` |
| AXI4-Lite classes | `axi4l_seq_item`, `axi4l_config`, `axi4l_manager_driver`, `axi4l_monitor`, `axi4l_sequencer` (typedef), `axi4l_coverage`, `axi4l_agent`; sequences `axi4l_base_seq`, `axi4l_write_seq`, `axi4l_read_seq`, `axi4l_rand_seq` |
| AHB-Lite classes | `ahb_seq_item`, `ahb_config`, `ahb_manager_driver`, `ahb_monitor`, `ahb_sequencer` (typedef), `ahb_coverage`, `ahb_agent`; sequences `ahb_base_seq`, `ahb_write_seq`, `ahb_read_seq`, `ahb_rand_seq` |
| Environment package | `bridge_env_pkg`: `bus_txn`, `axi4l_to_bus_txn`, `ahb_to_bus_txn`, `bridge_apb_model`, `bridge_scoreboard`, `bridge_reg_block` (and its register classes), `apb_reg_adapter`, `axi4l_reg_adapter`, `ahb_reg_adapter`, `bridge_reg_predictor`, `bridge_env_config`, `bridge_env` |
| Test packages | `apb_unit_pkg` (`apb_unit_env`, `apb_unit_base_test`, `apb_smoke_test`, `apb_rand_test`, `apb_agent_pair_test`), `bridge_test_pkg` (`bridge_base_test`, the `bridge_*_test` classes and `ahb_pipeline_test` of section 10) |
| SVA | modules `apb_sva`, `axi4l_sva`, `ahb_sva` in `tb/sva/`; bind modules `tb_axi4l_bridge_binds`, `tb_ahb_bridge_binds` |
| Tops | `tb_apb_unit`, `tb_axi4l_bridge`, `tb_ahb_bridge` in `tb/top/` |
| File lists | `flist/tb_apb_unit.f`, `flist/tb_axi4l_bridge.f`, `flist/tb_ahb_bridge.f` (named after the top they build, so the Makefile finds them from `TOP`) |
| Verilator waivers | `verilator/uvm_waivers.vlt` |
| Scripts | `scripts/get_uvm.sh`, `scripts/regress.py`, `scripts/testlist.json`, `scripts/bugs.json`, `scripts/cov_report.py`, `scripts/test_parse_log.py` (self-test of the log parser) |
| Build and run output | `sim/build/<key>/` and `sim/runs/<top>/<test>/seed_<N>/` (both ignored by git) |
| Committed results | `reports/regression_summary.md`, `reports/coverage_summary.md`, `reports/bug_matrix.md`, `reports/merged.dat`, `reports/merged_<top>.dat` |

### 3.3 Message ids and labels

| Kind | Scheme | Examples |
|------|--------|----------|
| Scoreboard errors | `SB_<WHAT>` | `SB_MISSING_APB`, `SB_EXTRA_APB`, `SB_FIELD_MISMATCH`, `SB_RESP_MISMATCH`, `SB_RDATA_MISMATCH`, `SB_REF_MEM_MISMATCH`; info `SB_SUMMARY`, `SB_MATCH`, `SB_RESET` |
| SVA checker ids (the `uvm_error` id) | `<BUS>_SVA` | `APB_SVA`, `AXI4L_SVA`, `AHB_SVA` |
| Assertion labels | `a_<bus>_<rule>` | `a_apb_setup_one_cycle`, `a_axi_bvalid_stable`, `a_ahb_error_two_cycles` |
| Cover property labels | `c_<bus>_<event>` | `c_apb_back_to_back`, `c_axi_w_before_aw` |
| Covergroups | `cg_<bus>` inside `<bus>_coverage`; coverpoints `cp_<name>`; crosses `x_<a>_<b>` | `cg_apb`, `cp_wait`, `x_dir_err` |
| Register-layer mismatches | UVM's own id | `RegModel` (printed by the library) |
| Test result | `$display` lines | `=== TEST PASSED ===`, `=== TEST FAILED ===` |
| Bug macros | `BUG_<AREA>_<WHAT>` | `BUG_APB_PENABLE_EARLY` (section 12) |
| Build defines | `USE_RTL_COMPLETER`, `USE_UVM_COMPLETER`, `APB_MEM_WS` | `USE_RTL_COMPLETER` puts `apb_mem_completer` instead of the UVM completer in a bridge top; `USE_UVM_COMPLETER` removes `apb_mem_completer` from `tb_apb_unit` so two APB agents talk to each other; `APB_MEM_WS=<n>` sets the RTL memory's wait states in `tb_apb_unit` |

---

## 4. Memory map (`bridge_map_pkg`)

One 4 KB window. All addresses are byte addresses. Offsets are relative to `APB_BASE`.

```systemverilog
package bridge_map_pkg;
  localparam logic [31:0] APB_BASE = 32'h4000_0000;  // window = APB_BASE .. APB_BASE + 'hFFF
  // offsets inside the window
  localparam logic [11:0] REG_LO  = 12'h000, REG_HI  = 12'h01B;  // seven 32-bit registers
  localparam logic [11:0] HOLE_LO = 12'h01C, HOLE_HI = 12'h3FF;  // unmapped
  localparam logic [11:0] MEM_LO  = 12'h400, MEM_HI  = 12'hBFF;  // 2 KB memory, 512 words
  localparam logic [11:0] RSVD_LO = 12'hC00, RSVD_HI = 12'hFFF;  // unmapped
  localparam int          MAX_APB_WAIT_STATES = 16;              // upper bound any completer knob may use

  function automatic bit in_window (logic [31:0] a); return a[31:12] == APB_BASE[31:12]; endfunction
  function automatic bit is_reg    (logic [31:0] a); return in_window(a) && (a[11:0] <= REG_HI); endfunction
  function automatic bit is_mem    (logic [31:0] a); return in_window(a) && (a[11:0] >= MEM_LO) && (a[11:0] <= MEM_HI); endfunction
  function automatic bit is_mapped (logic [31:0] a); return is_reg(a) || is_mem(a); endfunction
endpackage
```

| Offsets | Region | Behavior of the completer |
|---------|--------|---------------------------|
| `0x000` to `0x01B` | registers (section 5) | register semantics; OKAY |
| `0x01C` to `0x3FF` | hole | unmapped: PSLVERR, no state change (when `err_on_unmapped = 1`, the default) |
| `0x400` to `0xBFF` | memory | byte-strobed read/write memory; never-written bytes read `default_byte` (`0x00`); OKAY |
| `0xC00` to `0xFFF` | reserved | unmapped: PSLVERR, no state change |
| outside the window | no region | not generated by the agents in version 1 (see section 0) |

Random error injection (`slverr_pct`) applies on top of this map to mapped addresses. The scoreboard never predicts PSLVERR; it treats the PSLVERR the APB monitor observed as the truth and checks that the upstream response agrees (section 8.6).

Every component that needs an address class calls the package functions. No address literal appears anywhere else. `docs/memory_map.md` in the repository repeats this table for readers.

---

## 5. Register map (`bridge_reg_block`)

Map created with `create_map("default_map", bridge_map_pkg::APB_BASE, 4, UVM_LITTLE_ENDIAN, 1)` and registers added at their byte **offsets** (`add_reg(ID, 'h000, "RO")` and so on). The UVM map looks registers up by base plus offset, so a base of zero would silently break prediction.

| Offset | Name | Access | Reset | Fields (msb:lsb) |
|--------|------|--------|-------|------------------|
| `0x000` | `ID` | RO | `0xA5B5_0001` | `VALUE[31:0]` |
| `0x004` | `CTRL` | RW | `0x0000_0000` | `MODE[2:1]`, `EN[0]`; bits 31:3 unimplemented |
| `0x008` | `CONFIG` | RW | `0x0000_FF00` | `THRESH[15:8]` reset `0xFF`, `PRESCALE[7:0]` reset `0x00`; bits 31:16 unimplemented |
| `0x00C` | `SCRATCH0` | RW | `0x0000_0000` | `DATA[31:0]` |
| `0x010` | `SCRATCH1` | RW | `0x0000_0000` | `DATA[31:0]` |
| `0x014` | `INT_EN` | RW | `0x0000_0000` | `EN[3:0]`; bits 31:4 unimplemented |
| `0x018` | `INT_STATUS` | W1C | `0x0000_000F` | `PENDING[3:0]`; writing 1 clears a bit, writing 0 leaves it; bits 31:4 unimplemented |

Rules the completer model (`bridge_apb_model`, section 8.3) follows so that the register model's mirror always matches:

1. After reset every register holds its reset value.
2. RW registers store exactly what was written under the active byte strobes; unimplemented bits always read 0 (mask them on write).
3. RO registers ignore writes and respond OKAY.
4. W1C: for each strobed byte, `PENDING &= ~wdata_byte`; the result always reads back.
5. No register changes by itself (no hardware-set bits), so every field is declared with `volatile = 0` and the register layer's compare-on-read is meaningful.
6. Register-window offsets not in the table (`0x01C` and up) are holes (PSLVERR).

Field declarations use `configure(parent, size, lsb_pos, access, volatile = 0, reset, has_reset = 1, is_rand = 0, individually_accessible = 1)`. The register model's `reset()` and the model's `reset()` must produce the same values.

---

## 6. RTL specifications (the design you write)

All RTL uses `always_ff @(posedge CLK or negedge RESETn)` with asynchronous active-low reset, `always_comb` for next-state and output logic, `logic` types, and `typedef enum logic [N:0]` state types. No latches, no `initial` blocks (except the `BUG_ACTIVE` banner of section 12, which exists only inside bug `ifdef` branches), no `#` delays. Every output of a bridge is driven from registers or from registered state (no combinational path from an input to an output of the same interface, per the AXI specification's A3.1.1 rule).

### 6.1 `rtl/apb_requester.sv` (shared by both bridges)

Ports:

| Direction | Name | Width | Meaning |
|-----------|------|-------|---------|
| in | `PCLK`, `PRESETn` | 1 | clock, active-low reset |
| in | `req_valid` | 1 | a request is offered this cycle |
| out | `req_ready` | 1 | high when the requester is in `IDLE` and can accept |
| in | `req_write` | 1 | 1 = write |
| in | `req_addr` | 32 | byte address |
| in | `req_wdata` | 32 | write data |
| in | `req_strb` | 4 | byte strobes (bridge drives `4'b0000` for reads) |
| in | `req_prot` | 3 | protection, passed to `PPROT` |
| out | `rsp_valid` | 1 | one-cycle pulse: the APB transfer completed in the previous cycle |
| out | `rsp_rdata` | 32 | read data captured at completion (any value on writes) |
| out | `rsp_slverr` | 1 | `PSLVERR` captured at completion |
| out | `PSEL`, `PENABLE`, `PWRITE` | 1 | APB |
| out | `PADDR`, `PWDATA` | 32 | APB |
| out | `PSTRB` | 4 | APB |
| out | `PPROT` | 3 | APB |
| in | `PRDATA` | 32 | APB |
| in | `PREADY`, `PSLVERR` | 1 | APB |

State `state_t {IDLE, SETUP, ACCESS}`. Registers: `addr_r`, `write_r`, `wdata_r`, `strb_r`, `prot_r`, `rsp_valid`, `rsp_rdata`, `rsp_slverr`.

Behavior:

1. `req_ready = (state == IDLE)`. When `req_valid && req_ready` at a clock edge, capture all `req_*` fields; next state `SETUP`.
2. `SETUP` (exactly one cycle): `PSEL = 1`, `PENABLE = 0`, `PWRITE = write_r`, `PADDR = {addr_r[31:2], 2'b00}`, `PWDATA = wdata_r`, `PSTRB = write_r ? strb_r : 4'b0000`, `PPROT = prot_r`. Next state `ACCESS`.
3. `ACCESS`: same outputs with `PENABLE = 1`. Stay while `PREADY == 0`. At the edge where `PREADY == 1`: `rsp_rdata <= PRDATA`, `rsp_slverr <= PSLVERR`, `rsp_valid <= 1`, next state `IDLE`.
4. `IDLE`: `PSEL = 0`, `PENABLE = 0`; `rsp_valid` is high for exactly the first `IDLE` cycle after a completion, then low.
5. Reset: `state = IDLE`, `rsp_valid = 0`, all APB outputs 0.

The bridges never raise `req_valid` while a transfer is in flight, so `req_ready` is always 1 when they do. The `req_ready` port exists so that the module is reusable.

Timing with a zero-wait completer: request handshake at edge 0, `SETUP` in cycle 1, `ACCESS` in cycle 2 (`PREADY` sampled at edge 3), `rsp_valid` during cycle 3.

### 6.2 `rtl/axi4l_to_apb_bridge.sv`

Ports: `ACLK`, `ARESETn`; write address `AWADDR[31:0]`, `AWPROT[2:0]`, `AWVALID` (in), `AWREADY` (out); write data `WDATA[31:0]`, `WSTRB[3:0]`, `WVALID` (in), `WREADY` (out); write response `BRESP[1:0]`, `BVALID` (out), `BREADY` (in); read address `ARADDR[31:0]`, `ARPROT[2:0]`, `ARVALID` (in), `ARREADY` (out); read data `RDATA[31:0]`, `RRESP[1:0]`, `RVALID` (out), `RREADY` (in); APB outputs `PSEL`, `PENABLE`, `PWRITE`, `PADDR`, `PWDATA`, `PSTRB`, `PPROT` and inputs `PRDATA`, `PREADY`, `PSLVERR` (wired straight to the `apb_requester` instance `u_apb_requester`, whose `PCLK`/`PRESETn` are `ACLK`/`ARESETn`).

Registers: capture flags `aw_cap`, `w_cap`, `ar_cap`; payload `aw_addr_r`, `aw_prot_r`, `w_data_r`, `w_strb_r`, `ar_addr_r`, `ar_prot_r`; response `rdata_r`, `slverr_r`; `state_t {IDLE, WRITE, READ, W_RESP, R_DATA}`.

Behavior:

1. **Accepting requests.** `AWREADY = (state == IDLE) && !aw_cap`; `WREADY = (state == IDLE) && !w_cap`; `ARREADY = (state == IDLE) && !ar_cap`. On a handshake (VALID and READY both high at an edge) store the payload and set the flag. AW and W may arrive in either order or together. The READY outputs depend only on registers, never on the VALID inputs.
2. **Choosing.** In `IDLE`: `do_write = aw_cap && w_cap`; `do_read = ar_cap && !do_write` (a complete write wins over a waiting read). `req_valid = (state == IDLE) && (do_write || do_read)`; `req_write = do_write`; `req_addr`, `req_prot` from the chosen channel; `req_wdata = w_data_r`; `req_strb = do_write ? w_strb_r : 4'b0000`. Next state `WRITE` or `READ`.
3. `WRITE`: wait for `rsp_valid`; then `slverr_r <= rsp_slverr`; next `W_RESP`.
4. `W_RESP`: `BVALID = 1`, `BRESP = slverr_r ? 2'b10 : 2'b00` (SLVERR or OKAY). Hold both until `BREADY` is high at an edge; then clear `aw_cap` and `w_cap`; next `IDLE`.
5. `READ`: wait for `rsp_valid`; then `rdata_r <= rsp_rdata`, `slverr_r <= rsp_slverr`; next `R_DATA`.
6. `R_DATA`: `RVALID = 1`, `RDATA = rdata_r`, `RRESP = slverr_r ? 2'b10 : 2'b00`. Hold until `RREADY`; then clear `ar_cap`; next `IDLE`.
7. Reset: state `IDLE`, all flags 0, `BVALID = 0`, `RVALID = 0`.
8. `DECERR` (`2'b11`) is never generated in version 1. Stretch: `DECERR` without an APB transfer for addresses outside the window.

Timing with a zero-wait completer and `BREADY` high: AW and W handshake at edge 0; request to the requester in cycle 0; `SETUP` cycle 1; `ACCESS` cycle 2; `rsp_valid` cycle 3; `W_RESP` from cycle 4; B handshake at edge 5. Reads: AR handshake edge 0, R handshake edge 5.

### 6.3 `rtl/ahb_to_apb_bridge.sv`

Ports: `HCLK`, `HRESETn`; address phase `HSEL`, `HADDR[31:0]`, `HTRANS[1:0]`, `HWRITE`, `HSIZE[2:0]`, `HBURST[2:0]`, `HPROT[3:0]`, `HREADY` (in: the system-wide ready; the top wires it to `HREADYOUT`); data phase `HWDATA[31:0]` (in), `HRDATA[31:0]`, `HREADYOUT`, `HRESP` (out); APB as in 6.2 through `u_apb_requester`.

Registers: `addr_r`, `write_r`, `size_r`, `prot_r`, `rdata_r`; `state_t {IDLE, REQ, WAIT, DONE, ERR1, ERR2}`.

Behavior:

1. **Address-phase capture** happens at an edge where `HSEL && HREADY && HTRANS[1]` (`NONSEQ 2'b10` or `SEQ 2'b11`) and the state is one of `IDLE`, `DONE`, `ERR2` (the states with `HREADYOUT = 1`). Store `HADDR`, `HWRITE`, `HSIZE`, `HPROT`. Next state `REQ`. `IDLE` (`2'b00`) and `BUSY` (`2'b01`) transfers, and cycles with `HSEL = 0`, are never captured and get a zero-wait OKAY (that is what `IDLE`, `DONE` and `ERR2` already drive).
2. `REQ` (the first data-phase cycle; `HWDATA` is valid now): `HREADYOUT = 0`, `HRESP = 0`, `req_valid = 1`, `req_write = write_r`, `req_addr = addr_r`, `req_wdata = HWDATA` (pass-through; the manager holds `HWDATA` while `HREADY` is low), `req_strb` from the table below for writes and `4'b0000` for reads, `req_prot = 3'b000` (fixed; mapping `HPROT` to `PPROT` is a documented stretch). Next state `WAIT`.
3. `WAIT`: `HREADYOUT = 0`. On `rsp_valid`: `rdata_r <= rsp_rdata`; next `DONE` if `rsp_slverr == 0`, else `ERR1`.
4. `DONE`: `HREADYOUT = 1`, `HRESP = 0`, `HRDATA = rdata_r`. Capture allowed (rule 1); next `REQ` or `IDLE`.
5. `ERR1`: `HREADYOUT = 0`, `HRESP = 1`. Next `ERR2`.
6. `ERR2`: `HREADYOUT = 1`, `HRESP = 1`, `HRDATA = rdata_r`. Capture allowed (the manager may present `IDLE` to cancel its next transfer, which is simply not captured).
7. `IDLE`: `HREADYOUT = 1`, `HRESP = 0`.
8. Reset: state `IDLE`, `HREADYOUT = 1`, `HRESP = 0`.

Strobe table (little endian) for writes:

| `HSIZE` | Meaning | `HADDR[1:0]` | `req_strb` |
|---------|---------|--------------|------------|
| `3'b010` | word | `00` | `4'b1111` |
| `3'b001` | halfword | `00` / `10` | `4'b0011` / `4'b1100` |
| `3'b000` | byte | `00` / `01` / `10` / `11` | `4'b0001` / `4'b0010` / `4'b0100` / `4'b1000` |

Sizes above word are illegal on a 32-bit bus and never generated. The requester forces `PADDR[1:0] = 00`; the strobes carry the lane.

Timing with a zero-wait completer: address phase accepted at edge 0; `REQ` cycle 0; `SETUP` 1; `ACCESS` 2; `rsp_valid` 3; `DONE` cycle 4 (`HREADYOUT = 1`), so the data phase lasts 5 cycles (4 wait states). An error adds one cycle (`ERR1` cycle 4, `ERR2` cycle 5).

### 6.4 `rtl/apb_mem_completer.sv` (your first design, used by `tb_apb_unit` and by the passive-mode test)

Ports: the APB completer side (`PCLK`, `PRESETn`, `PSEL`, `PENABLE`, `PWRITE`, `PADDR[31:0]`, `PWDATA[31:0]`, `PSTRB[3:0]`, `PPROT[2:0]` in; `PREADY`, `PRDATA[31:0]`, `PSLVERR` out). Parameter `WAIT_STATES` (default 0, maximum `MAX_APB_WAIT_STATES`).

Behavior: a 512-word memory (`logic [31:0] mem [0:511]`, index `PADDR[10:2]`) that implements the memory region of section 4 only. In `ACCESS` (`PSEL && PENABLE`) it counts `WAIT_STATES` cycles with `PREADY = 0`, then drives `PREADY = 1` for one cycle; if `bridge_map_pkg::is_mem(PADDR)` is false it drives `PSLVERR = 1` and changes nothing; otherwise a write updates the strobed bytes at the completing edge and a read presents `mem[PADDR[10:2]]` on `PRDATA` in the completing cycle. `PSLVERR = 0` and `PREADY = 0` when idle. Reset clears the memory (one `mem <= '{default: 32'h0};` assignment in the reset branch).

### 6.5 Error mapping

| APB result | AXI4-Lite `BRESP`/`RRESP` | AHB-Lite response |
|------------|---------------------------|-------------------|
| `PSLVERR = 0` | `2'b00` OKAY | `HRESP = 0`, one-cycle completion |
| `PSLVERR = 1` | `2'b10` SLVERR | `HRESP = 1` for two cycles (`HREADYOUT` 0 then 1) |

`EXOKAY` (`2'b01`) is illegal on AXI4-Lite and never generated; `DECERR` is not generated in version 1.

---

## 7. Policies (one place for every cross-component rule)

### 7.1 Clock and reset (`clk_rst_if`)

```systemverilog
interface clk_rst_if;
  logic clk = 1'b0;
  logic rst_n = 1'b0;                 // in reset at time zero
  always #5ns clk = ~clk;             // 10 ns period
  task automatic apply_reset(int cycles);
    #($urandom_range(1, 9) * 1ns);    // asynchronous assertion at a random point in the cycle
    rst_n = 1'b0;
    repeat (cycles) @(posedge clk);
    rst_n <= 1'b1;                    // synchronous release just after a rising edge
  endtask
  task automatic wait_cycles(int n);
    repeat (n) @(posedge clk);
  endtask
endinterface
```

The base test calls `apply_reset(5)` at the start of `run_phase`; the reset test calls it again during traffic.

Reset behavior of every component:

| Component | During reset | After release |
|-----------|--------------|---------------|
| RTL | all state registers to their reset values (`IDLE`, flags 0, VALIDs 0, `HREADYOUT = 1`) | normal |
| `apb_requester_driver`, `axi4l_manager_driver`, `ahb_manager_driver` | drive idle levels immediately (fork/join_any on `negedge rst_n`), finish the in-flight item with `aborted = 1` and `item_done` | wait for `rst_n` high and a clock edge before driving the next item |
| `apb_completer_driver` | drive `PREADY = 0`, `PSLVERR = 0`, `PRDATA = 0`; drop the in-flight transfer; call `model.reset()` | normal |
| monitors | drop the partial transaction, publish nothing | normal |
| `bridge_scoreboard` | clear `apb_q`, clear `ref_mem` | normal |
| `bridge_reg_block` | the test calls `regmodel.reset()` while reset is asserted | normal |
| coverage | nothing sampled | normal |

`bridge_apb_model.reset()` reloads the register reset values and clears the memory (`clear_mem_on_reset = 1` always in this project); the scoreboard's `ref_mem` is cleared at the same time, so both agree. `docs/reset_policy.md` in the repository repeats this table.

### 7.2 Errors and data

- `PSLVERR` sources: unmapped address (`err_on_unmapped = 1`, default) or random injection (`slverr_pct`, default 0, applied to mapped addresses).
- On `PSLVERR` the completer drives `PRDATA = err_rdata` (`32'hDEAD_BEEF`) and changes no state. Bridges pass `PRDATA` through unchanged. The scoreboard checks that the upstream response encodes the error (6.5) and skips every data check and memory update for that transaction. The register predictor drops errored transfers.
- Register tests run with `slverr_pct = 0`.

### 7.3 Alignment

Upstream agents generate aligned addresses only (AXI: `addr[1:0] == 0`; AHB: aligned to `HSIZE`). The requester forces `PADDR[1:0] = 00`. The APB checker's project rule `a_apb_addr_aligned` flags any unaligned `PADDR`. The scoreboard compares word addresses (`addr[31:2]`) and strobes.

### 7.4 Wait states and bounded liveness

Completer knobs `min_wait_states`/`max_wait_states` (default 0/0) never exceed `bridge_map_pkg::MAX_APB_WAIT_STATES` (16). Checker bounds derive from it: `apb_sva` parameter `MAX_WAIT = MAX_APB_WAIT_STATES + 1`; `axi4l_sva` `MAX_RESP = MAX_APB_WAIT_STATES + 8`; `ahb_sva` `MAX_WAIT_AHB = MAX_APB_WAIT_STATES + 8`. These bounds are testbench rules (the protocols allow unlimited wait states); the README says so.

### 7.5 Idle PREADY

The completer drives `PREADY = 0` when not completing a transfer. Knob `pready_idle_random = 1` (stress tests) toggles `PREADY` randomly while `PENABLE` is low, which the APB spec allows and which catches bridges that sample `PREADY` in `SETUP`.

---

## 8. Verification components

### 8.1 Interfaces (no clocking blocks, no modports)

```systemverilog
interface apb_if (input logic PCLK, input logic PRESETn);
  logic        PSEL, PENABLE, PWRITE, PREADY, PSLVERR;
  logic [31:0] PADDR, PWDATA, PRDATA;
  logic [3:0]  PSTRB;
  logic [2:0]  PPROT;
endinterface
```

`axi4l_if (input logic ACLK, input logic ARESETn)` carries the nineteen AXI4-Lite signals of 6.2; `ahb_if (input logic HCLK, input logic HRESETn)` carries `HSEL`, `HADDR`, `HTRANS`, `HWRITE`, `HSIZE`, `HBURST`, `HPROT`, `HREADY`, `HWDATA`, `HRDATA`, `HREADYOUT`, `HRESP`. Tops connect `clk_rst_if.clk` and `.rst_n` to every interface's clock and reset ports. Drivers write interface signals with nonblocking assignments at `@(posedge <CLK>)`; monitors read them at `@(posedge <CLK>)`. Virtual interface types are written identically everywhere (`virtual apb_if`), because a mismatch makes `uvm_config_db::get` fail silently.

### 8.2 APB agent (`apb_pkg`)

`apb_seq_item`: `rand bit [31:0] addr; rand bit write; rand bit [31:0] wdata; rand bit [3:0] strb; rand bit [2:0] prot; rand int unsigned idle_cycles;` (cycles with `PSEL = 0` the requester driver inserts before the transfer, constrained 0 to 3) and the observed fields `bit [31:0] rdata; bit slverr; int wait_states; int idle_before; bit aborted; time start_time, end_time;`. Constraints: `c_aligned: addr[1:0] == 2'b00;` `c_read_strb: !write -> strb == 4'b0000;` `c_idle: idle_cycles inside {[0:3]};`. Implements `do_copy`, `do_compare`, `convert2string` by hand (no field macros).

`apb_config`: `virtual apb_if vif; uvm_active_passive_enum is_active = UVM_ACTIVE; apb_role_e role = APB_REQUESTER;` (`typedef enum {APB_REQUESTER, APB_COMPLETER} apb_role_e;`) `bit has_coverage = 1;` completer knobs `int min_wait_states = 0; int max_wait_states = 0; int slverr_pct = 0; bit err_on_unmapped = 1; bit pready_idle_random = 0; bit clear_mem_on_reset = 1; bit [7:0] default_byte = 8'h00; bit [31:0] err_rdata = 32'hDEAD_BEEF; apb_completer_model model;` (null means the completer driver creates the default model).

`apb_completer_model extends uvm_object`: `bit [7:0] mem [bit [31:0]];` (sparse, keyed by byte address) and `bit [7:0] default_byte;` with virtual functions `void reset()` (clears `mem`), `bit is_mapped(bit [31:0] addr)` (base: 1), `bit [31:0] read(bit [31:0] addr)` (four bytes from `{addr[31:2], 2'b00}`, `default_byte` for missing), `void write(bit [31:0] addr, bit [31:0] data, bit [3:0] strb)` (strobed bytes). The agent never knows about registers.

`apb_requester_driver extends uvm_driver #(apb_seq_item)`: `forever`: `get_next_item(req)`; wait `req.idle_cycles` edges with `PSEL <= 0`; at an edge drive `PSEL <= 1, PENABLE <= 0` and the payload; at the next edge `PENABLE <= 1`; then at every edge sample `PREADY`: if 0 count a wait state, if 1 capture `PRDATA`, `PSLVERR` into `req`, drive `PSEL <= 0, PENABLE <= 0`; `item_done()`. Reset handling per 7.1 (Phase 6).

`apb_completer_driver extends uvm_component`: `forever @(posedge vif.PCLK)`: when `vif.PSEL && !vif.PENABLE` is sampled (the SETUP cycle): choose `n_wait` in `[min_wait_states:max_wait_states]`, decide `slverr` (unmapped, or `$urandom_range(1,100) <= slverr_pct`), compute `rdata` (`model.read` or `err_rdata`); then `repeat (n_wait) begin vif.PREADY <= 0; @(posedge vif.PCLK); end`; then `vif.PREADY <= 1; vif.PRDATA <= rdata; vif.PSLVERR <= slverr; @(posedge vif.PCLK);` (this is the completing edge) `if (vif.PWRITE && !slverr) model.write(vif.PADDR, vif.PWDATA, vif.PSTRB); vif.PREADY <= 0; vif.PSLVERR <= 0;`. With `pready_idle_random` the idle value of `PREADY` is `$urandom` instead of 0. Reset handling per 7.1.

`apb_monitor extends uvm_monitor`: `uvm_analysis_port #(apb_seq_item) ap;` at every edge (outside reset): count idle edges; on `PSEL && !PENABLE` create an item from the pins (`start_time`, `idle_before`); on `PSEL && PENABLE`: if `PREADY` capture `PRDATA`, `PSLVERR`, `wait_states`, `end_time` and `ap.write(item)`, else `wait_states++`. Every published item is a new object.

`apb_sequencer`: `typedef uvm_sequencer #(apb_seq_item) apb_sequencer;`

`apb_coverage extends uvm_subscriber #(apb_seq_item)`: `covergroup cg_apb with function sample(bit is_write, bit slverr, int wait_states, bit [3:0] strb, bit [11:0] offset, int idle_before);` with `cp_dir`, `cp_err`, `cp_wait {zero = {0}; one = {1}; few = {[2:4]}; many = {[5:16]}}`, `cp_strb iff (write) {b0001, b0010, b0100, b1000, b0011, b1100, b1111, other = default}`, `cp_region {regs = {[12'h000:12'h01B]}; hole = {[12'h01C:12'h3FF]}; mem = {[12'h400:12'hBFF]}; rsvd = {[12'hC00:12'hFFF]}}`, `cp_gap {b2b = {0}; one = {1}; more = {[2:100]}}`, crosses `x_dir_err`, `x_dir_wait`, `x_region_err`. `cg_apb = new();` in the constructor; `write()` calls `cg_apb.sample(t.write, t.slverr, t.wait_states, t.strb, t.addr[11:0], t.idle_before)`.

`apb_agent extends uvm_agent`: receives its `apb_config` through its `cfg` handle, which the parent assigns right after `type_id::create` and before the child's `build_phase` runs (fatal if null); the agent copies the same handle into its monitor and drivers the same way. Only the virtual interfaces, `upstream_kind`, `apb_passive` and `use_uvm_completer` travel through `uvm_config_db`; the agent always builds `apb_monitor` and (if `has_coverage`) `apb_coverage`; if `UVM_ACTIVE`: role `APB_REQUESTER` builds `apb_sequencer` and `apb_requester_driver`, role `APB_COMPLETER` builds `apb_completer_driver`. Passive mode builds only the monitor and coverage.

Sequences (`apb_seq_lib.sv`): `apb_base_seq extends uvm_sequence #(apb_seq_item)`; `apb_write_seq` (fields `addr`, `data`, `strb`), `apb_read_seq` (`addr`, returns `data`), `apb_rand_seq` (`n_items`; a main address range `addr_lo`..`addr_hi` and an alternate range `alt_lo`..`alt_hi` that `pct_alt` percent of the items use, chosen with `$urandom_range`, then `randomize() with { addr inside {[lo:hi]}; }`; `expect_alt_err` and `check_rdata` control the sequence-level read-after-write check against its `expected[]` model; the AXI4-Lite and AHB-Lite random sequences use the same knob names). All sequences use `start_item`/`finish_item` and `uvm_fatal` on a failed `randomize()`; no `uvm_do` macros (they do not exist in IEEE 1800.2 libraries).

### 8.3 Environment-side APB model (`bridge_apb_model extends apb_completer_model`)

Overrides `is_mapped` (`bridge_map_pkg::is_mapped`), `reset` (reload the seven register values, clear the memory), `read`/`write` (register offsets per section 5; memory region through the base class). The environment creates it and stores it in `apb_config.model` before the agent is built.

### 8.4 AXI4-Lite agent (`axi4l_pkg`)

`axi4l_seq_item`: `rand bit [31:0] addr; rand bit write; rand bit [31:0] wdata; rand bit [3:0] strb; rand bit [2:0] prot; rand int unsigned aw_delay, w_delay, ar_delay, bready_delay, rready_delay;` observed `bit [31:0] rdata; bit [1:0] resp; aw_w_order_e order` (`AW_FIRST`, `W_FIRST`, `SAME_CYCLE`), `bit aborted; time start_time, end_time;`. Constraints: `addr[1:0] == 0`, delays `inside {[0:3]}`.

`axi4l_config`: `vif`, `is_active`, `has_coverage`, `int max_delay = 3`.

`axi4l_manager_driver extends uvm_driver #(axi4l_seq_item)`: one transaction at a time. Write: `fork` an AW thread (wait `aw_delay` edges, `AWVALID <= 1` with payload, hold until `AWREADY` sampled high, then `AWVALID <= 0`) and a W thread (same with `w_delay`) `join`; then the response: if `bready_delay == 0`, drive `BREADY <= 1` at once (the READY-before-VALID shape) and wait for `BVALID` sampled high; otherwise keep `BREADY` low until exactly `bready_delay` edges have sampled `BVALID` high (back-pressure), then `BREADY <= 1`; in both cases capture `BRESP` at the edge where `BVALID && BREADY`, then `BREADY <= 0`. Read: AR thread, then the same two shapes for `RREADY`/`RVALID`, capture `RDATA`/`RRESP`. Counting the delay from `BVALID` (not from the request) matters because the bridge answers only after about five cycles, so a delay counted from the request would never produce back-pressure. A VALID, once raised, stays high with stable payload until the handshake (the driver never looks at READY before raising VALID). `item_done()` with the response fields filled in.

`axi4l_monitor`: five handshake watchers; a write item is published at the B handshake edge once AW, W and B have all been seen (recording `order`), a read item at the R handshake edge.

`axi4l_coverage`: `cg_axi4l` with `cp_dir`, `cp_resp {okay = {2'b00}; slverr = {2'b10}}`, `cp_order`, `cp_strb iff (is_write)`, `cp_bready_delay {zero = {0}; some = {[1:3]}}`, `cp_rready_delay`, `cp_region` (offset bins as in 8.2), crosses `x_dir_resp`, `x_order_resp`.

`axi4l_agent`, sequences `axi4l_base_seq`, `axi4l_write_seq`, `axi4l_read_seq`, `axi4l_rand_seq` (same region-percentage scheme as APB).

### 8.5 AHB-Lite agent (`ahb_pkg`)

`ahb_seq_item`: `rand bit [31:0] addr; rand bit write; rand bit [2:0] size; rand bit [31:0] wdata; rand bit [3:0] prot; rand int unsigned idle_cycles;` observed `bit [31:0] rdata; bit resp; int wait_states; int idle_before; bit aborted; time start_time, end_time;`. Constraints: `size inside {0, 1, 2}`; `size == 1 -> addr[0] == 0`; `size == 2 -> addr[1:0] == 0`; `idle_cycles inside {[0:2]}`; `prot == 4'b0011` (the default data access). `HBURST` is always `SINGLE` and `HTRANS` always `NONSEQ` in version 1 (bursts are a stretch goal; the bridge needs no burst logic because it keys on `HTRANS[1]`).

`ahb_config`: `vif`, `is_active`, `has_coverage`, `bit pipelined = 0`.

`ahb_manager_driver extends uvm_driver #(ahb_seq_item)`, two modes:

- `pipelined = 0` (built first; used by register tests): `get_next_item`; drive `idle_cycles` IDLE address phases; drive the address phase (`HTRANS <= NONSEQ`, `HADDR`, `HWRITE`, `HSIZE`, `HBURST <= 0`, `HPROT`) and hold it until `HREADY` is sampled high; then drive `HTRANS <= IDLE` and `HWDATA <= wdata` for the data phase; wait for `HREADY` high, capture `HRDATA`/`HRESP` (a 1 is ERROR; its first cycle has `HREADY` low, so the capture happens in the second); fill `req`; `item_done()`.
- `pipelined = 1` (added in Phase 5): the address phase of the next item is presented in the same cycle the previous data phase starts, so that `HTRANS` is `NONSEQ` in consecutive accepted cycles; `item_done()` is called when the address phase is accepted, and the response fields are written into the same item object when its data phase completes (sequences in pipelined tests do not read `rdata`; the scoreboard checks data). The register adapter is never used with `pipelined = 1`.

`ahb_monitor`: at each edge with `HREADY` high: complete the data phase of the previously captured address phase (capture `HRDATA`, `HRESP`, `wait_states`, publish), then capture a new address phase if `HSEL && HTRANS[1]`. `HWDATA` is captured at the first data-phase edge. Transfers with `HSEL = 0` or `HTRANS` `IDLE`/`BUSY` are not published.

`ahb_coverage`: `cg_ahb` with `cp_dir`, `cp_size {byte_t, half, word}` (`byte` is a SystemVerilog keyword and cannot name a bin), `cp_resp {okay, error}`, `cp_wait`, `cp_gap {b2b = {0}; one = {1}; more}`, `cp_lane` (`addr[1:0]` iff `size != 2`), `cp_region`, crosses `x_dir_resp`, `x_size_dir`.

`ahb_agent`, sequences `ahb_base_seq`, `ahb_write_seq`, `ahb_read_seq`, `ahb_rand_seq`.

### 8.6 Generic transaction, converters, scoreboard (`bridge_env_pkg`)

`bus_txn extends uvm_sequence_item`: `bit [31:0] addr; bit write; bit [31:0] wdata; bit [3:0] strb; bit [31:0] rdata; bit resp_err; upstream_kind_e src; time start_time, end_time;` (`typedef enum {UPSTREAM_AXI4L, UPSTREAM_AHB} upstream_kind_e;`).

`axi4l_to_bus_txn extends uvm_subscriber #(axi4l_seq_item)` and `ahb_to_bus_txn extends uvm_subscriber #(ahb_seq_item)`, each with `uvm_analysis_port #(bus_txn) ap`. The AHB converter computes `strb` from `size` and `addr[1:0]` (6.3 table) and sets `addr = {addr[31:2], 2'b00}`; `resp_err = (HRESP == 1)`; the AXI converter sets `resp_err = (resp != 2'b00)`.

`bridge_scoreboard extends uvm_component` with `uvm_analysis_imp_decl(_up)` and `uvm_analysis_imp_decl(_apb)` (ports `up_imp`, `apb_imp`), `apb_seq_item apb_q[$]`, `bit [7:0] ref_mem [bit [31:0]]`, counters. The APB transfer always completes before the upstream response handshake, so APB items arrive first.

1. `write_apb(apb_seq_item t)`: push a copy on `apb_q`.
2. `write_up(bus_txn u)`: if `apb_q` is empty: `uvm_error("SB_MISSING_APB", ...)`, return. Pop `a = apb_q.pop_front()`. Compare `u.addr[31:2]` with `a.addr[31:2]`, `u.write` with `a.write`, for writes `u.strb` with `a.strb` and the strobed bytes of `u.wdata` with `a.wdata` (`SB_FIELD_MISMATCH` naming the field). Compare `u.resp_err` with `a.slverr` (`SB_RESP_MISMATCH`). If `a.slverr`: done (no data checks, no memory update). Else for reads: `u.rdata == a.rdata` (`SB_RDATA_MISMATCH`); if `bridge_map_pkg::is_mem(a.addr)`: `a.rdata` equals the four `ref_mem` bytes (`default_byte` for missing) (`SB_REF_MEM_MISMATCH`). For writes in the memory region: update the strobed bytes of `ref_mem`. Register-region data is checked by the register layer, not here.
3. `check_phase`: `apb_q` must be empty (`SB_EXTRA_APB` per leftover item).
4. `report_phase`: `SB_SUMMARY` with counts of upstream transactions, APB transfers, matches and mismatches. Each matched pair is reported as `SB_MATCH` at `UVM_HIGH`; the reset watcher reports `SB_RESET` at `UVM_LOW` when it clears its state.
5. Reset: clear `apb_q` and `ref_mem` (a watcher task in `run_phase`: `forever begin wait (!clk_rst_vif.rst_n); apb_q.delete(); ref_mem.delete(); wait (clk_rst_vif.rst_n); end`, where `clk_rst_vif` is the `virtual clk_rst_if` handle the env passes to the scoreboard).

### 8.7 Register model, adapters, predictor

`bridge_reg_block extends uvm_reg_block` with register classes `id_reg`, `ctrl_reg`, `config_reg`, `scratch_reg` (two instances), `int_en_reg`, `int_status_reg` (fields per section 5), `default_map` per section 5, `lock_model()` in `build()`.

Adapters: `axi4l_reg_adapter extends uvm_reg_adapter` (`reg2bus` fills an `axi4l_seq_item` with zero delays and `strb` from `rw.byte_en`; `bus2reg` fills `rw.data`, `rw.status = (resp == 0) ? UVM_IS_OK : UVM_NOT_OK`), `ahb_reg_adapter` (word size), `apb_reg_adapter` (`bus2reg` from an observed `apb_seq_item`, used by the predictor; `reg2bus` implemented but unused). All adapters set `supports_byte_enable = 1` and `provides_responses = 0`, so the drivers must fill `rdata`/`resp` into the request item before `item_done`.

`bridge_reg_predictor extends uvm_reg_predictor #(apb_seq_item)`: overrides `write(apb_seq_item t)` with two rules before calling `super.write(t)`. Rule 1: `if (t.slverr) return;` because the library predictor updates the mirror regardless of status. Rule 2: for a write whose `strb` is not `4'b1111` to a register with a field that spans several byte lanes (`ID.VALUE`, `SCRATCH0.DATA`, `SCRATCH1.DATA`), the unstrobed bytes of a copy of the item are replaced by the mirrored bytes and its `strb` is set to `4'b1111`, because the library's `uvm_reg_field::do_predict` ignores a write whose lowest byte enable is clear and takes the whole data word otherwise, which leaves the mirror wrong after a partial write and makes `set_check_on_read(1)` report a false `RegModel` error in `bridge_rand_test` (Phase 4 shows it). Reads and full-word writes go to `super.write(t)` unchanged.

Environment wiring: `regmodel.default_map.set_sequencer(upstream_sequencer, upstream_adapter)`; `regmodel.default_map.set_auto_predict(0)`; `regmodel.default_map.set_check_on_read(1)`; `predictor.map = regmodel.default_map; predictor.adapter = apb_adapter; apb_agent.monitor.ap.connect(predictor.bus_in)`. The mirror therefore changes only when the APB monitor observes a transfer on the far side of the bridge, so every register test also tests the bridge, and every observed read is compared against the mirror (`RegModel` error on mismatch).

### 8.8 Environment

`bridge_env_config extends uvm_object`: `upstream_kind_e upstream_kind; bit apb_passive = 0; bit has_coverage = 1; apb_config apb_cfg; axi4l_config axi4l_cfg; ahb_config ahb_cfg; virtual clk_rst_if clk_rst_vif;` (the three bus-config handles are created by the base test and filled with the virtual interfaces and knobs before the env is built).

`bridge_env extends uvm_env`: builds the upstream agent and converter selected by `upstream_kind`, `apb_agent` in completer role (`UVM_PASSIVE` when `apb_passive`), `bridge_apb_model` (plugged into `apb_config.model`), `bridge_scoreboard`, `bridge_reg_block`, the adapters and `bridge_reg_predictor`; connects monitors to converter, scoreboard and predictor. No virtual sequencer in version 1: tests coordinate traffic and reset with `fork`.

### 8.9 Base test and the run contract

`bridge_base_test extends uvm_test` (and `apb_unit_base_test` for the unit bench):

- `build_phase`: create the env config; read knobs with `$value$plusargs` (`+n_items=`, `+min_wait=`, `+max_wait=`, `+slverr_pct=`, `+pready_idle_random=`, `+pipelined=`); get the virtual interfaces set by the top; build the env.
- `start_of_simulation_phase`: read `+UVM_VERBOSITY=<name>` yourself and call `uvm_root::get().set_report_verbosity_level_hier(level)`; `uvm_report_server::get_server().set_max_quit_count(10)`; `uvm_root::get().set_timeout(1ms, 0)` (overridable with `+timeout_ns=`). UVM reads none of these itself under `UVM_NO_DPI`.
- `end_of_elaboration_phase`: `uvm_root::get().print_topology()`.
- `run_phase`: `phase.raise_objection(this)`; `clk_rst_vif.apply_reset(5)`; `regmodel.reset()` while in reset (bridge tests); `clk_rst_vif.wait_cycles(1)` (one idle edge before traffic, in both base tests; on the AXI top it makes the first VALID rise at an edge after `ARESETn` was first sampled high, IHI 0022H.c A3.1.2); `main_seq()` (a virtual task each test overrides); `phase.get_objection().set_drain_time(this, 200ns)`; `phase.drop_objection(this)`.
- `report_phase`: `uvm_report_server svr = uvm_report_server::get_server(); if (svr.get_severity_count(UVM_ERROR) == 0 && svr.get_severity_count(UVM_FATAL) == 0) $display("=== TEST PASSED ==="); else $display("=== TEST FAILED ===");`

The Python runner declares a run passed only when the log contains the UVM Report Summary with `UVM_ERROR :    0` and `UVM_FATAL :    0`, no `%Error` lines from Verilator, and the `=== TEST PASSED ===` line. Exit codes are never trusted.

### 8.10 SVA checkers (`tb/sva/`)

Each checker is a `module` whose ports are named exactly like the signals of the module it is bound to, so the bind uses `(.*)`. Each imports `uvm_pkg::*` and includes `uvm_macros.svh`; each assertion's action block is `else `` `uvm_error(<ID>, $sformatf("%m <label>: <values with $sampled()>")) `` with no semicolon after the macro (it expands to a `begin ... end` block). Every protocol rule has `disable iff (!<RESETn>)`; reset-behavior rules have none. Rules are written `a |-> ##1 b`, never `|=>`; liveness is bounded with the section 7.4 parameters. Each checker prints `checker alive: %m` once at time zero so the log proves the bind took effect.

`apb_sva` (bound to `apb_requester`; instantiated directly in `tb_apb_unit`):

| Label | Rule |
|-------|------|
| `a_apb_first_cycle_is_setup` | `$rose(PSEL) \|-> !PENABLE` |
| `a_apb_setup_one_cycle` | `PSEL && !PENABLE \|-> ##1 (PSEL && PENABLE)` |
| `a_apb_access_holds_until_ready` | `PSEL && PENABLE && !PREADY \|-> ##1 (PSEL && PENABLE)` |
| `a_apb_penable_drops_after_ready` | `PSEL && PENABLE && PREADY \|-> ##1 !PENABLE` |
| `a_apb_no_penable_without_psel` | `PENABLE \|-> PSEL` |
| `a_apb_stable_ctrl` | `PSEL && PENABLE \|-> $stable(PADDR) && $stable(PWRITE) && $stable(PSTRB) && $stable(PPROT)` |
| `a_apb_stable_wdata` | `PSEL && PENABLE && PWRITE \|-> $stable(PWDATA)` |
| `a_apb_pstrb_zero_on_read` | `PSEL && !PWRITE \|-> PSTRB == 4'b0000` |
| `a_apb_addr_aligned` (project rule) | `PSEL \|-> PADDR[1:0] == 2'b00` |
| `a_apb_bounded_wait` (testbench rule) | `$rose(PENABLE) \|-> ##[0:MAX_WAIT] PREADY` |
| `a_apb_idle_in_reset` (no disable iff) | `!PRESETn \|-> !PSEL && !PENABLE` |
| covers | `c_apb_write_zero_wait`, `c_apb_read_waited`, `c_apb_slverr`, `c_apb_back_to_back` (`PSEL && PENABLE && PREADY ##1 PSEL && !PENABLE`), `c_apb_pready_high_in_setup` |

`axi4l_sva` (bound to `axi4l_to_apb_bridge`); auxiliary flags `aw_done`, `w_done`, `ar_done` kept in an `always_ff` (set on the handshake, cleared on the B or R handshake):

| Label | Rule |
|-------|------|
| `a_axi_awvalid_stable` | `AWVALID && !AWREADY \|-> ##1 AWVALID && $stable(AWADDR) && $stable(AWPROT)` |
| `a_axi_wvalid_stable` | same for `WVALID`, `WDATA`, `WSTRB` |
| `a_axi_arvalid_stable` | same for `ARVALID`, `ARADDR`, `ARPROT` |
| `a_axi_bvalid_stable` | `BVALID && !BREADY \|-> ##1 BVALID && $stable(BRESP)` |
| `a_axi_rvalid_stable` | `RVALID && !RREADY \|-> ##1 RVALID && $stable(RDATA) && $stable(RRESP)` |
| `a_axi_b_after_aw_w` | `BVALID \|-> aw_done && w_done` |
| `a_axi_r_after_ar` | `RVALID \|-> ar_done` |
| `a_axi_no_exokay` | `(BVALID \|-> BRESP != 2'b01)` and `(RVALID \|-> RRESP != 2'b01)` |
| `a_axi_bounded_write` (testbench rule) | `aw_done && w_done && !BVALID \|-> ##[1:MAX_RESP] BVALID` |
| `a_axi_bounded_read` | `ar_done && !RVALID \|-> ##[1:MAX_RESP] RVALID` |
| `a_axi_valid_low_in_reset` (no disable iff) | `!ARESETn \|-> !BVALID && !RVALID && !AWVALID && !WVALID && !ARVALID` and `$rose(ARESETn) \|-> !BVALID && !RVALID` |
| covers | `c_axi_aw_before_w`, `c_axi_w_before_aw`, `c_axi_same_cycle`, `c_axi_bready_backpressure`, `c_axi_rready_backpressure`, `c_axi_slverr_b`, `c_axi_slverr_r` |

`ahb_sva` (bound to `ahb_to_apb_bridge`, so it sees the AHB ports and the APB ports of the bridge); auxiliary registers kept in an `always_ff` with asynchronous reset: `accepted` (an address phase was accepted at the previous HREADY-high edge), `dphase_write` (the current data phase is a write), `acc_cnt` (number of edges so far where `HSEL && HREADY && HTRANS[1]`, that is accepted AHB address phases) and `apb_cnt` (number of edges so far where `PSEL && PENABLE && PREADY`, that is completed APB transfers issued by the bridge):

| Label | Rule |
|-------|------|
| `a_ahb_addr_stable_when_wait` | `!HREADY && !HRESP && HSEL && HTRANS[1] \|-> ##1 $stable(HADDR) && $stable(HTRANS) && $stable(HWRITE) && $stable(HSIZE)` (the ERROR cycle is exempt) |
| `a_ahb_hwdata_stable_when_wait` | `!HREADY && dphase_write \|-> ##1 $stable(HWDATA)` |
| `a_ahb_idle_busy_zero_wait` | `HSEL && HREADY && !HTRANS[1] \|-> ##1 HREADYOUT && !HRESP` |
| `a_ahb_error_first_cycle_ready_low` | `$rose(HRESP) \|-> !HREADYOUT` |
| `a_ahb_error_two_cycles` | `HRESP && !HREADYOUT \|-> ##1 HRESP && HREADYOUT` |
| `a_ahb_error_ends` (bridge rule: this bridge always runs `REQ` and `WAIT` before `ERR1`; IHI 0033C itself lets the next transfer's first ERROR cycle follow at once) | `HRESP && HREADYOUT \|-> ##1 !HRESP` |
| `a_ahb_pipelining_lockstep` | `(acc_cnt - apb_cnt) inside {0, 1}` at every edge: every accepted AHB address phase produces exactly one APB transfer, and the bridge never has a second transfer in flight. Counting APB completions (not AHB completions) is what makes the rule able to fail: a bridge that captures without `HREADY` qualification issues APB transfers that no accepted phase asked for, and `apb_cnt` overtakes `acc_cnt`. |
| `a_ahb_bounded_wait` (testbench rule) | `accepted && !HREADYOUT \|-> ##[1:MAX_WAIT_AHB] HREADYOUT` |
| `a_ahb_readyout_high_in_reset` (no disable iff) | `!HRESETn \|-> HREADYOUT` |
| `a_ahb_htrans_idle_in_reset` (no disable iff; checks the agent) | `!HRESETn \|-> HTRANS == 2'b00` |
| covers | `c_ahb_back_to_back` (an address phase accepted at the same HREADY-high edge that completes a data phase), `c_ahb_wait_states`, `c_ahb_error`, `c_ahb_byte`, `c_ahb_halfword` |

Bind modules: `tb_axi4l_bridge_binds` contains `bind apb_requester apb_sva u_apb_sva (.*);` and `bind axi4l_to_apb_bridge axi4l_sva u_axi4l_sva (.*);`; `tb_ahb_bridge_binds` contains the APB bind and `bind ahb_to_apb_bridge ahb_sva u_ahb_sva (.*);`. Each top instantiates its bind module once. Verilator binds by module name only.

---

## 9. Repository layout

```
amba-bridge-uvm-vip/
  README.md  LICENSE  .gitignore  CHANGELOG.md  Makefile  ROADMAP.md
  roadmap/                 phase0_setup.md ... phase9_release.md
  docs/                    architecture.md (this file)  memory_map.md  reset_policy.md
                           coverage_plan.md  bug_injection.md  learn/*.md
  rtl/                     apb_requester.sv  axi4l_to_apb_bridge.sv  ahb_to_apb_bridge.sv  apb_mem_completer.sv
  tb/common/               bridge_map_pkg.sv  clk_rst_if.sv
  tb/apb/                  apb_if.sv  apb_pkg.sv  apb_seq_item.sv  apb_config.sv  apb_completer_model.sv
                           apb_requester_driver.sv  apb_completer_driver.sv  apb_monitor.sv
                           apb_coverage.sv  apb_agent.sv  apb_seq_lib.sv
  tb/axi4l/                axi4l_if.sv  axi4l_pkg.sv  axi4l_seq_item.sv  axi4l_config.sv
                           axi4l_manager_driver.sv  axi4l_monitor.sv  axi4l_coverage.sv  axi4l_agent.sv  axi4l_seq_lib.sv
  tb/ahb/                  ahb_if.sv  ahb_pkg.sv  ahb_seq_item.sv  ahb_config.sv
                           ahb_manager_driver.sv  ahb_monitor.sv  ahb_coverage.sv  ahb_agent.sv  ahb_seq_lib.sv
  tb/env/                  bridge_env_pkg.sv  bus_txn.sv  axi4l_to_bus_txn.sv  ahb_to_bus_txn.sv
                           bridge_apb_model.sv  bridge_scoreboard.sv  bridge_reg_block.sv
                           apb_reg_adapter.sv  axi4l_reg_adapter.sv  ahb_reg_adapter.sv  bridge_reg_predictor.sv
                           bridge_env_config.sv  bridge_env.sv
  tb/apb_unit/             apb_unit_pkg.sv  apb_unit_env.sv  apb_unit_base_test.sv  apb_smoke_test.sv  apb_rand_test.sv  apb_agent_pair_test.sv
  tb/tests/                bridge_test_pkg.sv  bridge_base_test.sv  bridge_<name>_test.sv ...  ahb_pipeline_test.sv
  tb/sva/                  apb_sva.sv  axi4l_sva.sv  ahb_sva.sv  tb_axi4l_bridge_binds.sv  tb_ahb_bridge_binds.sv
  tb/top/                  tb_apb_unit.sv  tb_axi4l_bridge.sv  tb_ahb_bridge.sv
  flist/                   tb_apb_unit.f  tb_axi4l_bridge.f  tb_ahb_bridge.f
  verilator/               uvm_waivers.vlt
  scripts/                 get_uvm.sh  regress.py  testlist.json  bugs.json  cov_report.py  test_parse_log.py
  reports/                 regression_summary.md  coverage_summary.md  bug_matrix.md  merged.dat  merged_<top>.dat
  sandbox/                 learning exercises (committed)
  .vscode/                 settings.json
  .github/workflows/       ci.yml               (optional; Phase 9 step 9.3)
  sim/                     build/  runs/        (ignored by git)
  uvm/                     uvm-core/            (ignored by git; fetched by scripts/get_uvm.sh)
```

The tops: `tb_apb_unit` instantiates `clk_rst_if`, `apb_if`, `apb_mem_completer`, `apb_sva` (direct instance, ports connected to the interface signals), publishes the virtual interfaces with `uvm_config_db` and calls `run_test()`. `tb_axi4l_bridge` adds `axi4l_if`, the DUT, the bind module and `` `ifdef USE_RTL_COMPLETER `` an `apb_mem_completer` on the APB interface (otherwise the UVM completer drives it). `tb_ahb_bridge` additionally has `assign ahb_vif.HSEL = bridge_map_pkg::in_window(ahb_vif.HADDR);` and `assign ahb_vif.HREADY = ahb_vif.HREADYOUT;`. Each top also contains `initial if ($test$plusargs("WAVES")) begin $dumpfile("waves.fst"); $dumpvars; end`.

---

## 10. Test list

| Top | Test | What it does |
|-----|------|--------------|
| `tb_apb_unit` | `apb_smoke_test` | one write and one read-back through the requester agent and `apb_mem_completer`, then one read of a hole that must return PSLVERR |
| `tb_apb_unit` | `apb_rand_test` | `n_items` random transfers (memory and hole regions), sequence-level read-after-write check |
| `tb_apb_unit` | `apb_agent_pair_test` | build with `+define+USE_UVM_COMPLETER`: the APB agent in requester role drives the APB agent in completer role on one interface, random wait states, random `PREADY` when idle, optional `slverr_pct`; no RTL |
| both bridges | `bridge_smoke_test` | one write, one read-back of it, one read of `ID`; zero wait states, no errors |
| both bridges | `bridge_rand_test` | `n_items` random transfers over all regions, zero wait states, `slverr_pct = 0` |
| both bridges | `bridge_wait_test` | random wait states `0..8`, `pready_idle_random = 1` |
| both bridges | `bridge_err_test` | holes and reserved region plus `slverr_pct = 20` |
| both bridges | `bridge_b2b_test` | response delays zero, request delays 0 to 1 (with every delay zero, AW and W would always arrive together), `idle_cycles = 0`: AXI AW/W in every order back-to-back; AHB `pipelined = 1` |
| both bridges | `bridge_reset_test` | traffic, three mid-traffic resets at random times, traffic |
| both bridges | `bridge_reg_hw_reset_test` | `uvm_reg_hw_reset_seq` on `bridge_reg_block` |
| both bridges | `bridge_reg_bitbash_test` | `uvm_reg_bit_bash_seq` |
| both bridges | `bridge_reg_access_test` | write/read/mirror/update by name, W1C and RO behavior, `INT_STATUS` clearing |
| both bridges | `bridge_passive_apb_test` | build with `+define+USE_RTL_COMPLETER`; `apb_mem_completer` is the completer, the APB agent is `UVM_PASSIVE`; stimulus in the memory region; scoreboard still checks everything |
| both bridges | `bridge_stress_test` | everything random, long, wait states, errors, back-to-back |
| `tb_ahb_bridge` | `ahb_pipeline_test` | `pipelined = 1`, zero idle cycles, mixed sizes, wait states 0 to 4 |

Tests select the upstream through `+UVM_TESTNAME` only; the top tells the env which bus it has (`upstream_kind` in the config db).

---

## 11. Coverage plan

Functional coverage is closed on the merged seeded regression (`verilator_coverage --write`), separately for each top, with every defined bin hit or listed in `docs/coverage_plan.md` with a reason. Bins that one environment cannot reach are listed there before coding:

| Covergroup | Bin | `tb_axi4l_bridge` | `tb_ahb_bridge` |
|------------|-----|-------------------|-----------------|
| `cg_apb.cp_strb` | `b0001`, `b0010`, `b0100`, `b1000`, `b0011`, `b1100` | reachable (random `WSTRB`) | reachable (byte and halfword sizes) |
| `cg_apb.cp_strb` | `other` (for example `4'b0101`) | reachable | unreachable; a `default` bin is not counted, so no exclusion is needed |
| `cg_apb.cp_wait.many` | 5 to 16 wait states | reachable (`bridge_wait_test`, `bridge_stress_test`) | reachable |
| `cg_apb.cp_gap.b2b` | back-to-back APB transfers | unreachable (the AXI bridge needs cycles between transfers), excluded | unreachable for the same reason, excluded |
| `cg_apb.cp_gap.one` | one idle cycle between APB transfers | unreachable (the shortest gap through the AXI bridge is 4 idle cycles), excluded | unreachable (3 idle cycles), excluded |
| `cg_apb.x_region_err` | `<hole,okay>`, `<rsvd,okay>` | unreachable (an unmapped offset always answers PSLVERR), excluded | unreachable, excluded |
| `apb_sva` cover | `c_apb_back_to_back` | unreachable (same reason as `cp_gap.b2b`), excluded | unreachable, excluded |
| `cg_axi4l.*` | all | reachable | not present |
| `cg_ahb.cp_gap.b2b` | pipelined back-to-back | not present | reachable (`ahb_pipeline_test`) |

Cover properties (`c_*`) are reported from the same merged data. Line coverage of `rtl/` is a stretch (`--coverage-line` with the UVM library excluded through the waivers file).

---

## 12. Injected bugs (compile-time macros in the RTL, default off)

Each macro wraps one `ifdef BUG_x` / `else` (golden code) / `endif` in the RTL only. Inside the `ifdef` branch the RTL also contains `initial $display("BUG_ACTIVE: BUG_x");`, the only `initial` block ever allowed in RTL (it exists only in bug builds, and the runner reports `CONFIG_ERROR` when the banner is missing from a bug run's log, which catches a misspelled macro that silently compiled the golden code). The runner compiles with exactly one `+define+BUG_x`, requires the golden build to pass first, greps the RTL for the macro name, requires the banner, and passes a bug run only when the run fails **and** one of the expected ids appears (`CAUGHT_BY_EXPECTED`); a failure for another id is `CAUGHT_BY_OTHER` and needs a written explanation; a passing bug run is `MISSED`. A checker counts as trusted only after it has caught at least one injected bug; the README publishes the generated `reports/bug_matrix.md` and the hand-maintained trust table.

| Macro | Module | Effect | Expected id(s) (first that must fire) | Exposing test |
|-------|--------|--------|----------------------------------------|---------------|
| `BUG_APB_PENABLE_EARLY` | `apb_requester` | `PENABLE = 1` already in `SETUP` | `APB_SVA` (`a_apb_first_cycle_is_setup`) | `bridge_smoke_test` |
| `BUG_APB_ADDR_CHANGES_IN_ACCESS` | `apb_requester` | `PADDR` incremented by 4 during `ACCESS` | `APB_SVA` (`a_apb_stable_ctrl`) | `bridge_smoke_test` |
| `BUG_APB_IGNORE_PREADY` | `apb_requester` | leaves `ACCESS` after one cycle regardless of `PREADY` | `APB_SVA` (`a_apb_access_holds_until_ready`) | `bridge_wait_test` |
| `BUG_APB_PSTRB_ON_READ` | `apb_requester` | `PSTRB = 4'b1111` on reads | `APB_SVA` (`a_apb_pstrb_zero_on_read`) | `bridge_smoke_test` |
| `BUG_APB_IGNORE_PSLVERR` | `apb_requester` | `rsp_slverr` always 0 | `SB_RESP_MISMATCH` | `bridge_err_test` |
| `BUG_APB_UNALIGNED_PADDR` | `apb_requester` | `PADDR[1:0]` passed through | `APB_SVA` (`a_apb_addr_aligned`) | `ahb_pipeline_test` |
| `BUG_APB_PSEL_NOT_RESET` | `apb_requester` | state register not reset | `APB_SVA` (`a_apb_idle_in_reset`) or `SB_*` | `bridge_reset_test` with a seed chosen so that a reset lands inside a transfer (Phase 8 step 8.6 hunts it) |
| `BUG_AXI_BVALID_DROP` | `axi4l_to_apb_bridge` | `BVALID` dropped after one cycle without `BREADY` | `AXI4L_SVA` (`a_axi_bvalid_stable`) | `bridge_wait_test` (bready delays) |
| `BUG_AXI_RDATA_UNSTABLE` | `axi4l_to_apb_bridge` | `RDATA` changes while `RVALID && !RREADY` | `AXI4L_SVA` (`a_axi_rvalid_stable`) | `bridge_wait_test` |
| `BUG_AXI_B_BEFORE_W` | `axi4l_to_apb_bridge` | write starts when AW alone is captured | `AXI4L_SVA` (`a_axi_b_after_aw_w`) | `bridge_rand_test` |
| `BUG_AXI_RRESP_EXOKAY` | `axi4l_to_apb_bridge` | `RRESP = 2'b01` on error | `AXI4L_SVA` (`a_axi_no_exokay`) only: the converter maps every non-OKAY response to `resp_err = 1`, so the scoreboard sees a consistent error and stays silent | `bridge_err_test` |
| `BUG_AXI_VALID_IN_RESET` | `axi4l_to_apb_bridge` | `BVALID`/`RVALID` not cleared by reset | `AXI4L_SVA` (`a_axi_valid_low_in_reset`) | `bridge_reset_test` with a seed chosen so that a reset lands while a response is pending (Phase 8 step 8.6 hunts it) |
| `BUG_AXI_STRB_ALL_ONES` | `axi4l_to_apb_bridge` | `req_strb = 4'b1111` | `SB_FIELD_MISMATCH`, `SB_REF_MEM_MISMATCH` | `bridge_rand_test` |
| `BUG_AHB_ERROR_ONE_CYCLE` | `ahb_to_apb_bridge` | `ERR1` skipped | `AHB_SVA` (`a_ahb_error_first_cycle_ready_low`) | `bridge_err_test` |
| `BUG_AHB_NO_HREADY_QUAL` | `ahb_to_apb_bridge` | capture ignores `HREADY` and the bridge's own state (`free`) | `AHB_SVA` (`a_ahb_pipelining_lockstep`), `SB_EXTRA_APB` | `ahb_pipeline_test` |
| `BUG_AHB_IDLE_STALL` | `ahb_to_apb_bridge` | `IDLE` transfers captured like `NONSEQ` | `AHB_SVA` (`a_ahb_idle_busy_zero_wait` or `a_ahb_pipelining_lockstep`), `SB_EXTRA_APB` | `bridge_rand_test` |
| `BUG_AHB_EARLY_READYOUT` | `ahb_to_apb_bridge` | `HREADYOUT = 1` in `WAIT` before `rsp_valid` | `SB_RDATA_MISMATCH` | `bridge_smoke_test` |
| `BUG_AHB_PSTRB_IGNORES_HADDR` | `ahb_to_apb_bridge` | `req_strb = 4'b1111` for every write | `SB_FIELD_MISMATCH` | `ahb_pipeline_test` |
| `BUG_AHB_READYOUT_LOW_IN_RESET` | `ahb_to_apb_bridge` | `HREADYOUT = 0` in reset | `AHB_SVA` (`a_ahb_readyout_high_in_reset`) | `bridge_smoke_test` |

Coverage data from bug runs is never merged into the published coverage.

---

## 13. Rules every file follows (Verilator 5.054 and UVM 1800.2-2020)

1. **No clocking blocks, no `program` blocks, no modports.** Drive with `<=` at `@(posedge CLK)`; sample at `@(posedge CLK)`.
2. **No X checks** (`$isunknown`, `=== 'x`). Verilator is two-state.
3. **SVA subset**: `|->`, `##1`, `##[m:n]` with constants, `$rose`, `$fell`, `$stable`, `$past`, `$sampled` in action blocks, `disable iff`. No `|=>`, no `##[1:$]`, no `s_eventually`, no `throughout`. Checkers are `module`s bound by module name.
4. **Covergroups**: inside classes, `with function sample(...)` with scalar arguments, `cg = new()` only in the class constructor, labeled coverpoints with explicit bins, crosses of labels only, `iff` on coverpoints only (never on bins), `ignore_bins` with `binsof ... intersect` where needed, no `illegal_bins`, no repetition or wildcard transitions, no reliance on `option.per_instance` (Verilator 5.054 parses and ignores it; the coverage classes may write `option.per_instance = 1` and print `get_inst_coverage()` for information, but no check and no closure decision depends on those numbers: closure is read from `verilator_coverage` reports). The feature probe `sandbox/03_cg_probe/cg_probe.sv` is exempt: it deliberately exercises constructs outside this list to confirm what the installed Verilator supports.
5. **Constraints**: `inside`, relational operators, implication `->`. No `dist`, no `solve ... before`, no `unique`, no `foreach`, no function calls. Always check the return value of `randomize()`.
6. **UVM**: factory `type_id::create` everywhere; `uvm_config_db` only for what the top publishes (the virtual interfaces, `upstream_kind`, `apb_passive`, `use_uvm_completer`); config objects are handed down by `child.cfg = cfg` assignments right after `create` (section 8.2); the only other resource mechanism is `uvm_resource_db#(bit)::set({"REG::", <register path>}, "NO_REG_BIT_BASH_TEST", 1, this)` style resources, which is how the UVM register sequences expect exclusions); `start_item`/`finish_item`, never `uvm_do*`; never name `uvm_path_e` or `uvm_door_e` (use the constant `UVM_FRONTDOOR`); `phase.get_objection().set_drain_time(...)`; `uvm_report_server::get_server()`; `uvm_root::get()`.
7. **Plusargs**: only `+UVM_TESTNAME` reaches UVM. The base test reads `+UVM_VERBOSITY`, `+timeout_ns` and the project knobs itself.
8. **Build**: `verilator --binary -j 0 --timescale 1ns/1ps -Wno-fatal --trace-fst +define+UVM_NO_DPI +incdir+$UVM_HOME/src verilator/uvm_waivers.vlt $UVM_HOME/src/uvm_pkg.sv -f flist/<top>.f --top-module <top> --Mdir sim/build/<key> -CFLAGS -I$(brew --prefix lz4)/include -LDFLAGS -L$(brew --prefix lz4)/lib` plus `--coverage-user` when coverage is wanted and `+define+<BUG>` for bug runs. The Makefile owns this line; nobody types it by hand.
9. **Run**: `sim/build/<key>/V<top> +UVM_TESTNAME=<test> +verilator+seed+<N> [+verilator+coverage+file+<dir>/coverage.dat] [+WAVES] [+UVM_VERBOSITY=UVM_HIGH] [project plusargs]` from the run directory.
10. **Files**: one class per file, included by its package; no `timescale` directives; interfaces, modules and packages compiled in the order of the file list (`bridge_map_pkg` first, then interfaces, RTL, VIP packages, env package, test package, SVA, bind module, top).
