import 'dart:io';
import 'dart:typed_data';

import 'package:coco/mobile/mobile_local_store.dart';
import 'package:coco/mobile/mobile_pairing.dart';
import 'package:coco/mobile/mobile_sync_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sembast/sembast_io.dart';

void main() {
  test(
    'native pairing separates origin, eight-character code and QR secret',
    () {
      const host = 'https://coco.test:9443';
      final manual = MobilePairing.parse('$host/', 'abcd2345');
      expect(manual.origin, host);
      expect(manual.secret, 'ABCD2345');
      final secret = 'Ab_-' * 10 + 'abc';
      final qr = MobilePairing.parse('$host/#pair=$secret', '');
      expect(qr.origin, host);
      expect(qr.secret, secret);
      for (final input in [
        'http://coco.test',
        'file:///tmp',
        '$host?pair=123',
        '$host/subpath',
        'https://user@coco.test',
        '$host/#pair=short',
        '$host/#other',
      ]) {
        expect(
          () => MobilePairing.parse(input, 'ABCD2345'),
          throwsFormatException,
        );
      }
      expect(() => MobilePairing.parse(host, 'abcd'), throwsFormatException);
    },
  );

  test(
    'native offline journal and image survive closing and reopening the file',
    () async {
      final dir = await Directory.systemTemp.createTemp('coco-native-test-');
      addTearDown(() => dir.delete(recursive: true));
      Future<MobileLocalStore> open() async => MobileLocalStore.forTesting(
        await databaseFactoryIo.openDatabase('${dir.path}/mobile.db'),
      );
      final store = await open();
      final controller = MobileSyncController.forTesting(store, baseUrl: '');
      await controller.initialize();
      expect(controller.connection, MobileConnectionState.pairedOffline);
      expect(controller.localOnly, isTrue);
      expect(controller.hasDesktop, isFalse);
      final bytes = Uint8List.fromList([1, 2, 3, 4, 255]);
      final hash = await controller.saveAsset(bytes);
      await controller.upsert('journal', {
        'imageAssets': [hash],
        'title': '离线',
      });
      controller.dispose();
      await store.db.close();

      final reopened = await open();
      addTearDown(reopened.db.close);
      final second = MobileSyncController.forTesting(reopened, baseUrl: '');
      addTearDown(second.dispose);
      await second.initialize();
      expect(second.localOnly, isTrue);
      expect(await reopened.assetBytes(hash), bytes);
      expect((await reopened.pendingAssets()).single['bytes'], bytes);
      expect((await reopened.pendingMutations()).single['entity'], 'journal');
      await second.forgetDevice();
      expect(second.connection, MobileConnectionState.unpaired);
      expect(await reopened.localOnly, isFalse);
      expect(await reopened.assetBytes(hash), bytes);
      await reopened.savePairing(
        token: 'token',
        deviceId: 'id',
        revision: 0,
        serverOrigin: 'https://coco.test',
      );
      expect(await reopened.serverOrigin, 'https://coco.test');
      await second.pair('ABCD2345', origin: 'https://different.test');
      expect(await reopened.serverOrigin, 'https://coco.test');
      expect(await reopened.token, 'token');
    },
  );
}
