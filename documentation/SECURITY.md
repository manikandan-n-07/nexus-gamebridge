# Security & Reliability Design

1. **Explicit Consent for Kernel Drivers**: ViGEmBus installation is strictly opt-in and runs through standard Windows UAC (`runas`). NEXUS GAMEBRIDGE never modifies Windows Defender, Smart App Control, or Driver Signature Enforcement.
2. **Local Authenticated Pairing & Encryption**:
   - Windows generates a CSPRNG 6-digit pairing PIN (`BCryptGenRandom`) and offline QR payload (`nxgb://pair?...`).
   - Client and server execute a mutual challenge-response (`PairRequest -> PairChallenge -> PairConfirm`) using **HKDF-SHA256** + **HMAC-SHA256** to derive a 256-bit **ChaCha20-Poly1305 AEAD** session key.
   - Every encrypted frame (`56` bytes) authenticates the 12-byte header + 4-byte `session_epoch` as AAD and encrypts the 24-byte controller state with a unique deterministic nonce `(epoch, direction, sequence)`.
3. **Replay & Tamper Protection**: A 64-packet sliding `ReplayWindow` drops duplicate/stale frames, and any bit flip fails Poly1305 or CRC32C verification before reaching the virtual driver.
4. **Fail-Safe Input Watchdog**: On explicit `Disconnect` packet, socket closure, or heartbeat timeout (`450 ms` Wi-Fi / `600 ms` USB / `800 ms` BT), `NexusEngine` immediately submits zeroed axes and released buttons to ViGEmBus so games never experience stuck throttle or steering.
5. **Minimal Port Surface**: Only binds UDP `48720` (input), UDP `48721` (LAN discovery), and loopback TCP `127.0.0.1:48722` (ADB tunnel).
