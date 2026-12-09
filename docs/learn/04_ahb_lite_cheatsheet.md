# AHB-Lite cheatsheet for this project

This note is the AHB-Lite reference for `tb_ahb_bridge`. Read it before you write `ahb_if`, `ahb_to_apb_bridge`, the `ahb_pkg` classes or `ahb_sva`; the roadmap tells you when. Nothing here replaces `docs/architecture.md`. When the two disagree, the architecture file wins, and this note points at its section numbers instead of repeating its tables.

The protocol facts come from Arm's AMBA AHB Protocol Specification, document IHI 0033C (issue C, September 2021), with the older AMBA 3 AHB-Lite Protocol Specification, IHI 0033A (issue A, June 2006), kept beside it for comparison. The project builds the AHB-Lite subset only, with none of the AHB5 additions (architecture section 2).

Three kinds of section numbers appear below. "Section 4.2" alone means a section of this note. "Architecture section 6.3" means `docs/architecture.md`. "IHI 0033C 3.7" means the Arm document, and a quoted sentence always carries one of those references.

---

## 1. Where AHB-Lite sits in this project

AHB-Lite is the upstream bus of the second bridge. The `ahb_agent` is the Manager: it starts every transfer. The `ahb_to_apb_bridge` is the Subordinate: it answers each transfer by performing one APB transfer through its `apb_requester` instance and returning the result. On the far side the `apb_agent` is the APB Completer.

This project says Manager and Subordinate for AHB and AXI, and Requester and Completer for APB (architecture section 0). Older documents, most textbooks and almost every UVM example on the web say master and slave. Those are the same two roles under older names, and this note uses Arm's current words from here on.

The top `tb_ahb_bridge` wires two things that an interconnect would do in a real chip (architecture section 9):

```systemverilog
assign ahb_vif.HSEL   = bridge_map_pkg::in_window(ahb_vif.HADDR);  // the address decoder
assign ahb_vif.HREADY = ahb_vif.HREADYOUT;                         // the ready multiplexor, with one Subordinate
```

Both lines matter for the rest of this note. HSEL is high exactly when HADDR lies inside the 4 KB window of architecture section 4. HREADY is simply the bridge's own HREADYOUT fed back to it and to the Manager.

---

## 2. Words

- **Edge**: a rising edge of HCLK. Every AHB signal is sampled at rising edges, and outputs change just after them.
- **Transfer**: one read or one write of 1, 2 or 4 bytes. The spec also calls it a beat when it is part of a burst.
- **Burst**: a group of transfers to consecutive addresses, announced up front. Version 1 of this project uses single transfers only, so HBURST is always SINGLE (architecture section 8.5).
- **Address phase**: the one cycle in which the Manager presents the address and control signals.
- **Data phase**: the one or more cycles in which the data moves and the Subordinate answers.
- **Wait state**: an extra data-phase cycle. The Subordinate asks for it by driving HREADYOUT low.
- **Pipelining**: the address phase of the next transfer happens in the same cycle as the data phase of the current one. This is the single most important idea in AHB and the source of most beginner bugs. Section 4 is about it, and section 11.1 defines what the project checks under that name.
- **Accepted**: an address phase is accepted at an edge where HREADY is high. From that edge on the transfer is in its data phase.
- **Completed**: a data phase completes at an edge where HREADY is high. The same edge accepts the next address phase.
- **Interconnect**: the decoder and multiplexors between Managers and Subordinates. Here it is the two `assign` lines of section 1.
- **HIGH** and **LOW** are the spec's words for 1 and 0. Every AHB signal is active high except HRESETn.

---

## 3. Signals

### 3.1 The signal table

Widths are this project's: 32-bit address, 32-bit data (architecture section 2). "Bridge port" is the direction at `ahb_to_apb_bridge`, the Subordinate. The interface `ahb_if (input logic HCLK, input logic HRESETn)` carries every signal below except HMASTLOCK (architecture section 8.1). Quoted words are from IHI 0033C chapter 2 unless another section is named.

| Signal | Width | Driven by | Bridge port | Phase | Meaning |
|--------|-------|-----------|-------------|-------|---------|
| `HCLK` | 1 | `clk_rst_if.clk` through the top | in | both | "All signal timings are related to the rising edge of HCLK." |
| `HRESETn` | 1 | `clk_rst_if.rst_n` through the top | in | both | Active-low reset, "the only active LOW signal". Asserted asynchronously, released synchronously after an edge (IHI 0033C 7.1.2). |
| `HSEL` | 1 | the top's decode of `HADDR` | in | address | "indicates that the current transfer is intended for the selected Subordinate." |
| `HADDR[31:0]` | 32 | Manager | in | address | "The byte address of the transfer." Aligned to HSIZE (section 6.2). |
| `HTRANS[1:0]` | 2 | Manager | in | address | Transfer type (section 3.2). Must hold a valid value in every cycle (IHI 0033C 8.2). |
| `HWRITE` | 1 | Manager | in | address | 1 = write, 0 = read. |
| `HSIZE[2:0]` | 3 | Manager | in | address | Transfer size as a logarithm (section 3.3). |
| `HBURST[2:0]` | 3 | Manager | in | address | Burst type (section 3.4). Optional in the spec; always `3'b000` SINGLE here. |
| `HPROT[3:0]` | 4 | Manager | in | address | Protection information (section 3.6). Optional in the spec; always `4'b0011` here. |
| `HMASTLOCK` | 1 | Manager | none | address | Locked sequence. Optional, default 0 (IHI 0033C Table A-2). Not in `ahb_if`, not a bridge port. |
| `HWDATA[31:0]` | 32 | Manager | in | data | Write data. Held until HREADY is high (IHI 0033C 6.1.1). |
| `HRDATA[31:0]` | 32 | Subordinate | out | data | Read data. Must be valid only in the completing cycle of a read with OKAY (IHI 0033C 6.1.2). |
| `HREADYOUT` | 1 | Subordinate | out | data | "When HIGH, the HREADYOUT signal indicates that a transfer has finished on the bus. This signal can be driven LOW to extend a transfer." |
| `HREADY` | 1 | the interconnect; here the top wires it to `HREADYOUT` | in | data | "When HIGH, the HREADY signal indicates to the Manager and all Subordinates, that the previous transfer is complete." |
| `HRESP` | 1 | Subordinate | out | data | 0 = OKAY, 1 = ERROR (section 3.5). |

Mandatory on both sides (IHI 0033C Table A-2): HCLK, HRESETn, HADDR, HSIZE, HTRANS, HWDATA, HWRITE, HRDATA, HREADY, HRESP. HREADYOUT and HSEL exist on a Subordinate only. HBURST, HMASTLOCK and HPROT are optional, with defaults INCR, 0 and `4'b0011`.

Spell every signal in uppercase exactly as above (architecture section 3.1). The `(.*)` in `tb_ahb_bridge_binds` connects by name, so `Hready` or `hreadyout` silently leaves a checker port unconnected.

### 3.2 HTRANS: the transfer type (IHI 0033C Table 3-1)

| `HTRANS` | Name | Meaning | The Subordinate must |
|---|---|---|---|
| `2'b00` | IDLE | "no data transfer is required" | give a zero-wait OKAY and ignore it |
| `2'b01` | BUSY | the Manager is inside a burst but "the next transfer cannot take place immediately" | give a zero-wait OKAY and ignore it |
| `2'b10` | NONSEQ | "a single transfer or the first transfer of a burst" | perform it |
| `2'b11` | SEQ | the remaining beats of a burst; the address is the previous address plus the size in bytes | perform it |

Bit 1 is 1 for the two real transfers and 0 for the two non-transfers. That is why the bridge and the checker test `HTRANS[1]` and never compare against NONSEQ alone. A bridge keyed on `HTRANS[1]` treats a SEQ beat as an ordinary transfer and so supports bursts without any burst logic. Version 1 generates NONSEQ only.

### 3.3 HSIZE: the transfer size (IHI 0033C Table 3-2)

| `HSIZE` | Bytes | Name | Legal on a 32-bit bus |
|---|---|---|---|
| `3'b000` | 1 | Byte | yes |
| `3'b001` | 2 | Halfword | yes |
| `3'b010` | 4 | Word | yes |
| `3'b011` | 8 | Doubleword | no |
| `3'b100` to `3'b111` | 16 to 128 | lines | no |

HSIZE is a logarithm: bytes per transfer = 1 << HSIZE. It is not a byte count and not a lane mask. The lanes come from HSIZE together with `HADDR[1:0]` (section 6.1). The sequence item constrains `size inside {0, 1, 2}`.

### 3.4 HBURST: the burst type (IHI 0033C Table 3-4)

| `HBURST` | Name | Meaning |
|---|---|---|
| `3'b000` | SINGLE | single transfer |
| `3'b001` | INCR | incrementing burst of undefined length |
| `3'b010` | WRAP4 | 4-beat wrapping burst |
| `3'b011` | INCR4 | 4-beat incrementing burst |
| `3'b100` | WRAP8 | 8-beat wrapping burst |
| `3'b101` | INCR8 | 8-beat incrementing burst |
| `3'b110` | WRAP16 | 16-beat wrapping burst |
| `3'b111` | INCR16 | 16-beat incrementing burst |

The driver drives `HBURST <= 3'b000` for every transfer and the bridge never reads HBURST. Bursts are a stretch goal; section 6.3 explains the one rule that would come with them.

### 3.5 HRESP: the response (IHI 0033C Tables 5-1 and 5-2)

| `HRESP` | `HREADYOUT` | Meaning |
|---|---|---|
| 0 | 0 | transfer pending: a wait state |
| 0 | 1 | transfer completed, OKAY |
| 1 | 0 | ERROR, first cycle |
| 1 | 1 | ERROR, second cycle |

HRESP is one bit in AHB-Lite. The 1999 AMBA 2 AHB, document IHI 0011A, had a two-bit HRESP with RETRY and SPLIT and a set of arbitration signals. AHB-Lite removed all of them. A tutorial that shows `HRESP[1:0]` or HBUSREQ is about AMBA 2, not about this bus.

### 3.6 HPROT: protection (IHI 0033C Table 3-5)

| Bit | 0 means | 1 means |
|---|---|---|
| `HPROT[0]` | opcode fetch | data access |
| `HPROT[1]` | user access | privileged access |
| `HPROT[2]` | non-bufferable | bufferable |
| `HPROT[3]` | non-cacheable | cacheable; issue C calls this bit Modifiable |

`4'b0011` means a privileged data access that is neither bufferable nor cacheable. The spec recommends it for a Manager with nothing better to say. The sequence item constrains `prot == 4'b0011`, and the bridge stores HPROT but drives `req_prot = 3'b000` (architecture section 6.3). Mapping HPROT to PPROT is a documented stretch.

### 3.7 HREADY versus HREADYOUT

Two wires with similar names and different jobs:

- HREADYOUT is the output of one Subordinate. It says "my current data phase is finished" when high and "I need another cycle" when low.
- HREADY is the one bus-wide signal that says the bus is moving. In a real system the interconnect builds it from the HREADYOUT of the Subordinate whose transfer is in its data phase, and feeds it to the Manager and back into every Subordinate as an input. IHI 0033C 3.1: "The interconnect is responsible for combining the HREADYOUT signals from all Subordinates to generate a single HREADY signal that is used to control the overall progress."

Why a Subordinate needs HREADY as an input when it already drives HREADYOUT: while Subordinate A is stalling, the Manager has already put the next address, for Subordinate B, on the bus. HSEL of B is high while HREADY is low, and B must not start. IHI 0033C 4.2: "A Subordinate must only sample the HSELx, address, and control signals when HREADY is HIGH, indicating that the current transfer is completing."

With one Subordinate the multiplexor degenerates to a wire, which is the `assign ahb_vif.HREADY = ahb_vif.HREADYOUT;` in the top. The bridge still has both ports and qualifies its capture with the HREADY input, never with its own HREADYOUT, so that the same RTL works beside a second Subordinate. In this bench the two are the same wire, so a missing HREADY term is easy to miss. The bug list has `BUG_AHB_NO_HREADY_QUAL` for it (architecture section 12), and reading the code is the other safeguard.

Naming note: IHI 0033A Figure 4-2 labels the Subordinate's input HREADYIN while its signal tables say HREADY. Arm's own IP uses HREADY and HREADYOUT, and so does this project.

---

## 4. The two-phase pipeline

### 4.1 Address phase and data phase

IHI 0033C 3.1: "A transfer consists of two phases: Address: Lasts for a single HCLK cycle unless it is extended by the previous bus transfer. Data: Might require several HCLK cycles. Use the HREADY signal to control the number of clock cycles required to complete the transfer."

Address-phase signals: HSEL, HADDR, HTRANS, HWRITE, HSIZE, HBURST, HPROT. Data-phase signals: HWDATA, HRDATA, HREADYOUT, HREADY, HRESP.

A zero-wait transfer spans three edges (IHI 0033C 3.1). The Manager drives address and control after edge 1. The Subordinate samples them at edge 2. The Subordinate then drives its response, which the Manager samples at edge 3. So address and control are on the wires for the cycle between edge 1 and edge 2, and data for the cycle between edge 2 and edge 3.

The key sentence, also from IHI 0033C 3.1: "The address phase of any transfer occurs during the data phase of the previous transfer. This overlapping of address and data is fundamental to the pipelined nature of the bus." A Subordinate cannot stretch an address phase; it can only stretch the data phase through HREADY (IHI 0033C 1.3).

### 4.2 Three back-to-back transfers, zero wait states

Conventions for every table in this note: one row is one clock cycle, the time between two edges. The values are what is on the wires during that cycle, which is what every block samples at the edge that ends the cycle. The Manager changes its outputs just after an edge. A dash means "not used". HREADY equals HREADYOUT, as in this bench. The Subordinate is ideal unless the table says otherwise.

A write to A, a read from B and a write to C, with a Subordinate that never waits:

| Cycle | `HTRANS` | `HADDR` | `HWRITE` | `HWDATA` | `HRDATA` | `HREADY` | `HRESP` | At the edge that ends this cycle |
|---|---|---|---|---|---|---|---|---|
| T0 | NONSEQ | A | 1 | - | - | 1 | OKAY | A accepted |
| T1 | NONSEQ | B | 0 | DataA | - | 1 | OKAY | A completes, DataA is taken; B accepted |
| T2 | NONSEQ | C | 1 | - | DataB | 1 | OKAY | B completes, the Manager samples DataB; C accepted |
| T3 | IDLE | - | - | DataC | - | 1 | OKAY | C completes, DataC is taken; the IDLE is accepted |
| T4 | IDLE | - | - | - | - | 1 | OKAY | zero-wait OKAY for the IDLE; nothing happens |

Three transfers finish in four cycles. In T1 and T2 the Manager drives the address of one transfer and the data of another in the same cycle. A driver that cannot do both is not an AHB driver; that is what `pipelined = 1` adds (section 10.3). This project's bridge never completes in zero wait states (section 9.2), so on your waveforms every row after T0 is stretched by the bridge's wait states.

### 4.3 Wait states

IHI 0033C 3.1: "When a transfer is extended in this way, it has the side-effect of extending the address phase of the next transfer." One cycle of HREADYOUT low does two things at once. It stretches the current data phase by one cycle, and it freezes the next address phase by one cycle. The Manager inserts nothing; it keeps presenting the same next address and control until it sees HREADY high.

A read from A with two wait states, while the Manager already offers B:

| Cycle | `HTRANS` | `HADDR` | `HRDATA` | `HREADY` | `HRESP` | At the edge that ends this cycle |
|---|---|---|---|---|---|---|
| T0 | NONSEQ | A | - | 1 | OKAY | A accepted |
| T1 | NONSEQ | B | any | 0 | OKAY | wait state 1; B's address phase begins and is extended; nothing is accepted |
| T2 | NONSEQ, held | B, held | any | 0 | OKAY | wait state 2; still held |
| T3 | NONSEQ, held | B, held | DataA | 1 | OKAY | the Manager samples DataA, A completes; B accepted now |

B's address phase lasted three cycles. HRDATA was allowed to be anything in T1 and T2, because IHI 0033C 6.1.2 only requires valid read data in the final cycle.

### 4.4 What the Manager holds while HREADY is low (IHI 0033C 3.7)

Transfer type (IHI 0033C 3.7.1): "When the Subordinate is requesting wait states, the Manager must not change the transfer type", with three exceptions. The one that matters here: during an IDLE "the Manager is permitted to change the transfer type from IDLE to NONSEQ. When the HTRANS transfer type changes to NONSEQ the Manager must keep HTRANS constant, until HREADY is HIGH." The other two exceptions concern BUSY inside bursts.

Address (IHI 0033C 3.7.2): "the Manager can only change the address once", with two exceptions. During an IDLE the address may change freely. After an ERROR response "the Manager is permitted to change the address when HREADY is LOW" (section 5.3).

HWRITE, HSIZE, HBURST and HPROT have the same timing as the address, so the same hold applies to them. Write data (IHI 0033C 6.1.1): "If the transfer is extended, then the Manager must hold the data valid until the transfer completes, as indicated by HREADY HIGH."

In one sentence for the driver: once you have presented a NONSEQ, do not touch HTRANS, HADDR, HWRITE, HSIZE, HBURST or HPROT until the edge at which HREADY is high; in the cycle after that edge present HWDATA and do not touch it until the next edge at which HREADY is high. While you wait you may present the next transfer's address phase, or IDLE, and during an IDLE you may change HADDR as often as you like.

### 4.5 The capture rule for a Subordinate

A Subordinate captures an address phase at an edge where all three terms hold:

```systemverilog
HSEL && HREADY && HTRANS[1]   // for me, the bus is moving, and it is a real transfer
```

Store HADDR, HWRITE, HSIZE and HPROT at that edge. Do not capture when HREADY is low even if HSEL is high (section 3.7). Do not look at HBURST at all. The bridge adds a fourth condition of its own, its state (section 9.1).

Why all three terms: without `HREADY` you would process a transfer that is still being presented and may still change, or that an ERROR is about to cancel; without `HTRANS[1]` you would start an APB transfer for an IDLE; without `HSEL` you would answer another Subordinate's transfer.

### 4.6 IDLE and BUSY get a zero-wait OKAY

IHI 0033C Table 3-1 says of IDLE that a Subordinate "must always provide a zero wait state OKAY response to IDLE transfers and the transfer must be ignored by the Subordinate", and the same of BUSY. In pipeline terms: if the address phase accepted at an edge was IDLE or BUSY, then in the following cycle, which is that transfer's data phase, HREADYOUT must be high and HRESP low. A Subordinate may not stall an IDLE.

If the Subordinate is still stalling an earlier real transfer, the IDLE's address phase is simply extended. The rule applies to the IDLE's own data phase, which begins only when the earlier transfer completes. A bridge that stalls or errors on IDLE deadlocks the bus, because the Manager presents IDLE between every pair of transfers, and in this bench HSEL stays high during those IDLEs whenever HADDR is left inside the window.

---

## 5. The ERROR response

### 5.1 Two cycles, cycle by cycle (IHI 0033C 5.1.3)

"Although an OKAY response can be given in a single cycle, the ERROR response requires two cycles. To start the ERROR response, the Subordinate drives HRESP HIGH to indicate ERROR while driving HREADYOUT LOW to extend the transfer for one extra cycle. In the next cycle HREADYOUT is driven HIGH to end the transfer and HRESP remains driven HIGH to indicate ERROR."

Why two cycles: "By the time a Subordinate starts to issue an ERROR response, then the address for the following transfer has already been broadcast onto the bus. The two-cycle response provides sufficient time for the Manager to cancel this next access and drive HTRANS[1:0] to IDLE before the start of the next transfer." A Subordinate may never shorten it to one cycle, because it cannot know whether the Manager wants to cancel.

A write to A fails and the Manager cancels B:

| Cycle | `HTRANS` | `HADDR` | `HWDATA` | `HREADY` | `HRESP` | At the edge that ends this cycle |
|---|---|---|---|---|---|---|
| T0 | NONSEQ | A | - | 1 | OKAY | A accepted |
| T1 | NONSEQ | B | DataA | 0 | ERROR | first error cycle: the Manager learns that A failed; B is not accepted because HREADY is low |
| T2 | IDLE | - | DataA, held | 1 | ERROR | second error cycle: A completes with ERROR; the IDLE on the bus is accepted, so B never happens |
| T3 | IDLE or next | - | - | 1 | OKAY | zero-wait OKAY for the IDLE |

Ordinary wait states may come first. IHI 0033C 5.1.3: "If the Subordinate requires more than two cycles to provide the ERROR response, then additional wait states can be inserted at the start of the transfer. During this time HREADY is LOW and the response must be set to OKAY." The Manager must not react to those wait states; it reacts only to HRESP high. This project's bridge always has wait states before an error (section 9.3).

### 5.2 Cancel or continue

The Manager may cancel the next transfer by driving HTRANS to IDLE during the second error cycle, as in the table. It may also continue. IHI 0033C 3.6.2: "If a Subordinate provides an ERROR response, then the Manager can cancel the remaining transfers in the burst. However, this is not a strict requirement and it is acceptable for the Manager to continue the remaining transfers in the burst." A Manager that continues leaves HTRANS, HADDR and the rest unchanged, and B is accepted at the edge that ends T2.

What cannot be cancelled is the failed transfer itself. IHI 0033C 5.1: "A Manager cannot cancel a transfer after it has commenced." The Subordinate does nothing special in either case: the address phase on the bus during the second error cycle is accepted exactly like any other, and an IDLE is simply not captured.

This project's `ahb_config` has no cancel knob (architecture section 8.5), so the project's Manager never cancels. The non-pipelined driver has IDLE on the bus during every data phase anyway. The pipelined driver holds the next address phase until it is accepted, so that transfer continues.

### 5.3 The address-stability exception

The hold rule of section 4.4 has one hole: after an ERROR response the Manager may change the address while HREADY is low (IHI 0033C 3.7.2), because that is how it cancels or redirects. The checker rule `a_ahb_addr_stable_when_wait` therefore has `!HRESP` in its antecedent, and the first error cycle is exempt (section 11.2).

### 5.4 Data on an error

IHI 0033C 6.1.2: "ERROR responses do not require valid read data." Arm recommends driving HRDATA to zero during an error (IHI 0033C 5.1.3). This project has one stricter policy for every bus instead (architecture sections 0 and 7.2). The APB Completer returns `0xDEAD_BEEF` with PSLVERR, the bridge passes PRDATA through unchanged, so `HRDATA = rdata_r` in `ERR2`, and the scoreboard skips the data compare on errors. An errored write never changes memory.

---

## 6. Sizes, lanes and alignment

### 6.1 HSIZE to byte lanes, little endian

The bus is little endian: byte 0 of a word is bits [7:0], and strobe bit 0 covers it (architecture section 2). AHB-Lite has no write strobes, so the bridge derives the APB strobes from HSIZE and `HADDR[1:0]` using the active lanes of IHI 0033C Table 6-1. This is the table of architecture section 6.3, which the bridge, the `ahb_to_bus_txn` converter and the scoreboard all follow:

| `HSIZE` | Meaning | `HADDR[1:0]` | `req_strb` |
|---------|---------|--------------|------------|
| `3'b010` | word | `00` | `4'b1111` |
| `3'b001` | halfword | `00` / `10` | `4'b0011` / `4'b1100` |
| `3'b000` | byte | `00` / `01` / `10` / `11` | `4'b0001` / `4'b0010` / `4'b0100` / `4'b1000` |

For reads `req_strb` is `4'b0000`, because APB requires all strobes low on a read (IHI 0024E 3.2). The bridge passes the full 32-bit HWDATA to `req_wdata`; the strobes say which lanes count. On a read it passes the full PRDATA to HRDATA, and the Manager picks its own lanes (IHI 0033C 6.1.2).

A shape for the bridge's strobe logic, with the register names of architecture section 6.3:

```systemverilog
// ahb_to_apb_bridge: byte strobes from the captured size and address (little endian)
always_comb begin
  case (size_r)
    3'b000:  req_strb = 4'b0001 << addr_r[1:0];        // byte: one lane
    3'b001:  req_strb = 4'b0011 << {addr_r[1], 1'b0};  // halfword: two lanes, shift by 0 or 2
    default: req_strb = 4'b1111;                       // word
  endcase
  if (!write_r) req_strb = 4'b0000;                    // reads: all strobes low
end
```

`req_strb` must be assigned in exactly one `always_comb`. If your bridge already drives it in a larger output block, fold this logic into that block instead of adding a second one.

### 6.2 Alignment

IHI 0033C 3.6: "All transfers in a burst must be aligned to the address boundary equal to the size of the transfer. For example, word transfers must align to word address boundaries (HADDR[1:0] = 0b00), and halfword transfers to halfword address boundaries (HADDR[0] = 0)." For IDLE transfers alignment is recommended, not required.

The sequence item enforces it (architecture sections 7.3 and 8.5): `size == 1 -> addr[0] == 0` and `size == 2 -> addr[1:0] == 0`. The `apb_requester` then forces `PADDR[1:0] = 00`, and the strobes carry the lane. A halfword with `HADDR[0] = 1`, a word with `HADDR[1:0]` not `00`, or any HSIZE above word is a protocol violation by the Manager and is never generated.

### 6.3 The 1 KB rule

IHI 0033C 3.6: "Managers must not attempt to start an incrementing burst that crosses a 1KB address boundary." The reason is in IHI 0033C 4.2: the smallest address region a Subordinate can own is 1 KB, aligned to 1 KB, so a burst that stays inside 1 KB can never straddle two Subordinates. 1 KB is 0x400 bytes, so every beat of an incrementing burst shares `HADDR[31:10]`.

Three things follow. It is a Manager rule, so a Subordinate, including this bridge, never checks it. It concerns incrementing bursts only; wrapping bursts stay inside their wrap region. And it cannot apply to version 1 of this project, where every transfer is a SINGLE: one aligned transfer of at most 4 bytes lies inside one 1 KB block by construction. When bursts are added as a stretch goal, the rule becomes a constraint in the burst sequence and a checker rule, not a change to the bridge.

---

## 7. Reset

IHI 0033C 7.1.2 gives three rules. "The reset can be asserted asynchronously, but is deasserted synchronously after the rising edge of HCLK." "During reset all Managers must ensure the address and control signals are at valid levels and that HTRANS[1:0] indicates IDLE." "During reset all Subordinates must ensure that HREADYOUT is HIGH."

This matches the project's reset policy (architecture section 7.1). `clk_rst_if.apply_reset` asserts `rst_n` at a random point inside a cycle and releases it just after an edge. During reset the `ahb_manager_driver` drives `HTRANS <= 2'b00` and valid levels on everything else, and finishes the in-flight item with `aborted = 1`. The bridge returns to `IDLE` with `HREADYOUT = 1` and `HRESP = 0`, which also abandons any APB transfer in flight. The monitor drops its partial transaction. Two checker rules watch the reset levels without a `disable iff` (section 11.2).

Why HREADYOUT must be high in reset: the first cycle after release is an address phase, and it can only be accepted if HREADY is already high. A Subordinate that resets HREADYOUT to 0 freezes the bus forever. That is the injected bug `BUG_AHB_READYOUT_LOW_IN_RESET` of architecture section 12.

---

## 8. What AHB5 added and why none of it is used

Issue B of IHI 0033 (2015) turned AHB-Lite into AHB5, and issue C (2021) added more. From IHI 0033C Appendix B and its body text, the protocol additions are: HNONSEC for Secure and Non-secure transfers; HPROT widened from 4 to 7 bits with extended memory types; exclusive transfers with HEXCL, HMASTER and HEXOKAY; several HSEL inputs on one Subordinate; an endianness property; atomicity rules; user signals HAUSER, HWUSER, HRUSER and HBUSER; and in issue C, signal width properties, write strobes HWSTRB and parity signals. Each one is optional and is switched on by a named property. Issue C also added chapter 8, the signal validity rules, and Appendix A, the signal matrix. Those two are documentation of the existing signals and you do read them (section 13).

IHI 0033C 1.2 says that "Unless stated, signals are common to both AHB-Lite and AHB5", so every rule it states for the plain signals applies to AHB-Lite. This project builds exactly the AHB-Lite signal set of section 3.1 (architecture section 2). None of the additions is needed to reach an APB Completer, and each one would add verification work without adding anything the bridge can show. Write strobes in particular would make the HSIZE-to-strobe logic of section 6.1 unnecessary, and that logic is one of the few places where the bridge does real work. When you read a section of issue C that exists only for an AHB5 property, skip it.

---

## 9. This project's bridge: `ahb_to_apb_bridge`

This section says architecture section 6.3 in words. The numbers there win if you find a difference.

### 9.1 States and capture

The bridge has states `IDLE`, `REQ`, `WAIT`, `DONE`, `ERR1`, `ERR2` and registers `addr_r`, `write_r`, `size_r`, `prot_r`, `rdata_r`. It contains the shared `apb_requester` as `u_apb_requester`, so the APB SETUP cycle (PSEL high, PENABLE low) and ACCESS cycles (PSEL and PENABLE high, until PREADY is high) live in the requester, not in the bridge.

Capture happens at an edge where `HSEL && HREADY && HTRANS[1]` and the state is `IDLE`, `DONE` or `ERR2`. Those are exactly the states that drive `HREADYOUT = 1`, so in this bench the state condition and the HREADY condition say the same thing twice. Both are written: the HREADY input is what the protocol requires, and the state is what the design needs. At capture the bridge stores HADDR, HWRITE, HSIZE and HPROT and moves to `REQ`.

IDLE and BUSY transfers, and cycles with `HSEL = 0`, are never captured. They get the zero-wait OKAY for free: `IDLE`, `DONE` and `ERR2` already drive `HREADYOUT = 1`, and when one of these non-transfers is accepted at the edge that ends such a state, nothing is captured, so the bridge goes to (or stays in) `IDLE`, which drives `HREADYOUT = 1` and `HRESP = 0` during the non-transfer's data phase (architecture section 6.3). One label to keep in mind: "an unselected Subordinate drives HREADYOUT high" is a design rule of this bridge, not a sentence in the Arm text. A correct multiplexor never looks at an unselected Subordinate, so the spec has no reason to state it.

### 9.2 The 5-cycle data phase

With a zero-wait APB Completer, call the edge that accepts the address phase edge 0. The data phase then lasts five cycles:

| Cycle | AHB side | Bridge state | `u_apb_requester` | `HREADYOUT` |
|---|---|---|---|---|
| before edge 0 | address phase: `HSEL` 1, NONSEQ, A, `HWRITE`, `HSIZE`; `HREADY` 1 | `IDLE`, `DONE` or `ERR2`; captures at edge 0 | `IDLE` | 1 |
| 0 | data phase 1: `HWDATA` valid | `REQ`: `req_valid = 1`, `req_wdata = HWDATA` | `IDLE`; accepts the request at edge 1 | 0 |
| 1 | data phase 2: `HWDATA` held | `WAIT` | `SETUP`: `PSEL` 1, `PENABLE` 0 | 0 |
| 2 | data phase 3 | `WAIT` | `ACCESS`: `PENABLE` 1; `PREADY` sampled at edge 3 | 0 |
| 3 | data phase 4 | `WAIT`; takes `rsp_rdata` into `rdata_r` at edge 4 | `IDLE`; `rsp_valid = 1` | 0 |
| 4 | data phase 5: `HRDATA = rdata_r` | `DONE` | `IDLE` | 1 |

The transfer completes at edge 5, which is also the edge at which the next address phase can be accepted, so `DONE` goes to `REQ` or to `IDLE`. Five data-phase cycles means four wait states. Every APB wait state, a cycle with `PREADY` low in ACCESS, adds one more `WAIT` cycle and one more AHB wait state. The checker's bound `MAX_WAIT_AHB = MAX_APB_WAIT_STATES + 8`, 24 with the default (architecture section 7.4), leaves room for that.

HWDATA is passed straight through as `req_wdata` during `REQ`. That is legal because the Manager must hold HWDATA while HREADY is low (section 4.4), and `u_apb_requester` copies every `req_*` field into its own registers at the handshake edge, so nothing downstream depends on HWDATA after cycle 0. `HRESP` is 0 in every one of these cycles; the first error cycle is the only place it may rise.

### 9.3 Errors

If `rsp_slverr` is 1 when `rsp_valid` arrives, `WAIT` goes to `ERR1` instead of `DONE`. Cycle 4 is `ERR1` with `HREADYOUT = 0, HRESP = 1`; cycle 5 is `ERR2` with `HREADYOUT = 1, HRESP = 1, HRDATA = rdata_r`. The data phase is six cycles, five wait states. Capture is allowed in `ERR2`, so a Manager that continues has its next transfer accepted at the edge ending cycle 5, and a Manager that cancelled has its IDLE ignored. This is the mapping of architecture section 6.5: `PSLVERR = 1` becomes `HRESP = 1` for two cycles, with `HREADYOUT` 0 then 1.

### 9.4 Reset

Reset puts the state at `IDLE` with `HREADYOUT = 1` and `HRESP = 0`, and the requester drops `PSEL` and `PENABLE`. An APB transfer in flight is abandoned; the APB Completer driver and the scoreboard are written to tolerate this (architecture section 7.1).

---

## 10. How the agent sees the bus

### 10.1 The sequence item

`ahb_seq_item` (architecture section 8.5) carries the address phase as `addr`, `write`, `size` and `prot`, the write data as `wdata`, and `idle_cycles`, the number of IDLE address phases the driver puts in front of the transfer. The observed fields are `rdata`, `resp` (1 means ERROR), `wait_states`, `idle_before`, `aborted`, `start_time` and `end_time`. The constraints, using only `inside` and `->` as architecture section 13 allows:

```systemverilog
constraint c_size         { size inside {0, 1, 2}; }          // byte, halfword, word
constraint c_half_aligned { size == 1 -> addr[0] == 1'b0; }
constraint c_word_aligned { size == 2 -> addr[1:0] == 2'b00; }
constraint c_idle         { idle_cycles inside {[0:2]}; }
constraint c_prot         { prot == 4'b0011; }
```

The spec fixes the expressions; the constraint names are yours. HBURST and HTRANS are not fields, because the driver always drives SINGLE and NONSEQ.

### 10.2 The manager driver, `pipelined = 0`

This mode is built first and is the only one the register layer uses. It serialises transfers: address phase, data phase, done. The shape of its loop, with every drive a nonblocking assignment after `@(posedge vif.HCLK)` (SV note 4.2):

```systemverilog
forever begin
  seq_item_port.get_next_item(req);
  repeat (req.idle_cycles) begin                 // idle address phases first
    @(posedge vif.HCLK);
    vif.HTRANS <= 2'b00;                         // IDLE
  end
  @(posedge vif.HCLK);                           // address phase
  vif.HTRANS <= 2'b10;                           // NONSEQ
  vif.HADDR  <= req.addr;
  vif.HWRITE <= req.write;
  vif.HSIZE  <= req.size;
  vif.HBURST <= 3'b000;                          // SINGLE
  vif.HPROT  <= req.prot;
  @(posedge vif.HCLK);                           // hold until the address phase is accepted
  while (!vif.HREADY) @(posedge vif.HCLK);
  vif.HTRANS <= 2'b00;                           // data phase: nothing follows
  vif.HWDATA <= req.wdata;
  @(posedge vif.HCLK);                           // wait for completion
  while (!vif.HREADY) begin
    req.wait_states++;
    @(posedge vif.HCLK);
  end
  req.rdata = vif.HRDATA;                        // sampled at the completing edge
  req.resp  = vif.HRESP;
  seq_item_port.item_done();
end
```

Three details to notice. The address phase is held with a `while` on HREADY, so a stall left over from a previous transfer costs nothing extra in code. The data phase also waits for HREADY, and an ERROR is caught without special code: its first cycle has HREADY low, so the loop keeps going, and the sample happens in the second error cycle, where HREADY is high and HRESP is still 1. And `req.rdata` and `req.resp` are filled before `item_done()`, because the register adapters set `provides_responses = 0` and read the response out of the request item (architecture section 8.7). Reset handling, a `fork ... join_any` on `negedge rst_n` that drives idle levels and finishes the item with `aborted = 1`, is added later; the roadmap tells you when.

### 10.3 The manager driver, `pipelined = 1`

Added later. The next item's address phase is presented in the same cycle in which the previous item's data phase starts, so HTRANS is NONSEQ in consecutive accepted cycles and the waveform looks like section 4.2 with the bridge's wait states stretched in. Two consequences follow from how a sequencer works:

- `item_done()` is called when the address phase is accepted, not when the data phase completes. The sequencer hands out the next item only after `item_done`, and the driver needs that item in the very next cycle.
- The response fields are written into the same item object when its data phase completes. Sequences in pipelined tests do not read `rdata`; the scoreboard checks the data. The register adapter is never used with `pipelined = 1`, because the register layer expects the response to be in the item at `item_done`.

While the data phase of item N waits, the driver holds item N+1's address phase unchanged until HREADY is high, exactly as section 4.4 demands, and holds item N's HWDATA for the same cycles.

### 10.4 The monitor

The monitor runs one loop at `@(posedge vif.HCLK)` and keeps one partially built item. At each edge with HREADY high it first completes the data phase of the previously captured address phase, then captures a new address phase if `HSEL && HTRANS[1]`. The order matters: at a back-to-back edge both happen, and the completion belongs to the old item. HWDATA is captured at the first data-phase edge. Transfers with `HSEL = 0` or with HTRANS IDLE or BUSY are never published. The shape:

```systemverilog
forever begin
  @(posedge vif.HCLK);
  if (!vif.HRESETn) begin
    in_data_phase = 0;                                   // drop the partial transfer, publish nothing
    continue;
  end
  if (in_data_phase) begin
    if (first_data_edge) begin
      item.wdata = vif.HWDATA;                           // HWDATA belongs to the first data-phase cycle
      first_data_edge = 0;
    end
    if (vif.HREADY) begin                                // this edge completes the data phase
      item.rdata    = vif.HRDATA;
      item.resp     = vif.HRESP;
      item.end_time = $time;
      ap.write(item);
      in_data_phase = 0;
    end else begin
      item.wait_states++;
    end
  end
  if (vif.HREADY && vif.HSEL && vif.HTRANS[1]) begin     // a new address phase is accepted now
    item = ahb_seq_item::type_id::create("item");        // every published item is a new object
    item.addr       = vif.HADDR;
    item.write      = vif.HWRITE;
    item.size       = vif.HSIZE;
    item.prot       = vif.HPROT;
    item.start_time = $time;
    in_data_phase   = 1;
    first_data_edge = 1;
  end
end
```

`wait_states` counts the HREADY-low edges inside the data phase: 4 for a zero-wait APB Completer behind this bridge, 5 for an error. `idle_before` records the gap between the previous completion and this acceptance as the monitor counts it; 0 means the address phase was accepted at the edge that completed the previous transfer. The `ahb_to_bus_txn` converter later turns `size` and `addr[1:0]` into `strb` with the table of section 6.1, clears `addr[1:0]`, and sets `resp_err` from `resp`.

### 10.5 Coverage

`ahb_coverage` holds `cg_ahb` with `cp_dir`, `cp_size {byte_t, half, word}` (`byte` is a keyword), `cp_resp {okay, error}`, `cp_wait`, `cp_gap {b2b = {0}; one = {1}; more}`, `cp_lane` (`addr[1:0]`, sampled only when `size != 2`), `cp_region`, and the crosses `x_dir_resp` and `x_size_dir` (architecture section 8.5). It samples the monitor's items through `with function sample(...)`, as architecture section 13 requires; nothing is sampled from signals. `cp_gap.b2b` can only be hit with `pipelined = 1`, which is why `ahb_pipeline_test` exists (architecture section 11).

---

## 11. The AHB checker: `ahb_sva`

`ahb_sva` is a module bound into the bridge by `tb_ahb_bridge_binds` with `bind ahb_to_apb_bridge ahb_sva u_ahb_sva (.*);`. A `bind` creates an instance of the checker inside every instance of the bridge without editing the bridge, and `(.*)` connects each checker port to the bridge signal of the same name. The same bind module also binds `apb_sva` into the `apb_requester` inside the bridge, so both sides of the bridge are watched.

The project's checker conventions (architecture sections 3.3 and 8.10): every protocol rule has `disable iff (!HRESETn)` and the two reset rules have none; a rule that looks one cycle ahead is written `a |-> ##1 b`, never `|=>`; every action block calls `` `uvm_error("AHB_SVA", ...) `` so that a failure counts in the UVM summary and fails the banner; and the module prints `checker alive: %m` once at time zero so the log proves the bind took effect. The checker keeps a little state of its own in an `always_ff`: `accepted` (an address phase was accepted at the previous HREADY-high edge), `dphase_write` (that transfer is a write) and the counters `acc_cnt` (accepted AHB address phases) and `apb_cnt` (completed APB transfers on the bridge's APB ports, which the checker sees through the same bind).

### 11.1 What "AHB pipelining" means in this project

Tutorials use the phrase loosely. Here it means three checkable things:

1. **Address-phase stability under wait.** While HREADY is low and a real transfer for this Subordinate is on the bus with HRESP OKAY, HADDR, HTRANS, HWRITE and HSIZE do not change (`a_ahb_addr_stable_when_wait`, from IHI 0033C 3.7). This is the Manager's half of the pipeline: a frozen address phase waits as long as the data phase needs.
2. **The accepted-versus-completed lockstep.** An acceptance is an edge with `HSEL && HREADY && HTRANS[1]`. A completion is an edge with `PSEL && PENABLE && PREADY` on the bridge's APB side, that is one APB transfer finished. `acc_cnt` counts acceptances, `apb_cnt` counts APB completions, and `(acc_cnt - apb_cnt) inside {0, 1}` must hold at every edge (`a_ahb_pipelining_lockstep`): every accepted address phase produces exactly one APB transfer, and the bridge never has a second transfer in flight. Counting APB completions is what gives the rule teeth. Counting AHB completions (HREADYOUT high) instead would make the difference equal to the bridge's own pending flag, 0 or 1 by construction, and the rule could never fail. A bridge that captures an address phase while `HREADY` is low issues an APB transfer that no accepted phase asked for, and `apb_cnt` overtakes `acc_cnt`.
3. **Back-to-back acceptance.** An address phase may be accepted at the very edge that completes the previous data phase, so the difference reads 1, 1, 1 across the edge instead of 1, 0, 1. The cover `c_ahb_back_to_back` and the bin `cg_ahb.cp_gap.b2b` prove that the tests exercised this; `pipelined = 1` is how they do.

### 11.2 The rules

The exact expressions are in architecture section 8.10. Each line below says what the rule means and where it comes from.

| Label | Plain-language meaning | Source |
|---|---|---|
| `a_ahb_addr_stable_when_wait` | While HREADY is low with a real transfer for this Subordinate on the bus and no ERROR in progress, HADDR, HTRANS, HWRITE and HSIZE are unchanged in the next cycle. The first error cycle is exempt. | IHI 0033C 3.7.1, 3.7.2 |
| `a_ahb_hwdata_stable_when_wait` | While HREADY is low during a write data phase, HWDATA is unchanged in the next cycle. | IHI 0033C 6.1.1 |
| `a_ahb_idle_busy_zero_wait` | An IDLE or BUSY accepted for this Subordinate gets HREADYOUT high and HRESP low in the next cycle. | IHI 0033C Table 3-1 |
| `a_ahb_error_first_cycle_ready_low` | In the cycle where HRESP rises, HREADYOUT is low: an ERROR never starts with a one-cycle completion. | IHI 0033C 5.1.3 |
| `a_ahb_error_two_cycles` | A cycle with HRESP high and HREADYOUT low is followed by a cycle with both high. | IHI 0033C 5.1.3 |
| `a_ahb_error_ends` | A cycle with HRESP and HREADYOUT both high is followed by HRESP low. Bridge rule: this bridge always runs `REQ` and `WAIT` before `ERR1`, so HRESP always drops; IHI 0033C itself lets the next transfer's first ERROR cycle follow at once. | IHI 0033C 5.1.3, Architecture section 6.3 |
| `a_ahb_pipelining_lockstep` | Accepted address phases and completed APB transfers never differ by more than one (section 11.1). | IHI 0033C 3.1, 4.2 |
| `a_ahb_bounded_wait` | After an acceptance, HREADYOUT returns high within `MAX_WAIT_AHB` cycles. A testbench rule: the protocol allows unlimited wait states, and issue A merely recommends at most 16 (IHI 0033A 5.1.2). | architecture section 7.4 |
| `a_ahb_readyout_high_in_reset` | While HRESETn is low, HREADYOUT is high. No `disable iff`. | IHI 0033C 7.1.2 |
| `a_ahb_htrans_idle_in_reset` | While HRESETn is low, HTRANS is IDLE. No `disable iff`. This rule checks the agent, not the bridge. | IHI 0033C 7.1.2 |
| covers `c_ahb_back_to_back`, `c_ahb_wait_states`, `c_ahb_error`, `c_ahb_byte`, `c_ahb_halfword` | The interesting situations happened at least once: an acceptance at a completing edge, a stall, an ERROR, a byte transfer, a halfword transfer. | |

There is deliberately no rule about X. Verilator is two-state, so the validity rules of IHI 0033C chapter 8 are covered by the reset rules and by the scoreboard, not by `$isunknown`. There is also no rule for transfers with `HSEL = 0`, because version 1 never generates addresses outside the window (architecture section 0), so that case is never exercised.

### 11.3 Two rules written out

The ERROR shape rule, in the project's style:

```systemverilog
a_ahb_error_two_cycles: assert property (
  @(posedge HCLK) disable iff (!HRESETn)
  (HRESP && !HREADYOUT) |-> ##1 (HRESP && HREADYOUT))
  else `uvm_error("AHB_SVA", $sformatf("%m a_ahb_error_two_cycles: HRESP=%0b HREADYOUT=%0b",
                                        $sampled(HRESP), $sampled(HREADYOUT)))
```

A reset rule, without `disable iff` because it must fire during reset:

```systemverilog
a_ahb_readyout_high_in_reset: assert property (
  @(posedge HCLK) !HRESETn |-> HREADYOUT)
  else `uvm_error("AHB_SVA", $sformatf("%m a_ahb_readyout_high_in_reset: HREADYOUT=%0b",
                                        $sampled(HREADYOUT)))
```

`$sampled` in the action block reports the values the assertion saw, not the values after the edge. The injected bug `BUG_AHB_READYOUT_LOW_IN_RESET` (architecture section 12) exists to prove that the reset rule fires. `BUG_AHB_ERROR_ONE_CYCLE` skips `ERR1`, so the antecedent of `a_ahb_error_two_cycles` (HRESP high with HREADYOUT low) never occurs; the rule that catches that bug is `a_ahb_error_first_cycle_ready_low`, the expected id in architecture section 12.

UNVERIFIED: the SVA in this note was checked by hand against the architecture section 13 subset, not compiled. If Verilator 5.054 rejects a line, move the condition into an `always_ff` flag inside `ahb_sva` and assert on the flag. The first build of `tb_ahb_bridge` is where you find out; the roadmap tells you when.

---

## 12. Pitfalls

1. **"HWDATA goes out with the address."** No. DataA appears one cycle after A's address phase, in the cycle where the next address is on the bus. Draw the table of section 4.2 on paper before writing the driver.
2. **"I must wait for the data phase to finish before I present the next address."** The opposite: the next address phase overlaps the current data phase. The non-pipelined driver is legal but never exercises the bridge's hardest path. That is why `pipelined = 1` and `cp_gap.b2b` exist.
3. **Capturing whenever HSEL is high.** The address phase is accepted only when HREADY is also high. In this bench HREADY equals HREADYOUT, so the mistake can hide; write `HSEL && HREADY && HTRANS[1]` anyway.
4. **Mixing up HREADY and HREADYOUT.** The Manager never drives HREADY; it reads it. The bridge drives HREADYOUT and reads HREADY. Keep both ports even though the top ties them together.
5. **"A wait state puts a bubble on the address bus."** The Manager inserts nothing; it keeps presenting the same next address until HREADY is high. The spec calls this extending the next address phase.
6. **Treating ERROR like PSLVERR or SLVERR**, a one-cycle flag at completion. AHB ERROR is two cycles with HREADYOUT low first, and HRESP must stay OKAY during ordinary wait states. `BUG_AHB_ERROR_ONE_CYCLE` makes this mistake on purpose.
7. **"After an ERROR the Manager must abort."** It may continue; cancelling is optional (IHI 0033C 3.6.2). The bridge does nothing different either way.
8. **Learning from an AMBA 2 tutorial.** Two-bit HRESP, RETRY, SPLIT, HBUSREQ, HGRANT, an arbiter driving HREADY: none of it exists in AHB-Lite.
9. **Treating HSIZE as a byte count or a strobe mask.** It is log2 of the bytes; the lanes come from `HADDR[1:0]` and little-endian byte order (section 6.1). `BUG_AHB_PSTRB_IGNORES_HADDR` is the version of this mistake that the scoreboard catches with `SB_FIELD_MISMATCH`.
10. **Thinking IDLE needs no response.** It needs a zero-wait OKAY. A bridge that stalls or errors on IDLE deadlocks the bus; `BUG_AHB_IDLE_STALL` shows it.
11. **Believing HREADY low freezes everything, including HRESP.** HRESP may go to ERROR while HREADY is low; that is the first error cycle.
12. **Thinking the 1 KB rule concerns the bridge or single transfers.** It is a Manager rule about incrementing bursts (section 6.3).
13. **Monitor pairing bugs.** Capturing HWDATA in the address-phase cycle, or pairing a data phase with the wrong address phase after a stall. The monitor records an address phase at an HREADY-high edge and completes it at the next HREADY-high edge, nothing else.
14. **Driving and sampling at the same edge with blocking assignments**, so the testbench races the RTL. Textbooks answer with a clocking block. This project does not, because a clocking block reached through a virtual interface can drop data on Verilator 5.054 (Verilator issue 7688). The rule is SV note 4.2: drive with `<=` after `@(posedge vif.HCLK)`, sample after `@(posedge vif.HCLK)`.
15. **Forgetting that the address phase on the bus during the second error cycle is a real acceptance.** If the Manager did not cancel, the next transfer starts immediately; if it presented IDLE, the bridge must do nothing.
16. **Leaving HTRANS at anything but IDLE during reset or between transfers.** The driver drives IDLE and valid, aligned levels whenever it has nothing to send; `a_ahb_htrans_idle_in_reset` checks the reset case. Since Verilator has no X, "valid" means a real value such as 0, never a don't-care.
17. **Raising HREADYOUT before the APB transfer has completed.** A read returns stale `rdata_r` and a write may be lost. `BUG_AHB_EARLY_READYOUT` is the bug and `SB_RDATA_MISMATCH` is the catch.

---

## 13. Reading list

Read IHI 0033C as the main text and keep IHI 0033A beside it: it is 56 pages, its page numbers are what older references quote, and its rules are identical for everything this project uses. The document pages are https://developer.arm.com/documentation/ihi0033/latest/ for issue C and https://developer.arm.com/documentation/ihi0033/a/ for issue A, and both are free. UNVERIFIED: whether the download asks for an Arm account or only a click-through licence. If it asks for an account, create one; the specifications themselves cost nothing. A verbatim copy of issue A is also hosted on the University of Michigan EECS 373 course page, for issue A only.

In this order, with issue C page numbers first and the issue A equivalent in brackets:

1. 1.3 Operation, page 1-18 [A: 1.2, page 1-5]. One page. Read it twice.
2. 2.1 to 2.5 Signal descriptions, pages 2-20 to 2-25 [A: 2.1 to 2.5, pages 2-2 to 2-7].
3. 3.1 Basic transfers, page 3-28 [A: 3.1, page 3-2]. Figures 3-1 to 3-5 are the whole pipeline idea.
4. 3.2 Transfer types, page 3-30 [A: 3.2, page 3-5].
5. 3.4 Transfer size, page 3-33 [A: 3.4, page 3-8].
6. 3.6 Burst operation with 3.6.1 and 3.6.2, pages 3-35 to 3-36 [A: 3.5, 3.5.1, 3.5.2, pages 3-9 to 3-11]. Skip the burst examples in 3.6.3 until you do bursts.
7. 3.7 Waited transfers with 3.7.1 and 3.7.2, pages 3-40 to 3-44 [A: 3.6, pages 3-16 to 3-21]. The checker rules come from here.
8. 3.8 Protection control, page 3-45 [A: 3.7, page 3-22]. Only the 4-bit table.
9. 4.2 Address decoding with 4.2.1 Default Subordinate, page 4-55, and 4.3 Read data and response multiplexor, page 4-56 [A: 4.1, 4.1.1, 4.2, pages 4-2 to 4-3].
10. 5.1 Subordinate transfer responses with 5.1.1 to 5.1.3, pages 5-60 to 5-61 [A: 5.1, pages 5-2 to 5-4]. Figure 5-1 is the ERROR response.
11. 6.1 Data buses with 6.1.1 and 6.1.2, page 6-64, and 6.2.1 Little-endian with Table 6-1, pages 6-65 to 6-66 [A: 6.1, 6.1.1, 6.1.2 and Table 6-1, pages 6-2 to 6-3].
12. 7.1 Clock and reset requirements, page 7-72 [A: 7.1, page 7-2].
13. 8.2 Signal validity rules, page 8-75 [no issue A equivalent]. Read it to know when a signal may be anything, even though this project writes no X checks.
14. Appendix A.1 Signal matrix, Table A-2, page A-98 [no issue A equivalent]. Which signals are mandatory, and the default of each optional one.

Skip for this project: 3.3 Locked transfers (read once, then forget HMASTLOCK), 3.5 Write strobes, 3.9 Memory types, 3.10 Secure transfers, 4.4, 6.2.2 to 6.2.4, 6.3 Data bus width, and chapters 9 to 12.

Two APB sentences you will want beside the bridge, from IHI 0024E: 3.2, "For read transfers, the Requester must drive all bits of PSTRB LOW", and 3.4.3, "An APB error on PSLVERR is mapped back to HRESP for reads and writes."

---

## 14. Checklist

You should be able to, without looking anything up:

- [ ] name the address-phase signals and the data-phase signals, and say which side drives each;
- [ ] write the four HTRANS encodings and say what `HTRANS[1]` means;
- [ ] fill in the table of section 4.2 for three back-to-back transfers, then stretch it for two wait states on the middle one;
- [ ] say what one cycle of HREADYOUT low does to the current data phase and to the next address phase;
- [ ] write the capture rule `HSEL && HREADY && HTRANS[1]` and explain why each term is there;
- [ ] draw the two ERROR cycles with HRESP and HREADYOUT, once with the Manager cancelling and once with it continuing;
- [ ] give `req_strb` for a halfword write to `HADDR[1:0] = 10` and for a byte write to `HADDR[1:0] = 11`;
- [ ] state the reset levels of HTRANS and HREADYOUT;
- [ ] walk through the bridge's five data-phase cycles, naming the bridge state and the `apb_requester` state in each;
- [ ] say in one sentence each what the three parts of "AHB pipelining" in section 11.1 check.

If any box is unchecked, reread that section and redo its table on paper.
