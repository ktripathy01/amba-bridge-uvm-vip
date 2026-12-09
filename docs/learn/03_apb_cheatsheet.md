# APB cheat sheet

Read this before you write `apb_if`, `apb_requester` or any class of `apb_pkg`. It is a reference, not a tutorial: the roadmap tells you when you need each part. Keep it open next to the specification while you work.

The protocol facts come from Arm's AMBA APB Protocol Specification, document IHI 0024E. "E 3.4" below means section 3.4 of that document. The project decisions come from `docs/architecture.md`. Where this note and `docs/architecture.md` differ, the architecture file wins.

Terms are defined the first time they appear. "SV note 4.2" means section 4.2 of `docs/learn/02_systemverilog_essentials.md`.

---

## 1. Words you need first

**Bus.** A bundle of wires plus the rules for using them. The rules are the protocol. APB stands for Advanced Peripheral Bus. It belongs to AMBA, Arm's family of on-chip bus protocols, together with AHB and AXI.

**Transfer.** One APB read or one APB write. It is the unit of the protocol. E 1.1 says a transfer takes at least two clock cycles. The specification also says "transaction" for the same thing. In this project one APB transfer becomes exactly one `apb_seq_item` published by the monitor.

**Requester.** The side that starts a transfer and decides what it is. In this project the requester is `apb_requester`, the RTL module inside both bridges, or `apb_requester_driver` when the APB agent drives the bus itself in `tb_apb_unit`.

**Completer.** The side that answers. Here it is `apb_completer_driver` with its `apb_completer_model`, or the RTL module `apb_mem_completer`. Older documents and most tutorials say master and slave for these two roles. IHI 0024E has said Requester and Completer since Issue D, and so does every name in this project.

**Peripheral.** A block with control registers that lives on an APB. The completer plays the peripheral.

**Cycle, edge, sampled.** A cycle is one period of `PCLK`, 10 ns in this project. Every APB signal is timed against the rising edge of `PCLK` (E Table 2-1). A value is sampled at an edge when a flip-flop copies it at that edge. Convention in this note: edges are numbered, and cycle N is the time from edge N to edge N+1. A value a driver writes with `<=` right after edge N is on the wire during cycle N and is sampled at edge N+1. That is the SV note 4.2 rule, and the DUT's `always_ff` blocks see exactly the same thing.

**Valid.** A signal must be valid in a cycle when some receiver samples it at the edge that ends that cycle. E Appendix A.1 lists when each APB signal must be valid.

**Stable.** The same value as in the previous cycle.

**Wait state.** An ACCESS cycle in which the completer holds `PREADY` low. Each wait state stretches the transfer by one cycle.

---

## 2. Which APB this project speaks

APB has grown in steps. Each step added wires. Nothing was ever removed.

| Name | Document | Year | What it added | New signals |
|------|----------|------|---------------|-------------|
| APB2 | IHI 0011A, chapter 5 | 1999 | The base protocol. States IDLE, SETUP, ENABLE. ENABLE lasted exactly one cycle, so a transfer could not be stretched and could not fail | `PCLK`, `PRESETn`, `PADDR`, `PSELx`, `PENABLE`, `PWRITE`, `PWDATA`, `PRDATA` |
| APB3 | IHI 0024B | 2004 | Wait states and error reporting. ENABLE was renamed ACCESS and may last several cycles | `PREADY`, `PSLVERR` |
| APB4 | IHI 0024C | 2010 | Byte-lane write strobes and protection attributes | `PSTRB`, `PPROT` |
| APB5 | IHI 0024D, then IHI 0024E | 2021, 2023 | Wake-up signaling, user side-band signals, parity protection, the words Requester and Completer, the Appendix A validity rules. Issue E adds RME support | `PWAKEUP`, `PAUSER`, `PWUSER`, `PRUSER`, `PBUSER`, the `*CHK` parity signals, `PNSE` |

Every APB5 addition is optional and switched on by an interface property (E Table B-1 and B-3). With every property off, an APB5 interface has exactly the APB4 wires. This project implements the APB4 signal set, which is the same thing as an APB5 interface with every optional feature off. Read Issue E anyway, because it is the current text and it added the explicit stability and validity rules the checker is built from.

Widths in this project (`docs/architecture.md` section 2): 32-bit byte addresses, 32-bit data, 4 strobe bits. The specification allows `PADDR` up to 32 bits (E 2.1.1) and data of 8, 16 or 32 bits, read and write the same width (E 2.1.2).

The interface, exactly as `docs/architecture.md` section 8.1 defines it. No clocking blocks, no modports.

```systemverilog
interface apb_if (input logic PCLK, input logic PRESETn);
  logic        PSEL, PENABLE, PWRITE, PREADY, PSLVERR;
  logic [31:0] PADDR, PWDATA, PRDATA;
  logic [3:0]  PSTRB;
  logic [2:0]  PPROT;
endinterface
```

---

## 3. The signals

Signal names are spelled in uppercase exactly as Arm spells them, because `bind ... (.*)` connects by name. "Must be valid when" is from E Appendix A.1.

| Signal | Width | Direction | Driven by | Must be valid when | Meaning |
|--------|-------|-----------|-----------|--------------------|---------|
| `PCLK` | 1 | to both sides | the clock source, `clk_rst_if.clk` | always | Clock. Every APB signal is sampled at its rising edge |
| `PRESETn` | 1 | to both sides | the system reset, `clk_rst_if.rst_n` | always | Reset, active low. The lowercase n means active low |
| `PSEL` | 1 | Requester to Completer | Requester | always | High: this completer is selected and a transfer is in progress. The specification spells it `PSELx`, one wire per completer. This project has one completer, so the wire is `PSEL` |
| `PENABLE` | 1 | Requester to Completer | Requester | `PSEL` high; this project keeps it valid always | High marks the ACCESS phase, the second and later cycles of a transfer |
| `PWRITE` | 1 | Requester to Completer | Requester | `PSEL` high | 1 is a write, 0 is a read |
| `PADDR` | 32 | Requester to Completer | Requester | `PSEL` high | Byte address. One address bus for reads and writes |
| `PWDATA` | 32 | Requester to Completer | Requester | `PSEL` and `PWRITE` high, strobed lanes only | Write data |
| `PSTRB` | 4 | Requester to Completer | Requester | `PSEL` high | Byte strobes. `PSTRB[n]` high means byte lane n of `PWDATA` is written. All zero on reads |
| `PPROT` | 3 | Requester to Completer | Requester | `PSEL` high | Protection attributes, section 7.2 |
| `PREADY` | 1 | Completer to Requester | Completer | `PSEL` and `PENABLE` high | Low in ACCESS adds a wait state. High in ACCESS completes the transfer at the edge that ends the cycle |
| `PRDATA` | 32 | Completer to Requester | Completer | `PSEL`, `PENABLE` and `PREADY` high, `PWRITE` low | Read data. Valid only in the completing cycle of a read |
| `PSLVERR` | 1 | Completer to Requester | Completer | `PSEL`, `PENABLE` and `PREADY` high | 1 means the transfer failed. Meaningful only in the completing cycle |

Byte lanes (E Figure 3-3, little endian as in `docs/architecture.md` section 2): `PSTRB[0]` covers `PWDATA[7:0]`, `PSTRB[1]` covers `PWDATA[15:8]`, `PSTRB[2]` covers `PWDATA[23:16]`, `PSTRB[3]` covers `PWDATA[31:24]`.

Clock and reset in this project: the testbench top connects `clk_rst_if.clk` to `PCLK` and `clk_rst_if.rst_n` to `PRESETn`. The same two wires also drive `ACLK` and `ARESETn`, or `HCLK` and `HRESETn`, so a bridge has one clock domain and nothing to synchronize. The specification expects this: E Table 2-1 says `PRESETn` is normally the system bus reset.

Only one completer may be selected at a time. The AMBA 2 specification says so in one sentence (IHI 0011A 5.4.2). Issue E does not repeat the sentence but makes it structurally necessary, because `PRDATA`, `PREADY` and `PSLVERR` are shared return wires from the selected completer. With one completer the question does not arise here.

---

## 4. The three states and the completing edge

The interface is always in one of three states (E 4.1, Figure 4-1). The state machine belongs to the requester. The completer only decides how long ACCESS lasts.

| State | Exact condition on the sampled wires | Meaning |
|-------|--------------------------------------|---------|
| IDLE | `PSEL == 0 && PENABLE == 0` | No transfer. The default state |
| SETUP | `PSEL == 1 && PENABLE == 0` | First cycle of a transfer. Address, direction, data, strobes and protection are on the wires |
| ACCESS | `PSEL == 1 && PENABLE == 1` | Second and later cycles. The completer answers |

Three facts carry the whole protocol:

1. SETUP lasts exactly one cycle and always moves to ACCESS at the next rising edge (E 4.1). A requester cannot stretch SETUP and cannot cancel a transfer once it has driven SETUP.
2. ACCESS lasts one cycle plus the number of wait states. While `PREADY` is low the interface stays in ACCESS (E 4.1).
3. The transfer completes at the first rising edge at which `PSEL`, `PENABLE` and `PREADY` are all sampled high. That edge is the completing edge, and the cycle it ends is the completing cycle. From there the interface goes to IDLE, or directly to the SETUP of the next transfer (E 4.1).

Why the exact conditions matter: a checker, a monitor or a completer that recognizes a new transfer by "`PSEL` went high" misses every back-to-back transfer, because `PSEL` never falls between them. Every component in this project tests `PSEL && !PENABLE` for SETUP and `PSEL && PENABLE && PREADY` for completion. The skeleton below is how `apb_monitor` sees the bus at every edge.

```systemverilog
// apb_monitor: one decision per rising edge, on the values sampled at that edge
forever begin
  @(posedge vif.PCLK);
  if (vif.PSEL && !vif.PENABLE) begin
    // SETUP: a transfer starts. Capture PADDR, PWRITE, PWDATA, PSTRB, PPROT.
  end else if (vif.PSEL && vif.PENABLE) begin
    if (vif.PREADY) begin
      // completing cycle: capture PRDATA and PSLVERR, publish the item
    end else begin
      // wait state: count it
    end
  end else begin
    // IDLE: count the idle cycle
  end
end
```

---

## 5. Cycle-by-cycle tables

How to read them: one row is one `PCLK` cycle. The values in a row are what is on the wires during that cycle, which is what every flip-flop samples at the rising edge that ends the cycle. "any" means the value does not matter. "ignored" means a receiver must not look at it. In the specification's figures, cycle 1 below is the cycle between edges T1 and T2, and "the transfer completes at T3" is the edge that ends cycle 2.

### 5.1 Write with zero wait states (E 3.1.1, Figure 3-1)

| Cycle | State | `PSEL` | `PENABLE` | `PWRITE` | `PADDR` | `PWDATA` | `PSTRB` | `PPROT` | `PREADY` | `PSLVERR` | `PRDATA` | At the edge that ends the cycle |
|-------|-------|--------|-----------|----------|---------|----------|---------|---------|----------|-----------|----------|---------------------------------|
| 0 | IDLE | 0 | 0 | any | any | any | any | any | any | 0 | any | nothing |
| 1 | SETUP | 1 | 0 | 1 | A | D | S | P | any, ignored | ignored | any | the completer sees the request; the requester moves to ACCESS |
| 2 | ACCESS | 1 | 1 | 1 | A | D | S | P | 1 | 0 | any | the transfer completes; the completer stores the strobed bytes of D at A |
| 3 | IDLE | 0 | 0 | any | any | any | any | any | any | 0 | any | nothing |

Two cycles, no waiting. This is the fastest APB transfer there is.

### 5.2 Read with two wait states (E 3.3, Figure 3-5)

| Cycle | State | `PSEL` | `PENABLE` | `PWRITE` | `PADDR` | `PSTRB` | `PPROT` | `PREADY` | `PRDATA` | `PSLVERR` | At the edge that ends the cycle |
|-------|-------|--------|-----------|----------|---------|---------|---------|----------|----------|-----------|---------------------------------|
| 0 | IDLE | 0 | 0 | any | any | any | any | any | any | 0 | nothing |
| 1 | SETUP | 1 | 0 | 0 | A | 0000 | P | any, ignored | any | ignored | the requester moves to ACCESS; the completer decides its answer |
| 2 | ACCESS, wait state 1 | 1 | 1 | 0 | A | 0000 | P | 0 | any | ignored | the requester stays in ACCESS |
| 3 | ACCESS, wait state 2 | 1 | 1 | 0 | A | 0000 | P | 0 | any | ignored | the requester stays in ACCESS |
| 4 | ACCESS, completing | 1 | 1 | 0 | A | 0000 | P | 1 | Q | 0 | the requester captures Q; the transfer completes |
| 5 | IDLE | 0 | 0 | any | any | any | any | any | any | 0 | nothing |

The number of wait states is the number of ACCESS cycles with `PREADY` low, here 2. A transfer takes 2 plus wait states cycles, here 4. `PRDATA` has to be right only in cycle 4. E 3.3 says the completer must provide the data before the end of the read transfer, and nothing more.

### 5.3 Write with an error after one wait state (E 3.4, Figure 3-6 pattern)

| Cycle | State | `PSEL` | `PENABLE` | `PWRITE` | `PADDR` | `PWDATA` | `PSTRB` | `PREADY` | `PSLVERR` | `PRDATA` | At the edge that ends the cycle |
|-------|-------|--------|-----------|----------|---------|----------|---------|----------|-----------|----------|---------------------------------|
| 0 | IDLE | 0 | 0 | any | any | any | any | any | 0 | any | nothing |
| 1 | SETUP | 1 | 0 | 1 | A | D | S | any, ignored | ignored | any | the requester moves to ACCESS |
| 2 | ACCESS, wait state 1 | 1 | 1 | 1 | A | D | S | 0 | ignored | any | the requester stays in ACCESS |
| 3 | ACCESS, completing with error | 1 | 1 | 1 | A | D | S | 1 | 1 | `0xDEAD_BEEF` in this project | the transfer completes with an error; memory is unchanged in this project; the bridge reports the error upstream |
| 4 | IDLE | 0 | 0 | any | any | any | any | any | 0 | any | nothing |

`PSLVERR` counts only in cycle 3. A `PSLVERR` of 1 during cycle 2, where `PREADY` is low, means nothing, and the requester and the monitor must ignore it.

### 5.4 Two back-to-back writes, zero wait states each (E 4.1, E 3.1.1)

| Cycle | State | `PSEL` | `PENABLE` | `PWRITE` | `PADDR` | `PWDATA` | `PSTRB` | `PREADY` | `PSLVERR` | At the edge that ends the cycle |
|-------|-------|--------|-----------|----------|---------|----------|---------|----------|-----------|---------------------------------|
| 1 | SETUP, transfer 1 | 1 | 0 | 1 | A1 | D1 | S1 | any, ignored | ignored | move to ACCESS |
| 2 | ACCESS, transfer 1 | 1 | 1 | 1 | A1 | D1 | S1 | 1 | 0 | transfer 1 completes; the requester goes straight to SETUP of transfer 2 |
| 3 | SETUP, transfer 2 | 1 | 0 | 1 | A2 | D2 | S2 | any, ignored | ignored | move to ACCESS |
| 4 | ACCESS, transfer 2 | 1 | 1 | 1 | A2 | D2 | S2 | 1 | 0 | transfer 2 completes |
| 5 | IDLE | 0 | 0 | any | any | any | any | any | 0 | nothing |

Observe three things. `PSEL` stays high for four cycles in a row. `PENABLE` goes 0, 1, 0, 1: it drops for exactly one cycle, the SETUP cycle of the next transfer, because SETUP always has `PENABLE` low and always lasts one cycle. Address and data change only in SETUP cycles. The fastest APB throughput is therefore one transfer every two cycles.

In version 1 only `apb_requester_driver` produces this pattern: with `idle_cycles = 0` (every `apb_write_seq` and `apb_read_seq` transfer, and a quarter of the `apb_rand_seq` items) it drives the next SETUP in the cycle right after the completing edge, so `tb_apb_unit` hits `cg_apb.cp_gap.b2b` and `c_apb_back_to_back`. `apb_requester` returns to IDLE for one cycle after every transfer (`docs/architecture.md` sections 6.1 and 11), so the bridge tops never do. The monitor, the completer driver and the checker all handle back-to-back transfers, which is why the agent-pair test of step 2.11 works.

---

## 6. What must stay stable, and what may change

The requester owns the stability rules. E 4.1 and E 3.1.2 list the signals that must not change between SETUP and ACCESS and between ACCESS cycles: `PADDR`, `PPROT`, `PWRITE`, `PWDATA` for writes, `PSTRB`, plus the APB5 user signals that this project does not have.

| Signal | Stable from | Stable until | Source |
|--------|-------------|--------------|--------|
| `PADDR`, `PWRITE`, `PPROT`, `PSTRB` | the SETUP cycle | the completing ACCESS cycle, included | E 4.1, E 3.1.2 |
| `PWDATA` on writes | the SETUP cycle | the completing ACCESS cycle, included. Strictly, only the strobed lanes need to be valid | E 4.1, E Appendix A.1 |
| `PSEL` | high from the SETUP cycle | high through the completing cycle; it may stay high for a back-to-back transfer | E 3.1.2, E 4.1 |
| `PENABLE` | low in SETUP, high from the first ACCESS cycle | high through the completing cycle, low in the cycle after | E 4.1, E 3.1.1 |

Why this matters for the RTL you write: `apb_requester` must drive `PADDR`, `PWRITE`, `PWDATA`, `PSTRB` and `PPROT` from registers captured at the request handshake (`addr_r`, `write_r`, `wdata_r`, `strb_r`, `prot_r`), never from the upstream bus directly. A combinational path from the upstream address to `PADDR` changes `PADDR` in the middle of a wait state as soon as the upstream manager presents its next address.

The completer's signals have no stability rules, only validity rules. Three consequences:

- `PREADY` is a don't-care outside ACCESS. IHI 0024E section 3.1.2 states: "PREADY can take any value when PENABLE is LOW." A completer with a fixed two-cycle access may tie `PREADY` high forever. So the requester must never look at `PREADY` in SETUP or IDLE, and the monitor must never count a SETUP cycle with `PREADY` high as a completion. The project completer exercises this on purpose with the knob `pready_idle_random` (section 8).
- `PSLVERR` is considered valid only in the completing cycle, when `PSEL`, `PENABLE` and `PREADY` are all high (E 3.4). The specification recommends, but does not require, that it is low at all other times. The project completer drives it low outside the completing cycle. No checker rule enforces that, because the specification does not.
- `PRDATA` must be right only in the completing cycle of a read. A completer may drive anything in wait states, and anything during writes.

---

## 7. PSTRB, PPROT and PADDR

### 7.1 PSTRB: which bytes a write touches

One strobe bit per byte lane. `PSTRB[n]` high means `PWDATA[8n+7:8n]` is valid and is written. Lanes with the strobe low are not written and their `PWDATA` bits are never looked at. A write with `PSTRB == 4'b0000` is legal and writes nothing (E 3.2).

On a read the requester must drive every bit of `PSTRB` low (E 3.2, E Table 2-1). `PSTRB` has no meaning on reads: a read always returns the whole data width, and there is no such thing as "bytes to read".

In this project:

- `apb_seq_item` has the constraint `c_read_strb: !write -> strb == 4'b0000;`, so the requester driver never breaks the rule.
- `apb_requester` drives `PSTRB = write_r ? strb_r : 4'b0000`.
- `axi4l_to_apb_bridge` passes `WSTRB` through as `req_strb`. `ahb_to_apb_bridge` derives `req_strb` from `HSIZE` and `HADDR[1:0]` using the table in `docs/architecture.md` section 6.3.
- `apb_completer_model.write` and `bridge_apb_model.write` update only strobed bytes. The scoreboard compares only strobed bytes.
- The checker rule `a_apb_pstrb_zero_on_read` catches a requester that forgets the read rule. The injected bug `BUG_APB_PSTRB_ON_READ` exists to prove it.

### 7.2 PPROT: three attribute bits

E 3.5, Table 3-2:

| Bit | Value 0 | Value 1 |
|-----|---------|---------|
| `PPROT[0]` | normal | privileged |
| `PPROT[1]` | secure | non-secure |
| `PPROT[2]` | data access | instruction access, a hint only |

Watch the polarity of bit 1: `PPROT[1] == 1` means non-secure. The specification says the main use of `PPROT` is to mark Secure and Non-secure transactions, and that the other two bits may be interpreted differently by different systems (E 3.5). `PPROT` is optional; an input that is not driven defaults to `3'b000` (E Table B-1). It is stable for the whole transfer like `PADDR`.

In this project nothing acts on `PPROT`. `axi4l_to_apb_bridge` passes `AWPROT` or `ARPROT` through as `req_prot`; `ahb_to_apb_bridge` drives `req_prot = 3'b000`; `apb_requester` drives `PPROT = prot_r`; the monitor records it in `apb_seq_item.prot`; `a_apb_stable_ctrl` checks that it does not change.

### 7.3 PADDR: a byte address that is always word aligned here

`PADDR` is a byte address (E 2.1.1). With 32-bit data, consecutive words are 4 bytes apart: the fourth register of the register map, `SCRATCH0`, sits at offset `0x00C`, not `0x003`, and `apb_mem_completer` indexes its memory with `PADDR[10:2]`. Every offset in `bridge_map_pkg` is a byte offset.

The specification permits an unaligned `PADDR` but says the result is UNPREDICTABLE: a completer may use the unaligned address, the aligned address, or signal an error (E 2.1.1). This project therefore never puts an unaligned address on the bus (`docs/architecture.md` section 7.3):

- the upstream agents generate aligned addresses only;
- `apb_requester` drives `PADDR = {addr_r[31:2], 2'b00}`, so `PADDR[1:0]` is always `00`;
- the byte lane travels in `PSTRB`, not in the address. An AHB byte write to `0x4000_0401` becomes `PADDR = 0x4000_0400` with `PSTRB = 4'b0010`;
- the checker rule `a_apb_addr_aligned` flags any unaligned `PADDR`, and the injected bug `BUG_APB_UNALIGNED_PADDR` proves it works;
- the scoreboard compares word addresses, `addr[31:2]`, plus strobes.

---

## 8. What the specification leaves open, and the project rules that fill the gaps

A protocol specification defines the wires and the handshake. It leaves many things to the system designer. Each gap below is filled by `docs/architecture.md` section 7, which is the single place for cross-component rules. Reading these as "the spec says" would be a mistake; they are project rules.

| Question | IHI 0024E | This project |
|----------|-----------|--------------|
| Reset values of the APB signals | Not defined. `PRESETn` is only described as active low and normally the system reset (E Table 2-1). IDLE is the default state (E 4.1) | `apb_requester` resets to IDLE with every APB output 0 (section 6.1). `apb_completer_driver` drives `PREADY = 0`, `PSLVERR = 0`, `PRDATA = 0` during reset (section 7.1) |
| Asynchronous or synchronous reset | Not defined | `clk_rst_if.apply_reset`: asserted asynchronously at a random point in a cycle, released synchronously just after a rising edge. RTL uses `always_ff @(posedge PCLK or negedge PRESETn)` (sections 6 and 7.1) |
| A transfer interrupted by reset | Not defined; it simply never completes | `apb_requester_driver` drives idle levels at once, finishes the in-flight item with `aborted = 1` and calls `item_done`. `apb_completer_driver` drops the pending response and calls `model.reset()`. `apb_monitor` drops the partial transfer and publishes nothing. `bridge_scoreboard` clears `apb_q` and `ref_mem` (section 7.1) |
| What the completer's memory and registers do on reset | Not APB's business | `bridge_apb_model.reset()` reloads the seven register reset values of section 5 and clears the memory; `clear_mem_on_reset = 1` always (section 7.1) |
| Upper bound on wait states | None. Any number from zero upwards (E 3.3.2) | Completer knobs `min_wait_states` and `max_wait_states`, default 0 and 0, never above `bridge_map_pkg::MAX_APB_WAIT_STATES = 16`. `apb_sva` parameter `MAX_WAIT = MAX_APB_WAIT_STATES + 1`. A testbench rule, not a protocol rule (section 7.4) |
| `PREADY` while `PENABLE` is low | Any value (E 3.1.2) | The completer drives 0 when idle. With `pready_idle_random = 1`, used by `bridge_wait_test` and `bridge_stress_test`, it toggles `PREADY` randomly while `PENABLE` is low (section 7.5) |
| `PSLVERR` outside the completing cycle | Recommended low, not required (E 3.4) | The completer drives 0 outside the completing cycle. No checker rule, because the specification does not require it |
| Does an errored write change the peripheral | Peripheral-specific (E 3.4) | Never. On `PSLVERR` the completer changes no state, memory or register (section 7.2) |
| What an errored read returns | May be invalid data; no requirement to return zero (E 3.4) | `PRDATA = err_rdata`, which is `32'hDEAD_BEEF`. Bridges pass `PRDATA` through unchanged. The scoreboard skips every data check for that transaction. `bridge_reg_predictor` drops errored transfers (section 7.2) |
| Which addresses produce `PSLVERR` | Not APB's business | Unmapped offsets of the section 4 memory map when `err_on_unmapped = 1`, the default, plus random injection with `slverr_pct` on mapped addresses. Register tests run with `slverr_pct = 0` (section 7.2) |
| Unaligned `PADDR` | Permitted, result UNPREDICTABLE (E 2.1.1) | Never generated. `apb_requester` forces `PADDR[1:0] = 00`; `a_apb_addr_aligned` checks it (section 7.3) |
| `PRDATA` during a write | Not defined | Anything. `rsp_rdata` of `apb_requester` is documented as any value on writes (section 6.1) |
| Signals that are not required to be valid | Recommended driven to zero (E Appendix A.1) | The requester drives 0 in reset. In IDLE only `PSEL = 0` and `PENABLE = 0` are required; the other outputs may hold their old values |

---

## 9. PSLVERR on the far side of a bridge

A bridge turns a transfer on an upstream bus into one APB transfer and carries the answer back. On AXI4-Lite and AHB-Lite the two sides are called Manager and Subordinate; the bridge is the Subordinate of the `axi4l_agent` or `ahb_agent` Manager, and at the same time the APB Requester.

E 3.4.3 says how the error travels back: from AXI to APB, an APB error on `PSLVERR` is mapped to `RRESP` for reads and to `BRESP` for writes; from AHB to APB, it is mapped to `HRESP` for reads and writes. The encodings belong to the AXI and AHB specifications and are fixed in `docs/architecture.md` section 6.5:

| APB result | AXI4-Lite `BRESP` or `RRESP` | AHB-Lite response |
|------------|------------------------------|-------------------|
| `PSLVERR = 0` | `2'b00` OKAY | `HRESP = 0`, one-cycle completion |
| `PSLVERR = 1` | `2'b10` SLVERR | `HRESP = 1` for two cycles, `HREADYOUT` 0 then 1 |

`EXOKAY` is illegal on AXI4-Lite and never generated. `DECERR` is not generated in version 1. The scoreboard never predicts `PSLVERR`; it takes the `PSLVERR` the APB monitor observed as the truth and checks that the upstream response agrees (`SB_RESP_MISMATCH`). That is also why the injected bug `BUG_APB_IGNORE_PSLVERR` is caught by the scoreboard and not by the APB checker: an APB transfer whose error is dropped by the bridge is still a perfectly legal APB transfer.

---

## 10. How this project's components see the bus

A driver is a UVM class that puts values on interface wires. A monitor is a UVM class that only reads wires and publishes what it saw as objects, here `apb_seq_item`. An agent bundles a driver, a sequencer and a monitor for one bus. The UVM note explains the classes; this section is only about who touches which wire at which edge. Everything is driven with `<=` right after `@(posedge vif.PCLK)` and sampled right after `@(posedge vif.PCLK)`, as in SV note 4.2. Full behavior: `docs/architecture.md` sections 6.1 and 8.2.

### 10.1 `apb_requester`, the RTL requester inside both bridges

Three states, `IDLE`, `SETUP`, `ACCESS`. In `IDLE` it drives `PSEL = 0`, `PENABLE = 0` and `req_ready = 1`. At an edge where `req_valid && req_ready`, it captures the request into `addr_r`, `write_r`, `wdata_r`, `strb_r`, `prot_r` and moves to `SETUP`. In `SETUP`, exactly one cycle, it drives `PSEL = 1`, `PENABLE = 0` and the payload from the registers. In `ACCESS` it drives the same with `PENABLE = 1` and waits for `PREADY`. At the edge where `PREADY` is sampled 1 it captures `PRDATA` into `rsp_rdata` and `PSLVERR` into `rsp_slverr`, pulses `rsp_valid` for the following cycle, and returns to `IDLE`. Reset puts it in `IDLE` with every APB output 0. The APB checker `apb_sva` is bound to this module.

### 10.2 `apb_requester_driver`, the UVM requester of `tb_apb_unit`

It takes one `apb_seq_item` at a time with `get_next_item(req)`. It waits `req.idle_cycles` edges with `PSEL <= 0` (with `idle_cycles = 0` the next SETUP is driven in the same time step in which the previous transfer completed, so `PSEL` stays high: a back-to-back transfer, section 5.4). At an edge it drives `PSEL <= 1`, `PENABLE <= 0` and the payload from the item. At the next edge it drives `PENABLE <= 1`. Then at every edge it samples `PREADY`: if 0 it adds one to `req.wait_states`; if 1 it captures `PRDATA` and `PSLVERR` into `req.rdata` and `req.slverr`, drives `PSEL <= 0` and `PENABLE <= 0`, and calls `item_done()`. On reset it drives idle levels at once, finishes the item with `aborted = 1`, and waits for `rst_n` high and one clock edge before the next item.

### 10.3 `apb_completer_driver`, the reactive completer of the bridge testbenches

It loops `forever @(posedge vif.PCLK)`. When it samples `PSEL && !PENABLE`, a SETUP cycle has just ended, and it decides the whole answer at once: `n_wait` inside `[min_wait_states:max_wait_states]`, `slverr` from `model.is_mapped(PADDR)` or from `$urandom_range(1,100) <= slverr_pct`, and `rdata` from `model.read(PADDR)` or `err_rdata`. It may read the address at this edge because `PADDR` is stable for the rest of the transfer. Then it drives the answer:

```systemverilog
// apb_completer_driver: the answer to one transfer, after the SETUP cycle was sampled
repeat (n_wait) begin
  vif.PREADY <= 1'b0;
  @(posedge vif.PCLK);
end
vif.PREADY  <= 1'b1;
vif.PRDATA  <= rdata;
vif.PSLVERR <= slverr;
@(posedge vif.PCLK);                       // the completing edge
if (vif.PWRITE && !slverr) model.write(vif.PADDR, vif.PWDATA, vif.PSTRB);
vif.PREADY  <= 1'b0;
vif.PSLVERR <= 1'b0;
```

The write into the model happens at the completing edge, on the sampled `PWDATA` and `PSTRB`, exactly when a real peripheral would store the data. With `pready_idle_random = 1` the idle value of `PREADY` is `$urandom` instead of 0. On reset it drives `PREADY = 0`, `PSLVERR = 0`, `PRDATA = 0`, drops the transfer in flight and calls `model.reset()`.

### 10.4 `apb_monitor`, the same in requester and completer role

At every edge outside reset it does one of three things, as in the skeleton of section 4. On `PSEL && !PENABLE` it creates a new `apb_seq_item` from the pins and records `start_time` and `idle_before`, the number of idle cycles it counted since the previous transfer. On `PSEL && PENABLE && !PREADY` it adds one to `wait_states`. On `PSEL && PENABLE && PREADY` it captures `rdata`, `slverr`, `end_time`, and publishes the item once through `ap.write(item)`. Every published item is a new object, so the scoreboard, the register predictor and `apb_coverage` may keep it. Exactly one publication per completed transfer is what lets `bridge_scoreboard` check that every upstream transaction produced exactly one APB transfer.

### 10.5 One zero-wait write, edge by edge

| When | `apb_requester` | `apb_completer_driver` | `apb_monitor` |
|------|-----------------|------------------------|---------------|
| cycle 0 | `IDLE`, `req_ready = 1`; the bridge offers `req_valid` with the payload | `PREADY = 0`, `PSLVERR = 0` on the wires | waits |
| edge 1 | samples `req_valid && req_ready`; captures the request; state becomes `SETUP` | samples `PSEL = 0`; nothing to do | samples `PSEL = 0`; counts an idle cycle |
| cycle 1, SETUP | `PSEL = 1`, `PENABLE = 0`, `PWRITE`, `PADDR = {addr_r[31:2], 2'b00}`, `PWDATA`, `PSTRB`, `PPROT` on the wires | outputs unchanged | waits |
| edge 2 | state becomes `ACCESS` | samples `PSEL && !PENABLE`; picks `n_wait = 0`, decides `slverr`, computes `rdata`; drives `PREADY <= 1`, `PRDATA <= rdata`, `PSLVERR <= slverr` | samples `PSEL && !PENABLE`; creates the item, records `start_time` and `idle_before` |
| cycle 2, ACCESS | `PENABLE = 1`, everything else unchanged | `PREADY = 1`, `PRDATA`, `PSLVERR` on the wires | waits |
| edge 3, the completing edge | samples `PREADY = 1`; `rsp_rdata <= PRDATA`, `rsp_slverr <= PSLVERR`, `rsp_valid <= 1`; state becomes `IDLE` | samples `PWRITE`, `PWDATA`, `PSTRB`; `model.write(...)` unless `slverr`; drives `PREADY <= 0`, `PSLVERR <= 0` | samples `PSEL && PENABLE && PREADY`; captures `rdata`, `slverr`, `wait_states = 0`, `end_time`; `ap.write(item)` |
| cycle 3, IDLE | `PSEL = 0`, `PENABLE = 0`, `rsp_valid = 1`; the bridge reads the response | idle | waits |

`apb_sva` evaluates every rule at every edge on the same sampled values, so all four components agree on what each cycle contained. In `tb_apb_unit` the same table holds with `apb_requester_driver` in the first column and `apb_mem_completer` in the second.

---

## 11. The APB checker rules, `apb_sva`

An assertion is a rule the simulator checks at every clock edge. The SVA note teaches the syntax. `apb_sva` is a module in `tb/sva/apb_sva.sv` whose ports are named exactly like the APB signals, so the bind modules attach it with `bind apb_requester apb_sva u_apb_sva (.*);`. In `tb_apb_unit` it is instantiated directly on the interface signals. Every failing rule calls the `uvm_error` macro with id `APB_SVA`, so the failure counts in the UVM summary and fails the banner. Every protocol rule has `disable iff (!PRESETn)`; the reset rule does not. Each rule is written `a |-> ##1 b`, never with `|=>`, as `docs/architecture.md` section 13 requires. The table is section 8.10 of the architecture file, with the plain meaning added.

| Label | Rule | Plain meaning |
|-------|------|---------------|
| `a_apb_first_cycle_is_setup` | `$rose(PSEL) \|-> !PENABLE` | A transfer that starts from idle begins with a SETUP cycle, never with `PENABLE` already high |
| `a_apb_setup_one_cycle` | `PSEL && !PENABLE \|-> ##1 (PSEL && PENABLE)` | Every SETUP cycle is followed one cycle later by an ACCESS cycle. SETUP cannot be stretched or cancelled |
| `a_apb_access_holds_until_ready` | `PSEL && PENABLE && !PREADY \|-> ##1 (PSEL && PENABLE)` | A wait state keeps the requester in ACCESS. It may not give up |
| `a_apb_penable_drops_after_ready` | `PSEL && PENABLE && PREADY \|-> ##1 !PENABLE` | After the completing cycle `PENABLE` is low for at least one cycle: IDLE or the next SETUP |
| `a_apb_no_penable_without_psel` | `PENABLE \|-> PSEL` | `PENABLE` is never high on its own |
| `a_apb_stable_ctrl` | `PSEL && PENABLE \|-> $stable(PADDR) && $stable(PWRITE) && $stable(PSTRB) && $stable(PPROT)` | Address, direction, strobes and protection do not change between SETUP and ACCESS, nor during wait states |
| `a_apb_stable_wdata` | `PSEL && PENABLE && PWRITE \|-> $stable(PWDATA)` | Write data does not change during a write transfer |
| `a_apb_pstrb_zero_on_read` | `PSEL && !PWRITE \|-> PSTRB == 4'b0000` | Reads carry no strobes |
| `a_apb_addr_aligned`, project rule | `PSEL \|-> PADDR[1:0] == 2'b00` | Every APB address in this project is word aligned |
| `a_apb_bounded_wait`, testbench rule | `$rose(PENABLE) \|-> ##[0:MAX_WAIT] PREADY` | A transfer completes within `MAX_WAIT` cycles of entering ACCESS. `MAX_WAIT` is 17, one more than `MAX_APB_WAIT_STATES` |
| `a_apb_idle_in_reset`, no `disable iff` | `!PRESETn \|-> !PSEL && !PENABLE` | While reset is asserted the requester drives no transfer |

Why `a_apb_stable_ctrl` works with one `$stable` per signal: every ACCESS cycle is preceded either by the SETUP cycle or by another ACCESS cycle of the same transfer, so "stable relative to the previous cycle in every ACCESS cycle" is exactly the specification's rule. `a_apb_stable_wdata` checks the whole bus, which is stricter than the specification, which only requires the strobed lanes. That is fine for `apb_requester`, which drives all four lanes from `wdata_r`.

Cover properties record that the stimulus really produced a situation. They never fail; they are read in the coverage report.

| Label | What it records |
|-------|-----------------|
| `c_apb_write_zero_wait` | a write that completed with zero wait states |
| `c_apb_read_waited` | a read that had at least one wait state |
| `c_apb_slverr` | a transfer that completed with `PSLVERR` high |
| `c_apb_back_to_back` | `PSEL && PENABLE && PREADY ##1 PSEL && !PENABLE`, a completing cycle followed directly by a SETUP cycle |
| `c_apb_pready_high_in_setup` | `PREADY` high during a SETUP cycle, proof that the requester was exposed to a don't-care `PREADY` and survived |

One rule in the form every rule of this project uses, so you can see the shape before the SVA note explains each piece:

```systemverilog
// inside module apb_sva, which imports uvm_pkg::* and includes "uvm_macros.svh"
a_apb_setup_one_cycle : assert property (
  @(posedge PCLK) disable iff (!PRESETn)
  (PSEL && !PENABLE) |-> ##1 (PSEL && PENABLE)
) else `uvm_error("APB_SVA", $sformatf("%m a_apb_setup_one_cycle: PSEL=%0b PENABLE=%0b",
                                        $sampled(PSEL), $sampled(PENABLE)))
```

Each checker also prints `checker alive: %m` once at time zero, so the log proves the bind took effect. A checker whose bind silently failed to attach passes every test, which is the most dangerous kind of pass.

Which injected bug each rule catches (`docs/architecture.md` section 12): `BUG_APB_PENABLE_EARLY` by `a_apb_first_cycle_is_setup`; `BUG_APB_ADDR_CHANGES_IN_ACCESS` by `a_apb_stable_ctrl`; `BUG_APB_IGNORE_PREADY` by `a_apb_access_holds_until_ready`; `BUG_APB_PSTRB_ON_READ` by `a_apb_pstrb_zero_on_read`; `BUG_APB_UNALIGNED_PADDR` by `a_apb_addr_aligned`; `BUG_APB_PSEL_NOT_RESET` by `a_apb_idle_in_reset`. `BUG_APB_IGNORE_PSLVERR` is caught by the scoreboard, as section 9 explains.

Two rules you may see in tutorials and must not write: "`PREADY` must be stable" and "`PREADY` must be low in SETUP". Both contradict E 3.1.2.

---

## 12. Pitfalls: twenty beginner misunderstandings

1. **"`PENABLE` is the handshake; `PREADY` is a detail."** Wrong twice. A transfer completes at the first rising edge where `PSEL`, `PENABLE` and `PREADY` are all high. Since APB3, `PENABLE` alone finishes nothing. Fill in the four tables of section 5 by hand before you write a line of `apb_requester`.
2. **Reading `PREADY` in SETUP.** A fixed two-cycle peripheral legally ties `PREADY` high, and a requester that completes on it in SETUP is broken. `apb_requester` looks at `PREADY` only in `ACCESS`. `pready_idle_random = 1` in `bridge_wait_test` and `bridge_stress_test`, and the cover `c_apb_pready_high_in_setup`, exist to catch this.
3. **Recognizing a new transfer by `$rose(PSEL)`.** It misses every back-to-back transfer. `apb_monitor`, `apb_completer_driver` and `apb_sva` all define SETUP as `PSEL && !PENABLE`. Only `a_apb_first_cycle_is_setup` uses `$rose(PSEL)`, on purpose, to check the first cycle after idle.
4. **Keeping `PENABLE` high across back-to-back transfers.** It must drop for exactly one cycle, the next SETUP. `a_apb_penable_drops_after_ready` checks it.
5. **Thinking `PSEL` must drop between transfers.** It may stay high for the next transfer to the same completer. Table 5.4.
6. **Changing `PADDR` or `PWDATA` during a wait state**, usually by taking them from the upstream bus combinationally or by registering them one cycle late. `a_apb_stable_ctrl` and `a_apb_stable_wdata` catch it, and `BUG_APB_ADDR_CHANGES_IN_ACCESS` proves they do. In `apb_requester` every APB output comes from a register captured at the request handshake.
7. **Driving `PSTRB` "whatever" on reads.** It must be `4'b0000`. `a_apb_pstrb_zero_on_read`, the constraint `c_read_strb`, and `PSTRB = write_r ? strb_r : 4'b0000` in `apb_requester`.
8. **Reading `PSTRB` as "which bytes to read".** It has no meaning on reads. A read returns all 32 bits of `PRDATA`, always.
9. **Looking at `PSLVERR` in wait states, or expecting it to stay high afterwards.** It is valid only in the completing cycle. `apb_monitor` captures it only when `PSEL && PENABLE && PREADY`.
10. **Assuming an errored write did nothing, or that an errored read returns zero.** The specification leaves both to the peripheral (E 3.4). This project decides: errored writes never change memory or registers, errored reads return `err_rdata`, the scoreboard skips the data compare, and `bridge_reg_predictor` drops the transfer.
11. **Byte versus word addressing.** `PADDR` is a byte address. `SCRATCH0` is at offset `0x00C`, not `0x003`; `INT_STATUS` is at `0x018`. `apb_mem_completer` indexes its words with `PADDR[10:2]`. Mixing the two is how a register model ends up predicting the wrong register.
12. **`PPROT` polarity.** `PPROT[1] == 1` means non-secure, not secure.
13. **Expecting the specification to define reset values.** It does not. Section 8 of this note and `docs/architecture.md` section 7.1 do, and `a_apb_idle_in_reset` tests them.
14. **Expecting APB to pipeline or overlap transfers.** It cannot; E 1.1 says the interface is not pipelined. A bridge holds one transfer at a time and stalls the upstream bus until `PREADY`: `axi4l_to_apb_bridge` keeps `AWREADY`, `WREADY` and `ARREADY` low outside `IDLE`, and `ahb_to_apb_bridge` keeps `HREADYOUT` low in `REQ` and `WAIT`.
15. **Races from driving a wire at the clock edge with a blocking assignment.** The DUT sees your value one cycle early or one cycle late depending on the simulator. Project rule: drive with `<=` after `@(posedge vif.PCLK)`, sample after `@(posedge vif.PCLK)`, no clocking blocks, because on Verilator 5.054 a clocking block through a virtual interface can drop data (SV note 4.2). If a tutorial writes `vif.cb.PSEL <= 1`, translate it.
16. **Reading the 2010 PDF, IHI 0024C, from a random website.** It omits `PSTRB` and `PPROT` from the stability lists and has no Appendix A validity rules. Issues D and E added both. Use IHI 0024E only.
17. **Confusing "APB4" with the current specification.** The current document is Issue E, which is APB5. APB4 is the signal set this project implements, which is an APB5 interface with every optional property off.
18. **Writing the protocol rules as assertions inside `apb_monitor`.** Concurrent assertions belong in a module attached with `bind`. Here that module is `apb_sva`, bound to `apb_requester`. The monitor does no protocol checking.
19. **Confusing `is_active` with `role`.** `apb_config` has both. `is_active` is `UVM_ACTIVE` or `UVM_PASSIVE` and says whether a driver is built. `role` is `APB_REQUESTER` or `APB_COMPLETER` and says which driver. `bridge_passive_apb_test` uses `apb_mem_completer` as the completer with the agent passive, so only the monitor and coverage are built.
20. **Comparing all four bytes of `PWDATA` on a partial write.** Only the strobed bytes carry data; the other lanes may hold anything. The scoreboard compares strobed bytes only, and `bridge_apb_model.write` touches strobed bytes only. Note that Verilator is two-state, so an unstrobed lane is never X here; it is just a value you must not look at.

---

## 13. What to read in IHI 0024E, and where to get it

The document is 48 PDF pages. About 20 matter for this project. Read them in this order.

| Part | Pages | Why |
|------|-------|-----|
| Preface, "APB Revisions" | x | the one-page version history behind section 2 of this note |
| 1.1 About the APB protocol | chapter 1 | one page: at least two cycles, not pipelined |
| 2.1 AMBA APB signals, Table 2-1, 2.1.1 Address bus, 2.1.2 Data buses | 2-16 to 2-18 | the signal table. Skip the `PNSE`, `PWAKEUP`, `PAUSER`, `PWUSER`, `PRUSER`, `PBUSER` rows |
| 3.1 Write transfers, 3.2 Write strobes, 3.3 Read transfers, 3.4 Error response with 3.4.3 Mapping of PSLVERR, 3.5 Protection unit support | 3-20 to 3-27 | every transfer rule, with the waveforms behind the tables of section 5 |
| 4.1 Operating states, Figure 4-1 | 4-34 | the heart of the protocol. Memorize the figure |
| Appendix A.1 Validity rules | A-42 | the list the checker is built from |
| Appendix B.1 Signal list, Table B-1 | B-44 | default values of optional inputs; mandatory or optional per version |
| Appendix C Revisions | Appendix C | what each issue changed |

Skip 3.6 RME support, 3.7 Wake-up signaling, 3.8 User signaling and chapter 5 Interface parity protection. None of it is wired in this project.

Also worth one reading: the Arm Community thread "APB assert timing of PSTRB and PPROT", where an Arm employee confirms that every control signal except `PENABLE` is constant for the whole transfer and that only `PREADY`, `PSLVERR` and `PRDATA` may change after `PENABLE` goes high. That gap in the 2010 text is what Issues D and E closed.

Where to get it. The stable entry point is `https://developer.arm.com/documentation/ihi0024/latest`. On 2026-11-06 it redirected to a viewer on `support.arm.com`, and the PDF of Issue E was served at `https://documentation-service.arm.com/static/63fe2c1356ea36189d4e79f3`. The static link may move; if it does, start from the first link or search Arm's developer site for "IHI 0024E". Keep the PDF outside the repository, for example in a folder next to it.

```bash
mkdir -p ~/dev/specs
```

```bash
open https://developer.arm.com/documentation/ihi0024/latest
```

Save the PDF as `~/dev/specs/IHI0024E_apb.pdf`. The repository never contains Arm's documents.

Community thread: `https://community.arm.com/support-forums/f/soc-design-and-simulation-forum/46479/apb-assert-timing-of-pstrb-and-pprot`.

---

## 14. Checklist

You should be able to, without looking anything up:

- [ ] write the exact conditions for IDLE, SETUP, ACCESS and the completing edge in terms of `PSEL`, `PENABLE` and `PREADY`;
- [ ] fill in the four cycle tables of section 5 on paper and get every cell right;
- [ ] name the signals that must stay stable and say from which cycle to which;
- [ ] say what `PREADY` may do while `PENABLE` is low, and what `PSLVERR` means outside the completing cycle;
- [ ] say what `PSTRB` must be on a read, and which bits of `PWDATA` `PSTRB[2]` covers;
- [ ] give the meaning of each `PPROT` bit, including the polarity of `PPROT[1]`;
- [ ] explain why `PADDR[1:0]` is always `00` in this project and where the byte lane goes instead;
- [ ] for each row of the table in section 8, name the project rule that fills the gap;
- [ ] for each `a_apb_*` label, say in one sentence which mistake it catches, and name the one APB bug that only the scoreboard can catch;
- [ ] open IHI 0024E at Figure 4-1 and at Appendix A.1 within ten seconds.

If any box is unchecked, reread that section with the specification open at the pages section 13 names.
