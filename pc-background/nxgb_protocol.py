"""NXGB v1 wire protocol, CRC32C, HKDF-SHA256 pairing, and ChaCha20-Poly1305 AEAD.

Implements the exact binary framing specified in `protocol/PROTOCOL.md` and
`core-rust/crates/nexus-protocol` using only the Python standard library.
"""

from __future__ import annotations

import hashlib
import hmac
import secrets
import struct
from dataclasses import dataclass
from typing import Dict, Optional, Tuple

PROTOCOL_MAGIC = 0x4E58
PROTOCOL_VERSION = 1

HEADER_SIZE = 12
PAYLOAD_SIZE = 24
CRC_SIZE = 4
PLAINTEXT_FRAME_SIZE = HEADER_SIZE + PAYLOAD_SIZE + CRC_SIZE  # 40
EPOCH_SIZE = 4
TAG_SIZE = 16
ENCRYPTED_FRAME_SIZE = HEADER_SIZE + EPOCH_SIZE + PAYLOAD_SIZE + TAG_SIZE  # 56
MAX_FRAME_SIZE = ENCRYPTED_FRAME_SIZE

DEFAULT_UDP_PORT = 48720
DEFAULT_DISCOVERY_PORT = 48721
DEFAULT_USB_TCP_PORT = 48722

FLAG_ENCRYPTED = 0x01
FLAG_KEYFRAME = 0x02
FLAG_ACK_REQ = 0x04

DIR_CLIENT_TO_SERVER = 0x01
DIR_SERVER_TO_CLIENT = 0x02

PKT_INPUT_STATE = 0x01
PKT_PING = 0x02
PKT_PONG = 0x03
PKT_PAIR_REQUEST = 0x04
PKT_PAIR_CHALLENGE = 0x05
PKT_PAIR_CONFIRM = 0x06
PKT_RUMBLE_FEEDBACK = 0x07
PKT_DISCONNECT = 0x08
PKT_DISCOVERY_QUERY = 0x09
PKT_DISCOVERY_REPLY = 0x0A

_UNENCRYPTED_TYPES = frozenset({
    PKT_PAIR_REQUEST,
    PKT_PAIR_CHALLENGE,
    PKT_DISCOVERY_QUERY,
    PKT_DISCOVERY_REPLY,
})

_HEADER_STRUCT = struct.Struct("<HBBII")
_INPUT_STRUCT = struct.Struct("<IhhhhHHhHbBH")
_PING_PONG_STRUCT = struct.Struct("<II16x")
_PAIR_REQ_STRUCT = struct.Struct("<16sQ")
_PAIR_CHAL_STRUCT = struct.Struct("<16sII")
_PAIR_CONF_STRUCT = struct.Struct("<16sI4x")
_RUMBLE_STRUCT = struct.Struct("<BBH20x")
_DISC_STRUCT = struct.Struct("<B23x")
_QUERY_STRUCT = struct.Struct("<I20x")
_REPLY_STRUCT = struct.Struct("<HHI16x")


def _build_crc32c_table() -> Tuple[int, ...]:
    table = []
    for i in range(256):
        crc = i
        for _ in range(8):
            crc = (crc >> 1) ^ 0x82F63B78 if (crc & 1) else (crc >> 1)
        table.append(crc)
    return tuple(table)


_CRC32C_TABLE = _build_crc32c_table()


def crc32c(data: bytes) -> int:
    """Computes Castagnoli CRC32C checksum matching Rust `nexus_protocol::crypto::crc32c`."""
    crc = 0xFFFFFFFF
    table = _CRC32C_TABLE
    for b in data:
        crc = (crc >> 8) ^ table[(crc ^ b) & 0xFF]
    return (~crc) & 0xFFFFFFFF


def hmac_sha256(key: bytes, *parts: bytes) -> bytes:
    """Computes RFC 2104 HMAC-SHA256 over concatenated parts."""
    mac = hmac.new(key, digestmod=hashlib.sha256)
    for part in parts:
        mac.update(part)
    return mac.digest()


def hkdf_sha256_32(salt: bytes, ikm: bytes, info: bytes) -> bytes:
    """Computes single-block RFC 5869 HKDF-SHA256 returning 32 bytes."""
    prk = hmac_sha256(salt, ikm)
    return hmac_sha256(prk, info, b"\x01")


def derive_pairing_key(pin: str, client_nonce: bytes, server_nonce: bytes) -> bytes:
    """Derives the 32-byte ChaCha20-Poly1305 session key from PIN and handshake nonces."""
    salt = client_nonce + server_nonce
    return hkdf_sha256_32(
        salt,
        pin.strip().encode("utf-8"),
        b"NEXUS-GAMEBRIDGE-NXGB-V1-SESSION-KEY",
    )


def compute_pair_proof(
    key: bytes,
    label: bytes,
    client_nonce: bytes,
    server_nonce: bytes,
    epoch: int,
) -> bytes:
    """Computes truncated 16-byte pairing proof."""
    epoch_bytes = struct.pack("<I", epoch & 0xFFFFFFFF)
    return hmac_sha256(key, label, client_nonce, server_nonce, epoch_bytes)[:16]


def _rotl32(v: int, n: int) -> int:
    return ((v << n) | (v >> (32 - n))) & 0xFFFFFFFF


def _chacha20_block(key: bytes, counter: int, nonce: bytes) -> bytes:
    k = struct.unpack("<8I", key)
    n = struct.unpack("<3I", nonce)
    init = [
        0x61707865, 0x3320646E, 0x79622D32, 0x6B206574,
        k[0], k[1], k[2], k[3],
        k[4], k[5], k[6], k[7],
        counter & 0xFFFFFFFF, n[0], n[1], n[2],
    ]
    s = list(init)
    for _ in range(10):
        # Column rounds
        for a, b, c, d in ((0, 4, 8, 12), (1, 5, 9, 13), (2, 6, 10, 14), (3, 7, 11, 15)):
            s[a] = (s[a] + s[b]) & 0xFFFFFFFF; s[d] = _rotl32(s[d] ^ s[a], 16)
            s[c] = (s[c] + s[d]) & 0xFFFFFFFF; s[b] = _rotl32(s[b] ^ s[c], 12)
            s[a] = (s[a] + s[b]) & 0xFFFFFFFF; s[d] = _rotl32(s[d] ^ s[a], 8)
            s[c] = (s[c] + s[d]) & 0xFFFFFFFF; s[b] = _rotl32(s[b] ^ s[c], 7)
        # Diagonal rounds
        for a, b, c, d in ((0, 5, 10, 15), (1, 6, 11, 12), (2, 7, 8, 13), (3, 4, 9, 14)):
            s[a] = (s[a] + s[b]) & 0xFFFFFFFF; s[d] = _rotl32(s[d] ^ s[a], 16)
            s[c] = (s[c] + s[d]) & 0xFFFFFFFF; s[b] = _rotl32(s[b] ^ s[c], 12)
            s[a] = (s[a] + s[b]) & 0xFFFFFFFF; s[d] = _rotl32(s[d] ^ s[a], 8)
            s[c] = (s[c] + s[d]) & 0xFFFFFFFF; s[b] = _rotl32(s[b] ^ s[c], 7)

    words = [(s[i] + init[i]) & 0xFFFFFFFF for i in range(16)]
    return struct.pack("<16I", *words)


def _chacha20_xor(key: bytes, initial_counter: int, nonce: bytes, data: bytes) -> bytes:
    if not data:
        return b""
    out = bytearray(len(data))
    counter = initial_counter
    offset = 0
    while offset < len(data):
        ks = _chacha20_block(key, counter, nonce)
        take = min(64, len(data) - offset)
        for i in range(take):
            out[offset + i] = data[offset + i] ^ ks[i]
        offset += take
        counter = (counter + 1) & 0xFFFFFFFF
    return bytes(out)


_POLY1305_P = (1 << 130) - 5


def _poly1305_mac(otk: bytes, msg: bytes) -> bytes:
    r = int.from_bytes(otk[:16], "little") & 0x0FFFFFFC0FFFFFFC0FFFFFFC0FFFFFFF
    s = int.from_bytes(otk[16:32], "little")
    acc = 0
    for off in range(0, len(msg), 16):
        chunk = msg[off : off + 16]
        n = int.from_bytes(chunk + b"\x01", "little")
        acc = ((acc + n) * r) % _POLY1305_P
    tag = (acc + s) & ((1 << 128) - 1)
    return tag.to_bytes(16, "little")


def _poly1305_aead_tag(key: bytes, nonce: bytes, aad: bytes, ciphertext: bytes) -> bytes:
    otk = _chacha20_block(key, 0, nonce)[:32]
    aad_pad = (-len(aad)) % 16
    ct_pad = (-len(ciphertext)) % 16
    mac_data = (
        aad
        + (b"\x00" * aad_pad)
        + ciphertext
        + (b"\x00" * ct_pad)
        + struct.pack("<QQ", len(aad), len(ciphertext))
    )
    return _poly1305_mac(otk, mac_data)


def chacha20_poly1305_encrypt(key: bytes, nonce: bytes, aad: bytes, plaintext: bytes) -> Tuple[bytes, bytes]:
    """Encrypts plaintext and returns `(ciphertext, tag16)` per RFC 8439."""
    ct = _chacha20_xor(key, 1, nonce, plaintext)
    tag = _poly1305_aead_tag(key, nonce, aad, ct)
    return ct, tag


def chacha20_poly1305_decrypt(key: bytes, nonce: bytes, aad: bytes, ciphertext: bytes, tag: bytes) -> Optional[bytes]:
    """Verifies tag in constant time and decrypts ciphertext, or returns None."""
    expected = _poly1305_aead_tag(key, nonce, aad, ciphertext)
    if not hmac.compare_digest(expected, tag):
        return None
    return _chacha20_xor(key, 1, nonce, ciphertext)


class SessionCipher:
    """Per-session ChaCha20-Poly1305 AEAD state matching `nexus_protocol::SessionCipher`."""

    def __init__(self, key: bytes, epoch: int) -> None:
        if len(key) != 32:
            raise ValueError("SessionCipher requires a 32-byte key")
        self.key = bytes(key)
        self.epoch = epoch & 0xFFFFFFFF

    def build_nonce(self, direction: int, sequence: int) -> bytes:
        return struct.pack("<IBI3x", self.epoch, direction & 0xFF, sequence & 0xFFFFFFFF)


class ReplayWindow:
    """Sliding 64-packet sequence replay filter."""

    def __init__(self) -> None:
        self.highest_seq = 0
        self.bitmap = 0
        self.initialized = False

    def reset(self) -> None:
        self.highest_seq = 0
        self.bitmap = 0
        self.initialized = False

    def accept(self, seq: int) -> bool:
        seq &= 0xFFFFFFFF
        if not self.initialized:
            self.initialized = True
            self.highest_seq = seq
            self.bitmap = 1
            return True

        diff = (seq - self.highest_seq) & 0xFFFFFFFF
        if diff >= 0x80000000:
            diff -= 0x100000000

        if diff > 0:
            shift = diff
            if shift >= 64:
                self.bitmap = 1
            else:
                self.bitmap = ((self.bitmap << shift) | 1) & 0xFFFFFFFFFFFFFFFF
            self.highest_seq = seq
            return True

        back = -diff
        if back >= 64:
            return False
        mask = 1 << back
        if self.bitmap & mask:
            return False
        self.bitmap |= mask
        return True


@dataclass(frozen=True)
class ControllerInputState:
    buttons: int = 0
    lx: int = 0
    ly: int = 0
    rx: int = 0
    ry: int = 0
    lt: int = 0
    rt: int = 0
    wheel_angle: int = 0
    clutch: int = 0
    gear: int = 0
    profile_mode: int = 0
    aux_flags: int = 0


@dataclass(frozen=True)
class DecodedFrame:
    flags: int
    packet_type: int
    sequence: int
    timestamp_us: int
    payload: object


def encode_frame(
    packet_type: int,
    sequence: int,
    timestamp_us: int,
    payload_bytes: bytes,
    cipher: Optional[SessionCipher] = None,
    direction: int = DIR_SERVER_TO_CLIENT,
    flags: int = 0,
) -> bytes:
    """Encodes a 24-byte payload into a 40-byte CRC32C or 56-byte AEAD NXGB v1 frame."""
    if len(payload_bytes) != PAYLOAD_SIZE:
        raise ValueError(f"Expected 24-byte payload, got {len(payload_bytes)}")

    encrypted = cipher is not None and packet_type not in _UNENCRYPTED_TYPES
    wire_flags = (flags | FLAG_ENCRYPTED) if encrypted else (flags & ~FLAG_ENCRYPTED)
    ver_flags = ((PROTOCOL_VERSION & 0x0F) << 4) | (wire_flags & 0x0F)
    header = _HEADER_STRUCT.pack(
        PROTOCOL_MAGIC,
        ver_flags,
        packet_type & 0xFF,
        sequence & 0xFFFFFFFF,
        timestamp_us & 0xFFFFFFFF,
    )

    if encrypted and cipher is not None:
        epoch_bytes = struct.pack("<I", cipher.epoch)
        aad = header + epoch_bytes
        nonce = cipher.build_nonce(direction, sequence)
        ct, tag = chacha20_poly1305_encrypt(cipher.key, nonce, aad, payload_bytes)
        return aad + ct + tag

    body = header + payload_bytes
    return body + struct.pack("<I", crc32c(body))


def decode_frame(
    buf: bytes,
    cipher: Optional[SessionCipher] = None,
    expected_direction: int = DIR_CLIENT_TO_SERVER,
) -> Tuple[Optional[DecodedFrame], str]:
    """Decodes and authenticates a wire frame. Returns `(frame, error_reason)`."""
    if len(buf) < PLAINTEXT_FRAME_SIZE:
        return None, "buffer_too_small"

    magic, ver_flags, pkt_type, sequence, timestamp_us = _HEADER_STRUCT.unpack_from(buf, 0)
    if magic != PROTOCOL_MAGIC:
        return None, "invalid_magic"
    if (ver_flags >> 4) != PROTOCOL_VERSION:
        return None, "unsupported_version"

    flags = ver_flags & 0x0F
    if flags & FLAG_ENCRYPTED:
        if len(buf) < ENCRYPTED_FRAME_SIZE:
            return None, "encrypted_too_small"
        if cipher is None:
            return None, "missing_cipher"
        epoch = struct.unpack_from("<I", buf, 12)[0]
        if epoch != cipher.epoch:
            return None, "epoch_mismatch"
        nonce = cipher.build_nonce(expected_direction, sequence)
        payload_bytes = chacha20_poly1305_decrypt(
            cipher.key, nonce, buf[:16], buf[16:40], buf[40:56]
        )
        if payload_bytes is None:
            return None, "auth_failed"
    else:
        expected_crc = crc32c(buf[:36])
        actual_crc = struct.unpack_from("<I", buf, 36)[0]
        if expected_crc != actual_crc:
            return None, "crc_mismatch"
        payload_bytes = buf[12:36]

    payload = _decode_payload(pkt_type, payload_bytes)
    if payload is None:
        return None, "unknown_or_invalid_payload"

    return DecodedFrame(flags, pkt_type, sequence, timestamp_us, payload), ""


def _decode_payload(pkt_type: int, buf: bytes) -> Optional[object]:
    if pkt_type == PKT_INPUT_STATE:
        btns, lx, ly, rx, ry, lt, rt, wheel, clutch, gear, mode, aux = _INPUT_STRUCT.unpack(buf)
        if mode > 3:
            return None
        gear = max(-1, min(18, gear))
        return ControllerInputState(btns, lx, ly, rx, ry, lt, rt, wheel, clutch, gear, mode, aux)
    if pkt_type in (PKT_PING, PKT_PONG):
        return _PING_PONG_STRUCT.unpack(buf)
    if pkt_type == PKT_PAIR_REQUEST:
        return _PAIR_REQ_STRUCT.unpack(buf)
    if pkt_type == PKT_PAIR_CHALLENGE:
        return _PAIR_CHAL_STRUCT.unpack(buf)
    if pkt_type == PKT_PAIR_CONFIRM:
        return _PAIR_CONF_STRUCT.unpack(buf)
    if pkt_type == PKT_RUMBLE_FEEDBACK:
        return _RUMBLE_STRUCT.unpack(buf)
    if pkt_type == PKT_DISCONNECT:
        return _DISC_STRUCT.unpack(buf)[0]
    if pkt_type == PKT_DISCOVERY_QUERY:
        return _QUERY_STRUCT.unpack(buf)[0]
    if pkt_type == PKT_DISCOVERY_REPLY:
        return _REPLY_STRUCT.unpack(buf)
    return None


def pack_pong(origin_timestamp_us: int, processing_delay_us: int) -> bytes:
    return _PING_PONG_STRUCT.pack(origin_timestamp_us & 0xFFFFFFFF, processing_delay_us & 0xFFFFFFFF)


def pack_pair_challenge(server_nonce: bytes, session_epoch: int, server_proof_prefix: int) -> bytes:
    return _PAIR_CHAL_STRUCT.pack(server_nonce, session_epoch & 0xFFFFFFFF, server_proof_prefix & 0xFFFFFFFF)


def pack_rumble(low_freq: int, high_freq: int, duration_ms: int) -> bytes:
    return _RUMBLE_STRUCT.pack(low_freq & 0xFF, high_freq & 0xFF, duration_ms & 0xFFFF)


def pack_discovery_reply(host_port: int, flags: int, host_id: int) -> bytes:
    return _REPLY_STRUCT.pack(host_port & 0xFFFF, flags & 0xFFFF, host_id & 0xFFFFFFFF)


def fnv1a_32(data: bytes) -> int:
    h = 0x811C9DC5
    for b in data:
        h ^= b
        h = (h * 0x01000193) & 0xFFFFFFFF
    return h


class PairingManager:
    """Handles NXGB v1 PIN challenge-response pairing in the background host."""

    def __init__(self, pin: str) -> None:
        self.pin = pin.strip()
        self.next_epoch = 1
        self._pending: Dict[int, Tuple[int, bytes, bytes]] = {}

    def handle_pair_request(self, client_nonce: bytes, client_id_hash: int) -> bytes:
        server_nonce = secrets.token_bytes(16)
        self.next_epoch = ((self.next_epoch + 1) & 0xFFFFFFFF) or 1
        epoch = self.next_epoch
        key = derive_pairing_key(self.pin, client_nonce, server_nonce)
        server_proof = compute_pair_proof(key, b"SERVER_CHALLENGE", client_nonce, server_nonce, epoch)
        expected_client_proof = compute_pair_proof(key, b"CLIENT_CONFIRM", client_nonce, server_nonce, epoch)
        self._pending[client_id_hash] = (epoch, key, expected_client_proof)
        prefix = struct.unpack_from("<I", server_proof, 0)[0]
        return pack_pair_challenge(server_nonce, epoch, prefix)

    def handle_pair_confirm(self, client_proof: bytes, session_epoch: int) -> Optional[SessionCipher]:
        matched_id = None
        for cid, (ep, _key, expected) in self._pending.items():
            if ep == session_epoch and hmac.compare_digest(expected, client_proof):
                matched_id = cid
                break
        if matched_id is None:
            return None
        ep, key, _ = self._pending.pop(matched_id)
        return SessionCipher(key, ep)
