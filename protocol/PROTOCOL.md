# NEXUS GAMEBRIDGE Wire Protocol Specification (`NXGB` v1)

## 1. Design Goals

1. **Zero-Allocation Hot Path**: Every real-time input packet is a fixed-size, little-endian, stack-allocated byte array (`[u8; 40]` plaintext frame or `[u8; 68]` AEAD-authenticated frame when encryption is active).
2. **Transport Agnostic**: Identical packet framing works over:
   - **Wi-Fi UDP** (datagram per frame on port `48720`)
   - **USB ADB / TCP** (`u16` little-endian length prefix + frame on TCP port `48722` with `TCP_NODELAY = 1`)
   - **Bluetooth Classic RFCOMM** (`u16` little-endian length prefix + frame over SPP UUID `7a4b9c20-6f3d-4e1a-9b80-4e5847420001`)
3. **Deterministic Integrity & Replay Protection**:
   - Unpaired / plaintext packets carry a **CRC32C (Castagnoli)** trailer.
   - Paired sessions use **ChaCha20-Poly1305 AEAD** with a 32-byte shared key (`PSK` derived via HKDF-SHA256 from pairing PIN + random nonces) and monotonic sequence numbers to reject duplicates and out-of-order replays.
4. **Fail-Safe Input Watchdog**:
   - Explicit `Disconnect (0x08)` packet or heartbeat timeout (`> 350 ms` without valid frame) immediately releases all virtual controller buttons and centers all axes to prevent stuck inputs.

## 2. Common 12-Byte Header (`little-endian`)

| Offset | Size | Field | Description |
|-------:|-----:|-------|-------------|
| `0` | 2 | `magic` | `0x4E58` (`'N'`, `'X'` -> `[0x58, 0x4E]` LE / `0x4E58` u16) |
| `2` | 1 | `version_flags` | High nibble: protocol version (`1`). Low nibble flags: `0x01 = ENCRYPTED`, `0x02 = KEYFRAME`, `0x04 = ACK_REQ` |
| `3` | 1 | `packet_type` | Message discriminant (see table below) |
| `4` | 4 | `sequence` | Monotonic per-direction `u32` packet counter |
| `8` | 4 | `timestamp_us` | Sender monotonic microseconds (`u32`, wrapping) |

### Packet Types (`packet_type`)

| Value | Name | Direction | Purpose |
|------:|------|-----------|---------|
| `0x01` | `InputState` | Android -> PC | Full controller state snapshot (24-byte payload) |
| `0x02` | `Ping` | Bidirectional | Latency probe carrying sender `timestamp_us` |
| `0x03` | `Pong` | Bidirectional | Echo of `Ping.timestamp_us` + receiver queue delay |
| `0x04` | `PairRequest` | Android -> PC | Client nonce + device name + requested mode |
| `0x05` | `PairChallenge` | PC -> Android | Server nonce + HMAC proof challenge |
| `0x06` | `PairConfirm` | Android -> PC | PIN-authenticated HKDF key confirmation |
| `0x07` | `RumbleFeedback` | PC -> Android | Low-freq & high-freq motor intensities (`u8`, `u8`) + duration ms (`u16`) |
| `0x08` | `Disconnect` | Bidirectional | Clean teardown + immediate input neutralization |
| `0x09` | `DiscoveryQuery` | Android -> LAN | Broadcast probe on UDP `48721` |
| `0x0A` | `DiscoveryReply` | PC -> Android | Host name, data port, ADB/BT availability, pairing required flag |

## 3. `InputState` Payload (24 Bytes, Offsets `12..36`)

| Offset | Size | Type | Field | Range / Semantics |
|-------:|-----:|------|-------|-------------------|
| `12` | 4 | `u32` | `buttons` | Bitmask of standard + extended simulator buttons |
| `16` | 2 | `i16` | `lx` | Left Stick X (`-32768 .. 32767`) |
| `18` | 2 | `i16` | `ly` | Left Stick Y (`-32768 .. 32767`, +Up in internal model; mapped cleanly to XInput) |
| `20` | 2 | `i16` | `rx` | Right Stick X (`-32768 .. 32767`) |
| `22` | 2 | `i16` | `ry` | Right Stick Y (`-32768 .. 32767`) |
| `24` | 2 | `u16` | `lt` | Left Trigger / Brake Pedal (`0 .. 65535`) |
| `26` | 2 | `u16` | `rt` | Right Trigger / Throttle Pedal (`0 .. 65535`) |
| `28` | 2 | `i16` | `wheel_angle` | Normalized Steering Wheel (`-32768 .. 32767` across configured range) |
| `30` | 2 | `u16` | `clutch` | Analog Clutch Pedal (`0 .. 65535`) |
| `32` | 1 | `i8` | `gear` | `-1 = Reverse`, `0 = Neutral`, `1..18 = Forward Gears` |
| `33` | 1 | `u8` | `profile_mode` | `0 = PS5`, `1 = TruckSim`, `2 = Racing`, `3 = Custom` |
| `34` | 2 | `u16` | `aux_flags` | Simulator latches (`LeftBlinker`, `RightBlinker`, `Hazards`, `Headlights`, `HighBeam`, `ParkingBrake`, `EngineRunning`, `CruiseActive`) |

### `buttons` Bitmask (`u32`)

| Bit | Mask | PS5 / Xbox Name | Simulator Alias |
|----:|------|-----------------|-----------------|
| 0 | `1 << 0` | Cross / A | Primary Select / Confirm |
| 1 | `1 << 1` | Circle / B | Cancel / Handbrake |
| 2 | `1 << 2` | Square / X | Shift Down / Action |
| 3 | `1 << 3` | Triangle / Y | Shift Up / Camera |
| 4 | `1 << 4` | D-Pad Up | Headlights / Look Up |
| 5 | `1 << 5` | D-Pad Down | Parking Brake / Look Down |
| 6 | `1 << 6` | D-Pad Left | Left Indicator / Look Left |
| 7 | `1 << 7` | D-Pad Right | Right Indicator / Look Right |
| 8 | `1 << 8` | L1 / LB | Left Paddle / Indicator L |
| 9 | `1 << 9` | R1 / RB | Right Paddle / Indicator R |
| 10 | `1 << 10` | L3 / LS | Horn / High Beam |
| 11 | `1 << 11` | R3 / RS | Camera Cycle / Center View |
| 12 | `1 << 12` | Options / Start | Engine Start / Pause |
| 13 | `1 << 13` | Create / Back | Cruise Control / Map |
| 14 | `1 << 14` | PS / Guide | Steam Overlay / Menu |
| 15 | `1 << 15` | Touchpad Click | Auxiliary Toggle |
| 16..31 | `1 << 16..31` | Extended Sim Buttons | Gear Up, Gear Down, Clutch Digital, Handbrake, Horn, Engine Start, Parking Brake, Headlights, Left Blinker, Right Blinker, Cruise Set, Camera Next, H-Shifter 1..4 |

## 4. Trailer & AEAD Wire Envelope

### Plaintext Mode (40 bytes total)
- Bytes `0..12`: Header (`version_flags & 0x01 == 0`)
- Bytes `12..36`: 24-byte Payload (zero-padded for smaller payloads like Ping/Rumble)
- Bytes `36..40`: `u32` CRC32C checksum computed over bytes `0..36`

### Authenticated & Encrypted Mode (`NXE1`, 68 bytes total)
When `version_flags & 0x01 != 0`:
- Bytes `0..12`: Clear Header (`magic`, `version_flags` with `FLAG_ENCRYPTED`, `packet_type`, `sequence`, `timestamp_us`) — passed as **AAD** to AEAD!
- Bytes `12..16`: `session_epoch` (`u32`)
- Bytes `16..52`: `ciphertext` (36 bytes: 24-byte payload + 12-byte metadata/CRC? Wait: `24`-byte payload + `16`-byte Poly1305 tag = 40 bytes -> `12 + 4 + 24 + 16 = 56` bytes!)
  - Exact Encrypted Frame Layout (**56 bytes** fixed):
    - `0..12`: 12-byte Header (AAD)
    - `12..16`: `session_epoch: u32` (AAD)
    - `16..40`: Encrypted 24-byte Payload
    - `40..56`: 16-byte Poly1305 Authentication Tag
  - 12-byte Nonce = `session_epoch (4 LE) || direction_byte (1: 0x01=C2S, 0x02=S2C) || sequence (4 LE) || 0x00, 0x00, 0x00 (3)`
  - Zero per-packet random nonce overhead, deterministic uniqueness per `(epoch, direction, sequence)`, zero heap allocations!
