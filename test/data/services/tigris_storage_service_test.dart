import 'package:flutter_test/flutter_test.dart';
import 'package:vaulta/data/services/tigris_storage_service.dart';

void main() {
  group('TigrisStorageService', () {
    test('buildReceiptKey scopes object keys per user and strips directories', () {
      expect(
        TigrisStorageService.buildReceiptKey('user-123', '/tmp/foo/abc.jpg'),
        'users/user-123/receipts/abc.jpg',
      );
      expect(
        TigrisStorageService.buildReceiptKey('u1', 'receipt.png'),
        'users/u1/receipts/receipt.png',
      );
    });

    test('buildSignedHeaders generates valid AWS4-HMAC-SHA256 headers', () {
      final service = TigrisStorageService(
        accessKey: 'AKIAEXAMPLE',
        secretKey: 'SECRETEXAMPLE',
        endpoint: 'https://t3.storage.dev',
        bucket: 'vaulta',
        region: 'auto',
      );

      final headers = service.buildSignedHeaders(
        method: 'PUT',
        canonicalUri: '/vaulta/users/u1/receipts/r1.jpg',
        payloadHash:
            'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
        timestamp: DateTime.utc(2026, 12, 5, 2, 30, 0),
      );

      expect(headers['x-amz-date'], '20261205T023000Z');
      expect(
        headers['x-amz-content-sha256'],
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
      expect(
        headers['Authorization'],
        startsWith(
          'AWS4-HMAC-SHA256 Credential=AKIAEXAMPLE/20261205/auto/s3/aws4_request, '
          'SignedHeaders=host;x-amz-content-sha256;x-amz-date, Signature=',
        ),
      );
    });
  });
}
