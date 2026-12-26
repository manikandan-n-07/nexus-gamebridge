import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus_gamebridge/main.dart';
import 'package:nexus_gamebridge/models/controller_models.dart';
import 'package:nexus_gamebridge/protocol/nxgb_protocol.dart';
import 'package:nexus_gamebridge/services/input_engine.dart';
import 'package:nexus_gamebridge/services/transport_service.dart';

Uint8List _hexToBytes(String hex) {
  final clean = hex.replaceAll(' ', '');
  return Uint8List.fromList([
    for (var i = 0; i < clean.length; i += 2) int.parse(clean.substring(i, i + 2), radix: 16),
  ]);
}

void main() {
  test('NXGB v1 CRC32C and RFC 8439 ChaCha20-Poly1305 vectors match', () {
    expect(crc32c(Uint8List.fromList('123456789'.codeUnits)), 0xE3069283);

    final key = Uint8List.fromList(List.generate(32, (i) => 0x80 + i));
    final nonce = _hexToBytes('070000004041424344454647');
    final aad = _hexToBytes('50515253c0c1c2c3c4c5c6c7');
    final pt = Uint8List.fromList(
      "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it."
          .codeUnits,
    );
    final expectedCt = _hexToBytes(
      'd31a8d34648e60db7b86afbc53ef7ec2a4aded51296e08fea9e2b5a736ee62d6'
      '3dbea45e8ca9671282fafb69da92728b1a71de0a9e060b2905d6a5b67ecd3b36'
      '92ddbd7f2d778b8c9803aee328091b58fab324e4fad675945585808b4831d7bc'
      '3ff4def08e4b7a9de576d26586cec64b6116',
    );
    final expectedTag = _hexToBytes('1ae10b594f09e26a7e902ecbd0600691');

    final res = chacha20Poly1305Encrypt(key, nonce, aad, pt);
    expect(res.ciphertext, expectedCt);
    expect(res.tag, expectedTag);
    expect(chacha20Poly1305Decrypt(key, nonce, aad, res.ciphertext, res.tag), pt);
    expect(chacha20Poly1305Decrypt(key, nonce, aad, res.ciphertext, Uint8List(16)), isNull);
  });

  test('NxgbCodec encodes 40-byte plaintext and 56-byte encrypted frames cleanly', () {
    final codec = NxgbCodec();
    final plain = codec.encodeInputState(
      buttons: ProtocolConstants.btnCrossA | ProtocolConstants.btnSimBlinkerLeft,
      lx: 0,
      ly: 0,
      rx: 0,
      ry: 0,
      lt: 0,
      rt: 65535,
      wheelAngle: 12000,
      clutch: 0,
      gear: 3,
      profileMode: ProfileMode.truckSimulator.code,
      auxFlags: ProtocolConstants.auxEngineRunning,
      timestampUs: 123456,
    );
    expect(plain.length, 40);
    expect(plain[0], 0x58);
    expect(plain[1], 0x4E);
    expect(plain[3], ProtocolConstants.pktInputState);

    codec.cipher = SessionCipher(Uint8List.fromList(List.filled(32, 7)), 5);
    final enc = codec.encodePing(777, 100);
    expect(enc.length, 56);
    expect(enc[2] & ProtocolConstants.flagEncrypted, ProtocolConstants.flagEncrypted);
  });

  test('TransportService connect actions handle invalid or offline targets without crashing', () async {
    final input = ControllerInputEngine();
    final transport = TransportService(inputEngine: input);

    await transport.connectWifiUdp('');
    expect(transport.telemetry.value.connectionMode, ConnectionMode.disconnected);

    await transport.connectWifiUdp('not valid ip !!!');
    expect(transport.telemetry.value.connectionMode, ConnectionMode.disconnected);

    await transport.connectUsbWired(port: 1);
    expect(transport.telemetry.value.connectionMode, ConnectionMode.disconnected);

    transport.dispose();
    input.dispose();
  });

  test('TransportService streams live UDP frames to a local PC listener', () async {
    final server = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    final packets = <Uint8List>[];
    final sub = server.listen((event) {
      if (event == RawSocketEvent.read) {
        final dg = server.receive();
        if (dg != null) packets.add(dg.data);
      }
    });

    final input = ControllerInputEngine();
    final transport = TransportService(inputEngine: input);
    await transport.connectWifiUdp('127.0.0.1', port: server.port, pin: '');
    await Future<void>.delayed(const Duration(milliseconds: 120));

    expect(packets.length, greaterThanOrEqualTo(3));
    expect(packets.first.length, 40);

    await transport.disconnect();
    await sub.cancel();
    server.close();
    transport.dispose();
    input.dispose();
  });

  test('ControllerInputEngine dispatches urgent input callbacks for gears, blinkers, and steering', () {
    final engine = ControllerInputEngine();
    final events = <bool>[];
    engine.onUrgentInput = ({bool force = false}) => events.add(force);

    engine.setButtonBit(ProtocolConstants.btnSimGearUp, true);
    engine.setButtonBit(ProtocolConstants.btnSimBlinkerLeft, true);
    engine.setViewKeyPressed(4, true);
    final codec = NxgbCodec();
    final frame = engine.sampleAndEncode(codec, 100);
    // auxFlags low+high bytes sit at payload bytes 22..23 (frame bytes 34..35)
    final auxLe = frame[34] | (frame[35] << 8);
    expect((auxLe >> 8) & 0x0F, 4);

    engine.setViewKeyPressed(4, false);
    final frameAfter = engine.sampleAndEncode(codec, 200);
    final auxAfterLe = frameAfter[34] | (frameAfter[35] << 8);
    expect((auxAfterLe >> 8) & 0x0F, 0);

    engine.setSteeringWheelTouch(true, 18.0);
    engine.setSteeringWheelTouch(false, 0.0);

    expect(events, [true, true, true, true, false, true]);
    engine.dispose();
  });

  testWidgets('Black & white Truck Simulator UI fits cleanly without overflow on small and landscape screens',
      (WidgetTester tester) async {
    for (final size in const [Size(800, 360), Size(640, 360), Size(320, 568)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      final input = ControllerInputEngine();
      final transport = TransportService(inputEngine: input);
      await tester.pumpWidget(
        NexusGameBridgeApp(key: ValueKey(size), inputEngine: input, transport: transport),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('MENU'), findsOneWidget);
      expect(find.text('GAS'), findsWidgets);
      expect(find.text('BRAKE'), findsOneWidget);
      expect(find.text('GEAR +'), findsOneWidget);
      expect(find.text('SHIFT'), findsOneWidget);
      expect(find.text('GEAR -'), findsOneWidget);
      expect(find.text('CTRL'), findsOneWidget);
      expect(find.text('HAZ'), findsOneWidget);
      expect(find.text('TRLR'), findsOneWidget);
      expect(find.text('VIEWS'), findsOneWidget);
      expect(find.text('H-GATE'), findsOneWidget);
      for (var v = 1; v <= 9; v++) {
        expect(find.text('$v'), findsOneWidget);
      }

      await tester.tap(find.text('VIEWS'));
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.text('VIEW KEYS 1 - 9'), findsOneWidget);
      await tester.tap(find.text('CLOSE'));
      await tester.pump(const Duration(milliseconds: 20));

      await tester.tap(find.text('H-GATE'));
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.text('H-SHIFTER'), findsOneWidget);
      await tester.tap(find.text('CLOSE'));
      await tester.pump(const Duration(milliseconds: 20));

      await tester.tap(find.text('STEER:WHEEL'));
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.text('STEER:ARROWS'), findsOneWidget);
      expect(find.text('LEFT'), findsOneWidget);
      expect(find.text('RIGHT'), findsOneWidget);

      await tester.tap(find.text('STEER:ARROWS'));
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.text('STEER:SLIDER'), findsOneWidget);

      await tester.tap(find.text('STEER:SLIDER'));
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.text('STEER:WHEEL'), findsOneWidget);

      await tester.tap(find.text('MENU'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('CONNECT WI-FI'), findsOneWidget);
      expect(find.text('CONNECT USB WIRED (ADB)'), findsOneWidget);

      await tester.tap(find.text('CONNECT WI-FI'));
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull);

      await transport.disconnect();
      transport.dispose();
      input.dispose();
      await tester.pump();
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    }
  });
}
