import 'dart:convert';
import 'dart:typed_data';

import 'package:fl_clash/common/exception.dart';
import 'package:fl_clash/common/webdav.dart';
import 'package:fl_clash/models/models.dart';
import 'package:yaml/yaml.dart';

const runtimeYamlPrimaryPath = 'clash-runtime.yaml';
const runtimeYamlLegacyPath = 'clash-runtime-yaml/runtime.yaml';
const runtimeYamlMaxBytes = 10 * 1024 * 1024;
const runtimeYamlManagedProfilePrefKey = 'diy.runtimeYamlManagedProfileId';
const runtimeYamlAutoIntervalPrefKey = 'diy.runtimeYamlAutoDownloadInterval';

enum RuntimeYamlAutoDownloadInterval {
  off(null, 'off', 'Off'),
  h1(Duration(hours: 1), '1h', 'Every 1 hour'),
  h6(Duration(hours: 6), '6h', 'Every 6 hours'),
  h12(Duration(hours: 12), '12h', 'Every 12 hours'),
  h24(Duration(hours: 24), '24h', 'Every 24 hours');

  const RuntimeYamlAutoDownloadInterval(
    this.duration,
    this.storageKey,
    this.label,
  );

  final Duration? duration;
  final String storageKey;
  final String label;

  static RuntimeYamlAutoDownloadInterval fromStorage(String? value) {
    for (final item in values) {
      if (item.storageKey == value) {
        return item;
      }
    }
    return off;
  }
}

/// Enforces ADR-003 credential & HTTPS transport rules before WebDAV transfers.
DAVProps validateWebDavHttpsProps(DAVProps? dav) {
  if (dav == null) {
    throw const MessageException('WebDAV is not configured');
  }
  final parsed = Uri.tryParse(dav.uri.trim());
  if (parsed == null || parsed.scheme.toLowerCase() != 'https') {
    throw const MessageException('WebDAV URL must use HTTPS');
  }
  if (dav.user.trim().isEmpty || dav.password.isEmpty) {
    throw const MessageException('WebDAV username and password are required');
  }
  return dav;
}

String validateRuntimeYamlBytes(Uint8List bytes) {
  if (bytes.isEmpty) {
    throw const MessageException('Runtime YAML is empty');
  }
  if (bytes.length > runtimeYamlMaxBytes) {
    throw const MessageException('Runtime YAML exceeds 10 MiB limit');
  }
  final String text;
  try {
    text = utf8.decode(bytes);
  } catch (_) {
    throw const MessageException('Runtime YAML must be valid UTF-8');
  }
  if (text.trim().isEmpty) {
    throw const MessageException('Runtime YAML is empty');
  }
  try {
    final parsed = loadYaml(text);
    if (parsed is! YamlMap || parsed.isEmpty) {
      throw const MessageException(
        'Runtime YAML root must be a non-empty mapping',
      );
    }
  } on MessageException {
    rethrow;
  } catch (error) {
    throw MessageException('Invalid runtime YAML: $error');
  }
  return text;
}

Future<void> uploadRuntimeYamlToWebDav(
  WebDavTransferClient client,
  String yamlContent,
) async {
  final bytes = Uint8List.fromList(utf8.encode(yamlContent));
  validateRuntimeYamlBytes(bytes);
  await client.putBytes(
    runtimeYamlPrimaryPath,
    bytes,
    contentType: 'text/yaml; charset=utf-8',
  );
}

Future<String> downloadRuntimeYamlFromWebDav(
  WebDavTransferClient client,
) async {
  Uint8List bytes;
  try {
    bytes = await client.getWithMaxBytes(
      runtimeYamlPrimaryPath,
      maxBytes: runtimeYamlMaxBytes,
    );
  } on DAVException catch (error) {
    if (error.statusCode != 404) {
      rethrow;
    }
    bytes = await client.getWithMaxBytes(
      runtimeYamlLegacyPath,
      maxBytes: runtimeYamlMaxBytes,
    );
  }
  return validateRuntimeYamlBytes(bytes);
}
