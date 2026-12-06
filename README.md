# MACsec Inline Cryptographic Engine (AES-GCM-128)

SystemVerilog RTL for the transmit-side cryptographic datapath of IEEE 802.1AE MACsec, the Layer 2
link-security protocol that sits between the Ethernet MAC and PHY. The design has a fully pipelined
AES-128 core, CTR-mode encryption, GHASH authentication and the MACsec frame blocks (frame parser,
SecTAG, IV and AAD generation, output frame builder).

![AES-GCM core with the CTR-mode datapath](docs/images/aes_gcm_ctr_datapath.png)

## Overview

| Item | Value |
|---|---|
| Cipher suite | GCM-AES-128 (AES-128 in CTR mode + GHASH, 128-bit ICV) |
| AES core | 10 rounds fully unrolled, one pipeline register per round |
| AES throughput | one 128-bit block per clock (II = 1), latency 10 cycles |
| GHASH | one 128-bit block per clock, combinational GF(2^128) multiplier |
| Data width | 128 bits per clock |
| Frame size | user data from 2 to 240 bytes (15 AES blocks) |

At an example clock of 200 MHz, one block per clock gives 128 x 200 MHz = 25.6 Gb/s. This number comes
from the architecture only. The design has not been synthesized, so the clock it can reach has not been
measured.

## AES-128 background

AES-128 (NIST FIPS 197) encrypts a 128-bit block with a 128-bit key in 10 rounds. The block is held as a
4 x 4 byte array called the State, filled column by column (`s[r][c] = p[4c + r]`).

```
State = Plaintext XOR K0
for r = 1 to 9:  SubBytes -> ShiftRows -> MixColumns -> XOR Kr
final round:     SubBytes -> ShiftRows -> XOR K10        (no MixColumns)
```

| Step | Hardware in this design |
|---|---|
| SubBytes | 16 S-boxes per round, each a 256-entry lookup table (`sub_bytes.sv`) |
| ShiftRows | fixed byte permutation, wiring only, no logic (`shift_rows.sv`) |
| MixColumns | GF(2^8) matrix per column using `xtime` and XOR, no integer multipliers (`mix_columns.sv`) |
| AddRoundKey | 128-bit XOR with the round key |
| Key expansion | 44 words w0..w43 with RotWord, SubWord and Rcon, giving K0..K10 (`key_expansion.sv`) |

`xtime(x)` is multiplication by 02 in GF(2^8): shift left by one bit and XOR with `0x1B` if bit 7 was set.
Multiplication by 03 is `xtime(x) XOR x`.

### Choice of AES architecture

The throughput of an AES core is `128 x f / II`, where II is the number of clock cycles between two
input blocks. The common options are:

| Architecture | Round units | S-boxes (data path) | II | Throughput at 200 MHz |
|---|---|---|---|---|
| Iterative, 1 round per cycle | 1 | 16 | 10 to 11 | 2.3 to 2.6 Gb/s |
| Partially unrolled, 2 rounds per cycle | 2 | 32 | 6 | 4.27 Gb/s |
| Fully unrolled and pipelined | 10 | 160 | 1 | 25.6 Gb/s |

An inline MACsec engine has to encrypt every frame at the full link rate without stalling the MAC. CTR mode
also makes every block independent (each block only encrypts a counter value), so a new block can start
every cycle. For these reasons the AES core here is fully unrolled with a register after each round. It
costs the most area of the three options, but it is the only one that gives one block per clock.

```mermaid
flowchart LR
    D[data] --> X0((XOR K0)) --> R1[Round 1] --> R2[Round 2] --> R3[...] --> R9[Round 9] --> R10[Round 10<br/>no MixColumns] --> C[ciphertext]
    K[key_reg] --> KE[key_expansion<br/>K0..K10]
    KE -.-> X0
    KE -.-> R1
    KE -.-> R10
```

Each `Round` box has a 128-bit input register followed by SubBytes, ShiftRows, MixColumns and the round-key
XOR. The round keys are computed combinationally from one stable key register (`key_reg`). When the key
input changes, `key_stall_controller` lowers `ready`, waits 10 cycles so that every block still in the
pipeline finishes with the old key, and only then loads the new key. Blocks in flight are never mixed
with the new key.

## AES-GCM datapath

| Block | File | Function |
|---|---|---|
| Counter generator | `counter_gen.sv` | counter blocks from J0 with the GCM `inc32` function; the first block uses inc32(J0) |
| AES core | `aes_top.sv`, `aes_structure.sv` | encrypts the counter values to produce the keystream |
| Delay buffer | `delay_buffer.sv` | delays the plaintext by 10 cycles to line it up with the keystream |
| CTR mode | `ctr_mode.sv` | ciphertext = keystream XOR delayed plaintext |
| GF(2^128) multiplier | `gf128_mult.sv` | fully parallel multiplier with the reduction polynomial of NIST SP 800-38D |
| GHASH | `ghash.sv` | `Y_i = (Y_{i-1} XOR X_i) x H`, one block per clock |
| Tag engine | `tag_engine.sv` | H = AES_K(0^128), AES_K(J0), Tag = AES_K(J0) XOR GHASH result |
| GCM top | `aes_gcm_core.sv` | FSM: `IDLE -> WAIT_H -> PROC_AAD -> PROC_PT -> PROC_LEN -> WAIT_TAG -> DONE` |

GHASH processes the blocks in the order required by SP 800-38D: AAD blocks, then ciphertext blocks, then
the length block `len(A) || len(C)`. Bytes after the end of the last ciphertext block are set to zero
before they enter GHASH. H is computed again whenever the key changes, and AES_K(J0) for every packet.

## MACsec TX blocks

```mermaid
flowchart LR
    IN[Ethernet frame<br/>DA, SA, user data] --> P[macsec_tx_parser]
    P -->|DA, SA| A[macsec_aad_gen]
    P -->|plaintext blocks| G[aes_gcm_core]
    S[macsec_sectag_gen] --> A
    S --> B
    I[macsec_iv_gen<br/>IV = SCI, PN] -->|J0| G
    A -->|AAD| G
    G -->|ciphertext, ICV| B[macsec_tx_builder]
    B --> OUT[MACsec frame<br/>DA, SA, SecTAG, C, ICV]
```

| Block | Function |
|---|---|
| `macsec_tx_parser` | splits the input frame into DA, SA and the user data, and repacks the user data into 128-bit blocks |
| `macsec_sectag_gen` | builds the SecTAG: EtherType 0x88E5, TCI/AN, SL, PN and the optional 8-byte SCI |
| `macsec_iv_gen` | IV = SCI (8 bytes) followed by PN (4 bytes); J0 = IV followed by 0x00000001 |
| `macsec_aad_gen` | AAD = DA, SA and SecTAG (20 or 28 bytes, always two GHASH blocks) |
| `macsec_tx_builder` | packs DA, SA, SecTAG, ciphertext and ICV into a 128-bit output stream with a byte-keep mask |

There is no top-level MACsec TX wrapper yet. The testbench `tb_macsec_tx.sv` connects the blocks and
checks the complete frame.

Byte order: inside the design, byte i of a 128-bit word is at bits `[i*8 +: 8]`, the same order as AXI4-Stream
TDATA. The MACsec blocks convert DA, SA, PN, SCI and the length fields from normal (most significant byte
first) numbers to this order.

## Directory structure

```
rtl/   RTL source (20 modules)
tb/    self-checking testbenches, test vectors and the Python script that generates them
sim/   Makefile and file list
docs/  images
```

## Simulation

```
cd sim
make all                          # Icarus Verilog, all three testbenches
make run  TB=tb_macsec_tx         # one testbench
make vsim TB=tb_aes_gcm_core      # ModelSim / Questa
make vectors                      # regenerate tb/vectors_*.svh (needs Python package "cryptography")
```

All three testbenches pass with Icarus Verilog 12 and Verilator 5:

| Testbench | What it checks | Result |
|---|---|---|
| `tb_aes_top` | FIPS 197 Appendix C.1, SP 800-38A F.1.1 ECB-AES128, 64 random blocks on consecutive cycles, key change with blocks in the pipeline, reset in the middle of a stream | 83 blocks, 0 errors, latency 10 cycles, II = 1 |
| `tb_aes_gcm_core` | GCM test cases 2, 3 and 4 from the GCM specification (McGrew and Viega), 12 random packets with AAD from 0 to 32 bytes, payload from 1 to 240 bytes and three key changes | 15 packets, 71 ciphertext blocks and 15 tags, 0 errors |
| `tb_macsec_tx` | parser, SecTAG, IV, AAD, GCM core and builder together; user data from 2 to 240 bytes, SCI in the SecTAG and implicit SCI | 18 frames, every output byte matches, 0 errors |

The expected values for the random tests come from the AES-GCM implementation of the Python
`cryptography` package (`tb/gen_vectors.py`). The script also checks itself against the published FIPS 197,
SP 800-38A and GCM test vectors before writing any file.

### Issues found by the testbenches

| Block | Problem | Fix |
|---|---|---|
| `aes_gcm_core`, `macsec_tx_builder` | the byte count of the last block was 4 bits wide, so 16 became 0: wrong tag and 16 missing output bytes when the payload was a multiple of 16 bytes | count widened to 5 bits |
| `aes_gcm_core`, `tag_engine` | H and AES_K(J0) were not recomputed after the second key, because the request was cleared by the old valid flag before the AES instance accepted it | request cleared only when the AES instance accepts it; valid flag cleared while a new value is pending; H also computed after reset |
| `macsec_tx_parser` | when the last input word produced one full block plus a few extra bytes, the extra bytes were lost | extra bytes sent in the next cycle as the last block |
| `macsec_tx_builder` | no `out_last` when the ICV exactly filled the last output word | the ICV arriving in the current cycle is counted |

## Limitations and next steps

- No synthesis results yet. The combinational key expansion and the fully parallel GF(2^128) multiplier are the
  paths most likely to limit the clock.
- Three full AES pipelines are used (CTR, H and AES_K(J0)). H and AES_K(J0) could share the CTR pipeline to
  save a large amount of area.
- One packet at a time, payload up to 15 blocks, and the payload cannot be empty.
- AAD has no ready signal: the caller must send AAD only when the FSM is in `PROC_AAD`.
- `pt_bitlen` must be known before the last ciphertext block leaves the core.
- No backpressure on the builder output, and the receive side (decryption and ICV check) is not implemented.

## Tools

SystemVerilog, Icarus Verilog, Verilator, ModelSim, Python (`cryptography`) for reference vectors.

## References

- NIST FIPS 197, Advanced Encryption Standard (AES)
- NIST SP 800-38A, Recommendation for Block Cipher Modes of Operation
- NIST SP 800-38D, Galois/Counter Mode (GCM) and GMAC
- D. McGrew and J. Viega, The Galois/Counter Mode of Operation (GCM)
- IEEE 802.1AE, MAC Security (MACsec)
