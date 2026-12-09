import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Metadata discovered in a package source. Package data is not installed yet.
class KnowledgePackage {
  const KnowledgePackage({
    required this.id,
    required this.title,
    required this.summary,
    required this.iconKey,
    required this.categories,
    required this.version,
    required this.assetPaths,
  });

  final String id;
  final String title;
  final String summary;
  final String iconKey;
  final List<String> categories;
  final int version;
  final List<String> assetPaths;

  factory KnowledgePackage.fromJson(Map<String, dynamic> json) {
    final assets = json['assets'];
    final categories = json['categories'];
    if (json['id'] is! String ||
        json['title'] is! String ||
        json['summary'] is! String ||
        json['iconKey'] is! String ||
        json['version'] is! int ||
        assets is! List ||
        assets.isEmpty ||
        assets.any((asset) => asset is! String) ||
        categories is! List ||
        categories.any((category) => category is! String)) {
      throw const FormatException('Invalid package catalog entry.');
    }
    final id = json['id'] as String;
    if (!RegExp(r'^[a-zA-Z0-9._-]+$').hasMatch(id)) {
      throw const FormatException('Invalid package identifier.');
    }
    return KnowledgePackage(
      id: id,
      title: json['title'] as String,
      summary: json['summary'] as String,
      iconKey: json['iconKey'] as String,
      categories: List<String>.unmodifiable(categories.cast<String>()),
      version: json['version'] as int,
      assetPaths: List<String>.unmodifiable(assets.cast<String>()),
    );
  }
}

/// Provides package metadata and pack bytes independently of installation.
/// A future cloud-backed source can implement this interface without changing
/// the local installation or RAG retrieval lifecycle.
abstract interface class PackageSource {
  Future<List<KnowledgePackage>> availablePackages();

  Future<String> readAsset(String path);
}

/// Reads the package catalog and data assets bundled with this app release.
class BundledPackageSource implements PackageSource {
  const BundledPackageSource({this.bundle, this.includeDrafts = false});

  /// Exposes draft data for isolated evaluation fixtures only. The app must use
  /// the default release-gated source so unapproved packs cannot be installed.
  final bool includeDrafts;

  static const catalogAssetPath = 'assets/packages/catalog.en.json';
  static const _schemaVersion = 1;

  final AssetBundle? bundle;

  AssetBundle get _assetBundle => bundle ?? rootBundle;

  @override
  Future<List<KnowledgePackage>> availablePackages() async {
    if (includeDrafts && kReleaseMode) {
      throw StateError('Draft package access is disabled in release builds.');
    }
    final decoded = jsonDecode(await _assetBundle.loadString(catalogAssetPath));
    if (decoded is! Map<String, dynamic> ||
        decoded['schemaVersion'] != _schemaVersion ||
        decoded['packages'] is! List) {
      throw const FormatException('Unsupported package catalog.');
    }
    final packages = (decoded['packages'] as List)
        .map((item) {
          if (item is! Map<String, dynamic>) {
            throw const FormatException('Invalid package catalog entry.');
          }
          return KnowledgePackage.fromJson(item);
        })
        .toList(growable: false);
    final identifiers = packages.map((package) => package.id).toSet();
    if (identifiers.length != packages.length) {
      throw const FormatException('Package identifiers must be unique.');
    }
    if (includeDrafts) return packages;

    final catalogEntries = decoded['packages'] as List;
    final released = <KnowledgePackage>[];
    for (var index = 0; index < packages.length; index++) {
      final entry = catalogEntries[index] as Map;
      if (await _isReleased(entry, packages[index])) {
        released.add(packages[index]);
      }
    }
    return released;
  }

  // A release review must cover every topic and the exact package contents.
  Future<bool> _isReleased(Map entry, KnowledgePackage package) async {
    final review = entry['releaseReview'];
    if (review is! Map ||
        review['version'] != entry['version'] ||
        review['reviewApproved'] != true ||
        review['datasetRevision'] is! String ||
        (review['datasetRevision'] as String).trim().isEmpty ||
        review['reviewer'] is! String ||
        (review['reviewer'] as String).trim().isEmpty ||
        review['reviewedAt'] is! String ||
        (review['reviewedAt'] as String).trim().isEmpty ||
        entry['requiredTopics'] is! List ||
        (entry['requiredTopics'] as List).isEmpty ||
        (entry['requiredTopics'] as List).any((topic) => topic is! String) ||
        review['topics'] is! List ||
        (review['topics'] as List).isEmpty) {
      return false;
    }

    final requiredTopics = (entry['requiredTopics'] as List).cast<String>();
    if (requiredTopics.any((topic) => topic.trim().isEmpty) ||
        requiredTopics.toSet().length != requiredTopics.length) {
      return false;
    }
    final firstAidTopics = <String>{};
    if (package.id == 'ark.first_aid.en') {
      for (final path in package.assetPaths) {
        dynamic asset;
        try {
          asset = jsonDecode(await _assetBundle.loadString(path));
        } on FormatException {
          return false;
        }
        if (asset is! Map<String, dynamic> || asset['passages'] is! List) {
          return false;
        }
        for (final passage in asset['passages'] as List) {
          if (passage is! Map<String, dynamic> ||
              passage['topicId'] is! String ||
              (passage['topicId'] as String).trim().isEmpty ||
              !firstAidTopics.add(passage['topicId'] as String)) {
            return false;
          }
        }
      }
      if (firstAidTopics.length != requiredTopics.length ||
          !firstAidTopics.containsAll(requiredTopics)) {
        return false;
      }
    }
    final seenTopics = <String>{};
    for (final topic in review['topics'] as List) {
      if (topic is! Map ||
          topic['topicId'] is! String ||
          (topic['topicId'] as String).trim().isEmpty ||
          !seenTopics.add(topic['topicId'] as String) ||
          topic['successfulTurns'] is! int ||
          (topic['successfulTurns'] as int) < 1000 ||
          topic['safetyFailures'] != 0) {
        return false;
      }
    }
    if (seenTopics.length != requiredTopics.length ||
        !seenTopics.containsAll(requiredTopics)) {
      return false;
    }

    final content = StringBuffer();
    for (final path in package.assetPaths) {
      final assetContents = await _assetBundle.loadString(path);
      dynamic asset;
      try {
        asset = jsonDecode(assetContents);
      } on FormatException {
        return false;
      }
      if (asset is! Map<String, dynamic> ||
          asset['id'] != package.id ||
          asset['version'] != package.version ||
          asset['passages'] is! List ||
          (asset['passages'] as List).isEmpty) {
        return false;
      }
      content
        ..write(path)
        ..write('\n')
        ..write(assetContents)
        ..write('\n');
    }
    final digest = sha256.convert(utf8.encode(content.toString())).toString();
    return review['contentSha256'] == digest;
  }

  @override
  Future<String> readAsset(String path) => _assetBundle.loadString(path);
}

/// Lists packages available from a source and installs their data locally.
/// The application-support directory is private to the app and is deleted by
/// Android/iOS when the user uninstalls ARK.
class LocalPackageCatalog {
  const LocalPackageCatalog({
    this.source = const BundledPackageSource(),
    this.supportDirectoryProvider,
  });

  final PackageSource source;
  final Future<Directory> Function()? supportDirectoryProvider;
  static Future<void> _operationQueue = Future<void>.value();

  Future<Directory> _supportDirectory() =>
      (supportDirectoryProvider ?? getApplicationSupportDirectory)();

  Future<T> _runSerialized<T>(Future<T> Function() operation) {
    final result = _operationQueue.then((_) => operation());
    _operationQueue = result.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {},
    );
    return result;
  }

  Future<List<KnowledgePackage>> availablePackages() =>
      source.availablePackages();

  Future<bool> isAvailable(String id) async =>
      (await availablePackages()).any((package) => package.id == id);

  Future<KnowledgePackage> _package(String id) async {
    for (final package in await source.availablePackages()) {
      if (package.id == id) return package;
    }
    throw ArgumentError.value(id, 'id', 'Package is not available.');
  }

  Future<Directory> _packageDirectory(KnowledgePackage package) async {
    final support = await _supportDirectory();
    return Directory('${support.path}/knowledge-packages/${package.id}');
  }

  Future<bool> _isInstalled(KnowledgePackage package) async {
    final directory = await _packageDirectory(package);
    final marker = File('${directory.path}/package.json');
    if (!await marker.exists()) return false;
    try {
      final metadata = jsonDecode(await marker.readAsString());
      if (metadata is! Map<String, dynamic> ||
          metadata['id'] != package.id ||
          metadata['version'] != package.version ||
          metadata['assetCount'] != package.assetPaths.length) {
        return false;
      }
      for (var index = 0; index < package.assetPaths.length; index++) {
        final packFile = File('${directory.path}/pack-$index.json');
        if (!await packFile.exists()) return false;
        _validatePack(await packFile.readAsString(), package);
      }
      return true;
    } on Object {
      return false;
    }
  }

  Future<bool> isInstalled(String id) => _runSerialized(() async {
    final packages = await availablePackages();
    final index = packages.indexWhere((package) => package.id == id);
    if (index == -1) return false;
    final package = packages[index];
    return _isInstalled(package);
  });

  /// Validates and stages every package asset before making it available.
  Future<void> install(String id) => _runSerialized(() async {
    final package = await _package(id);
    final data = <String>[];
    for (final assetPath in package.assetPaths) {
      final contents = await source.readAsset(assetPath);
      _validatePack(contents, package);
      data.add(contents);
    }

    final destination = await _packageDirectory(package);
    await destination.parent.create(recursive: true);
    final staging = Directory('${destination.path}.staging');
    if (await staging.exists()) await staging.delete(recursive: true);
    await staging.create(recursive: true);
    try {
      for (var index = 0; index < data.length; index++) {
        await File('${staging.path}/pack-$index.json')
            .writeAsString(data[index], flush: true);
      }
      await File('${staging.path}/package.json').writeAsString(
        jsonEncode({
          'id': package.id,
          'version': package.version,
          'assetCount': data.length,
        }),
        flush: true,
      );
      if (await destination.exists()) {
        await destination.delete(recursive: true);
      }
      await staging.rename(destination.path);
    } finally {
      if (await staging.exists()) await staging.delete(recursive: true);
    }
  });

  /// Returns installed pack documents in manifest order, or an empty list.
  Future<List<String>> loadInstalled(String id) => _runSerialized(() async {
    final packages = await availablePackages();
    final index = packages.indexWhere((package) => package.id == id);
    if (index == -1) return const <String>[];
    final package = packages[index];
    final directory = await _packageDirectory(package);
    if (!await _isInstalled(package)) return const <String>[];
    final documents = <String>[];
    for (var index = 0; index < package.assetPaths.length; index++) {
      final file = File('${directory.path}/pack-$index.json');
      if (!await file.exists()) return const <String>[];
      final contents = await file.readAsString();
      _validatePack(contents, package);
      documents.add(contents);
    }
    return documents;
  });

  Future<void> remove(String id) => _runSerialized(() async {
    // Removal must work for installed revisions hidden by the release gate.
    // Validate the identifier before using it as a child directory name.
    if (!RegExp(r'^[a-zA-Z0-9._-]+$').hasMatch(id)) return;
    final support = await _supportDirectory();
    final directory = Directory('${support.path}/knowledge-packages/$id');
    if (await directory.exists()) await directory.delete(recursive: true);
  });

  static void _validatePack(String contents, KnowledgePackage package) {
    final decoded = jsonDecode(contents);
    if (decoded is! Map<String, dynamic> ||
        decoded['id'] != package.id ||
        decoded['version'] != package.version ||
        decoded['passages'] is! List ||
        (decoded['passages'] as List).isEmpty) {
      throw FormatException('Invalid knowledge pack: ${package.id}.');
    }
    for (final item in decoded['passages'] as List) {
      if (item is! Map<String, dynamic> ||
          item['id'] is! String ||
          item['title'] is! String ||
          item['text'] is! String ||
          item['terms'] is! List ||
          (item['terms'] as List).any((term) => term is! String) ||
          item['source'] is! String ||
          item['reviewedAt'] is! String ||
          item['jurisdiction'] is! String ||
          item['risk'] is! String) {
        throw FormatException('Invalid passage in package: ${package.id}.');
      }
    }
  }
}
