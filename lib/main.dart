import 'dart:convert';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'first_aid_library.dart';
import 'knowledge_package_catalog.dart';
import 'widgets/deletion_confirmation.dart';
import 'models/conversation.dart';
import 'models/context_aware_generation.dart';
import 'models/clinical_review_status.dart';
import 'models/emergency_answer_guard.dart';
import 'math_library.dart';
import 'widgets/clinical_review_warning.dart';
import 'widgets/startup_screen.dart';

void main() => runApp(const ArkApp());

class ArkApp extends StatelessWidget {
  const ArkApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'ARK',
    debugShowCheckedModeBanner: false,
    themeMode: ThemeMode.system,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff195748)),
      scaffoldBackgroundColor: const Color(0xfff7f7f1),
    ),
    darkTheme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xff78b69c),
        brightness: Brightness.dark,
      ),
    ),
    home: const ArkChat(),
  );
}

class ArkChat extends StatefulWidget {
  const ArkChat({super.key});
  @override
  State<ArkChat> createState() => _ArkChatState();
}

class _ArkChatState extends State<ArkChat> with WidgetsBindingObserver {
  static const _engineChannel = MethodChannel('org.ark.mvp/engine');
  static const _statusChannel = EventChannel('org.ark.mvp/engine/status');
  static const _threadStorageKey = 'ark.threads';
  static const _setupStorageKey = 'ark.setup';
  static const _maximumThreadCount = 5;

  final _library = MathLibrary(catalog: _releaseCatalog);
  final _firstAidLibrary = FirstAidLibrary(
    catalog: _releaseCatalog,
    includeBasicDemo: kDebugMode,
  );
  static const _releaseCatalog = LocalPackageCatalog(
    source: BundledPackageSource(),
  );
  final _knowledgePackages = _releaseCatalog;
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();
  late SharedPreferences prefs;
  List<ConversationThread> _history = [];
  ConversationThread? _activeThread;
  bool _isLoading = true;
  ArkStartupStage _startupStage = ArkStartupStage.conversations;
  Completer<void>? _startupPause;
  int _modelReleaseCount = 0;
  bool _isSetup = true;
  bool _startedInLibrary = true;
  bool _libraryOpenedFromChat = false;
  bool _isMathInstalled = false;
  List<KnowledgePackage> _availablePackages = const [];
  final Map<String, bool> _installedPackages = {};
  final Set<String> _installingPackageIds = {};
  bool _isBusy = false;
  bool _isModelReady = false;
  bool _isModelLoading = false;
  bool _isPreparing = false;
  bool _isThinking = false;
  String _progress = 'Loading the offline model…';
  StreamSubscription<dynamic>? _statusSubscription;
  String? _errorMessage;

  ConversationThread get _active =>
      _activeThread ??= ConversationThread.create();
  List<ConversationMessage> get _messages => _active.messages;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _statusSubscription = _statusChannel.receiveBroadcastStream().listen((
      event,
    ) {
      if (!mounted || event is! String) return;
      setState(() {
        _progress = switch (event) {
          'loading' => 'Loading the offline model…',
          'ready' => 'Offline model ready',
          'generating' => 'Thinking through your question…',
          'idle' => 'Ready',
          'error' => 'Could not load the offline model',
          _ => event,
        };
        _isModelLoading = event == 'loading';
        if (event == 'generating') _isThinking = true;
        if (event == 'idle' || event == 'error' || event == 'ready') {
          _isThinking = false;
        }
        if (event == 'ready') _isModelReady = true;
        if (event == 'error') _isModelReady = false;
      });
    }, onError: (_) {});
    _restore();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      if (_isLoading) _startupPause ??= Completer<void>();
      _modelReleaseCount++;
      _isModelReady = false;
      _engineChannel.invokeMethod<void>('release').catchError((_) {});
    } else if (state == AppLifecycleState.resumed) {
      _startupPause?.complete();
      _startupPause = null;
      if (!_isLoading && !_isSetup) _prepareModel();
    }
  }

  Future<void> _prepareModel() async {
    if (_isPreparing) return;
    _isPreparing = true;
    final releaseCount = _modelReleaseCount;
    if (mounted) {
      setState(() {
        _isModelLoading = true;
        _progress = 'Loading the offline model…';
      });
    }
    try {
      final installed = await _engineChannel.invokeMethod<bool>('isReady');
      if (!mounted || releaseCount != _modelReleaseCount) return;
      if (installed == true) {
        await _engineChannel.invokeMethod<void>('prepare');
        if (mounted && releaseCount == _modelReleaseCount) {
          setState(() {
            _isModelReady = true;
            _progress = 'Offline model ready';
          });
        }
      } else {
        setState(() {
          _isModelReady = false;
          _isModelLoading = false;
          _progress = 'Offline model file not found';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isModelReady = false;
          _isModelLoading = false;
          _progress = 'Could not load the offline model';
        });
      }
    } finally {
      _isPreparing = false;
      if (mounted) setState(() => _isModelLoading = false);
    }
  }

  Future<void> _restore() async {
    try {
      prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      final decoded = jsonDecode(prefs.getString(_threadStorageKey) ?? '[]');
      if (decoded is! List) {
        throw const FormatException('Saved conversations must be a list.');
      }

      _history = [];
      for (final item in decoded) {
        if (item is Map<String, dynamic>) {
          try {
            _history.add(ConversationThread.fromJson(item));
          } on FormatException {
            // Preserve valid threads when one stored thread is malformed.
          }
        }
      }
      _history = _history.take(_maximumThreadCount).toList();
      _activeThread = _history.isEmpty
          ? ConversationThread.create()
          : _history.first;
      _isSetup = !(prefs.getBool(_setupStorageKey) ?? false);
      _startedInLibrary = _isSetup;
      final pending = prefs.getString('ark.pendingQuestion');
      if (pending != null && pending.isNotEmpty) {
        final last = _messages.isEmpty ? null : _messages.last;
        if (last == null || !last.isFromUser || last.body != pending) {
          _messages.add(
            ConversationMessage(author: MessageAuthor.user, body: pending),
          );
          await _save();
        }
        if (!mounted) return;
        _inputController.text = pending;
        _errorMessage = 'An earlier answer was interrupted. Review the saved question and tap Send to retry.';
        await prefs.remove('ark.pendingQuestion');
      }
      if (!mounted) return;
      setState(() => _startupStage = ArkStartupStage.library);
      await _refreshKnowledgePackages();
      if (!mounted) return;
      setState(() => _startupStage = ArkStartupStage.model);
      while (mounted) {
        final pause = _startupPause;
        if (pause != null) {
          await pause.future;
          if (!mounted) return;
        }
        final releaseCount = _modelReleaseCount;
        await _prepareModel();
        if (releaseCount == _modelReleaseCount) break;
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'Could not open local storage: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
        _scrollToLatestMessage();
      }
    }
  }

  Future<void> _refreshKnowledgePackages() async {
    final packages = await _knowledgePackages.availablePackages();
    final installed = <String, bool>{};
    for (final package in packages) {
      installed[package.id] = await _knowledgePackages.isInstalled(package.id);
    }
    _availablePackages = packages;
    _installedPackages
      ..clear()
      ..addAll(installed);
    _isMathInstalled = installed[MathLibrary.moduleId] ?? false;
  }

  KnowledgePackage? _packageForLibraryIndex(int index) {
    final category = switch (index) {
      0 => 'mathematics',
      1 => 'first_aid',
      2 => 'water',
      3 => 'food',
      5 => 'shelter',
      8 => 'navigation',
      9 => 'communications',
      _ => null,
    };
    if (category == null) return null;
    for (final package in _availablePackages) {
      if (package.categories.contains(category)) return package;
    }
    return null;
  }

  Future<void> _manageKnowledgePackage(
    KnowledgePackage package, {
    Offset? holdPosition,
  }) async {
    if (_isBusy) return;
    final installed = _installedPackages[package.id] ?? false;
    if (installed != (holdPosition != null)) return;
    final action = installed ? 'Remove' : 'Install';
    final shouldContinue = holdPosition != null
        ? await confirmDeletion(
            context: context,
            position: holdPosition,
            title: 'Remove ${package.title}?',
            description: 'This removes the offline copy. You can install it again while it is available locally.',
            action: 'Remove',
          )
        : await showDialog<bool>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              title: Text('$action ${package.title}?'),
              content: Text(
                '${package.summary}\n\nThe package will be copied into ARK\'s private storage and is available without internet.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: Text(action),
                ),
              ],
            ),
          );
    if (shouldContinue != true || !mounted || _isBusy) return;
    setState(() {
      _isBusy = true;
      _errorMessage = null;
      _installingPackageIds.add(package.id);
    });
    try {
      if (installed) {
        await _knowledgePackages.remove(package.id);
      } else {
        await _knowledgePackages.install(package.id);
      }
      await _refreshKnowledgePackages();
      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${package.title}: ${installed ? 'Available' : 'Installed'}',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        setState(() => _errorMessage = 'Could not $action package: $error');
      }
    } finally {
      if (mounted) {
        setState(() {
          _installingPackageIds.remove(package.id);
          _isBusy = false;
        });
      }
    }
  }

  Future<void> _save() async {
    _history = [
      _active,
      ..._history.where((thread) => thread.id != _active.id),
    ].take(_maximumThreadCount).toList();
    final serialized = _history.map((thread) => thread.toJson()).toList();
    if (!await prefs.setString(_threadStorageKey, jsonEncode(serialized))) {
      throw StateError('Local conversation could not be saved.');
    }
  }

  void _scrollToLatestMessage() =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scrollController.hasClients) {
          _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
        }
      });

  Future<void> _applySetup() async {
    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });
    try {
      await prefs.setBool(_setupStorageKey, true);
      if (mounted) {
        setState(() {
          _isSetup = false;
          _libraryOpenedFromChat = false;
        });
      }
      if (!_isModelReady) await _prepareModel();
      _scrollToLatestMessage();
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'Could not update the library: $e');
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _ask() async {
    final question = _inputController.text.trim();
    if (question.isEmpty || _isBusy) return;
    var recorded = false;
    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });
    try {
      final hasInterruptedQuestion =
          _messages.isNotEmpty &&
          _messages.last.isFromUser &&
          _messages.last.body == question;
      if (_messages.isEmpty) {
        _active.title = question.length > 54
            ? question.substring(0, 54)
            : question;
      }
      if (!hasInterruptedQuestion) {
        _messages.add(
          ConversationMessage(author: MessageAuthor.user, body: question),
        );
      }
      recorded = true;
      _inputController.clear();
      await prefs.setString('ark.pendingQuestion', question);
      await _save();
      if (!mounted) return;
      setState(() {});
      _scrollToLatestMessage();
      String? emergencyContext;
      final latestPrior = _messages.length >= 2
          ? _messages[_messages.length - 2]
          : null;
      final latestModule = latestPrior?.reference?['moduleId'];
      final isEmergencyFollowUp =
          latestPrior != null &&
          !latestPrior.isFromUser &&
          (latestModule == FirstAidLibrary.moduleId ||
              latestModule == FirstAidLibrary.emergencyModuleId);
      if (isEmergencyFollowUp) {
        final contextParts = <String>[];
        var includedExchanges = 0;
        for (
          var index = _messages.length - 2;
          index >= 0 && includedExchanges < 4;
          index--
        ) {
          final message = _messages[index];
          if (message.isFromUser) {
            contextParts.add('Earlier user detail: ${message.body}');
            continue;
          }
          final moduleId = message.reference?['moduleId'];
          if (moduleId != FirstAidLibrary.moduleId &&
              moduleId != FirstAidLibrary.emergencyModuleId) {
            break;
          }
          contextParts.add('Earlier ARK guidance: ${message.body}');
          final citedText = message.reference?['text'];
          if (citedText is String &&
              citedText.trim().isNotEmpty &&
              citedText.trim() != message.body.trim()) {
            contextParts.add('Earlier cited evidence: ${citedText.trim()}');
          }
          includedExchanges++;
        }
        emergencyContext = contextParts.reversed.join('\n');
        if (emergencyContext.length > 1800) {
          emergencyContext = emergencyContext.substring(0, 1800);
        }
      }
      final firstAidRoute = await _firstAidLibrary.resolve(
        question,
        followsFirstAid: emergencyContext != null,
        context: emergencyContext,
      );
      if (firstAidRoute.kind != FirstAidRouteKind.unrelated) {
        final firstAidHit = firstAidRoute.hit;
        if (firstAidRoute.kind == FirstAidRouteKind.unsupported ||
            firstAidHit == null) {
          final fallback = firstAidRoute.moduleId == FirstAidLibrary.moduleId
              ? FirstAidLibrary.emergencyFallback
              : 'ARK couldn’t find offline guidance for this question. '
                    'If you’re in immediate danger, contact local emergency services.';
          _messages.add(
            ConversationMessage(
              author: MessageAuthor.ark,
              body: fallback,
              reference: {
                'moduleId': firstAidRoute.moduleId!,
                'title': 'Emergency knowledge coverage limits',
                'text': fallback,
                'source': 'ARK offline emergency safety gate',
                'reviewedAt': '2026-12-09',
                'risk': 'emergency',
                'clinicalReviewStatus': 'unreviewed_demo',
              },
            ),
          );
          await _save();
          await prefs.remove('ark.pendingQuestion');
          _scrollToLatestMessage();
          return;
        }
        if (mounted) {
          setState(() {
            _progress = 'Checking the emergency reference…';
            _isThinking = true;
          });
        }
        String generatedAnswer = '';
        try {
          if (firstAidHit.id != FirstAidLibrary.nearbyWaterPassageId &&
              await _engineChannel.invokeMethod<bool>('isReady') == true) {
            if (!_isModelReady) await _prepareModel();
            generatedAnswer = (await generateWithContextFallback(
              question: question,
              messages: _messages,
              reference: 'Emergency knowledge reference: ${firstAidHit.text}',
              generate: (prompt) => _engineChannel.invokeMethod<String>(
                'generate',
                {'prompt': prompt},
              ),
              onContextRetry: (_) {
                if (mounted) {
                  setState(
                    () => _progress = 'Making room for the emergency reference…',
                  );
                }
              },
            )).answer;
          }
        } on Object {
          // A failed inference still returns the retrieved offline guidance.
          generatedAnswer = '';
        }
        final guardedAnswer = const EmergencyAnswerGuard().review(
          generatedAnswer,
          firstAidHit,
          question: question,
        );
        _messages.add(
          ConversationMessage(
            author: MessageAuthor.ark,
            body: guardedAnswer.answer,
            reference: {
              ...firstAidHit.toReference(),
              'clinicalReviewStatus': 'unreviewed_demo',
              if (guardedAnswer.usedReferenceFallback)
                'answerMode': 'reference_fallback',
            },
          ),
        );
        await _save();
        await prefs.remove('ark.pendingQuestion');
        _scrollToLatestMessage();
        return;
      }
      if (await _engineChannel.invokeMethod<bool>('isReady') != true) {
        throw StateError(
          'The local model is missing. Complete model setup on this phone.',
        );
      }
      final hit = _isMathInstalled ? await _library.retrieve(question) : null;
      if (!_isModelReady) await _prepareModel();
      if (mounted) {
        setState(() => _progress = 'Thinking through your question…');
      }
      if (mounted) setState(() => _isThinking = true);
      final generation = await generateWithContextFallback(
        question: question,
        messages: _messages,
        reference: hit?.text,
        generate: (prompt) =>
            _engineChannel.invokeMethod<String>('generate', {'prompt': prompt}),
        onContextRetry: (_) {
          if (mounted) {
            setState(() => _progress = 'Making room for the latest question…');
          }
        },
      );
      _messages.add(
        ConversationMessage(
          author: MessageAuthor.ark,
          body: generation.answer,
          reference: hit == null
              ? null
              : {
                  'title': hit.title,
                  'text': hit.text,
                  'source': hit.source,
                  'reviewedAt': hit.reviewedAt,
                  'diagram': hit.diagram,
                  'moduleId': 'ark.math.en',
                },
        ),
      );
      await _save();
      await prefs.remove('ark.pendingQuestion');
      _scrollToLatestMessage();
    } catch (e) {
      if (recorded) await _save();
      if (mounted) {
        setState(() {
          _errorMessage = 'Could not answer. $e';
          _inputController.text = question;
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
          _isThinking = false;
        });
      }
    }
  }

  Future<void> _openRecentConversations() async {
    final selection = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) =>
          RecentConversationSheet(history: List.of(_history)),
    );
    if (selection == null || !mounted) return;
    if (selection is _DeleteThread) {
      setState(() {
        _history.removeWhere((item) => item.id == selection.id);
        if (_active.id == selection.id) {
          _activeThread = ConversationThread.create();
        }
      });
      await prefs.setString(
        _threadStorageKey,
        jsonEncode(_history.map((item) => item.toJson()).toList()),
      );
      return;
    }
    final threadId = selection is String ? selection : null;
    setState(() {
      _activeThread = selection == _NewThread.instance
          ? ConversationThread.create()
          : _history.firstWhere((thread) => thread.id == threadId);
      _errorMessage = null;
      _inputController.clear();
    });
    if (threadId != null) await _save();
    if (_isModelReady) await _prepareModel();
    _scrollToLatestMessage();
  }

  static const _libraryCatalog = <_LibraryItem>[
    _LibraryItem('Mathematics', Icons.functions_outlined),
    _LibraryItem('First aid', Icons.medical_services_outlined),
    _LibraryItem('Water & sanitation', Icons.water_drop_outlined),
    _LibraryItem('Food & cooking', Icons.restaurant_outlined),
    _LibraryItem('Food growing', Icons.grass_outlined),
    _LibraryItem('Shelter', Icons.cabin_outlined),
    _LibraryItem('Fire & energy', Icons.local_fire_department_outlined),
    _LibraryItem('Tools & repairs', Icons.build_outlined),
    _LibraryItem('Navigation', Icons.explore_outlined),
    _LibraryItem('Communications', Icons.cell_tower_outlined),
  ];

  Future<void> _openLink(Uri uri) async {
    try {
      await const MethodChannel('org.ark.mvp/links')
          .invokeMethod<void>('open', uri.toString());
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open the link.')),
        );
      }
    }
  }

  Widget _linkedText(String text) {
    final links = RegExp(r'https?://[^\s<>]+')
        .allMatches(text)
        .map(
          (match) =>
              Uri.tryParse(match[0]!.replaceFirst(RegExp(r'[.,;!?)\]]+$'), '')),
        )
        .whereType<Uri>()
        .where((uri) => uri.host.isNotEmpty)
        .toSet();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SelectableText(text),
        for (final uri in links)
          TextButton(
            onPressed: () => _openLink(uri),
            child: Text('Open link: ${uri.host}'),
          ),
      ],
    );
  }

  void _showSource(Map<String, dynamic> reference) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(reference['title'] as String),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (requiresClinicalReviewWarning(reference))
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: const ClinicalReviewWarning(),
                ),
              SelectableText(reference['text'] as String),
              if ((reference['diagram'] ?? '').toString().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: SelectableText(
                    reference['diagram'] as String,
                    style: const TextStyle(fontFamily: 'monospace'),
                  ),
                ),
              _linkedText(
                '${reference['source']}\nSource checked ${reference['reviewedAt']}'
                '${(reference['jurisdiction'] ?? '').toString().isEmpty ? '' : '\n${reference['jurisdiction']}'}'
                '${(reference['url'] ?? '').toString().isEmpty ? '' : '\n${reference['url']}'}',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  // Only a screen reached from another screen consumes Android Back.
  bool get _hasPreviousScreen =>
      !_isLoading &&
      _activeThread != null &&
      (_isSetup ? _libraryOpenedFromChat : _startedInLibrary);

  void _handleSystemBack() {
    if (!_hasPreviousScreen) return;
    setState(() {
      _isSetup = !_isSetup;
      _libraryOpenedFromChat = false;
      _errorMessage = null;
    });
    if (!_isSetup && _isModelReady) _prepareModel();
  }

  Widget _buildMessageBubble(ConversationMessage message) {
    final isUserMessage = message.isFromUser;
    final label = isUserMessage ? 'You' : 'ARK';
    return Padding(
      padding: EdgeInsets.only(
        top: 10,
        left: isUserMessage ? 32 : 0,
        right: isUserMessage ? 0 : 20,
      ),
      child: Material(
        borderRadius: BorderRadius.circular(14),
        // Use the active theme so message text stays readable in dark mode.
        color: isUserMessage
            ? Theme.of(context).colorScheme.secondaryContainer
            : Theme.of(context).colorScheme.surfaceContainerLow,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: Theme.of(context).textTheme.labelMedium),
              const SizedBox(height: 5),
              if (requiresClinicalReviewWarning(message.reference)) ...[
                const ClinicalReviewWarning(),
                const SizedBox(height: 8),
              ],
              _linkedText(message.body),
              if (!isUserMessage && message.reference == null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'ARK couldn’t find a source for this answer. '
                    'It’s a best guess and could be wrong.',
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ),
              if (message.reference?['answerMode'] == 'reference_fallback')
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    children: [
                      Icon(
                        Icons.verified_user_outlined,
                        size: 16,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Showing matched offline guidance after a safety check.',
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ),
                    ],
                  ),
                ),
              if (message.reference != null)
                TextButton.icon(
                  onPressed: () => _showSource(message.reference!),
                  icon: const Icon(Icons.menu_book_outlined),
                  label: Text('Source · ${message.reference!['title']}'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _startupPause?.complete();
    WidgetsBinding.instance.removeObserver(this);
    _statusSubscription?.cancel();
    _engineChannel.invokeMethod<void>('release').catchError((_) {});
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  PreferredSizeWidget _buildAppBar() => AppBar(
    title: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const _ArkMark(size: 28),
        const SizedBox(width: 8),
        const Text('ARK'),
        const SizedBox(width: 10),
        ArkThinkingIndicator(isThinking: _isThinking),
      ],
    ),
    actions: !_isSetup && !_isLoading
        ? [
            IconButton(
              tooltip: 'Recent conversations',
              icon: const Icon(Icons.history),
              onPressed: _isBusy ? null : _openRecentConversations,
            ),
            IconButton(
              tooltip: 'Library',
              icon: const Icon(Icons.library_books_outlined),
              onPressed: _isBusy
                  ? null
                  : () => setState(() {
                      _errorMessage = null;
                      _isSetup = true;
                      _libraryOpenedFromChat = true;
                    }),
            ),
          ]
        : null,
  );

  Widget _buildSetupView() => LayoutBuilder(
    builder: (context, _) {
      return Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, gridConstraints) {
                const gap = 8.0;
                final landscape =
                    MediaQuery.orientationOf(context) == Orientation.landscape;
                // Rotate the grid layout so short screens get fewer, taller rows.
                final columns = landscape ? 5 : 2;
                final rows = (_libraryCatalog.length / columns).ceil();
                final availableHeight =
                    (gridConstraints.maxHeight - gap * (rows - 1)) / rows;
                final tileExtent = availableHeight.clamp(
                  landscape ? 84.0 : 48.0,
                  160.0,
                );
                final compact = !landscape && tileExtent < 84;
                // Center the grid on wide displays instead of stretching its tiles.
                final maxGridWidth = columns * tileExtent * 1.5 + gap * 4;
                final sideInset =
                    landscape && gridConstraints.maxWidth > maxGridWidth
                    ? (gridConstraints.maxWidth - maxGridWidth) / 2
                    : 0.0;
                return GridView.builder(
                  padding: EdgeInsets.symmetric(horizontal: sideInset),
                  physics: availableHeight < tileExtent
                      ? const AlwaysScrollableScrollPhysics()
                      : const NeverScrollableScrollPhysics(),
                  itemCount: _libraryCatalog.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    crossAxisSpacing: gap,
                    mainAxisSpacing: gap,
                    mainAxisExtent: tileExtent,
                  ),
                  itemBuilder: (context, index) {
                    final package = _packageForLibraryIndex(index);
                    final installed =
                        package != null &&
                        (_installedPackages[package.id] ?? false);
                    return ArkLibraryTile(
                      title: _libraryCatalog[index].title,
                      icon: _libraryCatalog[index].icon,
                      compact: compact,
                      available: package != null,
                      installed: installed,
                      installing:
                          package != null &&
                          _installingPackageIds.contains(package.id),
                      onHold: installed && !_isBusy
                          ? (position) => _manageKnowledgePackage(
                              package,
                              holdPosition: position,
                            )
                          : null,
                      onTap: installed
                          ? null
                          : () {
                              if (package != null) {
                                _manageKnowledgePackage(package);
                              } else {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'This library pack will be added later.',
                                    ),
                                  ),
                                );
                              }
                            },
                    );
                  },
                );
              },
            ),
          ),
          if (_errorMessage != null)
            Text(
              _errorMessage!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          const SizedBox(height: 4),
          FilledButton(
            onPressed: _isBusy ? null : _applySetup,
            child: Text(_isBusy ? 'Preparing…' : 'Open chat'),
          ),
        ],
      );
    },
  );

  Widget _buildChatView() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_isModelLoading || _isBusy || !_isModelReady)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                if (_isBusy || _isModelLoading)
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  Icon(
                    Icons.info_outline,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                const SizedBox(width: 12),
                Expanded(child: Text(_progress)),
                if (!_isModelReady && !_isModelLoading && !_isBusy)
                  IconButton(
                    onPressed: _prepareModel,
                    tooltip: 'Retry model loading',
                    icon: const Icon(Icons.refresh),
                  ),
              ],
            ),
          ),
        ),
      Expanded(
        child: ListView(
          controller: _scrollController,
          children: [
            if (_messages.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 32),
                child: Text(
                  'What would you like to know?',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
            for (final message in _messages) _buildMessageBubble(message),
            if (_isBusy)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Text('Answering on this phone…'),
              ),
          ],
        ),
      ),
      if (_errorMessage != null)
        Card(
          color: Theme.of(context).colorScheme.errorContainer,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Text(_errorMessage!),
          ),
        ),
      _buildComposer(),
    ],
  );

  Widget _buildComposer() => ArkChatComposer(
    controller: _inputController,
    enabled: !_isBusy,
    onSend: _ask,
  );

  @override
  Widget build(BuildContext context) => MediaQuery(
    data: MediaQuery.of(context).copyWith(
      textScaler: MediaQuery.textScalerOf(context)
          .clamp(minScaleFactor: 0.9, maxScaleFactor: 1.3),
    ),
    child: PopScope<Object?>(
      canPop: !_hasPreviousScreen,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _handleSystemBack();
      },
      child: Scaffold(
        appBar: _isLoading ? null : _buildAppBar(),
        body: _isLoading
            ? ArkStartupScreen(stage: _startupStage)
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                  child: _activeThread == null
                      ? Center(
                          child: Text(
                            _errorMessage ?? 'Local storage unavailable',
                          ),
                        )
                      : _isSetup
                      ? _buildSetupView()
                      : _buildChatView(),
                ),
              ),
      ),
    ),
  );
}

class _LibraryItem {
  const _LibraryItem(this.title, this.icon);
  final String title;
  final IconData icon;
}

class ArkThinkingIndicator extends StatelessWidget {
  const ArkThinkingIndicator({super.key, required this.isThinking});
  final bool isThinking;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = isThinking
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.42);
    return Tooltip(
      message: isThinking ? 'ARK is thinking' : 'ARK is idle',
      child: Semantics(
        label: isThinking ? 'ARK is thinking' : 'ARK is idle',
        child: AnimatedContainer(
          key: const ValueKey('ark-thinking-indicator'),
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            boxShadow: isThinking
                ? [
                    BoxShadow(
                      color: color.withValues(alpha: 0.62),
                      blurRadius: 12,
                      spreadRadius: 2,
                    ),
                  ]
                : const [],
          ),
        ),
      ),
    );
  }
}

class ArkChatComposer extends StatelessWidget {
  const ArkChatComposer({
    super.key,
    required this.controller,
    required this.enabled,
    required this.onSend,
  });

  final TextEditingController controller;
  final bool enabled;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsetsDirectional.fromSTEB(14, 5, 5, 5),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(26),
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: Row(
      children: [
        Expanded(
          child: TextField(
            controller: controller,
            enabled: enabled,
            maxLength: 1400,
            maxLines: 1,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => onSend(),
            decoration: const InputDecoration(
              hintText: 'Ask ARK',
              counterText: '',
              isDense: true,
              border: InputBorder.none,
              contentPadding: EdgeInsets.symmetric(vertical: 12),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 48,
          height: 48,
          child: IconButton.filled(
            tooltip: 'Send',
            padding: EdgeInsets.zero,
            onPressed: enabled ? onSend : null,
            icon: const Icon(Icons.arrow_upward),
          ),
        ),
      ],
    ),
  );
}

class ArkLibraryTile extends StatelessWidget {
  const ArkLibraryTile({
    super.key,
    required this.title,
    required this.icon,
    required this.compact,
    required this.installed,
    required this.onTap,
    this.onHold,
    this.available = true,
    this.installing = false,
  });
  final String title;
  final IconData icon;
  final bool compact;
  final bool installed;
  final bool available;
  final bool installing;
  final VoidCallback? onTap;
  final ValueChanged<Offset>? onHold;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = installing
        ? 'Installing…'
        : installed
        ? 'Installed'
        : !available
        ? 'Soon'
        : 'Available';
    return Card(
      margin: EdgeInsets.zero,
      color: installed ? colors.secondaryContainer : colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: installed ? colors.primary : colors.outlineVariant,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: HoldActionInkWell(
        onTap: onTap,
        onHold: onHold,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Opacity(
              opacity: installed ? 0.32 : 0.14,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.contain,
                  child: Icon(
                    icon,
                    size: 112,
                    color: installed
                        ? colors.onSecondaryContainer
                        : colors.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            // Short tiles share one row so the status never overlaps the title.
            if (!compact)
              PositionedDirectional(
                top: 6,
                end: 6,
                child: _badge(context, status),
              ),
            Align(
              alignment: AlignmentDirectional.bottomStart,
              child: compact
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Align(
                            alignment: AlignmentDirectional.bottomStart,
                            child: _title(context),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsetsDirectional.only(
                            end: 5,
                            bottom: 5,
                          ),
                          child: _badge(context, status),
                        ),
                      ],
                    )
                  : _title(context),
            ),
          ],
        ),
      ),
    );
  }

  Widget _title(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 7 : 10, vertical: 4),
      decoration: BoxDecoration(
        // Use an opaque theme pair so icon pixels cannot reduce text contrast.
        color: installed
            ? theme.colorScheme.primary
            : theme.colorScheme.surface,
        borderRadius: const BorderRadiusDirectional.only(
          topEnd: Radius.circular(12),
        ),
      ),
      child: Text(
        title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w700,
          color: installed
              ? theme.colorScheme.onPrimary
              : theme.colorScheme.onSurface,
        ),
      ),
    );
  }

  Widget _badge(BuildContext context, String label) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: installed ? colors.primary : colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: installed ? colors.onPrimary : colors.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _ArkMark extends StatelessWidget {
  const _ArkMark({required this.size});
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.primary,
      borderRadius: BorderRadius.circular(size * .32),
    ),
    child: Image.asset(
      arkMarkAsset,
      color: Theme.of(context).colorScheme.onPrimary,
      colorBlendMode: BlendMode.srcIn,
      excludeFromSemantics: true,
    ),
  );
}

class _NewThread {
  const _NewThread._();
  static const instance = _NewThread._();
}

class _DeleteThread {
  const _DeleteThread(this.id);
  final String id;
}

class RecentConversationSheet extends StatelessWidget {
  const RecentConversationSheet({super.key, required this.history});
  final List<ConversationThread> history;

  @override
  Widget build(BuildContext context) => DraggableScrollableSheet(
    initialChildSize: .72,
    minChildSize: .4,
    maxChildSize: .94,
    builder: (context, scrollController) => Material(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      child: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.outlineVariant,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Recent',
                      style: Theme.of(context).textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    onPressed: () =>
                        Navigator.pop(context, _NewThread.instance),
                    icon: const Icon(Icons.add),
                    tooltip: 'New conversation',
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                controller: scrollController,
                children: [
                  for (final thread in history)
                    _RecentThreadRow(thread: thread),
                  if (history.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('Your conversations will appear here.'),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _RecentThreadRow extends StatelessWidget {
  const _RecentThreadRow({required this.thread});
  final ConversationThread thread;

  Future<void> _confirmDelete(BuildContext context, Offset position) async {
    final confirmed = await confirmDeletion(
      context: context,
      position: position,
      title: 'Delete conversation?',
      description: '“${thread.title}” will be removed from Recent.',
    );
    if (confirmed && context.mounted) {
      Navigator.pop(context, _DeleteThread(thread.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: HoldActionInkWell(
          onTap: () => Navigator.pop(context, thread.id),
          onHold: (position) => _confirmDelete(context, position),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 68),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  Icon(
                    Icons.chat_bubble_outline,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          thread.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '${thread.messages.length} messages',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
