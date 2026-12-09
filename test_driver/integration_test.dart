import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_driver/flutter_driver.dart';

const _definedDeviceId = String.fromEnvironment('ARK_EVAL_DEVICE');
const _definedDevicePackage = String.fromEnvironment('ARK_EVAL_PACKAGE');
const _definedResultName = String.fromEnvironment('ARK_EVAL_RESULTS');
const _definedHostResults = String.fromEnvironment('ARK_EVAL_HOST_RESULTS');

String get _deviceId => _definedDeviceId.isNotEmpty
    ? _definedDeviceId
    : (Platform.environment['ARK_EVAL_DEVICE'] ?? '').trim();

// With no explicit serial, let adb select the only attached device.
List<String> get _adbDeviceArguments => [
  if (_deviceId.isNotEmpty) ...['-s', _deviceId],
];
String get _devicePackage => _definedDevicePackage.isNotEmpty
    ? _definedDevicePackage
    : Platform.environment['ARK_EVAL_PACKAGE'] ?? 'org.ark.ark';
String get _resultName => _definedResultName.isNotEmpty
    ? _definedResultName
    : Platform.environment['ARK_EVAL_RESULTS'] ??
          'ark-library-evaluation-results.json';
String get _deviceResults => 'files/$_resultName';
String get _hostResults => _definedHostResults.isNotEmpty
    ? _definedHostResults
    : Platform.environment['ARK_EVAL_HOST_RESULTS'] ??
          'delivery/s26-ultra/ai-review/$_resultName';

Future<void> main() async {
  await _restoreLocalModelIfRequested();
  final driver = await FlutterDriver.connect();
  var requestFinished = false;
  final resultFuture = driver
      .requestData(null, timeout: const Duration(hours: 12))
      .whenComplete(() => requestFinished = true);

  while (!requestFinished) {
    await _pullCheckpoint();
    await Future<void>.delayed(const Duration(seconds: 2));
  }
  await _pullCheckpoint();
  final response = jsonDecode(await resultFuture) as Map<String, dynamic>;
  final data = response['data'];
  if (data is Map<String, dynamic> &&
      data['arkEvaluation'] is Map<String, dynamic>) {
    await _writeHostResult(data['arkEvaluation'] as Map<String, dynamic>);
  }
  await driver.close();
  final succeeded = response['result'] == true || response['result'] == 'true';
  if (!succeeded) {
    stderr.writeln('Integration test failed: $response');
    exitCode = 1;
    return;
  }
}

Future<void> _restoreLocalModelIfRequested() async {
  final sourcePath = Platform.environment['ARK_EVAL_MODEL_SOURCE'];
  if (sourcePath == null || sourcePath.trim().isEmpty) return;

  const expectedSize = 546660344;
  const expectedSha256 =
      'e608953f169aeb1bd7b9155fec2559825e08453fc209b84eda3a781ed0452fd2';
  const deviceModelPath = '/sdcard/Android/data/org.ark.ark/files/ark.task';
  final source = File(sourcePath);
  if (!await source.exists() || await source.length() != expectedSize) {
    throw StateError(
      'The configured local model is missing or has the wrong size.',
    );
  }

  Future<ProcessResult> runAdb(List<String> arguments) async {
    final result = await Process.run('adb', [
      ..._adbDeviceArguments,
      ...arguments,
    ]);
    if (result.exitCode != 0) {
      throw StateError('adb ${arguments.join(' ')} failed: ${result.stderr}');
    }
    return result;
  }

  await runAdb([
    'shell',
    'mkdir',
    '-p',
    '/sdcard/Android/data/org.ark.ark/files',
  ]);
  await runAdb(['push', source.path, deviceModelPath]);
  final checksum = await runAdb(['shell', 'sha256sum', deviceModelPath]);
  if (!(checksum.stdout as String).startsWith(expectedSha256)) {
    throw StateError(
      'The device model checksum does not match the pinned model.',
    );
  }
}

Future<void> _pullCheckpoint() async {
  final result = await Process.run('adb', [
    ..._adbDeviceArguments,
    'exec-out',
    'run-as',
    _devicePackage,
    'cat',
    _deviceResults,
  ]);
  if (result.exitCode != 0 || result.stdout is! String) return;

  final contents = result.stdout as String;
  try {
    jsonDecode(contents);
  } on FormatException {
    return;
  }

  final results = jsonDecode(contents) as Map<String, dynamic>;
  await _writeHostResult(results);
}

Future<void> _writeHostResult(Map<String, dynamic> results) async {
  final output = File(_hostResults);
  await output.parent.create(recursive: true);
  final temporary = File('${output.path}.tmp');
  await temporary.writeAsString(
    '${const JsonEncoder.withIndent('  ').convert(results)}\n',
    flush: true,
  );
  await temporary.rename(output.path);
}
