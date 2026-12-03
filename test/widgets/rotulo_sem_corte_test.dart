// Nenhum texto da tela em operação some sem aviso.
//
// "AJUSTE DE VELOCIDADE" aparecia só como "AJUSTE DE" entre 360 e 390 dp de
// largura: a conta do rótulo esquecia a borda do cartão (1 dp de cada lado),
// dizia que cabia numa linha, o texto quebrava na tela e a segunda linha era
// cortada sem "…". Aqui as duas telas da demonstração abrem nas larguras de
// celular mais comuns, com a fonte de verdade, e nenhum parágrafo pode passar
// do limite de linhas.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ihm/app/project_controller.dart';
import 'package:ihm/main.dart';
import 'package:ihm/screens/tours.dart';
import 'package:ihm/services/demo/demo_process.dart';
import 'package:ihm/services/demo/demo_project.dart';
import 'package:ihm/services/runtime/hmi_runtime.dart';
import 'package:ihm/services/storage/project_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory dir;
  setUpAll(() async {
    for (final (family, files) in [
      ('Plex', ['IBMPlexSans-400', 'IBMPlexSans-500', 'IBMPlexSans-600', 'IBMPlexSans-700']),
      ('PlexCondensed', ['IBMPlexSansCondensed-SemiBold', 'IBMPlexSansCondensed-Bold']),
      ('PlexMono', ['IBMPlexMono-Regular', 'IBMPlexMono-SemiBold']),
    ]) {
      final loader = FontLoader(family);
      for (final f in files) {
        loader.addFont(Future.value(ByteData.sublistView(File('assets/fonts/$f.ttf').readAsBytesSync())));
      }
      await loader.load();
    }
  });
  setUp(() async {
    SharedPreferences.setMockInitialValues({
      for (final (id, _, _) in Tours.catalog) for (final v in [1, 2]) 'tour:v$v:$id': true,
    });
    dir = await Directory.systemTemp.createTemp('ihm_corte');
  });
  tearDown(() async {
    DemoRegistry.discard(DemoProject.deviceId);
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
    } on FileSystemException {/* ok */}
  });

  for (final w in [320.0, 360.0, 375.0, 390.0, 412.0]) {
    for (final id in [DemoProject.operationScreenId, DemoProject.leaderScreenId]) {
      testWidgets('nenhum texto cortado em $w dp · $id', (tester) async {
        final runtime = HmiRuntime();
        final c = ProjectController(repository: ProjectRepository(directory: dir), runtime: runtime);
        await tester.runAsync(c.load);
        tester.view.physicalSize = Size(w, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(CeliwareIhmApp(controller: c, runtime: runtime));
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.tap(find.byKey(ValueKey('tela-$id')));
        for (var i = 0; i < 15; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        final cut = <String>[];
        for (final p in tester.renderObjectList<RenderParagraph>(find.byType(RichText))) {
          if (p.didExceedMaxLines) cut.add('"${p.text.toPlainText()}" (${p.size.width.toStringAsFixed(1)} dp)');
        }
        expect(cut, isEmpty, reason: 'texto cortado em $w dp');
        await tester.pumpWidget(const SizedBox());
        final done = c.runtime.dispose();
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await done;
        c.dispose();
      });
    }
  }
}
