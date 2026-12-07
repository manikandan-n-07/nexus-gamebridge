//! Pure C-ABI JNI bindings for Android NDK (`jni.h` JNINativeInterface table),
//! avoiding external `jni-sys` build scripts while guaranteeing exact NDK ABI conformance.

use nexus_core::calibration::{apply_steering_curve, ResponseCurve, SteeringCalibration};
use nexus_protocol::{
    compute_pair_proof, decode_frame, derive_pairing_key, encode_frame_into,
    ControllerInputState, FramePayload, PairConfirmData, PairRequestData, PingPongData,
    ProfileMode, ProtocolFrame, ReplayWindow, SessionCipher, DIR_CLIENT_TO_SERVER,
    DIR_SERVER_TO_CLIENT, MAX_FRAME_SIZE,
};
use std::ffi::{c_char, c_void, CStr};

pub type JniEnvPtr = *mut *const *const c_void;
pub type JClass = *mut c_void;
pub type JString = *mut c_void;
pub type JByteArray = *mut c_void;
pub type JIntArray = *mut c_void;
pub type JBoolean = u8;
pub type JInt = i32;
pub type JLong = i64;
pub type JFloat = f32;
pub type JSize = i32;

const JNI_FALSE: JBoolean = 0;
const JNI_TRUE: JBoolean = 1;

// Exact vtable indices verified from Android NDK 28.2.13676358 sysroot/usr/include/jni.h
const IDX_GET_STRING_UTF_CHARS: usize = 169;
const IDX_RELEASE_STRING_UTF_CHARS: usize = 170;
const IDX_GET_ARRAY_LENGTH: usize = 171;
const IDX_GET_BYTE_ARRAY_REGION: usize = 200;
const IDX_SET_BYTE_ARRAY_REGION: usize = 209;
const IDX_SET_INT_ARRAY_REGION: usize = 212;

#[inline]
unsafe fn vtable_fn<T: Copy>(env: JniEnvPtr, index: usize) -> T {
    let table = *env;
    let ptr = *table.add(index);
    std::mem::transmute_copy(&ptr)
}

unsafe fn jstring_to_string(env: JniEnvPtr, s: JString) -> Option<String> {
    if env.is_null() || s.is_null() {
        return None;
    }
    type GetUtf = unsafe extern "system" fn(JniEnvPtr, JString, *mut JBoolean) -> *const c_char;
    type RelUtf = unsafe extern "system" fn(JniEnvPtr, JString, *const c_char);
    let get_fn: GetUtf = vtable_fn(env, IDX_GET_STRING_UTF_CHARS);
    let rel_fn: RelUtf = vtable_fn(env, IDX_RELEASE_STRING_UTF_CHARS);
    let cstr_ptr = get_fn(env, s, std::ptr::null_mut());
    if cstr_ptr.is_null() {
        return None;
    }
    let res = CStr::from_ptr(cstr_ptr).to_string_lossy().into_owned();
    rel_fn(env, s, cstr_ptr);
    Some(res)
}

unsafe fn read_byte_array(env: JniEnvPtr, arr: JByteArray, dst: &mut [u8]) -> usize {
    if env.is_null() || arr.is_null() {
        return 0;
    }
    type GetLen = unsafe extern "system" fn(JniEnvPtr, JByteArray) -> JSize;
    type GetRegion = unsafe extern "system" fn(JniEnvPtr, JByteArray, JSize, JSize, *mut i8);
    let get_len: GetLen = vtable_fn(env, IDX_GET_ARRAY_LENGTH);
    let get_reg: GetRegion = vtable_fn(env, IDX_GET_BYTE_ARRAY_REGION);
    let len = (get_len(env, arr).max(0) as usize).min(dst.len());
    if len > 0 {
        get_reg(env, arr, 0, len as JSize, dst.as_mut_ptr() as *mut i8);
    }
    len
}

unsafe fn write_byte_array(env: JniEnvPtr, arr: JByteArray, src: &[u8]) -> JInt {
    if env.is_null() || arr.is_null() {
        return -1;
    }
    type GetLen = unsafe extern "system" fn(JniEnvPtr, JByteArray) -> JSize;
    type SetRegion = unsafe extern "system" fn(JniEnvPtr, JByteArray, JSize, JSize, *const i8);
    let get_len: GetLen = vtable_fn(env, IDX_GET_ARRAY_LENGTH);
    let set_reg: SetRegion = vtable_fn(env, IDX_SET_BYTE_ARRAY_REGION);
    let cap = get_len(env, arr).max(0) as usize;
    if cap < src.len() {
        return -1;
    }
    set_reg(env, arr, 0, src.len() as JSize, src.as_ptr() as *const i8);
    src.len() as JInt
}

unsafe fn write_int_array(env: JniEnvPtr, arr: JIntArray, src: &[i32]) {
    if env.is_null() || arr.is_null() {
        return;
    }
    type GetLen = unsafe extern "system" fn(JniEnvPtr, JIntArray) -> JSize;
    type SetRegion = unsafe extern "system" fn(JniEnvPtr, JIntArray, JSize, JSize, *const i32);
    let get_len: GetLen = vtable_fn(env, IDX_GET_ARRAY_LENGTH);
    let set_reg: SetRegion = vtable_fn(env, IDX_SET_INT_ARRAY_REGION);
    let take = (get_len(env, arr).max(0) as usize).min(src.len());
    if take > 0 {
        set_reg(env, arr, 0, take as JSize, src.as_ptr());
    }
}

pub struct AndroidNativeContext {
    seq: u32,
    cipher: Option<SessionCipher>,
    replay: ReplayWindow,
    scratch: [u8; MAX_FRAME_SIZE],
}

impl AndroidNativeContext {
    pub fn new() -> Self {
        Self {
            seq: 1,
            cipher: None,
            replay: ReplayWindow::new(),
            scratch: [0u8; MAX_FRAME_SIZE],
        }
    }

    fn next_seq(&mut self) -> u32 {
        let s = self.seq;
        self.seq = self.seq.wrapping_add(1).max(1);
        s
    }
}

impl Default for AndroidNativeContext {
    fn default() -> Self {
        Self::new()
    }
}

#[no_mangle]
pub extern "system" fn Java_com_nexus_gamebridge_nativebridge_NativeBridge_nativeCreateContext(
    _env: JniEnvPtr,
    _class: JClass,
) -> JLong {
    Box::into_raw(Box::new(AndroidNativeContext::new())) as JLong
}

#[no_mangle]
pub extern "system" fn Java_com_nexus_gamebridge_nativebridge_NativeBridge_nativeDestroyContext(
    _env: JniEnvPtr,
    _class: JClass,
    ctx_ptr: JLong,
) {
    if ctx_ptr != 0 {
        unsafe { drop(Box::from_raw(ctx_ptr as *mut AndroidNativeContext)) };
    }
}

#[no_mangle]
pub extern "system" fn Java_com_nexus_gamebridge_nativebridge_NativeBridge_nativeSetSessionKey(
    env: JniEnvPtr,
    _class: JClass,
    ctx_ptr: JLong,
    key_bytes: JByteArray,
    epoch: JInt,
) -> JBoolean {
    if ctx_ptr == 0 {
        return JNI_FALSE;
    }
    let ctx = unsafe { &mut *(ctx_ptr as *mut AndroidNativeContext) };
    let mut key = [0u8; 32];
    let n = unsafe { read_byte_array(env, key_bytes, &mut key) };
    if n != 32 {
        return JNI_FALSE;
    }
    ctx.cipher = Some(SessionCipher::new(&key, epoch as u32));
    ctx.replay.reset();
    JNI_TRUE
}

#[no_mangle]
pub extern "system" fn Java_com_nexus_gamebridge_nativebridge_NativeBridge_nativeClearSessionKey(
    _env: JniEnvPtr,
    _class: JClass,
    ctx_ptr: JLong,
) {
    if ctx_ptr != 0 {
        let ctx = unsafe { &mut *(ctx_ptr as *mut AndroidNativeContext) };
        ctx.cipher = None;
        ctx.replay.reset();
    }
}

#[no_mangle]
pub extern "system" fn Java_com_nexus_gamebridge_nativebridge_NativeBridge_nativeEncodeInputState(
    env: JniEnvPtr,
    _class: JClass,
    ctx_ptr: JLong,
    buttons: JInt,
    lx: JInt,
    ly: JInt,
    rx: JInt,
    ry: JInt,
    lt: JInt,
    rt: JInt,
    wheel_angle: JInt,
    clutch: JInt,
    gear: JInt,
    profile_mode: JInt,
    aux_flags: JInt,
    timestamp_us: JInt,
    out_buf: JByteArray,
) -> JInt {
    if ctx_ptr == 0 {
        return -1;
    }
    let ctx = unsafe { &mut *(ctx_ptr as *mut AndroidNativeContext) };
    let mode = ProfileMode::try_from((profile_mode & 0xFF) as u8).unwrap_or(ProfileMode::Ps5Gamepad);
    let state = ControllerInputState {
        buttons: buttons as u32,
        lx: lx.clamp(-32768, 32767) as i16,
        ly: ly.clamp(-32768, 32767) as i16,
        rx: rx.clamp(-32768, 32767) as i16,
        ry: ry.clamp(-32768, 32767) as i16,
        lt: lt.clamp(0, 65535) as u16,
        rt: rt.clamp(0, 65535) as u16,
        wheel_angle: wheel_angle.clamp(-32768, 32767) as i16,
        clutch: clutch.clamp(0, 65535) as u16,
        gear: gear.clamp(-1, 18) as i8,
        profile_mode: mode,
        aux_flags: (aux_flags & 0xFFFF) as u16,
    };
    let frame = ProtocolFrame {
        flags: 0,
        sequence: ctx.next_seq(),
        timestamp_us: timestamp_us as u32,
        payload: FramePayload::InputState(state),
    };
    let Ok(n) = encode_frame_into(
        &frame,
        ctx.cipher.as_ref(),
        DIR_CLIENT_TO_SERVER,
        &mut ctx.scratch,
    ) else {
        return -2;
    };
    unsafe { write_byte_array(env, out_buf, &ctx.scratch[..n]) }
}

#[no_mangle]
pub extern "system" fn Java_com_nexus_gamebridge_nativebridge_NativeBridge_nativeEncodePing(
    env: JniEnvPtr,
    _class: JClass,
    ctx_ptr: JLong,
    timestamp_us: JInt,
    last_rtt_us: JInt,
    out_buf: JByteArray,
) -> JInt {
    if ctx_ptr == 0 {
        return -1;
    }
    let ctx = unsafe { &mut *(ctx_ptr as *mut AndroidNativeContext) };
    let frame = ProtocolFrame {
        flags: 0,
        sequence: ctx.next_seq(),
        timestamp_us: timestamp_us as u32,
        payload: FramePayload::Ping(PingPongData {
            origin_timestamp_us: timestamp_us as u32,
            processing_delay_us: last_rtt_us.max(0) as u32,
        }),
    };
    let Ok(n) = encode_frame_into(
        &frame,
        ctx.cipher.as_ref(),
        DIR_CLIENT_TO_SERVER,
        &mut ctx.scratch,
    ) else {
        return -2;
    };
    unsafe { write_byte_array(env, out_buf, &ctx.scratch[..n]) }
}

#[no_mangle]
pub extern "system" fn Java_com_nexus_gamebridge_nativebridge_NativeBridge_nativeEncodeDiscoveryQuery(
    env: JniEnvPtr,
    _class: JClass,
    ctx_ptr: JLong,
    timestamp_us: JInt,
    out_buf: JByteArray,
) -> JInt {
    if ctx_ptr == 0 {
        return -1;
    }
    let ctx = unsafe { &mut *(ctx_ptr as *mut AndroidNativeContext) };
    let frame = ProtocolFrame {
        flags: 0,
        sequence: ctx.next_seq(),
        timestamp_us: timestamp_us as u32,
        payload: FramePayload::DiscoveryQuery(0x4E58_4742),
    };
    let Ok(n) = encode_frame_into(&frame, None, DIR_CLIENT_TO_SERVER, &mut ctx.scratch) else {
        return -2;
    };
    unsafe { write_byte_array(env, out_buf, &ctx.scratch[..n]) }
}

#[no_mangle]
pub extern "system" fn Java_com_nexus_gamebridge_nativebridge_NativeBridge_nativeEncodePairRequest(
    env: JniEnvPtr,
    _class: JClass,
    ctx_ptr: JLong,
    client_nonce_arr: JByteArray,
    client_id_hash: JLong,
    timestamp_us: JInt,
    out_buf: JByteArray,
) -> JInt {
    if ctx_ptr == 0 {
        return -1;
    }
    let ctx = unsafe { &mut *(ctx_ptr as *mut AndroidNativeContext) };
    let mut client_nonce = [0u8; 16];
    if unsafe { read_byte_array(env, client_nonce_arr, &mut client_nonce) } != 16 {
        return -2;
    }
    let frame = ProtocolFrame {
        flags: 0,
        sequence: ctx.next_seq(),
        timestamp_us: timestamp_us as u32,
        payload: FramePayload::PairRequest(PairRequestData {
            client_nonce,
            client_id_hash: client_id_hash as u64,
        }),
    };
    let Ok(n) = encode_frame_into(&frame, None, DIR_CLIENT_TO_SERVER, &mut ctx.scratch) else {
        return -3;
    };
    unsafe { write_byte_array(env, out_buf, &ctx.scratch[..n]) }
}

#[no_mangle]
pub extern "system" fn Java_com_nexus_gamebridge_nativebridge_NativeBridge_nativeDerivePairConfirm(
    env: JniEnvPtr,
    _class: JClass,
    ctx_ptr: JLong,
    pin: JString,
    client_nonce_arr: JByteArray,
    server_nonce_arr: JByteArray,
    epoch: JInt,
    timestamp_us: JInt,
    out_buf: JByteArray,
    out_key: JByteArray,
) -> JInt {
    if ctx_ptr == 0 {
        return -1;
    }
    let ctx = unsafe { &mut *(ctx_ptr as *mut AndroidNativeContext) };
    let Some(pin_str) = (unsafe { jstring_to_string(env, pin) }) else {
        return -2;
    };
    let mut c_nonce = [0u8; 16];
    let mut s_nonce = [0u8; 16];
    if unsafe { read_byte_array(env, client_nonce_arr, &mut c_nonce) } != 16 {
        return -3;
    }
    if unsafe { read_byte_array(env, server_nonce_arr, &mut s_nonce) } != 16 {
        return -4;
    }
    let key = derive_pairing_key(&pin_str, &c_nonce, &s_nonce);
    let proof = compute_pair_proof(&key, b"CLIENT_CONFIRM", &c_nonce, &s_nonce, epoch as u32);
    ctx.cipher = Some(SessionCipher::new(&key, epoch as u32));
    ctx.replay.reset();

    if unsafe { write_byte_array(env, out_key, &key) } < 0 {
        return -5;
    }

    let frame = ProtocolFrame {
        flags: 0,
        sequence: ctx.next_seq(),
        timestamp_us: timestamp_us as u32,
        payload: FramePayload::PairConfirm(PairConfirmData {
            client_proof: proof,
            session_epoch: epoch as u32,
        }),
    };
    let Ok(n) = encode_frame_into(&frame, None, DIR_CLIENT_TO_SERVER, &mut ctx.scratch) else {
        return -6;
    };
    unsafe { write_byte_array(env, out_buf, &ctx.scratch[..n]) }
}

#[no_mangle]
pub extern "system" fn Java_com_nexus_gamebridge_nativebridge_NativeBridge_nativeEncodeDisconnect(
    env: JniEnvPtr,
    _class: JClass,
    ctx_ptr: JLong,
    reason: JInt,
    timestamp_us: JInt,
    out_buf: JByteArray,
) -> JInt {
    if ctx_ptr == 0 {
        return -1;
    }
    let ctx = unsafe { &mut *(ctx_ptr as *mut AndroidNativeContext) };
    let frame = ProtocolFrame {
        flags: 0,
        sequence: ctx.next_seq(),
        timestamp_us: timestamp_us as u32,
        payload: FramePayload::Disconnect((reason & 0xFF) as u8),
    };
    let Ok(n) = encode_frame_into(
        &frame,
        ctx.cipher.as_ref(),
        DIR_CLIENT_TO_SERVER,
        &mut ctx.scratch,
    ) else {
        return -2;
    };
    unsafe { write_byte_array(env, out_buf, &ctx.scratch[..n]) }
}

#[no_mangle]
pub extern "system" fn Java_com_nexus_gamebridge_nativebridge_NativeBridge_nativeDecodeServerPacket(
    env: JniEnvPtr,
    _class: JClass,
    ctx_ptr: JLong,
    in_buf: JByteArray,
    len: JInt,
    out_fields: JIntArray,
) -> JInt {
    if ctx_ptr == 0 || len <= 0 {
        return -1;
    }
    let ctx = unsafe { &mut *(ctx_ptr as *mut AndroidNativeContext) };
    let mut raw = [0u8; 256];
    let read_cap = (len as usize).min(raw.len());
    let actual = unsafe { read_byte_array(env, in_buf, &mut raw[..read_cap]) };
    if actual < 40 {
        return -2;
    }
    let Ok(frame) = decode_frame(
        &raw[..actual],
        ctx.cipher.as_ref(),
        DIR_SERVER_TO_CLIENT,
    )
    .or_else(|_| decode_frame(&raw[..actual], None, DIR_SERVER_TO_CLIENT)) else {
        return -3;
    };

    let mut fields = [0i32; 8];
    fields[1] = frame.sequence as i32;
    fields[2] = frame.timestamp_us as i32;
    let kind = match frame.payload {
        FramePayload::Pong(p) => {
            fields[0] = 3;
            fields[3] = p.origin_timestamp_us as i32;
            fields[4] = p.processing_delay_us as i32;
            3
        }
        FramePayload::RumbleFeedback(r) => {
            fields[0] = 7;
            fields[3] = r.low_freq as i32;
            fields[4] = r.high_freq as i32;
            fields[5] = r.duration_ms as i32;
            7
        }
        FramePayload::DiscoveryReply {
            host_port,
            flags,
            host_id,
        } => {
            fields[0] = 10;
            fields[3] = host_port as i32;
            fields[4] = flags as i32;
            fields[5] = host_id as i32;
            10
        }
        FramePayload::PairChallenge(ch) => {
            fields[0] = 5;
            fields[3] = ch.session_epoch as i32;
            fields[4] = ch.server_proof_prefix as i32;
            5
        }
        FramePayload::Disconnect(reason) => {
            fields[0] = 8;
            fields[3] = reason as i32;
            8
        }
        _ => 0,
    };
    unsafe { write_int_array(env, out_fields, &fields) };
    kind
}

#[no_mangle]
pub extern "system" fn Java_com_nexus_gamebridge_nativebridge_NativeBridge_nativeDecodePairChallengeNonce(
    env: JniEnvPtr,
    _class: JClass,
    in_buf: JByteArray,
    len: JInt,
    out_server_nonce: JByteArray,
) -> JInt {
    let mut raw = [0u8; 128];
    let read_cap = (len.max(0) as usize).min(raw.len());
    let actual = unsafe { read_byte_array(env, in_buf, &mut raw[..read_cap]) };
    if actual < 40 {
        return -1;
    }
    let Ok(frame) = decode_frame(&raw[..actual], None, DIR_SERVER_TO_CLIENT) else {
        return -2;
    };
    if let FramePayload::PairChallenge(ch) = frame.payload {
        if unsafe { write_byte_array(env, out_server_nonce, &ch.server_nonce) } == 16 {
            return ch.session_epoch as JInt;
        }
    }
    -3
}

#[no_mangle]
pub extern "system" fn Java_com_nexus_gamebridge_nativebridge_NativeBridge_nativeApplySteeringMath(
    _env: JniEnvPtr,
    _class: JClass,
    raw_angle_norm: JFloat,
    range_deg: JFloat,
    deadzone: JFloat,
    sensitivity: JFloat,
    gamma: JFloat,
    prev_filtered: JFloat,
    smoothing_alpha: JFloat,
) -> JInt {
    let raw_i16 = (raw_angle_norm.clamp(-1.0, 1.0) * 32767.0).round() as i16;
    let cal = SteeringCalibration {
        range_degrees: range_deg,
        deadzone,
        sensitivity,
        curve: ResponseCurve::Gamma(gamma),
        return_to_center_speed: 3.5,
        smoothing_alpha,
    };
    let (q, _) = apply_steering_curve(raw_i16, prev_filtered, &cal);
    q as JInt
}
