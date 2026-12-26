import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:chan_kline/data/kline_cache_prune.dart';
import 'package:chan_kline/data/kline_cache_store.dart';
import 'package:chan_kline/models/kline_bar.dart';

void main() {
  test('prune 按单 code 预算淘汰最旧项并保留受保护文件', () async {
    final root = await Directory.systemTemp.createTemp('kline_cache_prune_');
    final sep = Platform.pathSeparator;
    try {
      final dir = Directory('${root.path}${sep}.kline_cache${sep}v2${sep}002269');
      await dir.create(recursive: true);
      final oldCsv = File('${dir.path}${sep}old.csv');
      final oldMeta = File('${oldCsv.path}.meta.json');
      final newCsv = File('${dir.path}${sep}new.csv');
      final newMeta = File('${newCsv.path}.meta.json');
      await oldCsv.writeAsBytes(List.filled(60, 1));
      await oldMeta.writeAsBytes(List.filled(10, 1));
      await newCsv.writeAsBytes(List.filled(60, 1));
      await newMeta.writeAsBytes(List.filled(10, 1));
      final oldTime = DateTime.now().subtract(const Duration(hours: 2));
      await oldCsv.setLastModified(oldTime);
      await oldMeta.setLastModified(oldTime);

      // 旧版本目录、孤儿临时文件应清理；外部用户文件与旧格式目录不得触碰。
      final oldVersion = Directory('${root.path}${sep}.kline_cache${sep}v1');
      await oldVersion.create(recursive: true);
      final oldVersionFile = File('${oldVersion.path}${sep}x.csv');
      await oldVersionFile.writeAsString('old');
      final staleTmp = File('${dir.path}${sep}new.csv.tmp-123');
      await staleTmp.writeAsString('tmp');
      await staleTmp.setLastModified(DateTime.now().subtract(const Duration(days: 2)));
      final userFile = File('${root.path}${sep}user.csv');
      await userFile.writeAsString('user-data');
      final legacyDir = Directory('${root.path}${sep}.kline_cache${sep}002269');
      await legacyDir.create(recursive: true);
      final legacyFile = File('${legacyDir.path}${sep}legacy.csv');
      await legacyFile.writeAsString('legacy');

      KlineCachePrune.pruneSync(
        dataRoot: root.path,
        perCodeLimit: 100,
        globalLimit: 1000,
      );

      expect(oldCsv.existsSync(), isFalse);
      expect(oldMeta.existsSync(), isFalse);
      expect(newCsv.existsSync(), isTrue);
      expect(newMeta.existsSync(), isTrue);
      expect(oldVersionFile.existsSync(), isFalse);
      expect(staleTmp.existsSync(), isFalse);
      expect(userFile.existsSync(), isTrue);
      expect(legacyFile.existsSync(), isTrue);
    } finally {
      await root.delete(recursive: true);
    }
  });

  test('prune 全局预算跨 code 淘汰最旧项', () async {
    final root = await Directory.systemTemp.createTemp('kline_cache_prune_g_');
    final sep = Platform.pathSeparator;
    try {
      Future<File> put(String code, String name, DateTime mtime) async {
        final dir = Directory('${root.path}${sep}.kline_cache${sep}v2$sep$code');
        await dir.create(recursive: true);
        final f = File('${dir.path}${sep}$name.csv');
        await f.writeAsBytes(List.filled(50, 1));
        await File('${f.path}.meta.json').writeAsBytes(List.filled(10, 1));
        await f.setLastModified(mtime);
        await File('${f.path}.meta.json').setLastModified(mtime);
        return f;
      }

      final oldFile = await put('000001', 'a', DateTime.now().subtract(const Duration(days: 3)));
      final newFile = await put('000002', 'b', DateTime.now());
      KlineCachePrune.pruneSync(
        dataRoot: root.path,
        perCodeLimit: 1000,
        globalLimit: 70,
      );
      expect(oldFile.existsSync(), isFalse);
      expect(newFile.existsSync(), isTrue);
    } finally {
      await root.delete(recursive: true);
    }
  });

  test('读取命中会 touch mtime，作为 LRU 续命依据', () async {
    final root = await Directory.systemTemp.createTemp('kline_cache_touch_');
    try {
      final path = await KlineCacheStore.write(
        dataRoot: root.path,
        code: '002269',
        period: '1d',
        tickSource: 'file',
        quoteMode: 'native',
        firstNTicks: 0,
        firstNBars: 0,
        fullHistory: false,
        requestedBegin: '2024/01/02 09:30:00',
        requestedEnd: '2024/01/02 15:00:00',
        bars: [
          KlineBar(
            idx: 0,
            timeMs: KlineCacheStore.parseTimeMs('2024/01/02 15:00:00')!
                .millisecondsSinceEpoch,
            timeText: '2024/01/02 15:00:00',
            open: 10,
            high: 11,
            low: 9,
            close: 10,
            volume: 100,
            amount: 1000,
          ),
        ],
        lastBarClosed: true,
      );
      expect(path, isNotNull);
      final old = DateTime.now().subtract(const Duration(days: 2));
      await File(path!).setLastModified(old);
      final hit = await KlineCacheStore.lookup(
        dataRoot: root.path,
        code: '002269',
        period: '1d',
        tickSource: 'file',
        quoteMode: 'native',
        firstNTicks: 0,
        firstNBars: 0,
        fullHistory: false,
        requestedBegin: '2024/01/02 09:30:00',
        requestedEnd: '2024/01/02 15:00:00',
      );
      expect(hit, isNotNull);
      expect(File(path).lastModifiedSync().isAfter(old), isTrue);
    } finally {
      await root.delete(recursive: true);
    }
  });
}