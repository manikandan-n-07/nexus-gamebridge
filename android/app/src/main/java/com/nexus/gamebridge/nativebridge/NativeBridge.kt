package com.nexus.gamebridge.nativebridge

/**
 * Rust JNI bridge compiled from `core-rust/crates/nexus-android-jni` into `libnexus_android_jni.so`.
 * Performs zero-allocation NXGB v1 framing, CRC32C, ChaCha20-Poly1305 AEAD, HKDF-SHA256 pairing,
 * and deterministic steering response math on native ARM64.
 */
object NativeBridge {
    @Volatile
    var isLoaded: Boolean = false
        private set

    init {
        isLoaded = try {
            System.loadLibrary("nexus_android_jni")
            true
        } catch (_: UnsatisfiedLinkError) {
            false
        }
    }

    external fun nativeCreateContext(): Long
    external fun nativeDestroyContext(ctxPtr: Long)
    external fun nativeSetSessionKey(ctxPtr: Long, keyBytes: ByteArray, epoch: Int): Boolean
    external fun nativeClearSessionKey(ctxPtr: Long)

    external fun nativeEncodeInputState(
        ctxPtr: Long,
        buttons: Int,
        lx: Int,
        ly: Int,
        rx: Int,
        ry: Int,
        lt: Int,
        rt: Int,
        wheelAngle: Int,
        clutch: Int,
        gear: Int,
        profileMode: Int,
        auxFlags: Int,
        timestampUs: Int,
        outBuf: ByteArray
    ): Int

    external fun nativeEncodePing(
        ctxPtr: Long,
        timestampUs: Int,
        lastRttUs: Int,
        outBuf: ByteArray
    ): Int

    external fun nativeEncodeDiscoveryQuery(
        ctxPtr: Long,
        timestampUs: Int,
        outBuf: ByteArray
    ): Int

    external fun nativeEncodePairRequest(
        ctxPtr: Long,
        clientNonce: ByteArray,
        clientIdHash: Long,
        timestampUs: Int,
        outBuf: ByteArray
    ): Int

    external fun nativeDerivePairConfirm(
        ctxPtr: Long,
        pin: String,
        clientNonce: ByteArray,
        serverNonce: ByteArray,
        epoch: Int,
        timestampUs: Int,
        outBuf: ByteArray,
        outKey: ByteArray
    ): Int

    external fun nativeEncodeDisconnect(
        ctxPtr: Long,
        reason: Int,
        timestampUs: Int,
        outBuf: ByteArray
    ): Int

    external fun nativeDecodeServerPacket(
        ctxPtr: Long,
        inBuf: ByteArray,
        len: Int,
        outFields: IntArray
    ): Int

    external fun nativeDecodePairChallengeNonce(
        inBuf: ByteArray,
        len: Int,
        outServerNonce: ByteArray
    ): Int

    external fun nativeApplySteeringMath(
        rawAngleNorm: Float,
        rangeDeg: Float,
        deadzone: Float,
        sensitivity: Float,
        gamma: Float,
        prevFiltered: Float,
        smoothingAlpha: Float
    ): Int
}
