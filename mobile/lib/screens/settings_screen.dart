import 'package:material_ui/material_ui.dart';

import '../models/clip_models.dart';
import '../services/api_client.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.settings,
    required this.onSettingsChanged,
  });

  final AppSettings settings;
  final ValueChanged<AppSettings> onSettingsChanged;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _urlController;
  late final TextEditingController _apiKeyController;
  late AspectRatioPreset _defaultAspect;
  late QualityPreset _defaultQuality;
  bool _testing = false;
  HealthInfo? _health;
  String? _testError;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(text: widget.settings.serverUrl);
    _apiKeyController = TextEditingController(text: widget.settings.apiKey);
    _defaultAspect = widget.settings.defaultAspectRatio;
    _defaultQuality = widget.settings.defaultQuality;
  }

  @override
  void dispose() {
    _urlController.dispose();
    _apiKeyController.dispose();
    super.dispose();
  }

  AppSettings _currentDraft() {
    return AppSettings(
      serverUrl: StorageService.normalizeServerUrl(_urlController.text),
      apiKey: _apiKeyController.text.trim(),
      defaultAspectRatio: _defaultAspect,
      defaultQuality: _defaultQuality,
    );
  }

  void _save() {
    final next = _currentDraft();
    _urlController.text = next.serverUrl;
    widget.onSettingsChanged(next);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Ajustes guardados.')),
    );
  }

  Future<void> _testConnection() async {
    final draft = _currentDraft();
    setState(() {
      _testing = true;
      _health = null;
      _testError = null;
    });
    try {
      final client = ClipFlowApiClient(draft);
      final health = await client.checkHealth();
      if (!mounted) return;
      setState(() => _health = health);
      widget.onSettingsChanged(draft);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _testError = e.message);
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Ajustes')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Servidor de clipping',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Conecta la app a tu backend ClipFlow (FastAPI + yt-dlp + ffmpeg).',
                  style: TextStyle(fontSize: 12.5, color: AppColors.inkSecondary),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _urlController,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'URL del backend',
                    hintText: 'https://tu-servidor.com',
                    prefixIcon: Icon(Icons.dns_rounded, color: AppColors.inkMuted),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ActionChip(
                      label: const Text('Emulador Android'),
                      onPressed: () =>
                          setState(() => _urlController.text = 'http://10.0.2.2:8000'),
                    ),
                    ActionChip(
                      label: const Text('Simulador iOS'),
                      onPressed: () =>
                          setState(() => _urlController.text = 'http://127.0.0.1:8000'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _apiKeyController,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Clave API (opcional)',
                    hintText: 'Header X-API-Key',
                    prefixIcon: Icon(Icons.key_rounded, color: AppColors.inkMuted),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _testing ? null : _testConnection,
                        icon: _testing
                            ? const SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.wifi_tethering_rounded, size: 18),
                        label: Text(_testing ? 'Probando...' : 'Probar conexión'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(minimumSize: const Size(0, 46)),
                        onPressed: _save,
                        child: const Text('Guardar'),
                      ),
                    ),
                  ],
                ),
                if (_health != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: _health!.isReady ? AppColors.successSoft : AppColors.warningSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _health!.isReady
                              ? 'Servidor conectado y listo'
                              : 'Servidor conectado con advertencias',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: _health!.isReady ? AppColors.success : AppColors.warning,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'ffmpeg: ${_health!.ffmpegAvailable ? 'OK' : 'Falta'} · yt-dlp: ${_health!.ytDlpAvailable ? (_health!.ytDlpVersion ?? 'OK') : 'Falta'}',
                          style: const TextStyle(fontSize: 12, color: AppColors.inkSecondary),
                        ),
                        Text(
                          'Máximo por clip: ${_health!.maxClipSeconds}s · Auth: ${_health!.authRequired ? 'Activa' : 'Opcional'}',
                          style: const TextStyle(fontSize: 12, color: AppColors.inkMuted),
                        ),
                      ],
                    ),
                  ),
                ],
                if (_testError != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.errorSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      _testError!,
                      style: const TextStyle(fontSize: 12.5, color: AppColors.error),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Preferencias predeterminadas',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<AspectRatioPreset>(
                  initialValue: _defaultAspect,
                  decoration: const InputDecoration(labelText: 'Formato predeterminado'),
                  items: AspectRatioPreset.values
                      .map(
                        (p) => DropdownMenuItem(
                          value: p,
                          child: Text('${p.ratioLabel} — ${p.label}'),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setState(() => _defaultAspect = value);
                      widget.onSettingsChanged(_currentDraft());
                    }
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<QualityPreset>(
                  initialValue: _defaultQuality,
                  decoration: const InputDecoration(labelText: 'Calidad predeterminada'),
                  items: QualityPreset.values
                      .map(
                        (q) => DropdownMenuItem(
                          value: q,
                          child: Text('${q.apiValue} · ${q.label}'),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setState(() => _defaultQuality = value);
                      widget.onSettingsChanged(_currentDraft());
                    }
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Uso responsable y tiendas',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                SizedBox(height: 6),
                Text(
                  'ClipFlow v1.0.0 está pensado para flujos de edición móvil en iOS y Android. Antes de publicar en App Store o Google Play, asegúrate de cumplir los Términos de YouTube, las políticas de propiedad intelectual y añadir tu política de privacidad.',
                  style: TextStyle(fontSize: 12.5, height: 1.45, color: AppColors.inkSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
