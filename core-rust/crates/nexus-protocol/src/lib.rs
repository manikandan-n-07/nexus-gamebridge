//! NEXUS GAMEBRIDGE (`NXGB` v1) Wire Protocol & Cryptography
//!
//! Zero-allocation fixed-frame binary codec shared between the Windows engine
//! and the Android Rust JNI core.

pub mod crypto;

use core::fmt;

pub const PROTOCOL_MAGIC: u16 = 0x4E58; // 'N','X' (little-endian [0x58, 0x4E])
pub const PROTOCOL_VERSION: u8 = 1;

pub const HEADER_SIZE: usize = 12;
pub const PAYLOAD_SIZE: usize = 24;
pub const CRC_SIZE: usize = 4;
pub const PLAINTEXT_FRAME_SIZE: usize = HEADER_SIZE + PAYLOAD_SIZE + CRC_SIZE; // 40 bytes
pub const EPOCH_SIZE: usize = 4;
pub const TAG_SIZE: usize = 16;
pub const ENCRYPTED_FRAME_SIZE: usize = HEADER_SIZE + EPOCH_SIZE + PAYLOAD_SIZE + TAG_SIZE; // 56 bytes
pub const MAX_FRAME_SIZE: usize = ENCRYPTED_FRAME_SIZE;

pub const DEFAULT_UDP_PORT: u16 = 48720;
pub const DEFAULT_DISCOVERY_PORT: u16 = 48721;
pub const DEFAULT_USB_TCP_PORT: u16 = 48722;
pub const BLUETOOTH_SPP_UUID: &str = "7a4b9c20-6f3d-4e1a-9b80-4e5847420001";

pub const FLAG_ENCRYPTED: u8 = 0x01;
pub const FLAG_KEYFRAME: u8 = 0x02;
pub const FLAG_ACK_REQ: u8 = 0x04;

pub const DIR_CLIENT_TO_SERVER: u8 = 0x01;
pub const DIR_SERVER_TO_CLIENT: u8 = 0x02;

/// Controller button bitmasks (32 bits).
pub mod buttons {
    pub const CROSS_A: u32 = 1 << 0;
    pub const CIRCLE_B: u32 = 1 << 1;
    pub const SQUARE_X: u32 = 1 << 2;
    pub const TRIANGLE_Y: u32 = 1 << 3;
    pub const DPAD_UP: u32 = 1 << 4;
    pub const DPAD_DOWN: u32 = 1 << 5;
    pub const DPAD_LEFT: u32 = 1 << 6;
    pub const DPAD_RIGHT: u32 = 1 << 7;
    pub const L1_LB: u32 = 1 << 8;
    pub const R1_RB: u32 = 1 << 9;
    pub const L3_LS: u32 = 1 << 10;
    pub const R3_RS: u32 = 1 << 11;
    pub const OPTIONS_START: u32 = 1 << 12;
    pub const CREATE_BACK: u32 = 1 << 13;
    pub const PS_GUIDE: u32 = 1 << 14;
    pub const TOUCHPAD_CLICK: u32 = 1 << 15;

    // Extended Truck / Racing simulator digital actions
    pub const SIM_GEAR_UP: u32 = 1 << 16;
    pub const SIM_GEAR_DOWN: u32 = 1 << 17;
    pub const SIM_CLUTCH_DIGITAL: u32 = 1 << 18;
    pub const SIM_HANDBRAKE: u32 = 1 << 19;
    pub const SIM_HORN: u32 = 1 << 20;
    pub const SIM_ENGINE_START: u32 = 1 << 21;
    pub const SIM_PARKING_BRAKE: u32 = 1 << 22;
    pub const SIM_HEADLIGHTS: u32 = 1 << 23;
    pub const SIM_BLINKER_LEFT: u32 = 1 << 24;
    pub const SIM_BLINKER_RIGHT: u32 = 1 << 25;
    pub const SIM_CRUISE_CONTROL: u32 = 1 << 26;
    pub const SIM_CAMERA_NEXT: u32 = 1 << 27;
    pub const SIM_HSHIFTER_1: u32 = 1 << 28;
    pub const SIM_HSHIFTER_2: u32 = 1 << 29;
    pub const SIM_HSHIFTER_3: u32 = 1 << 30;
    pub const SIM_HSHIFTER_4: u32 = 1 << 31;
}

/// Auxiliary latch flags inside InputState.aux_flags (16 bits).
pub mod aux_flags {
    pub const BLINKER_LEFT_LATCH: u16 = 1 << 0;
    pub const BLINKER_RIGHT_LATCH: u16 = 1 << 1;
    pub const HAZARDS_LATCH: u16 = 1 << 2;
    pub const HEADLIGHTS_ON: u16 = 1 << 3;
    pub const HIGH_BEAM_ON: u16 = 1 << 4;
    pub const PARKING_BRAKE_LATCH: u16 = 1 << 5;
    pub const ENGINE_RUNNING: u16 = 1 << 6;
    pub const CRUISE_ACTIVE: u16 = 1 << 7;
    pub const WHEEL_MODE_DIRECT: u16 = 1 << 8;
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u8)]
pub enum ProfileMode {
    Ps5Gamepad = 0,
    TruckSimulator = 1,
    Racing = 2,
    Custom = 3,
}

impl ProfileMode {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Ps5Gamepad => "Ps5Gamepad",
            Self::TruckSimulator => "TruckSimulator",
            Self::Racing => "Racing",
            Self::Custom => "Custom",
        }
    }

    pub fn from_str_name(s: &str) -> Option<Self> {
        match s {
            "Ps5Gamepad" => Some(Self::Ps5Gamepad),
            "TruckSimulator" => Some(Self::TruckSimulator),
            "Racing" => Some(Self::Racing),
            "Custom" => Some(Self::Custom),
            _ => None,
        }
    }
}

impl TryFrom<u8> for ProfileMode {
    type Error = ProtocolError;

    fn try_from(value: u8) -> Result<Self, Self::Error> {
        match value {
            0 => Ok(Self::Ps5Gamepad),
            1 => Ok(Self::TruckSimulator),
            2 => Ok(Self::Racing),
            3 => Ok(Self::Custom),
            other => Err(ProtocolError::InvalidProfileMode(other)),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u8)]
pub enum PacketType {
    InputState = 0x01,
    Ping = 0x02,
    Pong = 0x03,
    PairRequest = 0x04,
    PairChallenge = 0x05,
    PairConfirm = 0x06,
    RumbleFeedback = 0x07,
    Disconnect = 0x08,
    DiscoveryQuery = 0x09,
    DiscoveryReply = 0x0A,
}

impl TryFrom<u8> for PacketType {
    type Error = ProtocolError;

    fn try_from(value: u8) -> Result<Self, Self::Error> {
        match value {
            0x01 => Ok(Self::InputState),
            0x02 => Ok(Self::Ping),
            0x03 => Ok(Self::Pong),
            0x04 => Ok(Self::PairRequest),
            0x05 => Ok(Self::PairChallenge),
            0x06 => Ok(Self::PairConfirm),
            0x07 => Ok(Self::RumbleFeedback),
            0x08 => Ok(Self::Disconnect),
            0x09 => Ok(Self::DiscoveryQuery),
            0x0A => Ok(Self::DiscoveryReply),
            other => Err(ProtocolError::UnknownPacketType(other)),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ControllerInputState {
    pub buttons: u32,
    pub lx: i16,
    pub ly: i16,
    pub rx: i16,
    pub ry: i16,
    pub lt: u16,
    pub rt: u16,
    pub wheel_angle: i16,
    pub clutch: u16,
    pub gear: i8,
    pub profile_mode: ProfileMode,
    pub aux_flags: u16,
}

impl Default for ControllerInputState {
    fn default() -> Self {
        Self {
            buttons: 0,
            lx: 0,
            ly: 0,
            rx: 0,
            ry: 0,
            lt: 0,
            rt: 0,
            wheel_angle: 0,
            clutch: 0,
            gear: 0,
            profile_mode: ProfileMode::Ps5Gamepad,
            aux_flags: 0,
        }
    }
}

impl ControllerInputState {
    #[inline]
    pub const fn neutral(profile_mode: ProfileMode) -> Self {
        Self {
            buttons: 0,
            lx: 0,
            ly: 0,
            rx: 0,
            ry: 0,
            lt: 0,
            rt: 0,
            wheel_angle: 0,
            clutch: 0,
            gear: 0,
            profile_mode,
            aux_flags: 0,
        }
    }

    #[inline]
    pub fn encode_payload(&self, out: &mut [u8; PAYLOAD_SIZE]) {
        out[0..4].copy_from_slice(&self.buttons.to_le_bytes());
        out[4..6].copy_from_slice(&self.lx.to_le_bytes());
        out[6..8].copy_from_slice(&self.ly.to_le_bytes());
        out[8..10].copy_from_slice(&self.rx.to_le_bytes());
        out[10..12].copy_from_slice(&self.ry.to_le_bytes());
        out[12..14].copy_from_slice(&self.lt.to_le_bytes());
        out[14..16].copy_from_slice(&self.rt.to_le_bytes());
        out[16..18].copy_from_slice(&self.wheel_angle.to_le_bytes());
        out[18..20].copy_from_slice(&self.clutch.to_le_bytes());
        out[20] = self.gear as u8;
        out[21] = self.profile_mode as u8;
        out[22..24].copy_from_slice(&self.aux_flags.to_le_bytes());
    }

    #[inline]
    pub fn decode_payload(buf: &[u8; PAYLOAD_SIZE]) -> Result<Self, ProtocolError> {
        let buttons = u32::from_le_bytes([buf[0], buf[1], buf[2], buf[3]]);
        let lx = i16::from_le_bytes([buf[4], buf[5]]);
        let ly = i16::from_le_bytes([buf[6], buf[7]]);
        let rx = i16::from_le_bytes([buf[8], buf[9]]);
        let ry = i16::from_le_bytes([buf[10], buf[11]]);
        let lt = u16::from_le_bytes([buf[12], buf[13]]);
        let rt = u16::from_le_bytes([buf[14], buf[15]]);
        let wheel_angle = i16::from_le_bytes([buf[16], buf[17]]);
        let clutch = u16::from_le_bytes([buf[18], buf[19]]);
        let gear = (buf[20] as i8).clamp(-1, 18);
        let profile_mode = ProfileMode::try_from(buf[21])?;
        let aux_flags = u16::from_le_bytes([buf[22], buf[23]]);

        Ok(Self {
            buttons,
            lx,
            ly,
            rx,
            ry,
            lt,
            rt,
            wheel_angle,
            clutch,
            gear,
            profile_mode,
            aux_flags,
        })
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct RumbleState {
    pub low_freq: u8,
    pub high_freq: u8,
    pub duration_ms: u16,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct PingPongData {
    pub origin_timestamp_us: u32,
    pub processing_delay_us: u32,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct PairRequestData {
    pub client_nonce: [u8; 16],
    pub client_id_hash: u64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct PairChallengeData {
    pub server_nonce: [u8; 16],
    pub session_epoch: u32,
    pub server_proof_prefix: u32,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct PairConfirmData {
    pub client_proof: [u8; 16],
    pub session_epoch: u32,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FramePayload {
    InputState(ControllerInputState),
    Ping(PingPongData),
    Pong(PingPongData),
    PairRequest(PairRequestData),
    PairChallenge(PairChallengeData),
    PairConfirm(PairConfirmData),
    RumbleFeedback(RumbleState),
    Disconnect(u8),
    DiscoveryQuery(u32),
    DiscoveryReply { host_port: u16, flags: u16, host_id: u32 },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ProtocolFrame {
    pub flags: u8,
    pub sequence: u32,
    pub timestamp_us: u32,
    pub payload: FramePayload,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ProtocolError {
    BufferTooSmall { expected: usize, actual: usize },
    InvalidMagic(u16),
    UnsupportedVersion(u8),
    UnknownPacketType(u8),
    InvalidProfileMode(u8),
    ChecksumMismatch { expected: u32, actual: u32 },
    AuthenticationFailed,
    MissingSessionCipher,
    EpochMismatch { expected: u32, actual: u32 },
}

impl fmt::Display for ProtocolError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::BufferTooSmall { expected, actual } => {
                write!(f, "buffer too small: expected {expected}, got {actual}")
            }
            Self::InvalidMagic(m) => write!(f, "invalid protocol magic: 0x{m:04X}"),
            Self::UnsupportedVersion(v) => write!(f, "unsupported protocol version: {v}"),
            Self::UnknownPacketType(t) => write!(f, "unknown packet type: 0x{t:02X}"),
            Self::InvalidProfileMode(p) => write!(f, "invalid profile mode: {p}"),
            Self::ChecksumMismatch { expected, actual } => {
                write!(f, "CRC32C mismatch: expected 0x{expected:08X}, got 0x{actual:08X}")
            }
            Self::AuthenticationFailed => write!(f, "AEAD authentication failed"),
            Self::MissingSessionCipher => write!(f, "encrypted packet without session key"),
            Self::EpochMismatch { expected, actual } => {
                write!(f, "epoch mismatch: expected {expected}, got {actual}")
            }
        }
    }
}

impl std::error::Error for ProtocolError {}

/// Sliding 64-packet replay & out-of-order window filter.
#[derive(Debug, Clone)]
pub struct ReplayWindow {
    highest_seq: u32,
    bitmap: u64,
    initialized: bool,
}

impl Default for ReplayWindow {
    fn default() -> Self {
        Self::new()
    }
}

impl ReplayWindow {
    pub const fn new() -> Self {
        Self {
            highest_seq: 0,
            bitmap: 0,
            initialized: false,
        }
    }

    pub fn reset(&mut self) {
        self.highest_seq = 0;
        self.bitmap = 0;
        self.initialized = false;
    }

    pub fn accept(&mut self, seq: u32) -> bool {
        if !self.initialized {
            self.initialized = true;
            self.highest_seq = seq;
            self.bitmap = 1;
            return true;
        }

        let diff = seq.wrapping_sub(self.highest_seq) as i32;
        if diff > 0 {
            let shift = diff as u32;
            self.bitmap = if shift >= 64 {
                1
            } else {
                (self.bitmap << shift) | 1
            };
            self.highest_seq = seq;
            true
        } else {
            let back = (-diff) as u32;
            if back >= 64 {
                return false;
            }
            let mask = 1u64 << back;
            if (self.bitmap & mask) != 0 {
                return false;
            }
            self.bitmap |= mask;
            true
        }
    }
}

#[derive(Clone)]
pub struct SessionCipher {
    key: [u8; 32],
    pub epoch: u32,
}

impl fmt::Debug for SessionCipher {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("SessionCipher")
            .field("epoch", &self.epoch)
            .finish_non_exhaustive()
    }
}

impl SessionCipher {
    pub fn new(key: &[u8; 32], epoch: u32) -> Self {
        Self { key: *key, epoch }
    }

    #[inline]
    fn build_nonce(epoch: u32, direction: u8, sequence: u32) -> [u8; 12] {
        let mut nonce = [0u8; 12];
        nonce[0..4].copy_from_slice(&epoch.to_le_bytes());
        nonce[4] = direction;
        nonce[5..9].copy_from_slice(&sequence.to_le_bytes());
        nonce
    }
}

pub fn derive_pairing_key(
    pin: &str,
    client_nonce: &[u8; 16],
    server_nonce: &[u8; 16],
) -> [u8; 32] {
    let mut salt = [0u8; 32];
    salt[0..16].copy_from_slice(client_nonce);
    salt[16..32].copy_from_slice(server_nonce);

    crypto::hkdf_sha256_32(
        &salt,
        pin.trim().as_bytes(),
        b"NEXUS-GAMEBRIDGE-NXGB-V1-SESSION-KEY",
    )
}

pub fn compute_pair_proof(
    key: &[u8; 32],
    label: &[u8],
    client_nonce: &[u8; 16],
    server_nonce: &[u8; 16],
    epoch: u32,
) -> [u8; 16] {
    let epoch_bytes = epoch.to_le_bytes();
    let full = crypto::hmac_sha256(key, &[label, client_nonce, server_nonce, &epoch_bytes]);
    let mut truncated = [0u8; 16];
    truncated.copy_from_slice(&full[0..16]);
    truncated
}

pub fn generate_random_nonce16() -> [u8; 16] {
    let mut out = [0u8; 16];
    #[cfg(unix)]
    {
        use std::io::Read;
        if let Ok(mut f) = std::fs::File::open("/dev/urandom") {
            let _ = f.read_exact(&mut out);
            return out;
        }
    }
    #[cfg(windows)]
    {
        #[link(name = "bcrypt")]
        extern "system" {
            fn BCryptGenRandom(
                algorithm: *mut core::ffi::c_void,
                buffer: *mut u8,
                count: u32,
                flags: u32,
            ) -> i32;
        }
        // BCRYPT_USE_SYSTEM_PREFERRED_RNG = 0x00000002
        let status = unsafe { BCryptGenRandom(core::ptr::null_mut(), out.as_mut_ptr(), 16, 2) };
        if status == 0 {
            return out;
        }
    }
    out
}

fn encode_payload_bytes(payload: &FramePayload, out: &mut [u8; PAYLOAD_SIZE]) -> PacketType {
    out.fill(0);
    match payload {
        FramePayload::InputState(state) => {
            state.encode_payload(out);
            PacketType::InputState
        }
        FramePayload::Ping(p) => {
            out[0..4].copy_from_slice(&p.origin_timestamp_us.to_le_bytes());
            out[4..8].copy_from_slice(&p.processing_delay_us.to_le_bytes());
            PacketType::Ping
        }
        FramePayload::Pong(p) => {
            out[0..4].copy_from_slice(&p.origin_timestamp_us.to_le_bytes());
            out[4..8].copy_from_slice(&p.processing_delay_us.to_le_bytes());
            PacketType::Pong
        }
        FramePayload::PairRequest(req) => {
            out[0..16].copy_from_slice(&req.client_nonce);
            out[16..24].copy_from_slice(&req.client_id_hash.to_le_bytes());
            PacketType::PairRequest
        }
        FramePayload::PairChallenge(ch) => {
            out[0..16].copy_from_slice(&ch.server_nonce);
            out[16..20].copy_from_slice(&ch.session_epoch.to_le_bytes());
            out[20..24].copy_from_slice(&ch.server_proof_prefix.to_le_bytes());
            PacketType::PairChallenge
        }
        FramePayload::PairConfirm(cf) => {
            out[0..16].copy_from_slice(&cf.client_proof);
            out[16..20].copy_from_slice(&cf.session_epoch.to_le_bytes());
            PacketType::PairConfirm
        }
        FramePayload::RumbleFeedback(r) => {
            out[0] = r.low_freq;
            out[1] = r.high_freq;
            out[2..4].copy_from_slice(&r.duration_ms.to_le_bytes());
            PacketType::RumbleFeedback
        }
        FramePayload::Disconnect(reason) => {
            out[0] = *reason;
            PacketType::Disconnect
        }
        FramePayload::DiscoveryQuery(client_tag) => {
            out[0..4].copy_from_slice(&client_tag.to_le_bytes());
            PacketType::DiscoveryQuery
        }
        FramePayload::DiscoveryReply {
            host_port,
            flags,
            host_id,
        } => {
            out[0..2].copy_from_slice(&host_port.to_le_bytes());
            out[2..4].copy_from_slice(&flags.to_le_bytes());
            out[4..8].copy_from_slice(&host_id.to_le_bytes());
            PacketType::DiscoveryReply
        }
    }
}

fn decode_payload_bytes(
    packet_type: PacketType,
    buf: &[u8; PAYLOAD_SIZE],
) -> Result<FramePayload, ProtocolError> {
    match packet_type {
        PacketType::InputState => Ok(FramePayload::InputState(
            ControllerInputState::decode_payload(buf)?,
        )),
        PacketType::Ping => Ok(FramePayload::Ping(PingPongData {
            origin_timestamp_us: u32::from_le_bytes([buf[0], buf[1], buf[2], buf[3]]),
            processing_delay_us: u32::from_le_bytes([buf[4], buf[5], buf[6], buf[7]]),
        })),
        PacketType::Pong => Ok(FramePayload::Pong(PingPongData {
            origin_timestamp_us: u32::from_le_bytes([buf[0], buf[1], buf[2], buf[3]]),
            processing_delay_us: u32::from_le_bytes([buf[4], buf[5], buf[6], buf[7]]),
        })),
        PacketType::PairRequest => {
            let mut client_nonce = [0u8; 16];
            client_nonce.copy_from_slice(&buf[0..16]);
            let client_id_hash = u64::from_le_bytes(buf[16..24].try_into().unwrap());
            Ok(FramePayload::PairRequest(PairRequestData {
                client_nonce,
                client_id_hash,
            }))
        }
        PacketType::PairChallenge => {
            let mut server_nonce = [0u8; 16];
            server_nonce.copy_from_slice(&buf[0..16]);
            let session_epoch = u32::from_le_bytes(buf[16..20].try_into().unwrap());
            let server_proof_prefix = u32::from_le_bytes(buf[20..24].try_into().unwrap());
            Ok(FramePayload::PairChallenge(PairChallengeData {
                server_nonce,
                session_epoch,
                server_proof_prefix,
            }))
        }
        PacketType::PairConfirm => {
            let mut client_proof = [0u8; 16];
            client_proof.copy_from_slice(&buf[0..16]);
            let session_epoch = u32::from_le_bytes(buf[16..20].try_into().unwrap());
            Ok(FramePayload::PairConfirm(PairConfirmData {
                client_proof,
                session_epoch,
            }))
        }
        PacketType::RumbleFeedback => Ok(FramePayload::RumbleFeedback(RumbleState {
            low_freq: buf[0],
            high_freq: buf[1],
            duration_ms: u16::from_le_bytes([buf[2], buf[3]]),
        })),
        PacketType::Disconnect => Ok(FramePayload::Disconnect(buf[0])),
        PacketType::DiscoveryQuery => Ok(FramePayload::DiscoveryQuery(u32::from_le_bytes([
            buf[0], buf[1], buf[2], buf[3],
        ]))),
        PacketType::DiscoveryReply => Ok(FramePayload::DiscoveryReply {
            host_port: u16::from_le_bytes([buf[0], buf[1]]),
            flags: u16::from_le_bytes([buf[2], buf[3]]),
            host_id: u32::from_le_bytes([buf[4], buf[5], buf[6], buf[7]]),
        }),
    }
}

pub fn encode_frame_into(
    frame: &ProtocolFrame,
    cipher: Option<&SessionCipher>,
    direction: u8,
    out: &mut [u8; MAX_FRAME_SIZE],
) -> Result<usize, ProtocolError> {
    let mut payload_bytes = [0u8; PAYLOAD_SIZE];
    let pkt_type = encode_payload_bytes(&frame.payload, &mut payload_bytes);
    let encrypted = cipher.is_some()
        && !matches!(
            pkt_type,
            PacketType::PairRequest
                | PacketType::PairChallenge
                | PacketType::DiscoveryQuery
                | PacketType::DiscoveryReply
        );

    let flags = if encrypted {
        frame.flags | FLAG_ENCRYPTED
    } else {
        frame.flags & !FLAG_ENCRYPTED
    };

    out[0..2].copy_from_slice(&PROTOCOL_MAGIC.to_le_bytes());
    out[2] = (PROTOCOL_VERSION << 4) | (flags & 0x0F);
    out[3] = pkt_type as u8;
    out[4..8].copy_from_slice(&frame.sequence.to_le_bytes());
    out[8..12].copy_from_slice(&frame.timestamp_us.to_le_bytes());

    if let (true, Some(sc)) = (encrypted, cipher) {
        out[12..16].copy_from_slice(&sc.epoch.to_le_bytes());
        out[16..40].copy_from_slice(&payload_bytes);

        let nonce = SessionCipher::build_nonce(sc.epoch, direction, frame.sequence);
        let (aad, ct_and_tag) = out[0..ENCRYPTED_FRAME_SIZE].split_at_mut(16);
        let (ct, tag_slot) = ct_and_tag.split_at_mut(PAYLOAD_SIZE);
        let tag = crypto::chacha20_poly1305_encrypt(&sc.key, &nonce, aad, ct);
        tag_slot.copy_from_slice(&tag);
        Ok(ENCRYPTED_FRAME_SIZE)
    } else {
        out[12..36].copy_from_slice(&payload_bytes);
        let crc = crypto::crc32c(&out[0..36]);
        out[36..40].copy_from_slice(&crc.to_le_bytes());
        Ok(PLAINTEXT_FRAME_SIZE)
    }
}

pub fn decode_frame(
    buf: &[u8],
    cipher: Option<&SessionCipher>,
    expected_direction: u8,
) -> Result<ProtocolFrame, ProtocolError> {
    if buf.len() < PLAINTEXT_FRAME_SIZE {
        return Err(ProtocolError::BufferTooSmall {
            expected: PLAINTEXT_FRAME_SIZE,
            actual: buf.len(),
        });
    }

    let magic = u16::from_le_bytes([buf[0], buf[1]]);
    if magic != PROTOCOL_MAGIC {
        return Err(ProtocolError::InvalidMagic(magic));
    }

    let ver = buf[2] >> 4;
    if ver != PROTOCOL_VERSION {
        return Err(ProtocolError::UnsupportedVersion(ver));
    }

    let flags = buf[2] & 0x0F;
    let pkt_type = PacketType::try_from(buf[3])?;
    let sequence = u32::from_le_bytes([buf[4], buf[5], buf[6], buf[7]]);
    let timestamp_us = u32::from_le_bytes([buf[8], buf[9], buf[10], buf[11]]);

    let mut payload_bytes = [0u8; PAYLOAD_SIZE];

    if (flags & FLAG_ENCRYPTED) != 0 {
        if buf.len() < ENCRYPTED_FRAME_SIZE {
            return Err(ProtocolError::BufferTooSmall {
                expected: ENCRYPTED_FRAME_SIZE,
                actual: buf.len(),
            });
        }
        let sc = cipher.ok_or(ProtocolError::MissingSessionCipher)?;
        let epoch = u32::from_le_bytes([buf[12], buf[13], buf[14], buf[15]]);
        if epoch != sc.epoch {
            return Err(ProtocolError::EpochMismatch {
                expected: sc.epoch,
                actual: epoch,
            });
        }

        payload_bytes.copy_from_slice(&buf[16..40]);
        let mut tag = [0u8; 16];
        tag.copy_from_slice(&buf[40..56]);
        let nonce = SessionCipher::build_nonce(epoch, expected_direction, sequence);
        if !crypto::chacha20_poly1305_decrypt(&sc.key, &nonce, &buf[0..16], &mut payload_bytes, &tag)
        {
            return Err(ProtocolError::AuthenticationFailed);
        }
    } else {
        let expected_crc = crypto::crc32c(&buf[0..36]);
        let actual_crc = u32::from_le_bytes([buf[36], buf[37], buf[38], buf[39]]);
        if expected_crc != actual_crc {
            return Err(ProtocolError::ChecksumMismatch {
                expected: expected_crc,
                actual: actual_crc,
            });
        }
        payload_bytes.copy_from_slice(&buf[12..36]);
    }

    let payload = decode_payload_bytes(pkt_type, &payload_bytes)?;
    Ok(ProtocolFrame {
        flags,
        sequence,
        timestamp_us,
        payload,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn plaintext_input_roundtrip_and_crc_check() {
        let state = ControllerInputState {
            buttons: buttons::CROSS_A | buttons::R1_RB | buttons::SIM_HORN,
            lx: -16384,
            ly: 28000,
            rx: 5120,
            ry: -9000,
            lt: 12000,
            rt: 65535,
            wheel_angle: -24576,
            clutch: 32768,
            gear: 4,
            profile_mode: ProfileMode::TruckSimulator,
            aux_flags: aux_flags::HEADLIGHTS_ON | aux_flags::ENGINE_RUNNING,
        };

        let frame = ProtocolFrame {
            flags: FLAG_KEYFRAME,
            sequence: 42,
            timestamp_us: 123_456_789,
            payload: FramePayload::InputState(state),
        };

        let mut buf = [0u8; MAX_FRAME_SIZE];
        let len = encode_frame_into(&frame, None, DIR_CLIENT_TO_SERVER, &mut buf).unwrap();
        assert_eq!(len, PLAINTEXT_FRAME_SIZE);

        let decoded = decode_frame(&buf[..len], None, DIR_CLIENT_TO_SERVER).unwrap();
        assert_eq!(decoded, frame);

        buf[20] ^= 0x01;
        let err = decode_frame(&buf[..len], None, DIR_CLIENT_TO_SERVER).unwrap_err();
        assert!(matches!(err, ProtocolError::ChecksumMismatch { .. }));
    }

    #[test]
    fn encrypted_aead_roundtrip_and_tamper_rejection() {
        let client_nonce = [0x11u8; 16];
        let server_nonce = [0x22u8; 16];
        let key = derive_pairing_key("482915", &client_nonce, &server_nonce);
        let cipher = SessionCipher::new(&key, 7);

        let frame = ProtocolFrame {
            flags: 0,
            sequence: 9001,
            timestamp_us: 999_001,
            payload: FramePayload::InputState(ControllerInputState {
                buttons: buttons::TRIANGLE_Y,
                lx: 32767,
                ly: -32768,
                rx: 0,
                ry: 0,
                lt: 44000,
                rt: 55000,
                wheel_angle: 16000,
                clutch: 0,
                gear: -1,
                profile_mode: ProfileMode::Racing,
                aux_flags: 0,
            }),
        };

        let mut buf = [0u8; MAX_FRAME_SIZE];
        let len = encode_frame_into(&frame, Some(&cipher), DIR_CLIENT_TO_SERVER, &mut buf).unwrap();
        assert_eq!(len, ENCRYPTED_FRAME_SIZE);

        let decoded = decode_frame(&buf[..len], Some(&cipher), DIR_CLIENT_TO_SERVER).unwrap();
        assert_eq!(decoded.sequence, 9001);
        assert_eq!(decoded.payload, frame.payload);

        assert_eq!(
            decode_frame(&buf[..len], Some(&cipher), DIR_SERVER_TO_CLIENT).unwrap_err(),
            ProtocolError::AuthenticationFailed
        );

        let mut tampered = buf;
        tampered[4] ^= 0xFF;
        assert_eq!(
            decode_frame(&tampered[..len], Some(&cipher), DIR_CLIENT_TO_SERVER).unwrap_err(),
            ProtocolError::AuthenticationFailed
        );
    }

    #[test]
    fn replay_window_handles_jitter_duplicates_and_wraparound() {
        let mut win = ReplayWindow::new();
        assert!(win.accept(1));
        assert!(!win.accept(1));
        assert!(win.accept(3));
        assert!(win.accept(2));
        assert!(!win.accept(2));
        assert!(win.accept(100));
        assert!(!win.accept(10));
    }
}
