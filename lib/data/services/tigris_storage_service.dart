import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

/// S3-compatible object storage client for Tigris (`https://t3.storage.dev`)
/// using AWS Signature Version 4 (`AWS4-HMAC-SHA256`).
class TigrisStorageService {
  TigrisStorageService({
    String? accessKey,
    String? secretKey,
    String? endpoint,
    String? bucket,
    String? region,
    HttpClient Function()? httpClientFactory,
  })  : _accessKey = accessKey ??
            const String.fromEnvironment(
              'TIGRIS_ACCESS_KEY',
              defaultValue:
                  'tid_bgqfiLGYJzURtZQWhooDHiGLOGvKSDtoFGIaKxpymNSehsd_aV',
            ),
        _secretKey = secretKey ??
            const String.fromEnvironment(
              'TIGRIS_SECRET_KEY',
              defaultValue:
                  'tsec_1y7KW412+Ag_twXhqlBTcpAcnPGNy-rXxi4vu2hS6nQEbnpZMjSmIxCpx55UA61pc5pYxv',
            ),
        _endpoint = endpoint ??
            const String.fromEnvironment(
              'TIGRIS_ENDPOINT',
              defaultValue: 'https://t3.storage.dev',
            ),
        _bucket = bucket ??
            const String.fromEnvironment(
              'TIGRIS_BUCKET',
              defaultValue: 'vaulta',
            ),
        _region = region ??
            const String.fromEnvironment(
              'TIGRIS_REGION',
              defaultValue: 'auto',
            ),
        _httpClientFactory = httpClientFactory ?? HttpClient.new;

  final String _accessKey;
  final String _secretKey;
  final String _endpoint;
  final String _bucket;
  final String _region;
  final HttpClient Function() _httpClientFactory;

  bool get isConfigured =>
      _accessKey.isNotEmpty &&
      _secretKey.isNotEmpty &&
      _endpoint.isNotEmpty &&
      _bucket.isNotEmpty;

  /// Builds a per-user object key for a receipt file.
  static String buildReceiptKey(String uid, String localPath) {
    final fileName = p.basename(localPath);
    return 'users/$uid/receipts/$fileName';
  }

  /// Uploads [file] to Tigris at [objectKey] inside the configured bucket.
  Future<void> uploadFile({
    required String objectKey,
    required File file,
    String contentType = 'application/octet-stream',
  }) async {
    final bytes = await file.readAsBytes();
    await uploadBytes(
      objectKey: objectKey,
      bytes: bytes,
      contentType: contentType,
    );
  }

  /// Uploads raw [bytes] to Tigris at [objectKey].
  Future<void> uploadBytes({
    required String objectKey,
    required Uint8List bytes,
    String contentType = 'application/octet-stream',
  }) async {
    if (!isConfigured) {
      throw StateError('Tigris storage is not configured.');
    }
    final payloadHash = sha256.convert(bytes).toString();
    final uri = _objectUri(objectKey);
    final headers = buildSignedHeaders(
      method: 'PUT',
      canonicalUri: uri.path,
      payloadHash: payloadHash,
    );

    final client = _httpClientFactory();
    try {
      final req = await client.openUrl('PUT', uri);
      headers.forEach(req.headers.set);
      req.headers.set(HttpHeaders.contentTypeHeader, contentType);
      req.headers.contentLength = bytes.length;
      req.add(bytes);
      final resp = await req.close();
      final body = await utf8.decoder.bind(resp).join();
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw HttpException(
          'Tigris upload failed (${resp.statusCode}): $body',
          uri: uri,
        );
      }
    } finally {
      client.close(force: true);
    }
  }

  /// Downloads [objectKey] to [destinationFile]. Returns `false` if not found.
  Future<bool> downloadFile({
    required String objectKey,
    required File destinationFile,
  }) async {
    if (!isConfigured) return false;
    final payloadHash = sha256.convert(const <int>[]).toString();
    final uri = _objectUri(objectKey);
    final headers = buildSignedHeaders(
      method: 'GET',
      canonicalUri: uri.path,
      payloadHash: payloadHash,
    );

    final client = _httpClientFactory();
    try {
      final req = await client.openUrl('GET', uri);
      headers.forEach(req.headers.set);
      final resp = await req.close();
      if (resp.statusCode == HttpStatus.notFound) {
        await resp.drain<void>();
        return false;
      }
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        final body = await utf8.decoder.bind(resp).join();
        throw HttpException(
          'Tigris download failed (${resp.statusCode}): $body',
          uri: uri,
        );
      }
      await destinationFile.parent.create(recursive: true);
      final tmpFile = File('${destinationFile.path}.tmp');
      final sink = tmpFile.openWrite();
      await resp.pipe(sink);
      if (await tmpFile.exists() && await tmpFile.length() > 0) {
        await tmpFile.rename(destinationFile.path);
        return true;
      }
      return false;
    } finally {
      client.close(force: true);
    }
  }

  /// Deletes [objectKey] from Tigris. Succeeds if already absent (404).
  Future<void> deleteFile({required String objectKey}) async {
    if (!isConfigured) return;
    final payloadHash = sha256.convert(const <int>[]).toString();
    final uri = _objectUri(objectKey);
    final headers = buildSignedHeaders(
      method: 'DELETE',
      canonicalUri: uri.path,
      payloadHash: payloadHash,
    );

    final client = _httpClientFactory();
    try {
      final req = await client.openUrl('DELETE', uri);
      headers.forEach(req.headers.set);
      final resp = await req.close();
      if (resp.statusCode == HttpStatus.notFound) {
        await resp.drain<void>();
        return;
      }
      final body = await utf8.decoder.bind(resp).join();
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw HttpException(
          'Tigris delete failed (${resp.statusCode}): $body',
          uri: uri,
        );
      }
    } finally {
      client.close(force: true);
    }
  }

  Uri _objectUri(String objectKey) {
    final base = Uri.parse(_endpoint);
    final cleanKey = objectKey.startsWith('/') ? objectKey.substring(1) : objectKey;
    final segments = <String>[
      _bucket,
      ...cleanKey.split('/').where((s) => s.isNotEmpty),
    ];
    return base.replace(
      pathSegments: segments,
    );
  }

  /// Builds AWS SigV4 authorization headers for the given request parameters.
  Map<String, String> buildSignedHeaders({
    required String method,
    required String canonicalUri,
    required String payloadHash,
    DateTime? timestamp,
  }) {
    final now = (timestamp ?? DateTime.now()).toUtc();
    final amzDate = _formatAmzDate(now);
    final dateStamp = amzDate.substring(0, 8);
    final host = Uri.parse(_endpoint).authority;

    final canonicalHeaders =
        'host:$host\nx-amz-content-sha256:$payloadHash\nx-amz-date:$amzDate\n';
    const signedHeaders = 'host;x-amz-content-sha256;x-amz-date';
    final canonicalRequest =
        '$method\n$canonicalUri\n\n$canonicalHeaders\n$signedHeaders\n$payloadHash';

    final credentialScope = '$dateStamp/$_region/s3/aws4_request';
    final stringToSign = 'AWS4-HMAC-SHA256\n'
        '$amzDate\n'
        '$credentialScope\n'
        '${sha256.convert(utf8.encode(canonicalRequest))}';

    final kDate = _hmacSha256(utf8.encode('AWS4$_secretKey'), dateStamp);
    final kRegion = _hmacSha256(kDate, _region);
    final kService = _hmacSha256(kRegion, 's3');
    final kSigning = _hmacSha256(kService, 'aws4_request');
    final signature = _hmacSha256Hex(kSigning, stringToSign);

    final authorization = 'AWS4-HMAC-SHA256 '
        'Credential=$_accessKey/$credentialScope, '
        'SignedHeaders=$signedHeaders, '
        'Signature=$signature';

    return {
      'x-amz-date': amzDate,
      'x-amz-content-sha256': payloadHash,
      'Authorization': authorization,
    };
  }

  static String _formatAmzDate(DateTime utc) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${utc.year}${two(utc.month)}${two(utc.day)}T'
        '${two(utc.hour)}${two(utc.minute)}${two(utc.second)}Z';
  }

  static List<int> _hmacSha256(List<int> key, String message) {
    return Hmac(sha256, key).convert(utf8.encode(message)).bytes;
  }

  static String _hmacSha256Hex(List<int> key, String message) {
    return Hmac(sha256, key).convert(utf8.encode(message)).toString();
  }
}
