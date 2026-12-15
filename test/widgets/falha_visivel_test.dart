// Falha que não pode passar em silêncio: o projeto que não foi gravado no
// aparelho e o pedaço de tela que não pôde ser desenhado.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ihm/app/project_controller.dart';
import 'package:ihm/main.dart';
import 'package:ihm/models/project.dart';
import 'package:ihm/screens/tours.dart';
import 'package:ihm/services/demo/demo_process.dart';
import 'package:ihm/services/demo/demo_project.dart';
import 'package:ihm/services/runtime/hmi_runtime.dart';
import 'package:ihm/services/storage/project_repository.dart';
import 'package:ihm/widgets/common/common.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Repositório que deixa de gravar quando o teste manda (aparelho sem espaço).
class _FullDisk extends ProjectRepository {
  _FullDisk({super.directory});

  bool full = false;

  @override
  Future<void> save(Project project) async {
    if (full) throw const FileSystemException('sem espaço no aparelho');
    return super.save(project);
  }
}

void main() {
  late Directory dir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      for (final (id, _, _) in Tours.catalog) for (final v in [1, 2]) 'tour:v$v:$id': true,
    });
    dir = await Directory.systemTemp.createTemp('ihm_falha');
  });

  tearDown(() async {
    DemoRegistry.discard(DemoProject.deviceId);
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
    } on FileSystemException {/* Windows ainda segurando o arquivo */}
  });

  testWidgets('projeto que não gravou: aviso na tela até uma gravação dar certo', (tester) async {
    final runtime = HmiRuntime();
    final repo = _FullDisk(directory: dir);
    final c = ProjectController(repository: repo, runtime: runtime);
    await tester.runAsync(c.load);
    await tester.pumpWidget(CeliwareIhmApp(controller: c, runtime: runtime));
    await tester.pump(const Duration(milliseconds: 600));
    const notice = ValueKey('aviso-nao-salvou');
    expect(c.saveFailed.value, isFalse);
    expect(find.byKey(notice), findsNothing);

    repo.full = true;
    c.rename('Linha 2');
    await tester.pump(const Duration(milliseconds: 500)); // a gravação espera 400 ms
    await tester.pump(const Duration(milliseconds: 500));
    expect(c.saveFailed.value, isTrue);
    expect(find.byKey(notice), findsOneWidget);
    expect(find.textContaining('Não consegui salvar o projeto'), findsOneWidget);

    // Espaço liberado: a alteração seguinte grava e o aviso sai.
    repo.full = false;
    c.rename('Linha 3');
    await tester.pump(const Duration(milliseconds: 500));
    // Gravar é disco de verdade: cada passo (escrever, renomear) termina
    // fora do relógio do teste.
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(c.saveFailed.value, isFalse);
    expect(find.byKey(notice), findsNothing);
    final saved = ProjectRepository.decode(File('${dir.path}/${ProjectRepository.fileName}').readAsBytesSync());
    expect(saved.name, 'Linha 3');

    await tester.pumpWidget(const SizedBox());
    final done = runtime.dispose();
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await done;
    c.dispose();
  });

  test('ir para segundo plano tenta de novo a gravação que falhou', () async {
    final runtime = HmiRuntime();
    final repo = _FullDisk(directory: dir);
    final c = ProjectController(repository: repo, runtime: runtime);
    await c.load();
    repo.full = true;
    c.rename('Linha 2');
    await c.flush();
    expect(c.saveFailed.value, isTrue);
    repo.full = false;
    await c.flush();
    expect(c.saveFailed.value, isFalse);
    expect(ProjectRepository.decode(File('${dir.path}/${ProjectRepository.fileName}').readAsBytesSync()).name, 'Linha 2');
    await runtime.dispose();
    c.dispose();
  });

  testWidgets('pedaço de tela que falhou ao desenhar: aviso curto, sem depender de tema', (tester) async {
    await tester.pumpWidget(const SizedBox(width: 200, height: 80, child: BrokenPart()));
    expect(find.text(BrokenPart.text), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
