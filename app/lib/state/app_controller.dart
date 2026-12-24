import 'dart:async';

import 'package:flex_core/flex_core.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;

import '../ui/liquid/liquid_glass.dart';
import '../update/update_service.dart';
import 'engine_isolate.dart';
import 'settings_store.dart';
import 'tray_window_service.dart';

enum NavTab { dashboard, chats, plugins, phone, settings }

enum OnboardingStep { configure, indexing }

/// Central ChangeNotifier state controller for Flex T.
///
/// Works cleanly both with a live [EngineIsolateClient] and in widget/golden
/// tests via [AppController.forFixture].
class AppController extends ChangeNotifier {
  AppController({
    SettingsStore? settingsStore,
    TrayWindowService? trayService,
    UpdateService? updateService,
    bool autoStart = true,
  })  : _settingsStore = settingsStore ?? SettingsStore(),
        _trayService = trayService,
        updateService = updateService ?? UpdateService() {
    if (autoStart) {
      unawaited(initialize());
    }
  }

  /// Viewer-mode controller (Android/iOS or Windows `--dart-define=FLEXT_MODE=viewer`):
  /// never starts an engine isolate, never creates a tray service, and persists UI
  /// preferences (`includeCache`, `privateMode`) in the viewer directory.
  factory AppController.viewer({
    required SettingsStore settingsStore,
  }) {
    final c = AppController(
      settingsStore: settingsStore,
      trayService: null,
      autoStart: false,
    );
    c._settings = AppSettingsData.defaults().copyWith(onboardingDone: true);
    c._initialized = true;
    return c;
  }

  /// Deterministic constructor for widget & golden screenshot tests.
  factory AppController.forFixture({
    required Snapshot snapshot,
    AppSettingsData? settings,
    List<Detection>? detections,
    NavTab initialTab = NavTab.dashboard,
    bool showOnboarding = false,
    OnboardingStep onboardingStep = OnboardingStep.configure,
    Map<String, ScanProgressEvent>? progressMap,
    List<AccountPrompt>? prompts,
    String sourceFilter = 'all',
    bool privateMode = false,
    bool includeCache = true,
    ThemeMode themeMode = ThemeMode.dark,
    LiquidEffectsMode effects = LiquidEffectsMode.auto,
    UpdateService? updateService,
    ChatDetail? Function(String source, String convId)? chatDetailLoader,
  }) {
    final c = AppController(
      autoStart: false,
      trayService: null,
      updateService: updateService,
    );
    c._settings = (settings ??
            AppSettingsData(
              profile: snapshot.profile,
              onboardingDone: !showOnboarding,
              privateMode: privateMode,
              includeCache: includeCache,
              themeMode: themeMode,
              effects: effects,
            ))
        .copyWith(
          privateMode: privateMode,
          includeCache: includeCache,
          themeMode: themeMode,
          effects: effects,
        );
    c._snapshot = snapshot;
    c._detections = detections ??
        const [
          Detection(
            sourceId: 'antigravity',
            displayName: 'Antigravity',
            colorHex: '#0A84FF',
            installed: true,
            itemCount: 64,
            summary: '64 chats · IDE detected (19)',
            paths: [
              r'C:\Users\alex\.gemini\antigravity',
              r'C:\Users\alex\.gemini\antigravity-ide',
            ],
            hasIdeVariant: true,
            ideDetected: true,
            ideItemCount: 19,
          ),
          Detection(
            sourceId: 'codex',
            displayName: 'Codex',
            colorHex: '#30D158',
            installed: true,
            itemCount: 78,
            summary: '78 sessions',
            paths: [r'C:\Users\alex\.codex'],
          ),
          Detection(
            sourceId: 'claude_code',
            displayName: 'Claude Code',
            colorHex: '#FF9F0A',
            installed: true,
            itemCount: 24,
            summary: '24 sessions',
            paths: [r'C:\Users\alex\.claude\projects'],
          ),
        ];
    c._selectedTab = initialTab;
    c._onboardingStep = onboardingStep;
    c._isIndexing = showOnboarding && onboardingStep == OnboardingStep.indexing;
    if (progressMap != null) c._scanProgress.addAll(progressMap);
    if (prompts != null) c._pendingPrompts.addAll(prompts);
    c._sourceFilter = sourceFilter;
    c._initialized = true;
    c._lastScanAt = DateTime.fromMillisecondsSinceEpoch(
      (snapshot.generatedAt * 1000).round(),
    );
    c._fixtureChatDetailLoader = chatDetailLoader;
    return c;
  }

  final SettingsStore _settingsStore;
  final TrayWindowService? _trayService;
  final UpdateService updateService;
  EngineIsolateClient? _engineClient;
  StreamSubscription<Map<String, dynamic>>? _engineSub;
  ChatDetail? Function(String source, String convId)? _fixtureChatDetailLoader;

  AppSettingsData _settings = AppSettingsData.defaults();
  Snapshot? _snapshot;
  List<Detection> _detections = const [];
  final Map<String, ScanProgressEvent> _scanProgress = {};
  final List<AccountPrompt> _pendingPrompts = [];
  final Set<String> _knownUnlockedBadges = {};
  BadgeStat? _newlyUnlockedBadge;
  Timer? _badgeToastTimer;

  bool _initialized = false;
  bool _isIndexing = false;
  NavTab _selectedTab = NavTab.dashboard;
  OnboardingStep _onboardingStep = OnboardingStep.configure;
  String _sourceFilter = 'all';
  DateTime? _lastScanAt;
  int? _prevTodayTokens;
  int _lastTodayDelta = 0;
  int _deltaSeq = 0;
  String? _lastError;

  // Getters
  AppSettingsData get settings => _settings;
  Snapshot? get snapshot => _snapshot;
  List<Detection> get detections => _detections;
  Map<String, ScanProgressEvent> get scanProgress =>
      Map.unmodifiable(_scanProgress);
  List<AccountPrompt> get pendingPrompts => List.unmodifiable(_pendingPrompts);
  BadgeStat? get newlyUnlockedBadge => _newlyUnlockedBadge;
  bool get initialized => _initialized;
  bool get isIndexing => _isIndexing;
  bool get showOnboarding => !_settings.onboardingDone;
  NavTab get selectedTab => _selectedTab;
  OnboardingStep get onboardingStep => _onboardingStep;
  String get sourceFilter => _sourceFilter;
  bool get includeCache => _settings.includeCache;
  bool get privateMode => _settings.privateMode;
  ThemeMode get themeMode => _settings.themeMode;
  LiquidEffectsMode get effects => _settings.effects;
  DateTime? get lastScanAt => _lastScanAt;
  int get lastTodayDelta => _lastTodayDelta;
  int get deltaSeq => _deltaSeq;
  String? get lastError => _lastError;

  StatsView get activeView {
    final s = _snapshot;
    if (s == null) {
      return StatsView.empty(DateTime.now().millisecondsSinceEpoch / 1000.0);
    }
    return s.viewFor(_sourceFilter);
  }

  /// Loads viewer-only UI preferences (`includeCache`, `privateMode`) from [SettingsStore].
  Future<void> loadViewerPreferences() async {
    final loaded = await _settingsStore.load();
    _settings = _settings.copyWith(
      onboardingDone: true,
      includeCache: loaded.includeCache,
      privateMode: loaded.privateMode,
    );
    notifyListeners();
  }

  /// Applies an externally fetched snapshot (from LAN or relay in viewer mode).
  void applyExternalSnapshot(Snapshot s, {DateTime? fetchedAt}) {
    final allView = s.viewFor('all');
    final todayNow = _settings.includeCache
        ? allView.live.todayTokens
        : allView.live.todayTokensNoCache;
    if (_prevTodayTokens != null && todayNow > _prevTodayTokens!) {
      _lastTodayDelta = todayNow - _prevTodayTokens!;
      _deltaSeq++;
    }
    _prevTodayTokens = todayNow;

    final snapSources = s.views.keys.where((k) => k != 'all').toSet();
    _snapshot = s;
    _lastScanAt = fetchedAt ??
        DateTime.fromMillisecondsSinceEpoch((s.generatedAt * 1000).round());
    _settings = _settings.copyWith(
      profile: s.profile,
      onboardingDone: true,
      enabledSources:
          snapSources.isNotEmpty ? snapSources : _settings.enabledSources,
    );
    if (_sourceFilter != 'all' && !s.views.containsKey(_sourceFilter)) {
      _sourceFilter = 'all';
    }
    notifyListeners();
  }

  /// Clears externally applied snapshot (e.g., on viewer unpair).
  void clearExternalSnapshot() {
    _snapshot = null;
    _lastScanAt = null;
    _prevTodayTokens = null;
    _lastTodayDelta = 0;
    _sourceFilter = 'all';
    notifyListeners();
  }

  Future<void> initialize() async {
    _settings = await _settingsStore.load();
    LiquidQuality.instance.setMode(_settings.effects);
    await _trayService?.configure(
      keepInTray: _settings.keepInTray,
      launchAtStartup: _settings.launchAtStartup,
      onSyncNow: () => rescanNow(),
    );

    _engineClient = await EngineIsolateClient.start(initialSettings: _settings);
    _engineSub = _engineClient!.events.listen(_handleEngineEvent);
    _detections = await _engineClient!.detect();
    _initialized = true;
    notifyListeners();

    const demoEnv = String.fromEnvironment('FLEXT_DEMO');
    if (demoEnv != '1' && demoEnv.toLowerCase() != 'true') {
      updateService.startAutoCheck();
    }

    if (_settings.onboardingDone) {
      await _engineClient!.rebuildSnapshot();
      await _engineClient!.startWatching();
      unawaited(rescanNow());
    } else {
      // Pre-select installed sources on onboarding step 1
      final detectedIds =
          _detections.where((d) => d.installed).map((d) => d.sourceId).toSet();
      if (detectedIds.isNotEmpty) {
        _settings = _settings.copyWith(enabledSources: detectedIds);
        notifyListeners();
      }
    }
  }

  void _handleEngineEvent(Map<String, dynamic> event) {
    final type = event['type'];
    if (type == 'progress') {
      final ev = ScanProgressEvent(
        sourceId: (event['source_id'] ?? '').toString(),
        done: (event['done'] as num?)?.toInt() ?? 0,
        total: (event['total'] as num?)?.toInt() ?? 0,
        detail: (event['detail'] ?? '').toString(),
      );
      _scanProgress[ev.sourceId] = ev;
      notifyListeners();
      return;
    }

    if (type == 'snapshot') {
      final snap = Snapshot.fromJson(
        Map<String, dynamic>.from(event['snapshot'] as Map),
      );
      final allView = snap.viewFor('all');

      // Track live today delta for floating "+12.3K" animation
      final todayNow = _settings.includeCache
          ? allView.live.todayTokens
          : allView.live.todayTokensNoCache;
      if (_prevTodayTokens != null && todayNow > _prevTodayTokens!) {
        _lastTodayDelta = todayNow - _prevTodayTokens!;
        _deltaSeq++;
      }
      _prevTodayTokens = todayNow;

      // Track newly unlocked badges (only after initial snapshot)
      if (_knownUnlockedBadges.isEmpty && _snapshot == null) {
        for (final b in allView.badges) {
          if (b.unlocked) _knownUnlockedBadges.add(b.id);
        }
      } else {
        for (final b in allView.badges) {
          if (b.unlocked && _knownUnlockedBadges.add(b.id)) {
            _triggerBadgeToast(b);
          }
        }
      }

      _snapshot = snap;
      _lastScanAt = DateTime.now();

      final rawPrompts = (event['prompts'] as List?) ?? const [];
      for (final item in rawPrompts.whereType<Map>()) {
        final m = Map<String, dynamic>.from(item);
        final acc = AccountInfo.fromJson(
          Map<String, dynamic>.from(m['account'] as Map),
        );
        final exists = _pendingPrompts.any(
          (p) =>
              p.source == acc.source &&
              p.account.accountKey == acc.accountKey,
        );
        if (!exists) {
          _pendingPrompts.add(
            AccountPrompt(
              source: (m['source'] ?? acc.source).toString(),
              account: acc,
              chats: (m['chats'] as num?)?.toInt() ?? acc.chatCount,
              tokens: (m['tokens'] as num?)?.toInt() ?? acc.tokens,
            ),
          );
        }
      }

      notifyListeners();
      return;
    }

    if (type == 'scan_complete') {
      _isIndexing = false;
      notifyListeners();
      return;
    }

    if (type == 'error') {
      _lastError = (event['message'] ?? 'Unknown error').toString();
      _isIndexing = false;
      notifyListeners();
    }
  }

  void _triggerBadgeToast(BadgeStat badge) {
    _newlyUnlockedBadge = badge;
    _badgeToastTimer?.cancel();
    _badgeToastTimer = Timer(const Duration(seconds: 6), () {
      _newlyUnlockedBadge = null;
      notifyListeners();
    });
  }

  void dismissBadgeToast() {
    _badgeToastTimer?.cancel();
    _newlyUnlockedBadge = null;
    notifyListeners();
  }

  void selectTab(NavTab tab) {
    if (_selectedTab == tab) return;
    _selectedTab = tab;
    notifyListeners();
  }

  void setSourceFilter(String sourceId) {
    if (_sourceFilter == sourceId) return;
    _sourceFilter = sourceId;
    notifyListeners();
  }

  Future<void> toggleIncludeCache(bool value) async {
    _prevTodayTokens = null; // Avoid spurious delta chip on mode switch
    _settings = _settings.copyWith(includeCache: value);
    notifyListeners();
    await _settingsStore.save(_settings);
  }

  Future<void> togglePrivateMode() async {
    _settings = _settings.copyWith(privateMode: !_settings.privateMode);
    notifyListeners();
    await _settingsStore.save(_settings);
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_settings.themeMode == mode) return;
    _settings = _settings.copyWith(themeMode: mode);
    notifyListeners();
    await _settingsStore.save(_settings);
  }

  Future<void> setEffectsMode(LiquidEffectsMode mode) async {
    if (_settings.effects == mode) return;
    _settings = _settings.copyWith(effects: mode);
    LiquidQuality.instance.setMode(mode);
    notifyListeners();
    await _settingsStore.save(_settings);
  }

  Future<void> updateOnboardingConfig({
    String? name,
    Set<String>? enabledSources,
    bool? includeAntigravityIde,
    bool? launchAtStartup,
  }) async {
    var nextProfile = _settings.profile;
    if (name != null) {
      final clean = name.trim();
      final handle = clean.toLowerCase().replaceAll(RegExp(r'[^a-z0-9._-]'), '');
      nextProfile = ProfileConfig(
        name: clean.isEmpty ? 'User' : clean,
        handle: handle.isEmpty ? _settings.profile.handle : handle,
        avatarColor: _settings.profile.avatarColor,
      );
    }
    _settings = _settings.copyWith(
      profile: nextProfile,
      enabledSources: enabledSources ?? _settings.enabledSources,
      includeAntigravityIde:
          includeAntigravityIde ?? _settings.includeAntigravityIde,
      launchAtStartup: launchAtStartup ?? _settings.launchAtStartup,
    );
    notifyListeners();
  }

  /// Moves onboarding from Step 1 -> Step 2 and launches the first full index.
  Future<void> startOnboardingIndexing() async {
    _onboardingStep = OnboardingStep.indexing;
    _isIndexing = true;
    _scanProgress.clear();
    notifyListeners();

    await _settingsStore.save(_settings);
    await _trayService?.setLaunchAtStartup(_settings.launchAtStartup);
    await _engineClient?.setSettings(_settings);
    await _engineClient?.triggerScan(markInitialDone: true);
    await _engineClient?.startWatching();
  }

  /// Finishes onboarding step 2 and enters the main dashboard.
  Future<void> finishOnboarding() async {
    _settings = _settings.copyWith(onboardingDone: true);
    notifyListeners();
    await _settingsStore.save(_settings);
  }

  Future<void> rescanNow() async {
    if (_engineClient == null) return;
    _isIndexing = true;
    notifyListeners();
    await _engineClient!.triggerScan(markInitialDone: true);
    try {
      _detections = await _engineClient!.detect();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> updateProfile(ProfileConfig profile) async {
    _settings = _settings.copyWith(profile: profile);
    notifyListeners();
    await _settingsStore.save(_settings);
    await _engineClient?.setSettings(_settings);
  }

  Future<void> toggleSourceEnabled(String sourceId, bool enabled) async {
    final next = Set<String>.from(_settings.enabledSources);
    if (enabled) {
      next.add(sourceId);
    } else if (next.length > 1) {
      next.remove(sourceId);
    }
    if (!next.contains(_sourceFilter) && _sourceFilter != 'all') {
      _sourceFilter = 'all';
    }
    _settings = _settings.copyWith(enabledSources: next);
    notifyListeners();
    await _settingsStore.save(_settings);
    await _engineClient?.setSettings(_settings);
    if (enabled) {
      unawaited(rescanNow());
    }
  }

  Future<void> toggleIncludeIde(bool include) async {
    _settings = _settings.copyWith(includeAntigravityIde: include);
    notifyListeners();
    await _settingsStore.save(_settings);
    await _engineClient?.setSettings(_settings);
    if (include) {
      unawaited(rescanNow());
    }
  }

  Future<void> setKeepInTray(bool value) async {
    _settings = _settings.copyWith(keepInTray: value);
    notifyListeners();
    await _settingsStore.save(_settings);
    await _trayService?.setKeepInTray(value);
  }

  Future<void> setLaunchAtStartup(bool value) async {
    _settings = _settings.copyWith(launchAtStartup: value);
    notifyListeners();
    await _settingsStore.save(_settings);
    await _trayService?.setLaunchAtStartup(value);
  }

  Future<void> updatePricing(
    List<PricingRule> rules,
    PricingRule defaultRule,
  ) async {
    _settings = _settings.copyWith(
      pricingRules: rules,
      defaultPricing: defaultRule,
    );
    notifyListeners();
    await _settingsStore.save(_settings);
    await _engineClient?.setSettings(_settings);
  }

  Future<void> answerAccountPrompt(
    AccountPrompt prompt, {
    required bool include,
  }) async {
    _pendingPrompts.removeWhere(
      (p) =>
          p.source == prompt.source &&
          p.account.accountKey == prompt.account.accountKey,
    );
    notifyListeners();
    await _engineClient?.answerPrompt(
      prompt.source,
      prompt.account.accountKey,
      include: include,
    );
  }

  Future<void> setAccountIncluded(
    String source,
    String accountKey, {
    required bool included,
  }) async {
    await _engineClient?.setAccountIncluded(
      source,
      accountKey,
      included: included,
    );
  }

  Future<void> renameAccount(
    String source,
    String accountKey,
    String label,
  ) async {
    final clean = label.trim();
    if (clean.isEmpty) return;
    await _engineClient?.renameAccount(source, accountKey, clean);
  }

  Future<ChatDetail?> loadChatDetail(String source, String convId) async {
    if (_fixtureChatDetailLoader != null) {
      return _fixtureChatDetailLoader!(source, convId);
    }
    if (_engineClient == null) return null;
    return _engineClient!.chatDetail(source, convId);
  }

  /// Gracefully releases isolate/SQLite & tray handles right before an in-place update exit.
  Future<void> prepareForUpdateExit() async {
    _badgeToastTimer?.cancel();
    await _engineSub?.cancel();
    _engineSub = null;
    await _engineClient?.dispose();
    _engineClient = null;
    _trayService?.dispose();
  }

  @override
  void dispose() {
    _badgeToastTimer?.cancel();
    unawaited(_engineSub?.cancel());
    unawaited(_engineClient?.dispose());
    _trayService?.dispose();
    updateService.dispose();
    super.dispose();
  }
}
