import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'models/clip_models.dart';
import 'screens/clips_library_screen.dart';
import 'screens/home_screen.dart';
import 'screens/settings_screen.dart';
import 'services/api_client.dart';
import 'services/storage_service.dart';
import 'theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ClipFlowApp());
}

class ClipFlowApp extends StatelessWidget {
  const ClipFlowApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ClipFlow',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark,
      home: const ClipFlowShell(),
    );
  }
}

class ClipFlowShell extends StatefulWidget {
  const ClipFlowShell({super.key});

  @override
  State<ClipFlowShell> createState() => _ClipFlowShellState();
}

class _ClipFlowShellState extends State<ClipFlowShell> {
  final StorageService _storage = StorageService();
  late AppSettings _settings;
  late ClipFlowApiClient _apiClient;

  bool _bootstrapped = false;
  int _tabIndex = 0;
  List<ClipJob> _clips = const [];
  bool _loadingClips = false;
  String? _clipsError;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    _settings = AppSettings(serverUrl: AppSettings.defaultServerUrl);
    _apiClient = ClipFlowApiClient(_settings);
    _bootstrap();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    final loaded = await _storage.loadSettings();
    if (!mounted) return;
    setState(() {
      _settings = loaded;
      _apiClient = ClipFlowApiClient(loaded);
      _bootstrapped = true;
    });
    await _refreshClips(silent: true);
  }

  void _syncPolling() {
    final hasActive = _clips.any((c) => c.status.isActive);
    if (hasActive && _pollTimer == null) {
      _pollTimer = Timer.periodic(
        const Duration(milliseconds: 2500),
        (_) => _refreshClips(silent: true),
      );
    } else if (!hasActive && _pollTimer != null) {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  Future<void> _refreshClips({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loadingClips = true;
        _clipsError = null;
      });
    }
    try {
      final fetched = await _apiClient.listClips();
      if (!mounted) return;
      setState(() {
        _clips = fetched;
        _clipsError = null;
        _loadingClips = false;
      });
      _syncPolling();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _clipsError = e.message;
        _loadingClips = false;
      });
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  Future<void> _updateSettings(AppSettings next) async {
    await _storage.saveSettings(next);
    if (!mounted) return;
    setState(() {
      _settings = next;
      _apiClient.settings = next;
    });
    await _refreshClips(silent: true);
  }

  void _handleClipsSubmitted(List<ClipJob> newJobs) {
    setState(() {
      final existingIds = newJobs.map((j) => j.id).toSet();
      _clips = [
        ...newJobs,
        ..._clips.where((j) => !existingIds.contains(j.id)),
      ];
      _tabIndex = 1;
    });
    _syncPolling();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          newJobs.length == 1
              ? 'Clip enviado a procesamiento.'
              : '${newJobs.length} clips enviados a procesamiento.',
        ),
      ),
    );
  }

  Future<void> _deleteClip(ClipJob job) async {
    try {
      await _apiClient.deleteClip(job.id);
      if (!mounted) return;
      setState(() {
        _clips = _clips.where((c) => c.id != job.id).toList();
      });
      _syncPolling();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Clip eliminado.')),
      );
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_bootstrapped) {
      return const Scaffold(
        backgroundColor: AppColors.background,
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final activeCount = _clips.where((c) => c.status.isActive).length;

    return Scaffold(
      body: IndexedStack(
        index: _tabIndex,
        children: [
          HomeScreen(
            apiClient: _apiClient,
            storageService: _storage,
            settings: _settings,
            onClipsSubmitted: _handleClipsSubmitted,
            onOpenSettings: () => setState(() => _tabIndex = 2),
          ),
          ClipsLibraryScreen(
            clips: _clips,
            isLoading: _loadingClips,
            errorMessage: _clipsError,
            apiClient: _apiClient,
            onRefresh: () => _refreshClips(silent: false),
            onDelete: _deleteClip,
          ),
          SettingsScreen(
            settings: _settings,
            onSettingsChanged: _updateSettings,
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (index) {
          setState(() => _tabIndex = index);
          if (index == 1) _refreshClips(silent: true);
        },
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.add_box_outlined),
            selectedIcon: Icon(Icons.add_box_rounded),
            label: 'Crear',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: activeCount > 0,
              label: Text('$activeCount'),
              child: const Icon(Icons.video_library_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: activeCount > 0,
              label: Text('$activeCount'),
              child: const Icon(Icons.video_library_rounded),
            ),
            label: 'Clips',
          ),
          const NavigationDestination(
            icon: Icon(Icons.tune_outlined),
            selectedIcon: Icon(Icons.tune_rounded),
            label: 'Ajustes',
          ),
        ],
      ),
    );
  }
}
