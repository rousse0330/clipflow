import 'package:clipflow/main.dart';
import 'package:clipflow/models/clip_models.dart';
import 'package:clipflow/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('YouTube URL extraction', () {
    test('extracts IDs from supported YouTube formats', () {
      expect(extractYouTubeVideoId('https://www.youtube.com/watch?v=dQw4w9WgXcQ'), 'dQw4w9WgXcQ');
      expect(extractYouTubeVideoId('https://youtu.be/dQw4w9WgXcQ?t=15'), 'dQw4w9WgXcQ');
      expect(extractYouTubeVideoId('https://m.youtube.com/shorts/abc123DEF45'), 'abc123DEF45');
      expect(extractYouTubeVideoId('https://www.youtube.com/live/xyz987_-ABC'), 'xyz987_-ABC');
    });

    test('rejects invalid or non-YouTube URLs', () {
      expect(extractYouTubeVideoId(''), isNull);
      expect(extractYouTubeVideoId('https://example.com/watch?v=dQw4w9WgXcQ'), isNull);
      expect(extractYouTubeVideoId('https://www.youtube.com/watch?v=123'), isNull);
    });
  });

  group('Time formatting and parsing', () {
    test('formats durations cleanly', () {
      expect(formatDuration(0), '00:00');
      expect(formatDuration(65), '01:05');
      expect(formatDuration(3661), '1:01:01');
    });

    test('parses timestamps cleanly', () {
      expect(parseTimestamp('45'), 45);
      expect(parseTimestamp('01:30'), 90);
      expect(parseTimestamp('1:02:03'), 3723);
      expect(parseTimestamp('01:99'), isNull);
      expect(parseTimestamp('bad'), isNull);
    });
  });

  group('Server URL normalization', () {
    test('normalizes missing scheme and trailing slashes', () {
      expect(StorageService.normalizeServerUrl('api.clipflow.app///'), 'http://api.clipflow.app');
      expect(
        StorageService.normalizeServerUrl('https://api.clipflow.app/'),
        'https://api.clipflow.app',
      );
    });
  });

  testWidgets('ClipFlowApp renders main navigation tabs', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const ClipFlowApp());
    await tester.pumpAndSettle();

    expect(find.text('ClipFlow'), findsOneWidget);
    expect(find.text('Crear'), findsOneWidget);
    expect(find.text('Clips'), findsOneWidget);
    expect(find.text('Ajustes'), findsOneWidget);
  });
}
