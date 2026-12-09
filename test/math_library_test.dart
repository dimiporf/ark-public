import 'dart:io';

import 'package:ark/math_library.dart';
import 'package:ark/knowledge_package_catalog.dart';
import 'package:flutter_test/flutter_test.dart';
// Test-only adapter for path_provider's platform interface.
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _TestPathProvider extends PathProviderPlatform {
  _TestPathProvider(this.directory);

  final String directory;

  @override
  Future<String?> getApplicationSupportPath() async => directory;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory supportDirectory;
  late PathProviderPlatform originalPathProvider;
  late MathLibrary library;

  setUp(() async {
    originalPathProvider = PathProviderPlatform.instance;
    supportDirectory = await Directory.systemTemp.createTemp(
      'ark-library-test-',
    );
    PathProviderPlatform.instance = _TestPathProvider(supportDirectory.path);
    library = MathLibrary(
      catalog: LocalPackageCatalog(
        source: const BundledPackageSource(includeDrafts: true),
        supportDirectoryProvider: () async => supportDirectory,
      ),
    );
  });

  tearDown(() async {
    PathProviderPlatform.instance = originalPathProvider;
    if (await supportDirectory.exists()) {
      await supportDirectory.delete(recursive: true);
    }
  });

  test(
    'installs, retrieves a matching passage, and removes the module',
    () async {
      expect(await library.isInstalled(), isFalse);

      await library.install();

      expect(await library.isInstalled(), isTrue);
      final hit = await library.retrieve(
        'How do I read a scale drawing blueprint?',
      );
      expect(hit, isNotNull);
      expect(hit!.title, isNotEmpty);
      expect(await library.retrieve('a completely unrelated query'), isNull);

      await library.remove();

      expect(await library.isInstalled(), isFalse);
      expect(await library.retrieve('scale drawing'), isNull);
    },
  );
}
