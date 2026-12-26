import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// Pure-Dart NXGB v1 wire protocol, Castagnoli CRC32C, HKDF-SHA256,
/// HMAC-SHA256, and RFC 8439 ChaCha20-Poly1305 AEAD.
abstract final class ProtocolConstants {
  static const int protocolMagic = 0x4E58;
  static const int protocolVersion = 1;

  static const int headerSize = 12;
  static const int payloadSize = 24;
  static const int crcSize = 4;
  static const int plaintextFrameSize = headerSize + payloadSize + crcSize; // 40
  static const int encryptedFrameSize = headerSize + 4 + payloadSize + 16; // 56
  static const int maxFrameSize = encryptedFrameSize;

  static const int defaultUdpPort = 48720;
  static const int defaultDiscoveryPort = 48721;
  static const int defaultUsbTcpPort = 48722;

  static const int flagEncrypted = 0x01;
  static const int flagKeyframe = 0x02;

  static const int dirClientToServer = 0x01;
  static const int dirServerToClient = 0x02;

  static const int pktInputState = 0x01;
  static const int pktPing = 0x02;
  static const int pktPong = 0x03;
  static const int pktPairRequest = 0x04;
  static const int pktPairChallenge = 0x05;
  static const int pktPairConfirm = 0x06;
  static const int pktRumbleFeedback = 0x07;
  static const int pktDisconnect = 0x08;
  static const int pktDiscoveryQuery = 0x09;
  static const int pktDiscoveryReply = 0x0A;

  // Standard button bits (0..15)
  static const int btnCrossA = 1 << 0;
  static const int btnCircleB = 1 << 1;
  static const int btnSquareX = 1 << 2;
  static const int btnTriangleY = 1 << 3;
  static const int btnDpadUp = 1 << 4;
  static const int btnDpadDown = 1 << 5;
  static const int btnDpadLeft = 1 << 6;
  static const int btnDpadRight = 1 << 7;
  static const int btnL1Lb = 1 << 8;
  static const int btnR1Rb = 1 << 9;
  static const int btnL3Ls = 1 << 10;
  static const int btnR3Rs = 1 << 11;
  static const int btnOptionsStart = 1 << 12;
  static const int btnCreateBack = 1 << 13;
  static const int btnPsGuide = 1 << 14;
  static const int btnTouchpad = 1 << 15;

  // Extended truck/racing simulator digital bits (16..27)
  static const int btnSimGearUp = 1 << 16;
  static const int btnSimGearDown = 1 << 17;
  static const int btnSimClutchDig = 1 << 18;
  static const int btnSimHandbrake = 1 << 19;
  static const int btnSimHorn = 1 << 20;
  static const int btnSimEngineStart = 1 << 21;
  static const int btnSimParkingBrake = 1 << 22;
  static const int btnSimHeadlights = 1 << 23;
  static const int btnSimBlinkerLeft = 1 << 24;
  static const int btnSimBlinkerRight = 1 << 25;
  static const int btnSimCruise = 1 << 26;
  static const int btnSimCamera = 1 << 27;
  static const int btnSimHighBeam = 1 << 28;
  static const int btnSimHazards = 1 << 29;
  static const int btnSimWipers = 1 << 30;
  static const int btnSimMap = 1 << 31;

  // Auxiliary latches
  static const int auxBlinkerL = 1 << 0;
  static const int auxBlinkerR = 1 << 1;
  static const int auxHazards = 1 << 2;
  static const int auxHeadlights = 1 << 3;
  static const int auxHighBeam = 1 << 4;
  static const int auxParkingBrake = 1 << 5;
  static const int auxEngineRunning = 1 << 6;
  static const int auxCruiseActive = 1 << 7;
}

final Uint32List _crc32cTable = () {
  final t = Uint32List(256);
  for (var i = 0; i < 256; i++) {
    var c = i;
    for (var j = 0; j < 8; j++) {
      c = (c & 1) != 0 ? ((c >>> 1) ^ 0x82F63B78) : (c >>> 1);
    }
    t[i] = c & 0xFFFFFFFF;
  }
  return t;
}();

int crc32c(Uint8List data, [int length = -1]) {
  final n = length < 0 ? data.length : length;
  var crc = 0xFFFFFFFF;
  for (var i = 0; i < n; i++) {
    crc = ((crc >>> 8) ^ _crc32cTable[(crc ^ data[i]) & 0xFF]) & 0xFFFFFFFF;
  }
  return (~crc) & 0xFFFFFFFF;
}

const List<int> _sha256K = [
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
  0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
  0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
  0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
  0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
  0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

int _rotr32(int v, int n) => ((v >>> n) | (v << (32 - n))) & 0xFFFFFFFF;
int _rotl32(int v, int n) => ((v << n) | (v >>> (32 - n))) & 0xFFFFFFFF;

Uint8List sha256Bytes(Uint8List input) {
  final state = Uint32List.fromList([
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
    0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
  ]);
  final bitLen = input.length * 8;
  final padLen = ((input.length + 9 + 63) ~/ 64) * 64;
  final padded = Uint8List(padLen);
  padded.setRange(0, input.length, input);
  padded[input.length] = 0x80;
  final bd = ByteData.sublistView(padded);
  bd.setUint32(padLen - 8, (bitLen ~/ 0x100000000) & 0xFFFFFFFF, Endian.big);
  bd.setUint32(padLen - 4, bitLen & 0xFFFFFFFF, Endian.big);

  final w = Uint32List(64);
  for (var off = 0; off < padLen; off += 64) {
    for (var i = 0; i < 16; i++) {
      w[i] = bd.getUint32(off + i * 4, Endian.big);
    }
    for (var i = 16; i < 64; i++) {
      final s0 = _rotr32(w[i - 15], 7) ^ _rotr32(w[i - 15], 18) ^ (w[i - 15] >>> 3);
      final s1 = _rotr32(w[i - 2], 17) ^ _rotr32(w[i - 2], 19) ^ (w[i - 2] >>> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xFFFFFFFF;
    }
    var a = state[0], b = state[1], c = state[2], d = state[3];
    var e = state[4], f = state[5], g = state[6], h = state[7];
    for (var i = 0; i < 64; i++) {
      final s1 = _rotr32(e, 6) ^ _rotr32(e, 11) ^ _rotr32(e, 25);
      final ch = (e & f) ^ ((~e) & g);
      final t1 = (h + s1 + ch + _sha256K[i] + w[i]) & 0xFFFFFFFF;
      final s0 = _rotr32(a, 2) ^ _rotr32(a, 13) ^ _rotr32(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final t2 = (s0 + maj) & 0xFFFFFFFF;
      h = g; g = f; f = e; e = (d + t1) & 0xFFFFFFFF;
      d = c; c = b; b = a; a = (t1 + t2) & 0xFFFFFFFF;
    }
    state[0] = (state[0] + a) & 0xFFFFFFFF;
    state[1] = (state[1] + b) & 0xFFFFFFFF;
    state[2] = (state[2] + c) & 0xFFFFFFFF;
    state[3] = (state[3] + d) & 0xFFFFFFFF;
    state[4] = (state[4] + e) & 0xFFFFFFFF;
    state[5] = (state[5] + f) & 0xFFFFFFFF;
    state[6] = (state[6] + g) & 0xFFFFFFFF;
    state[7] = (state[7] + h) & 0xFFFFFFFF;
  }

  final out = Uint8List(32);
  final outBd = ByteData.sublistView(out);
  for (var i = 0; i < 8; i++) {
    outBd.setUint32(i * 4, state[i], Endian.big);
  }
  return out;
}

Uint8List hmacSha256(Uint8List key, List<Uint8List> parts) {
  final keyBlock = Uint8List(64);
  if (key.length > 64) {
    keyBlock.setRange(0, 32, sha256Bytes(key));
  } else {
    keyBlock.setRange(0, key.length, key);
  }
  final ipad = Uint8List(64);
  final opad = Uint8List(64);
  for (var i = 0; i < 64; i++) {
    ipad[i] = keyBlock[i] ^ 0x36;
    opad[i] = keyBlock[i] ^ 0x5C;
  }
  var innerTotal = 64;
  for (final p in parts) {
    innerTotal += p.length;
  }
  final inner = Uint8List(innerTotal);
  inner.setRange(0, 64, ipad);
  var off = 64;
  for (final p in parts) {
    inner.setRange(off, off + p.length, p);
    off += p.length;
  }
  final innerHash = sha256Bytes(inner);
  final outer = Uint8List(96);
  outer.setRange(0, 64, opad);
  outer.setRange(64, 96, innerHash);
  return sha256Bytes(outer);
}

Uint8List derivePairingKey(String pin, Uint8List clientNonce, Uint8List serverNonce) {
  final salt = Uint8List(32);
  salt.setRange(0, 16, clientNonce);
  salt.setRange(16, 32, serverNonce);
  final ikm = Uint8List.fromList(utf8.encode(pin.trim()));
  final info = Uint8List.fromList(utf8.encode('NEXUS-GAMEBRIDGE-NXGB-V1-SESSION-KEY'));
  final prk = hmacSha256(salt, [ikm]);
  return hmacSha256(prk, [info, Uint8List.fromList([0x01])]);
}

Uint8List computePairProof(
  Uint8List key,
  String label,
  Uint8List clientNonce,
  Uint8List serverNonce,
  int epoch,
) {
  final ep = Uint8List(4);
  ByteData.sublistView(ep).setUint32(0, epoch & 0xFFFFFFFF, Endian.little);
  final mac = hmacSha256(key, [
    Uint8List.fromList(utf8.encode(label)),
    clientNonce,
    serverNonce,
    ep,
  ]);
  return Uint8List.sublistView(mac, 0, 16);
}

Uint8List _chacha20Block(Uint8List key, int counter, Uint8List nonce) {
  final kbd = ByteData.sublistView(key);
  final nbd = ByteData.sublistView(nonce);
  final init = Uint32List.fromList([
    0x61707865, 0x3320646e, 0x79622d32, 0x6b206574,
    kbd.getUint32(0, Endian.little), kbd.getUint32(4, Endian.little),
    kbd.getUint32(8, Endian.little), kbd.getUint32(12, Endian.little),
    kbd.getUint32(16, Endian.little), kbd.getUint32(20, Endian.little),
    kbd.getUint32(24, Endian.little), kbd.getUint32(28, Endian.little),
    counter & 0xFFFFFFFF,
    nbd.getUint32(0, Endian.little), nbd.getUint32(4, Endian.little), nbd.getUint32(8, Endian.little),
  ]);
  final s = Uint32List.fromList(init);

  void qround(int a, int b, int c, int d) {
    s[a] = (s[a] + s[b]) & 0xFFFFFFFF; s[d] = _rotl32(s[d] ^ s[a], 16);
    s[c] = (s[c] + s[d]) & 0xFFFFFFFF; s[b] = _rotl32(s[b] ^ s[c], 12);
    s[a] = (s[a] + s[b]) & 0xFFFFFFFF; s[d] = _rotl32(s[d] ^ s[a], 8);
    s[c] = (s[c] + s[d]) & 0xFFFFFFFF; s[b] = _rotl32(s[b] ^ s[c], 7);
  }

  for (var i = 0; i < 10; i++) {
    qround(0, 4, 8, 12); qround(1, 5, 9, 13); qround(2, 6, 10, 14); qround(3, 7, 11, 15);
    qround(0, 5, 10, 15); qround(1, 6, 11, 12); qround(2, 7, 8, 13); qround(3, 4, 9, 14);
  }

  final out = Uint8List(64);
  final outBd = ByteData.sublistView(out);
  for (var i = 0; i < 16; i++) {
    outBd.setUint32(i * 4, (s[i] + init[i]) & 0xFFFFFFFF, Endian.little);
  }
  return out;
}

Uint8List _chacha20Xor(Uint8List key, int initialCounter, Uint8List nonce, Uint8List data) {
  final out = Uint8List(data.length);
  var counter = initialCounter;
  var off = 0;
  while (off < data.length) {
    final ks = _chacha20Block(key, counter, nonce);
    final take = math.min(64, data.length - off);
    for (var i = 0; i < take; i++) {
      out[off + i] = data[off + i] ^ ks[i];
    }
    off += take;
    counter = (counter + 1) & 0xFFFFFFFF;
  }
  return out;
}

final BigInt _poly1305P = (BigInt.one << 130) - BigInt.from(5);
final BigInt _poly1305Clamp = BigInt.parse('0ffffffc0ffffffc0ffffffc0fffffff', radix: 16);

BigInt _leBytesToBigInt(Uint8List bytes, int start, int end, {bool appendOne = false}) {
  var acc = BigInt.zero;
  for (var i = end - 1; i >= start; i--) {
    acc = (acc << 8) | BigInt.from(bytes[i]);
  }
  if (appendOne) {
    acc = acc | (BigInt.one << ((end - start) * 8));
  }
  return acc;
}

Uint8List _poly1305AeadTag(Uint8List key, Uint8List nonce, Uint8List aad, Uint8List ct) {
  final otk = _chacha20Block(key, 0, nonce);
  final r = _leBytesToBigInt(otk, 0, 16) & _poly1305Clamp;
  final s = _leBytesToBigInt(otk, 16, 32);

  final aadPad = (-aad.length) % 16;
  final ctPad = (-ct.length) % 16;
  final macLen = aad.length + aadPad + ct.length + ctPad + 16;
  final macInput = Uint8List(macLen);
  macInput.setRange(0, aad.length, aad);
  final ctStart = aad.length + aadPad;
  macInput.setRange(ctStart, ctStart + ct.length, ct);
  final lensStart = ctStart + ct.length + ctPad;
  final lbd = ByteData.sublistView(macInput);
  lbd.setUint32(lensStart, aad.length & 0xFFFFFFFF, Endian.little);
  lbd.setUint32(lensStart + 4, (aad.length ~/ 0x100000000) & 0xFFFFFFFF, Endian.little);
  lbd.setUint32(lensStart + 8, ct.length & 0xFFFFFFFF, Endian.little);
  lbd.setUint32(lensStart + 12, (ct.length ~/ 0x100000000) & 0xFFFFFFFF, Endian.little);

  var acc = BigInt.zero;
  for (var off = 0; off < macInput.length; off += 16) {
    final end = math.min(off + 16, macInput.length);
    final n = _leBytesToBigInt(macInput, off, end, appendOne: true);
    acc = ((acc + n) * r) % _poly1305P;
  }

  var tagVal = (acc + s) & ((BigInt.one << 128) - BigInt.one);
  final tag = Uint8List(16);
  for (var i = 0; i < 16; i++) {
    tag[i] = (tagVal & BigInt.from(0xFF)).toInt();
    tagVal = tagVal >> 8;
  }
  return tag;
}

({Uint8List ciphertext, Uint8List tag}) chacha20Poly1305Encrypt(
  Uint8List key,
  Uint8List nonce,
  Uint8List aad,
  Uint8List plaintext,
) {
  final ct = _chacha20Xor(key, 1, nonce, plaintext);
  final tag = _poly1305AeadTag(key, nonce, aad, ct);
  return (ciphertext: ct, tag: tag);
}

Uint8List? chacha20Poly1305Decrypt(
  Uint8List key,
  Uint8List nonce,
  Uint8List aad,
  Uint8List ciphertext,
  Uint8List tag,
) {
  final expected = _poly1305AeadTag(key, nonce, aad, ciphertext);
  var diff = 0;
  for (var i = 0; i < 16; i++) {
    diff |= expected[i] ^ tag[i];
  }
  if (diff != 0) return null;
  return _chacha20Xor(key, 1, nonce, ciphertext);
}

class SessionCipher {
  SessionCipher(this.key, int epoch) : epoch = epoch & 0xFFFFFFFF;
  final Uint8List key;
  final int epoch;

  Uint8List buildNonce(int direction, int sequence) {
    final n = Uint8List(12);
    final bd = ByteData.sublistView(n);
    bd.setUint32(0, epoch, Endian.little);
    n[4] = direction & 0xFF;
    bd.setUint32(5, sequence & 0xFFFFFFFF, Endian.little);
    return n;
  }
}

class DecodedServerPacket {
  DecodedServerPacket({
    required this.packetType,
    required this.sequence,
    required this.timestampUs,
    this.originTimestampUs = 0,
    this.processingDelayUs = 0,
    this.lowFreq = 0,
    this.highFreq = 0,
    this.durationMs = 0,
    this.hostPort = 0,
    this.discoveryFlags = 0,
    this.hostName = '',
    this.serverNonce,
    this.sessionEpoch = 0,
    this.disconnectReason = 0,
  });

  final int packetType;
  final int sequence;
  final int timestampUs;
  final int originTimestampUs;
  final int processingDelayUs;
  final int lowFreq;
  final int highFreq;
  final int durationMs;
  final int hostPort;
  final int discoveryFlags;
  final String hostName;
  final Uint8List? serverNonce;
  final int sessionEpoch;
  final int disconnectReason;
}

class NxgbCodec {
  int _seq = 1;
  SessionCipher? cipher;

  void resetSession() {
    cipher = null;
  }

  int _nextSeq() {
    final s = _seq;
    _seq = (_seq + 1) & 0xFFFFFFFF;
    if (_seq == 0) _seq = 1;
    return s;
  }

  Uint8List encodeInputState({
    required int buttons,
    required int lx,
    required int ly,
    required int rx,
    required int ry,
    required int lt,
    required int rt,
    required int wheelAngle,
    required int clutch,
    required int gear,
    required int profileMode,
    required int auxFlags,
    required int timestampUs,
  }) {
    final payload = Uint8List(ProtocolConstants.payloadSize);
    final bd = ByteData.sublistView(payload);
    bd.setUint32(0, buttons & 0xFFFFFFFF, Endian.little);
    bd.setInt16(4, lx.clamp(-32768, 32767), Endian.little);
    bd.setInt16(6, ly.clamp(-32768, 32767), Endian.little);
    bd.setInt16(8, rx.clamp(-32768, 32767), Endian.little);
    bd.setInt16(10, ry.clamp(-32768, 32767), Endian.little);
    bd.setUint16(12, lt.clamp(0, 65535), Endian.little);
    bd.setUint16(14, rt.clamp(0, 65535), Endian.little);
    bd.setInt16(16, wheelAngle.clamp(-32768, 32767), Endian.little);
    bd.setUint16(18, clutch.clamp(0, 65535), Endian.little);
    bd.setInt8(20, gear.clamp(-1, 18));
    payload[21] = profileMode & 0xFF;
    bd.setUint16(22, auxFlags & 0xFFFF, Endian.little);
    return _encodeFrame(ProtocolConstants.pktInputState, timestampUs, payload, useCipher: true);
  }

  Uint8List encodePing(int timestampUs, int lastRttUs) {
    final payload = Uint8List(ProtocolConstants.payloadSize);
    final bd = ByteData.sublistView(payload);
    bd.setUint32(0, timestampUs & 0xFFFFFFFF, Endian.little);
    bd.setUint32(4, math.max(0, lastRttUs) & 0xFFFFFFFF, Endian.little);
    return _encodeFrame(ProtocolConstants.pktPing, timestampUs, payload, useCipher: true);
  }

  Uint8List encodeDiscoveryQuery(int timestampUs) {
    final payload = Uint8List(ProtocolConstants.payloadSize);
    ByteData.sublistView(payload).setUint32(0, 0x4E584742, Endian.little);
    return _encodeFrame(ProtocolConstants.pktDiscoveryQuery, timestampUs, payload, useCipher: false);
  }

  Uint8List encodePairRequest(Uint8List clientNonce, int clientIdHash, int timestampUs) {
    final payload = Uint8List(ProtocolConstants.payloadSize);
    payload.setRange(0, 16, clientNonce);
    final bd = ByteData.sublistView(payload);
    bd.setUint32(16, clientIdHash & 0xFFFFFFFF, Endian.little);
    bd.setUint32(20, (clientIdHash >>> 32) & 0xFFFFFFFF, Endian.little);
    return _encodeFrame(ProtocolConstants.pktPairRequest, timestampUs, payload, useCipher: false);
  }

  Uint8List encodePairConfirmAndSetKey(
    String pin,
    Uint8List clientNonce,
    Uint8List serverNonce,
    int epoch,
    int timestampUs,
  ) {
    final key = derivePairingKey(pin, clientNonce, serverNonce);
    final proof = computePairProof(key, 'CLIENT_CONFIRM', clientNonce, serverNonce, epoch);
    final payload = Uint8List(ProtocolConstants.payloadSize);
    payload.setRange(0, 16, proof);
    ByteData.sublistView(payload).setUint32(16, epoch & 0xFFFFFFFF, Endian.little);
    final frame = _encodeFrame(ProtocolConstants.pktPairConfirm, timestampUs, payload, useCipher: false);
    cipher = SessionCipher(key, epoch);
    return frame;
  }

  Uint8List encodeDisconnect(int reason, int timestampUs) {
    final payload = Uint8List(ProtocolConstants.payloadSize);
    payload[0] = reason & 0xFF;
    return _encodeFrame(ProtocolConstants.pktDisconnect, timestampUs, payload, useCipher: true);
  }

  Uint8List _encodeFrame(int pktType, int timestampUs, Uint8List payload, {required bool useCipher}) {
    final seq = _nextSeq();
    final active = useCipher ? cipher : null;
    final encrypted = active != null;
    final verFlags = ((ProtocolConstants.protocolVersion & 0x0F) << 4) |
        (encrypted ? ProtocolConstants.flagEncrypted : 0);

    if (encrypted) {
      final out = Uint8List(ProtocolConstants.encryptedFrameSize);
      final bd = ByteData.sublistView(out);
      bd.setUint16(0, ProtocolConstants.protocolMagic, Endian.little);
      out[2] = verFlags;
      out[3] = pktType & 0xFF;
      bd.setUint32(4, seq, Endian.little);
      bd.setUint32(8, timestampUs & 0xFFFFFFFF, Endian.little);
      bd.setUint32(12, active.epoch, Endian.little);
      final aad = Uint8List.sublistView(out, 0, 16);
      final nonce = active.buildNonce(ProtocolConstants.dirClientToServer, seq);
      final res = chacha20Poly1305Encrypt(active.key, nonce, aad, payload);
      out.setRange(16, 40, res.ciphertext);
      out.setRange(40, 56, res.tag);
      return out;
    }

    final out = Uint8List(ProtocolConstants.plaintextFrameSize);
    final bd = ByteData.sublistView(out);
    bd.setUint16(0, ProtocolConstants.protocolMagic, Endian.little);
    out[2] = verFlags;
    out[3] = pktType & 0xFF;
    bd.setUint32(4, seq, Endian.little);
    bd.setUint32(8, timestampUs & 0xFFFFFFFF, Endian.little);
    out.setRange(12, 36, payload);
    final crc = crc32c(out, 36);
    bd.setUint32(36, crc, Endian.little);
    return out;
  }

  DecodedServerPacket? decodeServerPacket(Uint8List buf) {
    if (buf.length < ProtocolConstants.plaintextFrameSize) return null;
    final bd = ByteData.sublistView(buf);
    final magic = bd.getUint16(0, Endian.little);
    if (magic != ProtocolConstants.protocolMagic) return null;
    if ((buf[2] >> 4) != ProtocolConstants.protocolVersion) return null;

    final flags = buf[2] & 0x0F;
    final pktType = buf[3];
    final seq = bd.getUint32(4, Endian.little);
    final tsUs = bd.getUint32(8, Endian.little);

    late Uint8List payload;
    if ((flags & ProtocolConstants.flagEncrypted) != 0) {
      if (buf.length < ProtocolConstants.encryptedFrameSize) return null;
      final sc = cipher;
      if (sc == null) return null;
      final epoch = bd.getUint32(12, Endian.little);
      if (epoch != sc.epoch) return null;
      final nonce = sc.buildNonce(ProtocolConstants.dirServerToClient, seq);
      final dec = chacha20Poly1305Decrypt(
        sc.key,
        nonce,
        Uint8List.sublistView(buf, 0, 16),
        Uint8List.sublistView(buf, 16, 40),
        Uint8List.sublistView(buf, 40, 56),
      );
      if (dec == null) return null;
      payload = dec;
    } else {
      final expectedCrc = crc32c(buf, 36);
      final actualCrc = bd.getUint32(36, Endian.little);
      if (expectedCrc != actualCrc) return null;
      payload = Uint8List.sublistView(buf, 12, 36);
    }

    final pbd = ByteData.sublistView(payload);
    switch (pktType) {
      case ProtocolConstants.pktPong:
        return DecodedServerPacket(
          packetType: pktType,
          sequence: seq,
          timestampUs: tsUs,
          originTimestampUs: pbd.getUint32(0, Endian.little),
          processingDelayUs: pbd.getUint32(4, Endian.little),
        );
      case ProtocolConstants.pktPairChallenge:
        return DecodedServerPacket(
          packetType: pktType,
          sequence: seq,
          timestampUs: tsUs,
          serverNonce: Uint8List.fromList(payload.sublist(0, 16)),
          sessionEpoch: pbd.getUint32(16, Endian.little),
        );
      case ProtocolConstants.pktRumbleFeedback:
        return DecodedServerPacket(
          packetType: pktType,
          sequence: seq,
          timestampUs: tsUs,
          lowFreq: payload[0],
          highFreq: payload[1],
          durationMs: pbd.getUint16(2, Endian.little),
        );
      case ProtocolConstants.pktDisconnect:
        return DecodedServerPacket(
          packetType: pktType,
          sequence: seq,
          timestampUs: tsUs,
          disconnectReason: payload[0],
        );
      case ProtocolConstants.pktDiscoveryReply:
        final hostName = buf.length > 40
            ? utf8.decode(buf.sublist(40), allowMalformed: true).trim()
            : 'NEXUS-PC';
        return DecodedServerPacket(
          packetType: pktType,
          sequence: seq,
          timestampUs: tsUs,
          hostPort: pbd.getUint16(0, Endian.little),
          discoveryFlags: pbd.getUint16(2, Endian.little),
          hostName: hostName.isEmpty ? 'NEXUS-PC' : hostName,
        );
      default:
        return null;
    }
  }
}

int applySteeringMath({
  required double rawAngleNorm,
  required double deadzone,
  required double sensitivity,
  required double gamma,
  required double prevFiltered,
  required double smoothingAlpha,
}) {
  final norm = rawAngleNorm.clamp(-1.0, 1.0);
  final dz = deadzone.clamp(0.0, 0.25);
  double active;
  if (norm.abs() <= dz) {
    active = 0.0;
  } else {
    final sign = norm < 0 ? -1.0 : 1.0;
    final remapped = (norm.abs() - dz) / math.max(0.05, 1.0 - dz);
    final curved = sign * math.pow(remapped, gamma.clamp(0.25, 4.0)).toDouble();
    active = (curved * sensitivity.clamp(0.25, 2.5)).clamp(-1.0, 1.0);
  }
  final alpha = smoothingAlpha.clamp(0.1, 1.0);
  final filtered = prevFiltered + alpha * (active - prevFiltered);
  return (filtered * 32767.0).round().clamp(-32768, 32767);
}
