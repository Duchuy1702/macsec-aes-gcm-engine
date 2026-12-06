import os, random, sys
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(os.path.abspath(__file__))
rng = random.Random(2026)

def h(b):
    return int.from_bytes(bytes(reversed(b.ljust(16, b"\x00"))), "big")

def hx(b):
    return "128'h%032x" % h(b)

def blocks(b):
    return [b[i:i + 16] for i in range(0, len(b), 16)]

def aes_ecb(key, pt):
    e = Cipher(algorithms.AES(key), modes.ECB()).encryptor()
    return e.update(pt) + e.finalize()

assert aes_ecb(bytes(range(16)), bytes.fromhex("00112233445566778899aabbccddeeff")).hex() == "69c4e0d86a7b0430d8cdb78070b4c55a"

aes = []
k_fips = bytes(range(16))
aes.append((k_fips, bytes.fromhex("00112233445566778899aabbccddeeff")))
k_sp = bytes.fromhex("2b7e151628aed2a6abf7158809cf4f3c")
for p in ["6bc1bee22e409f96e93d7e117393172a", "ae2d8a571e03ac9c9eb76fac45af8e51",
          "30c81c46a35ce411e5fbc1191a0a52ef", "f69f2445df4f9b17ad2b417be66c3710"]:
    aes.append((k_sp, bytes.fromhex(p)))
assert aes_ecb(k_sp, aes[1][1]).hex() == "3ad77bb40d7a3660a89ecaf32466ef97"
k_r = bytes(rng.getrandbits(8) for _ in range(16))
for _ in range(64):
    aes.append((k_r, bytes(rng.getrandbits(8) for _ in range(16))))

with open(os.path.join(OUT, "vectors_aes.svh"), "w") as f:
    f.write("localparam int N_AES = %d;\n" % len(aes))
    f.write("task automatic load_aes_vectors();\n")
    for i, (k, p) in enumerate(aes):
        f.write("  v_key[%d] = %s; v_pt[%d] = %s; v_ct[%d] = %s;\n" % (i, hx(k), i, hx(p), i, hx(aes_ecb(k, p))))
    f.write("endtask\n")

def gcm(key, iv, aad, pt):
    out = AESGCM(key).encrypt(iv, pt, aad)
    return out[:-16], out[-16:]

k3 = bytes.fromhex("feffe9928665731c6d6a8f9467308308")
iv3 = bytes.fromhex("cafebabefacedbaddecaf888")
p3 = bytes.fromhex("d9313225f88406e5a55909c5aff5269a86a7a9531534f7da2e4c303d8a318a72"
                   "1c3c0c95956809532fcf0e2449a6b525b16aedf5aa0de657ba637b391aafd255")
a4 = bytes.fromhex("feedfacedeadbeeffeedfacedeadbeefabaddad2")
pk = [
    ("NIST GCM TC2", bytes(16), bytes(12), b"", bytes(16)),
    ("NIST GCM TC3", k3, iv3, b"", p3),
    ("NIST GCM TC4", k3, iv3, a4, p3[:60]),
]
assert gcm(*pk[0][1:])[1].hex() == "ab6e47d42cec13bdf53a67b21257bddf"
assert gcm(*pk[1][1:])[1].hex() == "4d5c2af327cd64a62cf35abd2ba6fab4"
assert gcm(*pk[2][1:])[1].hex() == "5bc94fbc3221a5db94fae95ae7121a47"
kA = bytes(rng.getrandbits(8) for _ in range(16))
kB = bytes(rng.getrandbits(8) for _ in range(16))
for i in range(12):
    key = kA if i < 6 else kB
    iv = bytes(rng.getrandbits(8) for _ in range(12))
    aad = bytes(rng.getrandbits(8) for _ in range(rng.choice([0, 8, 16, 20, 28, 32])))
    pt = bytes(rng.getrandbits(8) for _ in range(rng.choice([1, 15, 16, 17, 42, 48, 64, 100, 200, 240])))
    pk.append(("random %d" % i, key, iv, aad, pt))

with open(os.path.join(OUT, "vectors_gcm.svh"), "w") as f:
    f.write("localparam int N_PKT = %d;\n" % len(pk))
    f.write("task automatic load_gcm_vectors();\n")
    for n, (name, key, iv, aad, pt) in enumerate(pk):
        ct, tag = gcm(key, iv, aad, pt)
        f.write("  p_name[%d] = \"%s\";\n" % (n, name))
        f.write("  p_key[%d] = %s; p_j0[%d] = %s;\n" % (n, hx(key), n, hx(iv + b"\x00\x00\x00\x01")))
        f.write("  p_aad_len[%d] = %d; p_pt_len[%d] = %d; p_tag[%d] = %s;\n" % (n, len(aad), n, len(pt), n, hx(tag)))
        for i, b in enumerate(blocks(aad)):
            f.write("  p_aad[%d] = %s;\n" % (n * 2 + i, hx(b)))
        for i, (b, c) in enumerate(zip(blocks(pt), blocks(ct))):
            f.write("  p_pt[%d] = %s; p_ct[%d] = %s;\n" % (n * 16 + i, hx(b), n * 16 + i, hx(c)))
    f.write("endtask\n")

frames = []
specs = [
    (False, 0x4C, "e20106d7cd0d", "f0761e8dcd3d", 0x76D457ED, 0xF0761E8DCD3D0001, 42),
    (True,  0x2E, "d609b1f05663", "7a0d46df998d", 0xB2C28465, 0x12153524C0895E81, 48),
    (True,  0x2C, "001122334455", "66778899aabb", 0x00000001, 0x66778899AABB0001, 20),
    (False, 0x0C, "a0b0c0d0e0f0", "0a0b0c0d0e0f", 0x12345678, 0x0A0B0C0D0E0F0001, 64),
    (True,  0x2D, "010203040506", "0708090a0b0c", 0xFFFFFFF0, 0x0708090A0B0C0002, 100),
    (False, 0x4F, "ffffffffffff", "020406080a0c", 0x00ABCDEF, 0x020406080A0C0001, 240),
]
for i, n in enumerate([2, 15, 16, 17, 31, 32, 33, 46, 63, 128, 200, 239]):
    inc = (i % 2 == 0)
    sa = bytes(rng.getrandbits(8) for _ in range(6)).hex()
    specs.append((inc, 0x2C if inc else 0x0C, bytes(rng.getrandbits(8) for _ in range(6)).hex(), sa,
                  rng.getrandbits(32), int(sa + "0001", 16) if not inc else rng.getrandbits(64), n))
kM = bytes(rng.getrandbits(8) for _ in range(16))
for inc, tci, da, sa, pn, sci, n in specs:
    da = bytes.fromhex(da); sa = bytes.fromhex(sa)
    ud = (bytes([0x08, 0x00]) + bytes(rng.getrandbits(8) for _ in range(n)))[:n]
    sl = n if n < 48 else 0
    sectag = bytes([0x88, 0xE5, tci, sl]) + pn.to_bytes(4, "big") + (sci.to_bytes(8, "big") if inc else b"")
    iv = sci.to_bytes(8, "big") + pn.to_bytes(4, "big")
    ct, icv = gcm(kM, iv, da + sa + sectag, ud)
    frames.append((inc, tci, sl, pn, sci, da + sa + ud, da + sa + sectag + ct + icv))

with open(os.path.join(OUT, "vectors_macsec.svh"), "w") as f:
    f.write("localparam int N_FRM = %d;\n" % len(frames))
    f.write("localparam logic [127:0] M_KEY = %s;\n" % hx(kM))
    f.write("task automatic load_macsec_vectors();\n")
    for n, (inc, tci, sl, pn, sci, fin, fout) in enumerate(frames):
        f.write("  f_inc_sci[%d] = 1'b%d; f_tci[%d] = 8'h%02x; f_sl[%d] = 8'h%02x;\n" % (n, inc, n, tci, n, sl))
        f.write("  f_pn[%d] = 32'h%08x; f_sci[%d] = 64'h%016x;\n" % (n, pn, n, sci))
        f.write("  f_in_len[%d] = %d; f_out_len[%d] = %d;\n" % (n, len(fin), n, len(fout)))
        for i, b in enumerate(blocks(fin)):
            f.write("  f_in[%d] = %s;\n" % (n * 20 + i, hx(b)))
        for i, b in enumerate(blocks(fout)):
            f.write("  f_out[%d] = %s;\n" % (n * 20 + i, hx(b)))
    f.write("endtask\n")
print("vectors written to", OUT)
