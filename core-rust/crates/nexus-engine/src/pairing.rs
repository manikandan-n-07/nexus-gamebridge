use nexus_core::profiles::parse_flat_json_object;
use nexus_protocol::{
    compute_pair_proof, derive_pairing_key, generate_random_nonce16, FramePayload,
    PairChallengeData, PairConfirmData, PairRequestData, SessionCipher,
};
use qrcode::{Color, QrCode};
use std::collections::HashMap;
use std::fmt::Write as _;
use std::fs;
use std::path::{Path, PathBuf};

#[derive(Debug, Clone)]
pub struct PairedDeviceRecord {
    pub client_id_hash: u64,
    pub label: String,
    pub psk_hex: String,
    pub epoch: u32,
}

#[derive(Debug, Clone)]
struct PendingHandshake {
    session_epoch: u32,
    derived_key: [u8; 32],
    expected_client_proof: [u8; 16],
    client_id_hash: u64,
}

pub struct PairingManager {
    pub current_pin: String,
    pub require_encryption: bool,
    storage_path: PathBuf,
    paired_devices: HashMap<u64, PairedDeviceRecord>,
    pending: HashMap<u64, PendingHandshake>,
    next_epoch: u32,
}

impl PairingManager {
    pub fn new(storage_dir: impl AsRef<Path>) -> Self {
        let dir = storage_dir.as_ref();
        let _ = fs::create_dir_all(dir);
        let storage_path = dir.join("paired_devices.json");
        let paired_devices = Self::load_records(&storage_path);
        let pin = Self::generate_6_digit_pin();

        Self {
            current_pin: pin,
            require_encryption: true,
            storage_path,
            paired_devices,
            pending: HashMap::new(),
            next_epoch: 1,
        }
    }

    pub fn generate_6_digit_pin() -> String {
        let bytes = generate_random_nonce16();
        let val = u32::from_le_bytes([bytes[0], bytes[1], bytes[2], bytes[3]]) % 900_000 + 100_000;
        format!("{val:06}")
    }

    pub fn regenerate_pin(&mut self) -> &str {
        self.current_pin = Self::generate_6_digit_pin();
        &self.current_pin
    }

    pub fn build_qr_payload(
        &self,
        primary_ip: &str,
        udp_port: u16,
        usb_port: u16,
        host_name: &str,
    ) -> String {
        format!(
            "nxgb://pair?host={}&udp={}&usb={}&pin={}&name={}",
            primary_ip,
            udp_port,
            usb_port,
            self.current_pin,
            host_name.replace(' ', "_")
        )
    }

    pub fn build_qr_matrix(payload: &str) -> Option<(usize, Vec<bool>)> {
        let code = QrCode::new(payload.as_bytes()).ok()?;
        let width = code.width();
        let bits = code
            .to_colors()
            .into_iter()
            .map(|c| c == Color::Dark)
            .collect();
        Some((width, bits))
    }

    pub fn handle_pair_request(&mut self, req: &PairRequestData) -> FramePayload {
        let server_nonce = generate_random_nonce16();
        self.next_epoch = self.next_epoch.wrapping_add(1).max(1);
        let epoch = self.next_epoch;
        let key = derive_pairing_key(&self.current_pin, &req.client_nonce, &server_nonce);
        let server_proof = compute_pair_proof(
            &key,
            b"SERVER_CHALLENGE",
            &req.client_nonce,
            &server_nonce,
            epoch,
        );
        let expected_client_proof = compute_pair_proof(
            &key,
            b"CLIENT_CONFIRM",
            &req.client_nonce,
            &server_nonce,
            epoch,
        );

        self.pending.insert(
            req.client_id_hash,
            PendingHandshake {
                session_epoch: epoch,
                derived_key: key,
                expected_client_proof,
                client_id_hash: req.client_id_hash,
            },
        );

        FramePayload::PairChallenge(PairChallengeData {
            server_nonce,
            session_epoch: epoch,
            server_proof_prefix: u32::from_le_bytes([
                server_proof[0],
                server_proof[1],
                server_proof[2],
                server_proof[3],
            ]),
        })
    }

    pub fn handle_pair_confirm(&mut self, cf: &PairConfirmData) -> Option<(u64, SessionCipher)> {
        let matched_id = self
            .pending
            .iter()
            .find(|(_, p)| {
                p.session_epoch == cf.session_epoch && p.expected_client_proof == cf.client_proof
            })
            .map(|(k, _)| *k)?;

        let hand = self.pending.remove(&matched_id)?;
        let cipher = SessionCipher::new(&hand.derived_key, hand.session_epoch);
        let record = PairedDeviceRecord {
            client_id_hash: hand.client_id_hash,
            label: format!("Android-{:08X}", (hand.client_id_hash & 0xFFFF_FFFF) as u32),
            psk_hex: hex_encode(&hand.derived_key),
            epoch: hand.session_epoch,
        };
        self.paired_devices.insert(hand.client_id_hash, record);
        self.save_records();

        Some((hand.client_id_hash, cipher))
    }

    pub fn paired_count(&self) -> usize {
        self.paired_devices.len()
    }

    fn load_records(path: &Path) -> HashMap<u64, PairedDeviceRecord> {
        let Ok(text) = fs::read_to_string(path) else {
            return HashMap::new();
        };
        let mut map = HashMap::new();
        for chunk in text.split('}') {
            if !chunk.contains("client_id_hash") {
                continue;
            }
            let kv = parse_flat_json_object(chunk);
            if let (Some(id_s), Some(label), Some(psk), Some(ep_s)) = (
                kv.get("client_id_hash"),
                kv.get("label"),
                kv.get("psk_hex"),
                kv.get("epoch"),
            ) {
                if let (Ok(id), Ok(epoch)) = (id_s.parse::<u64>(), ep_s.parse::<u32>()) {
                    map.insert(
                        id,
                        PairedDeviceRecord {
                            client_id_hash: id,
                            label: label.clone(),
                            psk_hex: psk.clone(),
                            epoch,
                        },
                    );
                }
            }
        }
        map
    }

    fn save_records(&self) {
        let mut out = String::from("[\n");
        let len = self.paired_devices.len();
        for (idx, r) in self.paired_devices.values().enumerate() {
            let _ = writeln!(out, "  {{");
            let _ = writeln!(out, "    \"client_id_hash\": {},", r.client_id_hash);
            let _ = writeln!(out, "    \"label\": \"{}\",", r.label);
            let _ = writeln!(out, "    \"psk_hex\": \"{}\",", r.psk_hex);
            let _ = writeln!(out, "    \"epoch\": {}", r.epoch);
            let comma = if idx + 1 < len { "," } else { "" };
            let _ = writeln!(out, "  }}{comma}");
        }
        out.push(']');
        let _ = fs::write(&self.storage_path, out);
    }
}

fn hex_encode(bytes: &[u8]) -> String {
    let mut s = String::with_capacity(bytes.len() * 2);
    for b in bytes {
        let _ = write!(&mut s, "{b:02x}");
    }
    s
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn offline_pin_pairing_handshake_produces_matching_cipher() {
        let tmp = std::env::temp_dir().join(format!("nexus_pair_test_{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        let mut pm = PairingManager::new(&tmp);
        let pin = pm.current_pin.clone();

        let client_nonce = [0xAA; 16];
        let req = PairRequestData {
            client_nonce,
            client_id_hash: 0x123456789ABCDEF0,
        };

        let FramePayload::PairChallenge(ch) = pm.handle_pair_request(&req) else {
            panic!("expected challenge");
        };

        let client_key = derive_pairing_key(&pin, &client_nonce, &ch.server_nonce);
        let proof = compute_pair_proof(
            &client_key,
            b"CLIENT_CONFIRM",
            &client_nonce,
            &ch.server_nonce,
            ch.session_epoch,
        );

        let confirm = PairConfirmData {
            client_proof: proof,
            session_epoch: ch.session_epoch,
        };
        let paired = pm.handle_pair_confirm(&confirm);
        assert!(paired.is_some());
        assert_eq!(pm.paired_count(), 1);
        let _ = fs::remove_dir_all(&tmp);
    }
}
