use nexus_engine::{ActiveTransport, NexusEngine};
use nexus_protocol::{
    buttons, compute_pair_proof, decode_frame, derive_pairing_key, encode_frame_into,
    ControllerInputState, FramePayload, PairConfirmData, PairRequestData, PingPongData,
    ProfileMode, ProtocolFrame, SessionCipher, DEFAULT_UDP_PORT, DEFAULT_USB_TCP_PORT,
    DIR_CLIENT_TO_SERVER, DIR_SERVER_TO_CLIENT, MAX_FRAME_SIZE,
};
use std::io::{Read, Write};
use std::net::{TcpStream, UdpSocket};
use std::time::{Duration, Instant};

#[test]
fn e2e_encrypted_wifi_udp_and_usb_tcp_with_vigem_xinput() {
    let tmp_dir = std::env::temp_dir().join(format!("nexus_e2e_{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&tmp_dir);

    let mut engine = NexusEngine::new(tmp_dir.clone());
    let pin = engine.snapshot.read().unwrap().pairing_pin.clone();
    engine.start();

    // Give sockets & ViGEmBus plug-in a brief moment to settle
    std::thread::sleep(Duration::from_millis(250));
    let vigem_active = engine.snapshot.read().unwrap().vigem_active;

    // 1. Test encrypted Wi-Fi UDP pairing + input transmission + Ping/Pong RTT
    let udp = UdpSocket::bind("127.0.0.1:0").expect("bind client udp");
    udp.set_read_timeout(Some(Duration::from_millis(1000))).unwrap();
    let target = format!("127.0.0.1:{DEFAULT_UDP_PORT}");

    let c_nonce = [0x42u8; 16];
    let mut tx = [0u8; MAX_FRAME_SIZE];
    let req = ProtocolFrame {
        flags: 0,
        sequence: 1,
        timestamp_us: 1000,
        payload: FramePayload::PairRequest(PairRequestData {
            client_nonce: c_nonce,
            client_id_hash: 0xABCD_1234,
        }),
    };
    let n = encode_frame_into(&req, None, DIR_CLIENT_TO_SERVER, &mut tx).unwrap();
    udp.send_to(&tx[..n], &target).unwrap();

    let mut rx = [0u8; 128];
    let (rn, _) = udp.recv_from(&mut rx).unwrap();
    let FramePayload::PairChallenge(ch) = decode_frame(&rx[..rn], None, DIR_SERVER_TO_CLIENT).unwrap().payload else {
        panic!("expected PairChallenge");
    };

    let key = derive_pairing_key(&pin, &c_nonce, &ch.server_nonce);
    let proof = compute_pair_proof(&key, b"CLIENT_CONFIRM", &c_nonce, &ch.server_nonce, ch.session_epoch);
    let cipher = SessionCipher::new(&key, ch.session_epoch);

    let confirm = ProtocolFrame {
        flags: 0,
        sequence: 2,
        timestamp_us: 2000,
        payload: FramePayload::PairConfirm(PairConfirmData {
            client_proof: proof,
            session_epoch: ch.session_epoch,
        }),
    };
    let cn = encode_frame_into(&confirm, None, DIR_CLIENT_TO_SERVER, &mut tx).unwrap();
    udp.send_to(&tx[..cn], &target).unwrap();
    let (an, _) = udp.recv_from(&mut rx).unwrap();
    assert!(matches!(
        decode_frame(&rx[..an], Some(&cipher), DIR_SERVER_TO_CLIENT).unwrap().payload,
        FramePayload::Pong(_)
    ));

    // Send encrypted InputState frames and verify engine state + XInput slot if ViGEm active
    let input = ControllerInputState {
        buttons: buttons::CROSS_A | buttons::R1_RB,
        lx: 32767,
        ly: 0,
        rx: 0,
        ry: 0,
        lt: 0,
        rt: 65535,
        wheel_angle: 0,
        clutch: 0,
        gear: 0,
        profile_mode: ProfileMode::Ps5Gamepad,
        aux_flags: 0,
    };
    for seq in 3..=6u32 {
        let f = ProtocolFrame {
            flags: 0,
            sequence: seq,
            timestamp_us: seq * 1000,
            payload: FramePayload::InputState(input),
        };
        let fn_len = encode_frame_into(&f, Some(&cipher), DIR_CLIENT_TO_SERVER, &mut tx).unwrap();
        udp.send_to(&tx[..fn_len], &target).unwrap();
        std::thread::sleep(Duration::from_millis(8));
    }

    // Ping RTT
    let t0 = Instant::now();
    let ping = ProtocolFrame {
        flags: 0,
        sequence: 7,
        timestamp_us: 7000,
        payload: FramePayload::Ping(PingPongData {
            origin_timestamp_us: 7000,
            processing_delay_us: 1500,
        }),
    };
    let pn = encode_frame_into(&ping, Some(&cipher), DIR_CLIENT_TO_SERVER, &mut tx).unwrap();
    udp.send_to(&tx[..pn], &target).unwrap();
    let (pon, _) = udp.recv_from(&mut rx).unwrap();
    assert!(matches!(
        decode_frame(&rx[..pon], Some(&cipher), DIR_SERVER_TO_CLIENT).unwrap().payload,
        FramePayload::Pong(_)
    ));
    let _rtt = t0.elapsed();

    {
        let snap = engine.snapshot.read().unwrap();
        assert_eq!(snap.transport, ActiveTransport::WifiUdp);
        assert!(snap.xbox_output.thumb_lx > 25000);
        assert_eq!(snap.xbox_output.right_trigger, 255);
    }

    if vigem_active {
        let mut observed = None;
        for seq in 10..25u32 {
            let f = ProtocolFrame {
                flags: 0,
                sequence: seq,
                timestamp_us: seq * 1000,
                payload: FramePayload::InputState(input),
            };
            let fn_len = encode_frame_into(&f, Some(&cipher), DIR_CLIENT_TO_SERVER, &mut tx).unwrap();
            udp.send_to(&tx[..fn_len], &target).unwrap();
            std::thread::sleep(Duration::from_millis(80));
            for slot in 0..4u32 {
                if let Some(x) = nexus_engine::ffi::read_xinput_slot(slot) {
                    if x.right_trigger == 255 && x.thumb_lx > 25000 {
                        observed = Some((slot, x));
                        break;
                    }
                }
            }
            if observed.is_some() {
                break;
            }
        }
        let (slot, xstate) = observed.expect("ViGEmBus virtual controller should be visible to OS XInputGetState");
        assert_ne!(xstate.buttons & 0x1000, 0);
        println!("Observed live OS XInput slot {slot}: buttons=0x{:04X}, lx={}, rt={}", xstate.buttons, xstate.thumb_lx, xstate.right_trigger);
    }

    // 2. Test USB TCP loopback transport
    let mut tcp = TcpStream::connect(format!("127.0.0.1:{DEFAULT_USB_TCP_PORT}")).expect("connect usb tcp");
    tcp.set_nodelay(true).unwrap();
    tcp.set_read_timeout(Some(Duration::from_millis(1000))).unwrap();

    // Verify encrypted Ping/Pong over USB TCP stream first
    let usb_ping = ProtocolFrame {
        flags: 0,
        sequence: 80,
        timestamp_us: 8000,
        payload: FramePayload::Ping(PingPongData {
            origin_timestamp_us: 8000,
            processing_delay_us: 500,
        }),
    };
    let upn = encode_frame_into(&usb_ping, Some(&cipher), DIR_CLIENT_TO_SERVER, &mut tx).unwrap();
    tcp.write_all(&(upn as u16).to_le_bytes()).unwrap();
    tcp.write_all(&tx[..upn]).unwrap();
    let mut len_hdr = [0u8; 2];
    tcp.read_exact(&mut len_hdr).unwrap();
    let plen = u16::from_le_bytes(len_hdr) as usize;
    tcp.read_exact(&mut rx[..plen]).unwrap();
    assert!(matches!(
        decode_frame(&rx[..plen], Some(&cipher), DIR_SERVER_TO_CLIENT).unwrap().payload,
        FramePayload::Pong(_)
    ));

    let usb_input = ProtocolFrame {
        flags: 0,
        sequence: 81,
        timestamp_us: 8100,
        payload: FramePayload::InputState(ControllerInputState {
            buttons: buttons::TRIANGLE_Y,
            rt: 32768,
            ..Default::default()
        }),
    };
    let un = encode_frame_into(&usb_input, Some(&cipher), DIR_CLIENT_TO_SERVER, &mut tx).unwrap();
    tcp.write_all(&(un as u16).to_le_bytes()).unwrap();
    tcp.write_all(&tx[..un]).unwrap();
    std::thread::sleep(Duration::from_millis(60));
    assert_eq!(engine.snapshot.read().unwrap().transport, ActiveTransport::UsbAdb);

    // 3. Test Disconnect neutralizes controller outputs
    let disc = ProtocolFrame {
        flags: 0,
        sequence: 82,
        timestamp_us: 8200,
        payload: FramePayload::Disconnect(0),
    };
    let dn = encode_frame_into(&disc, Some(&cipher), DIR_CLIENT_TO_SERVER, &mut tx).unwrap();
    tcp.write_all(&(dn as u16).to_le_bytes()).unwrap();
    tcp.write_all(&tx[..dn]).unwrap();
    std::thread::sleep(Duration::from_millis(60));

    {
        let snap = engine.snapshot.read().unwrap();
        assert_eq!(snap.xbox_output.buttons, 0);
        assert_eq!(snap.xbox_output.thumb_lx, 0);
        assert_eq!(snap.xbox_output.right_trigger, 0);
    }

    engine.stop();
    let _ = std::fs::remove_dir_all(&tmp_dir);
}
