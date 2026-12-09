# AXI4-Lite cheat sheet

This note is the reference for everything AXI4-Lite in this project: the Manager agent in `tb/axi4l/`, the bridge `rtl/axi4l_to_apb_bridge.sv` and the checker `tb/sva/axi4l_sva.sv`. The roadmap tells you when to read it. Read it once from top to bottom before you write the first AXI4-Lite file, then come back to single sections while you work.

Terms are defined the first time they appear. `docs/architecture.md` is the specification of this project; when this note and that file differ, that file wins. "SV note 4.2" means section 4.2 of the SystemVerilog essentials note.

---

## 1. Which protocol, which document, which words

### 1.1 AXI4-Lite in one paragraph

AMBA is Arm's family of on-chip bus protocols. AXI, the Advanced eXtensible Interface, is the high-performance member: reads and writes travel on separate channels, several transactions can be in flight, and data can move in bursts. AXI4-Lite is the cut-down version for control registers: one data word per transaction, no bursts, no identifiers, 32-bit or 64-bit data. It keeps the AXI handshake and the AXI channel structure, which is why learning it well teaches you most of full AXI. In this project AXI4-Lite is the upstream side of `axi4l_to_apb_bridge`. The agent in `tb/axi4l/` drives it, and the bridge converts each transaction into exactly one APB transfer.

### 1.2 The document: Arm IHI 0022H.c, chapter B1

Read Arm IHI 0022H.c, "AMBA AXI and ACE Protocol Specification", Issue H.c, dated 26 January 2021. AXI4-Lite is defined in Part B, chapter B1 "AMBA AXI4-Lite". Everything chapter B1 does not change is inherited from the AXI4 chapters in Part A: the handshake, the ordering between channels, reset, responses and the protection bits.

Do not use the newest issue. Issue L, dated 27 August 2025, and the issues J and K before it describe only the AXI5 family. Issue J removed the AXI3, AXI4, AXI4-Lite, ACE and ACE5 content, so Issue L mentions AXI4-Lite only in its release notes. If a page or a search result says "latest", check the issue letter on the title page before reading.

Issue E from 2013 contains the same AXI4-Lite chapter and the same rules in the older master/slave wording; it is an acceptable fallback. Section 16 lists the download links and the reading order.

### 1.3 Words used in this note

- **Manager**: the side that starts a transaction. **Subordinate**: the side that answers. Older documents, and most UVM code you will find online, say master and slave; Arm renamed the roles in issue H.b of the AXI specification on 11 January 2021. The signals and the rules did not change. APB uses Requester and Completer for the same two roles. This project follows Arm: Manager/Subordinate for AXI and AHB, Requester/Completer for APB.
- **Channel**: a one-direction bundle of payload signals plus one VALID/READY pair. AXI4-Lite has five.
- **Payload**: the signals of a channel other than VALID and READY. For the write address channel the payload is `AWADDR` and `AWPROT`.
- **Transfer**: one VALID/READY handshake on one channel. **Transaction**: a complete write, which is one AW, one W and one B transfer, or a complete read, which is one AR and one R transfer. AXI documents also say **beat** for one data transfer; in AXI4-Lite every transaction has exactly one beat.
- **Handshake**: the rising edge of `ACLK` at which VALID and READY of one channel are both sampled high. Nothing happens between edges. Every AXI input is sampled on the rising edge of `ACLK`, and every output may change only after a rising edge (IHI 0022H.c A3.1.1).

In this project the Manager is the UVM agent `axi4l_agent` with its driver `axi4l_manager_driver`, and the Subordinate is the design under test, `axi4l_to_apb_bridge`.

---

## 2. The five channels and their signals

Source: IHI 0022H.c Table B1-1 for the list, Tables A2-1 to A2-6 for the meaning, A9.3 for which signals are optional. The widths are this project's values from `docs/architecture.md` section 2: 32-bit byte addresses, 32-bit data, 4 strobe bits. "Bridge port" is the direction at the bridge, which is the Subordinate.

| Channel | Signal | Width | Driven by | Bridge port | Meaning |
|---|---|---|---|---|---|
| global | `ACLK` | 1 | clock source | in | clock; everything is sampled on its rising edge |
| global | `ARESETn` | 1 | reset source | in | active-low reset; section 10 |
| write address, AW | `AWVALID` | 1 | Manager | in | the write address channel signals are valid |
| write address, AW | `AWREADY` | 1 | Subordinate | out | the Subordinate can accept the write address |
| write address, AW | `AWADDR` | 32 | Manager | in | byte address of the write |
| write address, AW | `AWPROT` | 3 | Manager | in | protection attributes; section 8 |
| write data, W | `WVALID` | 1 | Manager | in | write data and strobes are valid |
| write data, W | `WREADY` | 1 | Subordinate | out | the Subordinate can accept the write data |
| write data, W | `WDATA` | 32 | Manager | in | write data |
| write data, W | `WSTRB` | 4 | Manager | in | one bit per byte lane of `WDATA`; section 7 |
| write response, B | `BVALID` | 1 | Subordinate | out | the write response is valid |
| write response, B | `BREADY` | 1 | Manager | in | the Manager can accept the write response |
| write response, B | `BRESP` | 2 | Subordinate | out | write response code; section 6 |
| read address, AR | `ARVALID` | 1 | Manager | in | the read address channel signals are valid |
| read address, AR | `ARREADY` | 1 | Subordinate | out | the Subordinate can accept the read address |
| read address, AR | `ARADDR` | 32 | Manager | in | byte address of the read |
| read address, AR | `ARPROT` | 3 | Manager | in | protection attributes; section 8 |
| read data, R | `RVALID` | 1 | Subordinate | out | read data and response are valid |
| read data, R | `RREADY` | 1 | Manager | in | the Manager can accept the read data |
| read data, R | `RDATA` | 32 | Subordinate | out | read data |
| read data, R | `RRESP` | 2 | Subordinate | out | read response code; section 6 |

That is nineteen channel signals plus the clock and the reset. Spell them exactly like this, in uppercase, everywhere. `docs/architecture.md` section 3.1 requires it, and the `bind ... (.*)` statement that attaches the checker to the bridge connects ports by name, so one lowercase letter breaks the bind.

Three facts from the signal tables that matter here:

- `AWPROT` and `ARPROT` are required outputs of a Manager (Tables A9-1 and A9-3). The agent must always drive them.
- `WSTRB` is required on a Subordinate that gives memory access (Table A9-2). The bridge passes it to the APB `PSTRB` unchanged; see section 7.
- `BRESP` and `RRESP` are optional, with a default of OKAY when absent (Tables A9-2 and A9-4). The bridge drives both, because it must report APB errors; see section 6.

Addresses in version 1 always lie inside the 4 KB window that starts at `bridge_map_pkg::APB_BASE`, which is `32'h4000_0000`. `AWADDR` and `ARADDR` carry the full byte address, never the offset.

The interface of this project, `tb/axi4l/axi4l_if.sv`, carries exactly these nineteen signals. There are no parameters, no modports and no clocking blocks (`docs/architecture.md` sections 2 and 8.1):

```systemverilog
interface axi4l_if (input logic ACLK, input logic ARESETn);
  // write address channel
  logic [31:0] AWADDR;
  logic [2:0]  AWPROT;
  logic        AWVALID, AWREADY;
  // write data channel
  logic [31:0] WDATA;
  logic [3:0]  WSTRB;
  logic        WVALID, WREADY;
  // write response channel
  logic [1:0]  BRESP;
  logic        BVALID, BREADY;
  // read address channel
  logic [31:0] ARADDR;
  logic [2:0]  ARPROT;
  logic        ARVALID, ARREADY;
  // read data channel
  logic [31:0] RDATA;
  logic [1:0]  RRESP;
  logic        RVALID, RREADY;
endinterface
```

The top `tb_axi4l_bridge` connects `clk` and `rst_n` of `clk_rst_if` to `ACLK` and `ARESETn`, wires every bridge port to the interface signal of the same name, and publishes the handle as `virtual axi4l_if` through `uvm_config_db`. Write the virtual interface type identically everywhere; a mismatch makes the `get` fail silently.

---

## 3. The VALID/READY handshake

### 3.1 The rules

All five channels use the same mechanism, described in IHI 0022H.c A3.2.1 "Handshake process". The source is the side that sends the payload and drives VALID; the destination drives READY. The sentences below are the rules you will enforce in `axi4l_sva` and obey in `axi4l_manager_driver`. Each is quoted from A3.2.1.

1. "Transfer occurs only when both the VALID and READY signals are HIGH."
2. "A source is not permitted to wait until READY is asserted before asserting VALID."
3. "When VALID is asserted, it must remain asserted until the handshake occurs, at a rising clock edge when VALID and READY are both asserted."
4. "The source must keep its information stable until the transfer occurs." The payload may not change while VALID is high and READY is low.
5. "A destination is permitted to wait for VALID to be asserted before asserting the corresponding READY."
6. "If READY is asserted, it is permitted to deassert READY before VALID is asserted."

Rule 2 is the one that prevents deadlock. If the Manager waited for `AWREADY` before raising `AWVALID`, and the Subordinate waited for `AWVALID` before raising `AWREADY`, both would wait forever. Rule 5 says the Subordinate may do exactly that waiting, so the Manager never may.

Rules 3 and 4 are why a slow destination is harmless: the source holds the same values for more cycles. They are also why your monitor can read the payload at the handshake edge and nowhere else.

Rule 6 surprises beginners. READY alone promises nothing: a Subordinate may raise `AWREADY`, change its mind and lower it, and no transfer happened. Only an edge where both are high counts.

### 3.2 The three legal shapes

IHI 0022H.c Figures A3-2 to A3-4 show the three ways a handshake can happen. V is VALID, R is READY, and HS marks the edge at which the transfer occurs.

| Shape | Cycle 1 | Cycle 2 | Cycle 3 |
|---|---|---|---|
| VALID before READY | V=1 R=0 | V=1 R=0 | V=1 R=1 HS |
| READY before VALID | V=0 R=1 | V=0 R=0 | V=1 R=1 HS |
| same cycle | V=1 R=1 HS | | |

In the first row the payload is identical in all three cycles, which is rule 4. In the second row READY was withdrawn in cycle 2, which rule 6 allows. The third row is the fastest case: when READY is already high the transfer takes a single cycle, and A3.2.2 recommends that `AWREADY` and `ARREADY` default to high for that reason.

### 3.3 The handshake in testbench code

Everything in this project drives and samples at `@(posedge ACLK)` with the race-free rule of SV note 4.2: drive with `<=` after the edge, sample after the edge. A handshake is therefore one Boolean, evaluated at an edge:

```systemverilog
@(posedge vif.ACLK);
if (vif.AWVALID && vif.AWREADY) begin
  // the AW transfer happened at this edge; AWADDR and AWPROT hold the accepted values
end
```

Define the handshake once like this in every monitor and never test READY alone. On the driving side the shape is one task per channel:

```systemverilog
task automatic drive_aw(axi4l_seq_item req);
  repeat (req.aw_delay) @(posedge vif.ACLK);     // 0 to 3 idle edges first
  vif.AWVALID <= 1'b1;                            // raise VALID together with the payload
  vif.AWADDR  <= req.addr;
  vif.AWPROT  <= req.prot;
  @(posedge vif.ACLK);
  while (!vif.AWREADY) @(posedge vif.ACLK);      // leave at the edge where AWREADY is sampled high
  vif.AWVALID <= 1'b0;                            // takes effect just after the handshake edge
endtask
```

The `while` loop waits for the edge at which `AWREADY` is sampled high. `AWVALID` has been high since before that edge, so that edge is the handshake, and the nonblocking assignment to 0 takes effect just after it. This code never looks at `AWREADY` before raising `AWVALID`, which is rule 2, and it never changes the payload while waiting, which is rule 4.

### 3.4 Per-channel wording in A3.2.2

A3.2.2 "Channel signaling requirements" restates the rules for each channel and adds a few points:

- `AWVALID`, `WVALID` and `ARVALID` may be asserted only when the Manager drives valid address, data or control. `BVALID` and `RVALID` may be asserted only when the Subordinate drives a valid response or valid data.
- The default state of `AWREADY` and `ARREADY` may be high or low. High is recommended, because a low default forces every transfer to take at least two cycles. `WREADY`, `BREADY` and `RREADY` may default to high only if their owner can always accept in a single cycle.
- `RVALID` may be asserted only in response to a read request, even when the Subordinate has one single source of read data.
- The specification recommends driving `WDATA` and `RDATA` to zero on inactive byte lanes. This is a recommendation, not a rule. This project's scoreboard compares only the strobed bytes (`docs/architecture.md` section 8.6), so random values on inactive lanes are fine.

The bridge of this project follows the recommendation for its READYs: `AWREADY`, `WREADY` and `ARREADY` are high whenever the bridge is idle and the matching request has not yet been captured; see section 12.

---

## 4. Ordering between channels

### 4.1 Writes

IHI 0022H.c A3.3 defines only two relationships: a write response must follow the last write transfer of its transaction, and read data must follow its read address. Everything else is deliberately open. In particular, the write data may appear before the write address, or in the same cycle as the address.

A3.3.1 "Dependencies between channel handshake signals" turns this into rules for AXI4 writes, which AXI4-Lite inherits:

- The Manager must not wait for `AWREADY` or `WREADY` before asserting `AWVALID` or `WVALID`.
- The Subordinate may wait for `AWVALID`, `WVALID` or both before asserting `AWREADY`, and it may assert `AWREADY` before either. The same two sentences hold for `WREADY`.
- "The Subordinate must wait for AWVALID, AWREADY, WVALID, and WREADY to be asserted before asserting BVALID." Both handshakes must have completed. A Subordinate that answers after the address alone is broken, and so is one that answers after the data alone.
- The Subordinate must not wait for `BREADY` before asserting `BVALID`. The Manager may wait for `BVALID` before asserting `BREADY`, or assert `BREADY` first.

A3.3 adds one rule about the Manager: when it issues a write request it must be able to provide all the write data for that transaction without depending on other transactions, and when it issues a read it must be able to accept all the read data. For the agent this means the W thread must never be held back because of some other transaction, and `RREADY` must never depend on anything but this read.

### 4.2 Reads

The read rules in A3.3.1 have the same form:

- The Manager must not wait for `ARREADY` before asserting `ARVALID`.
- The Subordinate may wait for `ARVALID` before asserting `ARREADY`, or assert `ARREADY` first.
- The Subordinate must wait for both `ARVALID` and `ARREADY` to be asserted before it asserts `RVALID`.
- The Subordinate must not wait for `RREADY` before asserting `RVALID`. The Manager may wait for `RVALID` before asserting `RREADY`, or assert `RREADY` first.

### 4.3 Why the rules are one-sided

Every rule says the sender of information may not depend on the receiver's READY, while the receiver may depend on the sender's VALID. Dependencies therefore only ever point one way, and a loop of mutual waiting cannot form. A3.3.1 gives the classic failure: a Manager that waits for `AWREADY` before driving `WVALID`, connected to a Subordinate that waits for `WVALID` before asserting `AWREADY`. Each waits for the other and nothing moves.

In this project the AW and W threads of `axi4l_manager_driver` are separate processes started with `fork`, and the bridge accepts AW and W independently and stores whichever comes first; see section 12. Both sides satisfy the rules by construction.

---

## 5. Cycle tables for this project's bridge

### 5.1 How to read the tables

Each row is one rising edge of `ACLK`. The values in a row are the values on the wires during the cycle before that edge, which is what the hardware samples at the edge. HS next to a READY value marks the edge at which that channel's handshake happens. "-" means do not care, and Q is the read data. The APB columns show the `apb_requester` inside the bridge: `PSEL = 1, PENABLE = 0` is the APB Setup phase, `PSEL = 1, PENABLE = 1` is the Access phase, and the APB transfer completes at the edge where `PREADY` is sampled high. The completer adds no wait states, so every APB transfer completes in its first Access cycle. The "state" column is the bridge's state register during the cycle.

`docs/architecture.md` section 6.2 counts the same events with cycle numbers that start at the edge: its "SETUP cycle 1" is the cycle sampled at edge 2 here. The edges agree. An AW and W handshake at edge 0 gives a B handshake at edge 5, and an AR handshake at edge 0 gives an R handshake at edge 5 when `RREADY` is already high. That is the bridge's latency of five cycles.

### 5.2 Write with W two cycles before AW

The W transfer is accepted at edge 0, the AW transfer at edge 2, the completer answers OKAY, and the Manager raises `BREADY` once both requests are done. This is what `axi4l_manager_driver` produces for an item with `w_delay = 0`, `aw_delay = 2` and `bready_delay = 0`.

| Edge | AWVALID | AWREADY | WVALID | WREADY | BVALID | BRESP | BREADY | PSEL | PENABLE | PREADY | state | what happens at this edge |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 0 | 0 | 1 | 1 | 1 HS | 0 | - | 0 | 0 | 0 | - | IDLE | W accepted: `WDATA` and `WSTRB` stored, `w_cap` set |
| 1 | 0 | 1 | 0 | 0 | 0 | - | 0 | 0 | 0 | - | IDLE | `WREADY` is low because one W is stored; `AWREADY` stays high |
| 2 | 1 | 1 HS | 0 | 0 | 0 | - | 0 | 0 | 0 | - | IDLE | AW accepted: address stored, `aw_cap` set |
| 3 | 0 | 0 | 0 | 0 | 0 | - | 1 | 0 | 0 | - | IDLE | `aw_cap && w_cap`: request offered to `apb_requester`; bridge goes to `WRITE`; the driver has raised `BREADY` |
| 4 | 0 | 0 | 0 | 0 | 0 | - | 1 | 1 | 0 | - | WRITE | APB Setup |
| 5 | 0 | 0 | 0 | 0 | 0 | - | 1 | 1 | 1 | 1 | WRITE | APB Access completes; `PSLVERR` is sampled at this edge and nowhere else |
| 6 | 0 | 0 | 0 | 0 | 0 | - | 1 | 0 | 0 | - | WRITE | `rsp_valid` pulse seen; bridge stores `slverr_r`, goes to `W_RESP` |
| 7 | 0 | 0 | 0 | 0 | 1 | 00 | 1 HS | 0 | 0 | - | W_RESP | B accepted; `aw_cap` and `w_cap` cleared |
| 8 | 0 | 1 | 0 | 1 | 0 | - | 0 | 0 | 0 | - | IDLE | ready for the next transaction |

Points to check in your waveform:

- `WREADY` drops after edge 0 and `AWREADY` does not. The bridge can hold only one data item, so it must stop accepting data, but the address has not arrived yet and the Manager may present it whenever it likes. A bridge that dropped `AWREADY` here could wait forever.
- Nothing happens on the APB side until both halves of the write are stored. `BVALID` rises only after the APB transfer completed, which is later than the rule of section 4.1 requires but never earlier.
- The B handshake at edge 7 is five edges after the AW handshake at edge 2.

### 5.3 Read with RREADY held low for two cycles

The AR transfer is accepted at edge 0. The Manager is slow to accept the data, so `RVALID` stays high and `RDATA` and `RRESP` stay unchanged until the handshake.

| Edge | ARVALID | ARREADY | RVALID | RDATA | RRESP | RREADY | PSEL | PENABLE | PREADY | PRDATA | state | what happens at this edge |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 0 | 1 | 1 HS | 0 | - | - | 0 | 0 | 0 | - | - | IDLE | AR accepted: address stored, `ar_cap` set |
| 1 | 0 | 0 | 0 | - | - | 0 | 0 | 0 | - | - | IDLE | request offered to `apb_requester`; bridge goes to `READ` |
| 2 | 0 | 0 | 0 | - | - | 0 | 1 | 0 | - | - | READ | APB Setup with `PWRITE = 0` and `PSTRB = 4'b0000` |
| 3 | 0 | 0 | 0 | - | - | 0 | 1 | 1 | 1 | Q | READ | APB Access completes; requester captures `PRDATA` |
| 4 | 0 | 0 | 0 | - | - | 0 | 0 | 0 | - | - | READ | `rsp_valid` with `rsp_rdata = Q`; bridge stores `rdata_r`, goes to `R_DATA` |
| 5 | 0 | 0 | 1 | Q | 00 | 0 | 0 | 0 | - | - | R_DATA | no handshake: the Manager is not ready |
| 6 | 0 | 0 | 1 | Q | 00 | 0 | 0 | 0 | - | - | R_DATA | still no handshake; `RDATA` and `RRESP` unchanged |
| 7 | 0 | 0 | 1 | Q | 00 | 1 HS | 0 | 0 | - | - | R_DATA | R accepted; `ar_cap` cleared |
| 8 | 0 | 1 | 0 | - | - | 0 | 0 | 0 | - | - | IDLE | ready for the next transaction |

Points to check:

- From edge 5 to edge 7 the bridge holds `RVALID`, `RDATA` and `RRESP`. That is rules 3 and 4 of section 3.1, checked by `a_axi_rvalid_stable`, and it is exactly what the injected bug `BUG_AXI_RDATA_UNSTABLE` breaks.
- `ARREADY` stays low from edge 1 to edge 7, so a second read cannot be accepted while this one is in flight. That is legal back-pressure, and it is how the bridge limits itself to one transaction at a time.
- Whether a given test produces this shape depends on the delay knobs. The cover property `c_axi_rready_backpressure` in `axi4l_sva` tells you whether it happened.

---

## 6. Responses

`BRESP` and `RRESP` carry a two-bit code (IHI 0022H.c A3.4.5, Table A3-5):

| Code | Name | Meaning | In AXI4-Lite | In this project |
|---|---|---|---|---|
| `2'b00` | OKAY | normal access success | legal | the completer answered with `PSLVERR = 0` |
| `2'b01` | EXOKAY | exclusive access okay | illegal (B1.1.1) | never; `a_axi_no_exokay` fails the test if it appears |
| `2'b10` | SLVERR | Subordinate error: the access reached the Subordinate, which reports an error | legal | the completer answered with `PSLVERR = 1` |
| `2'b11` | DECERR | decode error: no Subordinate at that address, usually reported by an interconnect | legal | never in version 1; a stretch goal for addresses outside the window |

Facts to remember:

- A write gets exactly one B transfer and a read gets exactly one R transfer, even when the response is an error. A3.4.5 states that the required number of data transfers must be performed even if an error is reported. The bridge therefore always finishes with a handshake; it never swallows a transaction.
- The read response rides with the data: `RRESP` is valid in the same transfer as `RDATA`. The write response is a transfer of its own on the B channel.
- The mapping from APB is in `docs/architecture.md` section 6.5: `PSLVERR = 0` becomes OKAY and `PSLVERR = 1` becomes SLVERR, in `BRESP` for writes and in `RRESP` for reads. IHI 0024E section 3.4.3 describes the same mapping from the APB side.
- Error data follows the policy of `docs/architecture.md` section 7.2. The completer drives `PRDATA = 32'hDEAD_BEEF` together with `PSLVERR`, the bridge passes `PRDATA` through unchanged into `RDATA`, and the scoreboard checks that the AXI response says SLVERR and skips every data compare for that transaction. An errored write never changes the completer's memory.
- The agent stores the code it saw in `axi4l_seq_item.resp`, and `axi4l_to_bus_txn` turns it into `resp_err = (resp != 2'b00)` for the scoreboard.

---

## 7. Write strobes

`WSTRB` has one bit per byte lane of `WDATA`: `WSTRB[n]` covers `WDATA[8n+7:8n]` (IHI 0022H.c A3.4.4). This project is little endian, so byte 0 is `WDATA[7:0]` and `WSTRB[0]` covers it (`docs/architecture.md` section 2). A strobe bit high means that lane carries valid data and must be written. A strobe bit low means the lane must be left alone.

The rules and permissions:

- A Manager must drive strobes high only for lanes that contain valid data, and every Manager must provide correct strobes (B1.1.3).
- When `WVALID` is low the strobes may take any value. The specification recommends driving them low or holding the previous value (A3.4.4).
- A Subordinate may use the strobes, ignore them and write the full width, or reject unsupported patterns with an error. A Subordinate that provides memory access must support them fully (B1.1.3). The completer model of this project supports them fully: `apb_completer_model::write` updates only the strobed bytes.
- A write with all strobes low is legal (B1.1.3). The Subordinate may suppress such a write but does not have to.

What this project does with them:

- The bridge passes `WSTRB` to the APB requester as `req_strb` on writes and drives `4'b0000` on reads, so `PSTRB` equals `WSTRB` for every write (`docs/architecture.md` section 6.2). A write with `WSTRB = 4'b0000` therefore reaches the completer as an APB transfer that changes no byte and gets OKAY. The scoreboard still expects exactly one APB transfer for it.
- The sequence item randomizes `strb` over all sixteen values, which is what makes the `cp_strb` bins reachable from `tb_axi4l_bridge` (`docs/architecture.md` section 11).
- The scoreboard compares the strobes and only the strobed bytes of `wdata` (section 8.6), so the inactive lanes of `WDATA` may hold anything.
- Addresses are always word aligned in version 1 (`docs/architecture.md` section 7.3), so the full-AXI rule that forbids strobes below the start address never arises. UNVERIFIED: whether a design that is AXI4-Lite only must honor that rule at all; the Lite chapter is silent. If you ever add unaligned addresses as a stretch goal, keep the strobe bits below `AWADDR[1:0]` at zero, which is correct under either reading.

---

## 8. Protection bits

`AWPROT` and `ARPROT` have the same three bits (IHI 0022H.c A4.7, Table A4-6):

| Bit | 0 means | 1 means |
|---|---|---|
| `AxPROT[0]` | unprivileged access | privileged access |
| `AxPROT[1]` | Secure access | Non-secure access |
| `AxPROT[2]` | data access | instruction access |

A4.7 says that bit 1 can be treated as an additional address bit, and A9.3.7 warns that a wrong value can lead to incorrect system behavior: in a real system a Non-secure access to a Secure register is refused. The specification recommends that a Manager keeps `AxPROT[2]` low unless the access is known to be an instruction fetch.

In this project the bits carry no meaning but must be correct wires. The agent randomizes `prot` over all eight values, the bridge stores the value with the address and passes it to the requester as `req_prot`, and the requester drives it on `PPROT` (`docs/architecture.md` sections 6.1 and 6.2). APB `PPROT` has the same three-bit meaning (IHI 0024E 3.5). The completer ignores `PPROT`. A test that cared about Secure and Non-secure would add a check in `bridge_apb_model`; version 1 does not.

Never leave `AWPROT` or `ARPROT` undriven. They are required Manager outputs, and the APB checker's `a_apb_stable_ctrl` expects the `PPROT` copy to hold still during a transfer.

---

## 9. No combinational path from input to output

IHI 0022H.c A3.1.1 says: "On Manager and Subordinate interfaces, there must be no combinatorial paths between input and output signals." A3.2.1 repeats the sentence. A combinational path is an output that changes in the same cycle as an input, with no register in between.

The tempting shortcut is `assign AWREADY = AWVALID;`, or an `AWREADY` that depends on `AWVALID && WVALID`. It handshakes in one cycle and it works against many Managers. It still breaks the rule, and against a Manager whose VALID is itself combinational from READY it forms a loop with no register in it, which simulators and synthesis tools handle badly.

For the bridge this means:

- `AWREADY = (state == IDLE) && !aw_cap`, `WREADY = (state == IDLE) && !w_cap` and `ARREADY = (state == IDLE) && !ar_cap`. All three depend only on registers; none depends on a VALID input (`docs/architecture.md` section 6.2, rule 1).
- `BVALID` is high exactly in `W_RESP` and `RVALID` exactly in `R_DATA`. The APB inputs `PREADY`, `PRDATA` and `PSLVERR` reach the AXI side only through the registers `rdata_r` and `slverr_r` and a state change.
- `docs/architecture.md` section 6 states the general version for both bridges: every output is driven from registers or from registered state.

The price is latency: the handshake and the state change are a cycle apart, which is where the five cycles of section 5 come from. The reward is that cycle counts are deterministic, which is what lets you write the tables of section 5 and the bounded-latency assertions of section 14.

A registered READY that defaults to high still gives single-cycle handshakes when the bridge is idle, as in the first row of section 5.2, because the Manager's VALID meets a READY that is already high.

---

## 10. Reset

IHI 0022H.c A3.1.2 defines the reset behavior:

- `ARESETn` is the single active-low reset. It can be asserted asynchronously, but deassertion can only be synchronous with a rising edge of `ACLK`.
- During reset a Manager must drive `ARVALID`, `AWVALID` and `WVALID` low, and a Subordinate must drive `RVALID` and `BVALID` low. All other signals may hold any value. READY signals have no reset requirement.
- The earliest point at which a Manager may drive a VALID high is a rising `ACLK` edge after `ARESETn` is high.

The last sentence has a precise consequence, and Arm's own protocol checker tests it under names such as `AXI4_ERRM_AWVALID_RESET`: if `ARESETn` is sampled high for the first time at edge N, every VALID must still be sampled low at edge N, and the earliest a VALID may be sampled high is edge N+1. "Low for the first cycle after reset" is the short form.

How this project does it (`docs/architecture.md` section 7.1):

- `clk_rst_if.apply_reset(cycles)` asserts `rst_n` at a random point inside a cycle, holds it for `cycles` edges and releases it with a nonblocking assignment just after a rising edge. One net is `ARESETn`, `PRESETn` and `HRESETn`.
- The bridge uses `always_ff @(posedge ACLK or negedge ARESETn)`, so the asynchronous assertion puts it into `IDLE` at once, with `aw_cap`, `w_cap`, `ar_cap`, `BVALID` and `RVALID` all 0.
- `axi4l_manager_driver` watches `negedge rst_n` with `fork ... join_any`, drives its VALIDs low and its READYs to their idle level immediately, finishes the in-flight item with `aborted = 1` and `item_done()`, then waits for `rst_n` high and one more clock edge before driving the next item. That extra edge is what satisfies the first-cycle rule.
- `axi4l_monitor` drops the partial transaction and publishes nothing.
- The checker rule `a_axi_valid_low_in_reset` has no `disable iff`, because a rule about reset cannot be switched off by reset. It checks all five VALIDs low while `ARESETn` is low, and `BVALID` and `RVALID` low at the edge where `ARESETn` rises.

The payload signals are undefined while their VALID is low, in reset and out of it. Do not add checks on them outside a handshake.

---

## 11. What AXI4-Lite leaves out

Chapter B1.1 lists what is fixed or absent compared with full AXI4. Knowing the list keeps you from reading the burst and ID chapters you do not need.

| Full AXI4 feature | AXI4-Lite |
|---|---|
| bursts of several beats, `AxLEN` | always one beat; `AxLEN` does not exist |
| transfer size, `AxSIZE` | always the full data width |
| burst type, `AxBURST` | not present |
| transaction IDs `AWID`, `BID`, `ARID`, `RID` | not present; all transactions complete in order, as if they shared one ID |
| `WLAST`, `RLAST` | not present; every beat is the last one |
| exclusive access, `AxLOCK` and EXOKAY | not supported; EXOKAY is illegal |
| cache, QoS, region and user signals | not present; every access is non-modifiable and non-bufferable |
| a wide choice of data widths | 32 or 64 bits; this project uses 32 |

Two things AXI4-Lite does keep:

- Several transactions may be outstanding at once (B1.1.4). A Subordinate may limit this with READY, which is what this bridge does by holding its READYs low while busy. In version 1 the driver also issues one transaction at a time (`docs/architecture.md` section 8.4), so the limit is never pushed from the Manager side.
- Separate read and write channels. `ARVALID`, `AWVALID` and `WVALID` may all be high in the same cycle, and the idle bridge accepts all three. It then serves them one at a time with the write-first rule of section 12.

---

## 12. How this project's bridge behaves

This is `docs/architecture.md` section 6.2 in words. The file wins where they differ.

**Structure.** The bridge has three capture flags, `aw_cap`, `w_cap` and `ar_cap`, one payload register per request (`aw_addr_r`, `aw_prot_r`, `w_data_r`, `w_strb_r`, `ar_addr_r`, `ar_prot_r`), two response registers, `rdata_r` and `slverr_r`, and a state register of type `state_t {IDLE, WRITE, READ, W_RESP, R_DATA}`. The APB side is the shared module `apb_requester`, instance `u_apb_requester`, driven through the `req_*` and `rsp_*` ports described in section 6.1 of the architecture file.

**Accepting.** In `IDLE` each READY is high when its flag is clear. A handshake stores the payload and sets the flag; AW and W may arrive in either order or together. Once a flag is set its READY is low, so at most one of each request is stored, and a READY never depends on a VALID; see section 9.

**Choosing.** In `IDLE` the bridge computes `do_write = aw_cap && w_cap` and `do_read = ar_cap && !do_write`. A complete write wins over a waiting read; this is the write-first rule. The bridge offers the chosen request to `apb_requester` with `req_valid`, using `req_strb = w_strb_r` for writes and `4'b0000` for reads, and moves to `WRITE` or `READ`. A read that lost keeps its flag and is served as soon as the write's B handshake is done.

**Waiting.** In `WRITE` or `READ` the bridge waits for `rsp_valid`, the one-cycle pulse that says the APB transfer completed in the previous cycle. It captures `rsp_slverr` into `slverr_r` and, for reads, `rsp_rdata` into `rdata_r`. APB wait states make this wait longer; nothing on the AXI side changes while it waits.

**Answering.** In `W_RESP` the bridge drives `BVALID = 1` and `BRESP = slverr_r ? 2'b10 : 2'b00`, holds both until `BREADY` is sampled high, then clears `aw_cap` and `w_cap` and returns to `IDLE`. In `R_DATA` it drives `RVALID = 1`, `RDATA = rdata_r` and `RRESP = slverr_r ? 2'b10 : 2'b00` until `RREADY`, then clears `ar_cap`. Because the response handshake finishes before the next request is chosen, APB transfers complete in exactly the order of the AXI responses, which is what lets `bridge_scoreboard` match them with one queue.

**Latency.** With a zero-wait completer and READY already high on the response channel, a request accepted at edge 0 is answered at edge 5: one cycle to offer the request, Setup, Access, the `rsp_valid` cycle and the response cycle. Each APB wait state and each cycle the Manager delays `BREADY` or `RREADY` adds one.

**Reset.** `IDLE`, all flags 0, `BVALID = 0`, `RVALID = 0`.

**Responses.** OKAY or SLVERR, from `PSLVERR`. DECERR is never generated in version 1. The stretch goal is DECERR without an APB transfer for addresses outside the window, which the agents do not generate in version 1 either (section 0 of the architecture file).

---

## 13. How the Manager agent sees the bus

`docs/architecture.md` section 8.4 defines the agent. This section explains what each component does at the pins.

### 13.1 The sequence item

`axi4l_seq_item` carries the request fields `addr`, `write`, `wdata`, `strb` and `prot`, three request delays `aw_delay`, `w_delay`, `ar_delay` (0 to 3 edges before VALID rises) and two response delays `bready_delay`, `rready_delay` (0 to 3 cycles of back-pressure counted from the first edge at which `BVALID` or `RVALID` is sampled high; 0 means READY is already high), and the observed fields `rdata`, `resp`, `order`, `aborted`, `start_time` and `end_time`. `order` is an `aw_w_order_e` with the values `AW_FIRST`, `W_FIRST` and `SAME_CYCLE`. Addresses are constrained to `addr[1:0] == 0`.

The delays give you the shapes of section 5: `w_delay = 0` with `aw_delay = 2` puts the data two cycles ahead of the address, and equal delays put both in the same cycle. Section 3.2 told you every shape is legal; the item lets you ask for each one.

### 13.2 The driver

`axi4l_manager_driver` handles one item at a time. For a write it forks two threads and joins both:

- AW thread: wait `aw_delay` edges, drive `AWVALID <= 1` with `AWADDR` and `AWPROT`, hold until `AWREADY` is sampled high, drive `AWVALID <= 0`. This is the task of section 3.3.
- W thread: the same with `w_delay`, `WVALID`, `WDATA` and `WSTRB`.

Then it handles the response: with `bready_delay = 0` it drives `BREADY <= 1` at once and waits for `BVALID` sampled high (the READY-before-VALID shape); with `bready_delay = n > 0` it keeps `BREADY` low until `BVALID` has been sampled high at `n` edges (back-pressure), then drives `BREADY <= 1`; in both cases it captures `BRESP` into `resp` at the edge where `BVALID && BREADY`, drives `BREADY <= 0` and calls `item_done()`. A read is the same with one AR thread and `rready_delay` on `RREADY`/`RVALID`, capturing `RDATA` and `RRESP` at the R handshake. The delay is counted from BVALID, not from the request, because the bridge answers only five cycles after the request and the knob is at most 3 (`docs/architecture.md` section 8.4).

From the driver's point of view, `AWVALID <= 1` written just after edge k is visible during the cycle that ends at edge k+1. If `AWREADY` is high at that edge the handshake is edge k+1, which is the same-cycle shape, and that is what happens against the idle bridge. The driver calls each channel task just after a clock edge, so with a delay of 0 the assignments still follow an edge, as SV note 4.2 requires.

The driver never looks at a READY before raising a VALID, and once a VALID is up it stays up with the same payload until the handshake. The response fields must be filled into the request item before `item_done()`, because the register adapter runs with `provides_responses = 0` and reads them from that item (`docs/architecture.md` section 8.7).

On reset the driver follows section 10.

### 13.3 The monitor

`axi4l_monitor` runs five handshake watchers, one per channel. Each is an `@(posedge vif.ACLK)` loop that tests `VALID && READY` as in section 3.3 and records the payload and the time when the test is true. A write item is published on the analysis port at the B handshake edge, once AW, W and B have all been seen, with `order` set from the AW and W handshake times. A read item is published at the R handshake edge. Every published item is a new object. During reset the watchers clear their partial state and publish nothing.

`axi4l_to_bus_txn` in the environment converts each item into a `bus_txn` for the scoreboard, and `axi4l_coverage` samples `cg_axi4l` from it: direction, response, AW/W order, strobes, the two response delays and the address region.

The monitor sees only edges, so it cannot tell a slow Manager from a slow Subordinate; it reports what happened and when. The checker of section 14 is where the rules are enforced.

---

## 14. The checker `axi4l_sva`

`tb/sva/axi4l_sva.sv` is a `module` whose ports are named exactly like the bridge's ports. `tb_axi4l_bridge_binds` attaches it to the bridge with:

```systemverilog
bind axi4l_to_apb_bridge axi4l_sva u_axi4l_sva (.*);
```

The `.*` connects every port of `axi4l_sva` to the signal of the same name inside `axi4l_to_apb_bridge`. Verilator binds by module name only (`docs/architecture.md` section 8.10). The checker only needs to declare the AXI ports; the bridge's APB ports are simply not connected.

The module imports `uvm_pkg::*`, includes `uvm_macros.svh`, and every action block calls `` `uvm_error("AXI4L_SVA", ...) `` so that a failure counts in the UVM summary and fails the banner. It prints `checker alive: %m` once at time zero, so the log proves the bind took effect. Every protocol rule carries `disable iff (!ARESETn)`; the reset rule carries none. Rules are written `a |-> ##1 b`, never `|=>`, and bounded ranges use constants, which is the SVA subset of `docs/architecture.md` section 13. The bound `MAX_RESP` is `bridge_map_pkg::MAX_APB_WAIT_STATES + 8`, that is 24 cycles (section 7.4).

The skeleton:

```systemverilog
module axi4l_sva (
  input logic        ACLK, ARESETn,
  input logic [31:0] AWADDR,
  input logic [2:0]  AWPROT,
  input logic        AWVALID, AWREADY,
  input logic [31:0] WDATA,
  input logic [3:0]  WSTRB,
  input logic        WVALID, WREADY,
  input logic [1:0]  BRESP,
  input logic        BVALID, BREADY,
  input logic [31:0] ARADDR,
  input logic [2:0]  ARPROT,
  input logic        ARVALID, ARREADY,
  input logic [31:0] RDATA,
  input logic [1:0]  RRESP,
  input logic        RVALID, RREADY
);
  import uvm_pkg::*;
  `include "uvm_macros.svh"

  localparam int MAX_RESP = bridge_map_pkg::MAX_APB_WAIT_STATES + 8;   // 24

  initial $display("checker alive: %m");

  // auxiliary flags, assertions and covers go here

endmodule
```

The rules, with the label of each and what it means in plain words:

| Label | Rule | In plain words |
|---|---|---|
| `a_axi_awvalid_stable` | `AWVALID && !AWREADY \|-> ##1 AWVALID && $stable(AWADDR) && $stable(AWPROT)` | once the Manager offers an address and is not yet accepted, it must still offer the same address next cycle |
| `a_axi_wvalid_stable` | same for `WVALID`, `WDATA`, `WSTRB` | the same for the write data and strobes |
| `a_axi_arvalid_stable` | same for `ARVALID`, `ARADDR`, `ARPROT` | the same for the read address |
| `a_axi_bvalid_stable` | `BVALID && !BREADY \|-> ##1 BVALID && $stable(BRESP)` | the bridge may not drop or change a write response the Manager has not taken yet |
| `a_axi_rvalid_stable` | `RVALID && !RREADY \|-> ##1 RVALID && $stable(RDATA) && $stable(RRESP)` | the bridge may not drop or change read data the Manager has not taken yet |
| `a_axi_b_after_aw_w` | `BVALID \|-> aw_done && w_done` | no write response before both the address and the data were accepted |
| `a_axi_r_after_ar` | `RVALID \|-> ar_done` | no read data before a read address was accepted |
| `a_axi_no_exokay` | `BVALID \|-> BRESP != 2'b01` and `RVALID \|-> RRESP != 2'b01` | EXOKAY never appears on an AXI4-Lite bus |
| `a_axi_bounded_write` | `aw_done && w_done && !BVALID \|-> ##[1:MAX_RESP] BVALID` | a complete write gets its response within 24 cycles; a testbench rule, since the protocol sets no limit |
| `a_axi_bounded_read` | `ar_done && !RVALID \|-> ##[1:MAX_RESP] RVALID` | the same for reads |
| `a_axi_valid_low_in_reset` | `!ARESETn \|-> !BVALID && !RVALID && !AWVALID && !WVALID && !ARVALID` and `$rose(ARESETn) \|-> !BVALID && !RVALID`, no `disable iff` | nobody claims anything during reset, and the bridge still claims nothing at the first edge after reset |

The auxiliary flags `aw_done`, `w_done` and `ar_done` live in an `always_ff` inside the checker: set at the matching handshake, cleared at the B handshake for `aw_done` and `w_done` and at the R handshake for `ar_done`.

```systemverilog
logic aw_done, w_done, ar_done;

always_ff @(posedge ACLK or negedge ARESETn) begin
  if (!ARESETn) begin
    aw_done <= 1'b0;
    w_done  <= 1'b0;
    ar_done <= 1'b0;
  end else begin
    if (AWVALID && AWREADY) aw_done <= 1'b1;
    if (WVALID  && WREADY)  w_done  <= 1'b1;
    if (ARVALID && ARREADY) ar_done <= 1'b1;
    if (BVALID  && BREADY) begin
      aw_done <= 1'b0;
      w_done  <= 1'b0;
    end
    if (RVALID  && RREADY)  ar_done <= 1'b0;
  end
end
```

One assertion written out in full, in the form every rule of the table takes:

```systemverilog
a_axi_bvalid_stable : assert property (@(posedge ACLK) disable iff (!ARESETn)
    BVALID && !BREADY |-> ##1 BVALID && $stable(BRESP))
  else `uvm_error("AXI4L_SVA", $sformatf("%m a_axi_bvalid_stable: BVALID=%0b BREADY=%0b BRESP=%0b",
                  $sampled(BVALID), $sampled(BREADY), $sampled(BRESP)))
```

The cover properties `c_axi_aw_before_w`, `c_axi_w_before_aw`, `c_axi_same_cycle`, `c_axi_bready_backpressure`, `c_axi_rready_backpressure`, `c_axi_slverr_b` and `c_axi_slverr_r` record that the interesting shapes were actually exercised. A checker that never saw back-pressure has never really tested `a_axi_bvalid_stable`.

Each rule earns trust by catching an injected bug (`docs/architecture.md` section 12): `BUG_AXI_BVALID_DROP` for `a_axi_bvalid_stable`, `BUG_AXI_RDATA_UNSTABLE` for `a_axi_rvalid_stable`, `BUG_AXI_B_BEFORE_W` for `a_axi_b_after_aw_w`, `BUG_AXI_RRESP_EXOKAY` for `a_axi_no_exokay` and `BUG_AXI_VALID_IN_RESET` for `a_axi_valid_low_in_reset`.

Arm's protocol assertions guide, DUI 0534B chapter 4, lists the same rules under names such as `AXI4_ERRM_AWVALID_STABLE`, `AXI4_ERRS_BRESP_AW` and `AXI4LITE_ERRS_BRESP_EXOKAY`. Knowing that helps when you read a vendor checker's log. Arm's list also contains X checks; this project writes none, because Verilator is two-state and they could never fire (`docs/architecture.md` section 13).

---

## 15. Pitfalls

1. **"READY must come after VALID."** False. Either order or the same cycle is legal; the only forbidden thing is a source that waits for READY before raising VALID. The bridge keeps its READYs high while idle, so most handshakes in this project are the same-cycle shape.
2. **"I saw READY, so the transfer happened."** False. A transfer is VALID and READY both high at the same edge, and READY may be withdrawn before VALID arrives. Write `VALID && READY` once in each monitor and use nothing else.
3. **"The address must come before the data."** False. A3.3 allows W before AW and both in the same cycle. The item's `aw_delay` and `w_delay` produce all three orders, the monitor records `order`, and `cp_order` in `cg_axi4l` must see all three values.
4. **"If the other side is slow I can drop VALID or update the payload."** False. VALID stays high and the payload stays stable until the handshake. The `a_axi_*_stable` rules catch this on both sides.
5. **"BVALID may go high as soon as the data arrived."** False. Both the AW and the W handshake must have completed, and in this bridge the APB transfer too. `BUG_AXI_B_BEFORE_W` is this mistake made on purpose.
6. **"RVALID may go high whenever data is ready."** False. Only in response to a read request. `a_axi_r_after_ar` checks it.
7. **"EXOKAY is just another success code."** It is illegal in AXI4-Lite. `a_axi_no_exokay` fails the test, and `cp_resp` has bins only for OKAY and SLVERR.
8. **"Reset is synchronous."** Assertion may be asynchronous; only the release must be synchronous. VALIDs must be low throughout reset and still low at the first edge where `ARESETn` is sampled high.
9. **"WSTRB = 0 is a protocol error."** It is permitted. In this project it becomes an APB write with `PSTRB = 4'b0000` that changes nothing and gets OKAY.
10. **"AXI4-Lite means one transaction at a time."** The protocol allows several outstanding transactions; this bridge chooses to accept one at a time by holding READY low. Do not treat the bridge's choice as a protocol rule when you read someone else's design.
11. **"PROT does not matter, leave it at anything."** `AWPROT` and `ARPROT` are required Manager outputs, and bit 1 flips Secure and Non-secure in a real system. Drive them always; this project randomizes them and passes them to `PPROT`.
12. **"AWREADY = AWVALID is fine, it gives one-cycle handshakes."** Forbidden by A3.1.1. Decode READY from registers only, as the bridge does. The handshake is still one cycle when the bridge is idle.
13. **"A read and a write cannot be in flight together."** The channels are independent. The idle bridge accepts an AW, a W and an AR at the same edge and serializes them with the write-first rule. Tests that run read and write sequences in parallel are what cover that path.
14. **"I need WLAST and RLAST."** They do not exist in AXI4-Lite. Every transaction is one beat.
15. **"The latest specification on arm.com is the one to read."** Issue L dropped AXI4-Lite. Read H.c.
16. **"Master/slave and Manager/Subordinate are different protocols."** Same signals, same rules; only the words changed in 2021.
17. **"An error response means the write did not happen."** Neither AXI nor APB guarantees that. This project makes it true by policy: the completer never changes state when it returns `PSLVERR` (`docs/architecture.md` section 7.2), and the scoreboard depends on that policy, not on the protocol.
18. **"`ARADDR` is the register offset."** It is the full byte address. `ID` lives at `32'h4000_0000`, not at 0. Use the `bridge_map_pkg` functions and `APB_BASE`, never a bare offset; the register model is created with `APB_BASE` as its base for the same reason (`docs/architecture.md` section 5).
19. **Copying a checker from the internet.** Arm's and vendors' checkers use `default clocking`, `|=>`, `##[1:$]` and `$isunknown`. None of them is allowed by `docs/architecture.md` section 13, and the X checks could never fire on two-state Verilator. Translate: `|=>` becomes `|-> ##1`, unbounded ranges become `##[1:MAX_RESP]`, and X checks are dropped.
20. **Comparing all of `WDATA` in a scoreboard.** Only the strobed bytes are meaningful. Compare `strb` and the strobed bytes, as `bridge_scoreboard` does.
21. **Sampling `PSLVERR` in the wrong cycle.** It is meaningful only at the edge where `PSEL`, `PENABLE` and `PREADY` are all high. The requester captures it exactly there; a bridge that looked at it earlier would report random errors.

---

## 16. Reading list and downloads

Read in this order. The whole list is about sixty pages. Skip everything about bursts, IDs, caches, exclusive access and ACE.

1. "Learn the architecture - An introduction to AMBA AXI", Arm document 102202, version 3.0. Sections 1 to 5 and 7; skip section 6 on atomic accesses. Pages 17 to 27 walk through the handshake and a single-beat write and read with timing diagrams. Read this before the specification; it is Arm's own beginner text.
2. IHI 0022H.c A1.1 "About the AXI protocol", A1.2 "AXI Architecture", A1.3 "Terminology", pages A1-26 to A1-30.
3. IHI 0022H.c A2 "Signal Descriptions", A2-31 to A2-37, only the rows that appear in section 2 of this note.
4. IHI 0022H.c A3.1 "Clock and reset" on A3-40, A3.2 "Basic read and write transactions" on A3-41 to A3-43, A3.3 "Relationships between the channels" on A3-44 to A3-47. In A3.3.1 read the read dependencies and the AXI4 write dependencies; skip AXI3.
5. IHI 0022H.c A3.4.4 "Data read and write structure", only the "Write strobes" paragraph on A3-54, and A3.4.5 "Read and write response structure" on A3-59 to A3-60.
6. IHI 0022H.c A4.7 "Access permissions" on A4-75.
7. IHI 0022H.c A9.3 "Default signal values" on A9-110 to A9-115, to see which signals are optional and what a missing one defaults to.
8. IHI 0022H.c chapter B1 "AMBA AXI4-Lite" on B1-119 to B1-122. B1.3 and B1.4 on conversion are optional.

Optional: Arm DUI 0534B, "AMBA 4 AXI4, AXI4-Lite, and AXI4-Stream Protocol Assertions User Guide", chapter 4. It is the checklist Arm's own checker enforces, with a column saying which rules apply to AXI4-Lite, and the rule names quoted in section 14 come from it.

In the H.c PDF the printed page label equals the PDF page number, so "A3-41" is PDF page 41.

Downloads are free and need no login. The landing page for H.c is https://developer.arm.com/documentation/ihi0022/hc. It is rendered by JavaScript, and it is UNVERIFIED whether it still shows a download button. The direct links below were verified to deliver the named documents on 2026-11-06. If one stops working, search developer.arm.com for the document number and check the issue on the title page: it must say Issue H.c, 26 January 2021.

Keep the PDFs outside the repository; they are not yours to commit. Create a folder and fetch them one by one:

```bash
mkdir -p ~/dev/specs
```

```bash
curl -L -o ~/dev/specs/IHI0022H_c_axi.pdf https://documentation-service.arm.com/static/602a9df190ee6824a1e02b98
```

```bash
curl -L -o ~/dev/specs/102202_intro_to_axi.pdf https://documentation-service.arm.com/static/6560cd802c8b3557fee70a89
```

```bash
curl -L -o ~/dev/specs/DUI0534B_axi4_assertions.pdf https://documentation-service.arm.com/static/5f106bd90daa596235e808ed
```

Then open the AXI specification and confirm the title page:

```bash
open ~/dev/specs/IHI0022H_c_axi.pdf
```

For the record: the older Issue E with the same AXI4-Lite content in master/slave wording is at https://documentation-service.arm.com/static/5f915b62f86e16515cdc3b1c, and Issue L, which you should not use for this project, is at https://documentation-service.arm.com/static/68b03beb01ae952d9559f9eb. The APB specification IHI 0024E, needed for the other side of the bridge, is at https://documentation-service.arm.com/static/63fe2c1356ea36189d4e79f3 and is covered by the APB note.

---

## 17. Checklist

You should be able to, without looking anything up:

- [ ] name the five channels, say which side drives each VALID and each READY, and list the payload of each;
- [ ] state the handshake rules of section 3.1 and say which one prevents deadlock;
- [ ] draw the three handshake shapes and say which one needs the payload to be held;
- [ ] say when `BVALID` may rise and when `RVALID` may rise;
- [ ] trace the write of section 5.2 and the read of section 5.3 edge by edge, and explain why `AWREADY` stays high after the W handshake;
- [ ] give the four response codes, say which one is illegal in AXI4-Lite and which two this project generates;
- [ ] explain what `WSTRB = 4'b0000` does in this project;
- [ ] explain why `AWREADY` is decoded from registers and not from `AWVALID`;
- [ ] state the three reset requirements and name the first edge at which a VALID may be high;
- [ ] write the handshake test and the one-channel driver task of section 3.3 from memory;
- [ ] for each rule of `axi4l_sva`, say in one sentence what it checks.

If any box is unchecked, reread that section.
