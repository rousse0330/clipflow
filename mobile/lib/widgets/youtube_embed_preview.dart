import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../models/clip_models.dart';
import '../theme/app_theme.dart';

class YouTubeEmbedPreview extends StatefulWidget {
  const YouTubeEmbedPreview({
    super.key,
    required this.videoId,
    this.thumbnailUrl,
    required this.durationSeconds,
    required this.startSeconds,
  });

  final String videoId;
  final String? thumbnailUrl;
  final double durationSeconds;
  final double startSeconds;

  @override
  State<YouTubeEmbedPreview> createState() => _YouTubeEmbedPreviewState();
}

class _YouTubeEmbedPreviewState extends State<YouTubeEmbedPreview> {
  bool _showInteractivePlayer = false;
  WebViewController? _controller;

  void _openPlayer() {
    final startAt = widget.startSeconds.round();
    final embedHtml = '''
<!DOCTYPE html>
<html>
<head>
  <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0">
  <style>
    html, body { margin: 0; padding: 0; width: 100%; height: 100%; background: #000; overflow: hidden; }
    iframe { width: 100%; height: 100%; border: 0; }
  </style>
</head>
<body>
  <iframe
    src="https://www.youtube-nocookie.com/embed/${widget.videoId}?start=$startAt&playsinline=1&rel=0&modestbranding=1"
    allow="autoplay; encrypted-media; picture-in-picture"
    allowfullscreen>
  </iframe>
</body>
</html>
''';

    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..loadHtmlString(embedHtml, baseUrl: 'https://www.youtube-nocookie.com');

    setState(() {
      _controller = controller;
      _showInteractivePlayer = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final thumb = widget.thumbnailUrl ?? 'https://i.ytimg.com/vi/${widget.videoId}/hqdefault.jpg';

    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Container(
          color: Colors.black,
          child: _showInteractivePlayer && _controller != null
              ? WebViewWidget(controller: _controller!)
              : Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.network(
                      thumb,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const Center(
                        child: Icon(
                          Icons.movie_creation_outlined,
                          color: AppColors.inkMuted,
                          size: 44,
                        ),
                      ),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.15),
                            Colors.black.withValues(alpha: 0.55),
                          ],
                        ),
                      ),
                    ),
                    Center(
                      child: Material(
                        color: AppColors.accent.withValues(alpha: 0.94),
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: _openPlayer,
                          child: const Padding(
                            padding: EdgeInsets.all(14),
                            child: Icon(
                              Icons.play_arrow_rounded,
                              color: Colors.white,
                              size: 34,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: 10,
                      bottom: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.78),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          formatDuration(widget.durationSeconds),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 10,
                      bottom: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          'Toca para previsualizar',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
