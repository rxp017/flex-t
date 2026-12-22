import 'dart:convert';
import 'dart:io';

import 'package:integration_test/integration_test_driver.dart';

Future<void> main() {
  return integrationDriver(
    responseDataCallback: (data) async {
      if (data == null) return;
      final outDir = Directory('build/perf');
      if (!outDir.existsSync()) {
        outDir.createSync(recursive: true);
      }

      for (final key in ['overview_scroll', 'interactions']) {
        final raw = data[key];
        if (raw is Map<String, dynamic>) {
          final file = File('${outDir.path}/$key.timeline_summary.json');
          await file.writeAsString(
            const JsonEncoder.withIndent('  ').convert(raw),
          );
          String fmt(String k) {
            final v = raw[k];
            return v is num ? v.toStringAsFixed(2) : 'n/a';
          }

          stdout.writeln(
            '[PerfSummary:$key] '
            'avg_build=${fmt('average_frame_build_time_millis')}ms '
            'p90_build=${fmt('90th_percentile_frame_build_time_millis')}ms '
            'p99_build=${fmt('99th_percentile_frame_build_time_millis')}ms | '
            'avg_raster=${fmt('average_frame_rasterizer_time_millis')}ms '
            'p90_raster=${fmt('90th_percentile_frame_rasterizer_time_millis')}ms '
            'p99_raster=${fmt('99th_percentile_frame_rasterizer_time_millis')}ms | '
            'frames=${raw['frame_count']}',
          );
        }
      }

      final meta = data['meta'];
      if (meta != null) {
        stdout.writeln('[PerfMeta] ${jsonEncode(meta)}');
      }
    },
  );
}
