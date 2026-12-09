import 'dart:convert';

import 'knowledge_package_catalog.dart';

class MathHit {
  const MathHit({
    required this.title,
    required this.text,
    required this.source,
    required this.reviewedAt,
    this.diagram = '',
  });

  final String title;
  final String text;
  final String source;
  final String reviewedAt;
  final String diagram;

  factory MathHit.fromJson(Map<String, dynamic> item) {
    return MathHit(
      title: item['title'] as String,
      text: item['text'] as String,
      source: item['source'] as String,
      reviewedAt: item['reviewedAt'] as String,
      diagram: item['diagram'] as String? ?? '',
    );
  }
}

/// Retrieves mathematics references only from the installed package copy.
class MathLibrary {
  const MathLibrary({this._catalog = const LocalPackageCatalog()});

  static const moduleId = 'ark.math.en';

  final LocalPackageCatalog _catalog;

  Future<bool> isInstalled() => _catalog.isInstalled(moduleId);

  Future<void> install() => _catalog.install(moduleId);

  Future<void> remove() => _catalog.remove(moduleId);

  static String _normalize(String value) => value.toLowerCase();

  Future<MathHit?> retrieve(String question) async {
    final documents = await _catalog.loadInstalled(moduleId);
    if (documents.isEmpty) return null;

    final passages = _decodePassages(documents.single);
    final normalizedQuestion = _normalize(question);
    MathHit? bestHit;
    var bestScore = 0;

    for (final passage in passages) {
      final matchingTerms = (passage['terms'] as List).cast<String>().where((
        term,
      ) {
        final normalizedTerm = RegExp.escape(_normalize(term));
        final expression = RegExp(
          '(?:^|[^a-z0-9])$normalizedTerm(?:\$|[^a-z0-9])',
        );
        return expression.hasMatch(normalizedQuestion);
      });
      final score = matchingTerms.length;

      if (score > bestScore) {
        bestScore = score;
        bestHit = MathHit.fromJson(passage);
      }
    }

    return bestHit;
  }

  List<Map<String, dynamic>> _decodePassages(String rawJson) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic> ||
        decoded['id'] != moduleId ||
        decoded['version'] != 2 ||
        decoded['passages'] is! List) {
      throw const FormatException('Unsupported mathematics package.');
    }
    return (decoded['passages'] as List)
        .whereType<Map<String, dynamic>>()
        .toList(growable: false);
  }
}
