// Comando na tela em operação, do toque ao aviso: o que o operador vê.
//
// O motor (um pedido por escrita, erro certo × incerto, valor velho) é
// conferido contra o servidor Modbus de verdade em
// `test/runtime/chao_de_fabrica_test.dart`. Aqui é a tela: dedo que encosta
// duas vezes, o texto do aviso, a hora da última leitura e o valor esmaecido.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ihm/app/project_controller.dart';
import 'package:ihm/core/modbus/modbus_client_simulated.dart';
import 'package:ihm/core/modbus/modbus_exception.dart';
import 'package:ihm/core/modbus/modbus_memory.dart';
import 'package:ihm/main.dart';
import 'package:ihm/screens/tours.dart';
import 'package:ihm/services/demo/demo_process.dart';
import 'package:ihm/services/demo/demo_project.dart';
import 'package:ihm/services/runtime/hmi_runtime.dart';
import 'package:ihm/services/runtime/tag_store.dart';
import 'package:ihm/services/storage/project_repository.dart';
import 'package:ihm/widgets/common/common.dart';
import 'package:ihm/widgets/hmi/hmi_frame.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// O CLP da demonstração, com defeitos que se ligam no meio do teste.
class _Clp extends SimulatedModbusClient {
  _Clp(ModbusMemory memory, {super.latency}) : super(memory: memory);

  /// Pedidos de escrita que chegaram ao "equipamento".
  int writes = 0;

  /// Grava e não responde (a resposta se perde no caminho).
  bool loseAnswer = false;

  /// Cabo fora: nada chega.
  bool off = false;

  /// Lê, mas não responde a mais nada (queda no meio do uso).
  bool silent = false;

  @override
  Future<Uint8List> transact(Uint8List requestPdu) async {
    if (off) throw const ModbusConnectionError('cabo fora');
    if (silent) throw const ModbusTimeout('sem resposta');
    final isWrite = const {5, 6, 15, 16}.contains(requestPdu[0]);
    if (isWrite) writes++;
    final answer = await super.transact(requestPdu);
    if (isWrite && loseAnswer) throw const ModbusTimeout('resposta perdida');
    return answer;
  }
}

void main() {
  WidgetController.hitTestWarningShouldBeFatal = true;

  late Directory dir;
  late _Clp clp;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      for (final (id, _, _) in Tours.catalog) for (final v in [1, 2]) 'tour:v$v:$id': true,
    });
    dir = await Directory.systemTemp.createTemp('ihm_escrita');
  });

  tearDown(() async {
    DemoRegistry.discard(DemoProject.deviceId);
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
    } on FileSystemException {/* Windows ainda segurando o arquivo */}
  });

  Future<void> live(WidgetTester tester, int ms) async {
    for (var t = 0; t < ms; t += 100) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// App com a demonstração e a tela de operação aberta.
  Future<ProjectController> open(WidgetTester tester, {bool confirm = true, Duration latency = const Duration(milliseconds: 15)}) async {
    final runtime = HmiRuntime(clientFactory: (d) => clp = _Clp(DemoRegistry.forDevice(d.id).memory, latency: latency));
    final c = ProjectController(repository: ProjectRepository(directory: dir), runtime: runtime);
    await tester.runAsync(c.load);
    if (!confirm) c.saveScreen(c.project.screen(DemoProject.operationScreenId)!.copyWith(confirmWrites: false));
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(CeliwareIhmApp(controller: c, runtime: runtime));
    await live(tester, 600);
    await tester.tap(find.byKey(const ValueKey('tela-${DemoProject.operationScreenId}')));
    await live(tester, 1500);
    expect(find.textContaining('Online'), findsOneWidget);
    return c;
  }

  Future<void> shutdown(WidgetTester tester, ProjectController c) async {
    await tester.pumpWidget(const SizedBox());
    final done = c.runtime.dispose();
    await live(tester, 1200);
    await done;
    c.dispose();
  }

  bool coil() => DemoRegistry.forDevice(DemoProject.deviceId).memory.bit(ModbusArea.coil, DemoMap.coilRun);

  group('um toque, uma escrita', () {
    testWidgets('dois toques seguidos no botão abrem uma pergunta só e mandam um pedido', (tester) async {
      final c = await open(tester);
      await tester.tap(find.text('LIGA'));
      // O dedo encostou de novo antes de a pergunta aparecer.
      await tester.tap(find.text('LIGA'), warnIfMissed: false);
      await live(tester, 400);
      expect(find.byKey(const ValueKey('confirmar-escrita')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('confirmar-escrita')));
      await live(tester, 800);
      expect(find.byKey(const ValueKey('confirmar-escrita')), findsNothing, reason: 'não ficou outra pergunta atrás');
      expect(clp.writes, 1);
      expect(coil(), isTrue);
      await shutdown(tester, c);
    });

    testWidgets('tela sem confirmação, rede lenta: o segundo toque não manda outro pedido', (tester) async {
      final c = await open(tester, confirm: false, latency: const Duration(milliseconds: 300));
      await tester.tap(find.text('LIGA'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.text('LIGA'));
      await live(tester, 1500);
      expect(clp.writes, 1);
      expect(coil(), isTrue);
      // Terminado o primeiro, o botão volta a aceitar comando.
      await tester.tap(find.text('LIGA'));
      await live(tester, 1500);
      expect(clp.writes, 2);
      expect(coil(), isFalse);
      await shutdown(tester, c);
    });
  });

  group('o aviso diz a verdade', () {
    testWidgets('gravou e a resposta se perdeu: "Sem confirmação", nunca "Não gravou"', (tester) async {
      final c = await open(tester, confirm: false);
      clp.loseAnswer = true;
      await tester.tap(find.text('LIGA'));
      await live(tester, 600);
      expect(coil(), isTrue, reason: 'o equipamento recebeu o comando');
      expect(find.text('Sem confirmação: sem resposta do equipamento. Confira o valor antes de repetir.'), findsOneWidget);
      expect(find.textContaining('Não gravou'), findsNothing);
      expect(clp.writes, 1, reason: 'o app não repete sozinho');
      await shutdown(tester, c);
    });

    testWidgets('sem conexão: "Não gravou", e nada chega ao equipamento', (tester) async {
      final c = await open(tester, confirm: false);
      clp.off = true;
      await tester.tap(find.text('LIGA'));
      await live(tester, 600);
      expect(find.text('Não gravou: sem conexão com o equipamento.'), findsOneWidget);
      expect(clp.writes, 0);
      expect(coil(), isFalse);
      await shutdown(tester, c);
    });
  });

  group('sem comunicação', () {
    testWidgets('a faixa do topo mostra a hora da última leitura, sem empurrar a tela', (tester) async {
      final c = await open(tester);
      expect(find.text('Última leitura'), findsNothing);
      final before = tester.getRect(find.byKey(const ValueKey('el-op_liga')));

      clp.silent = true;
      await live(tester, 1500);
      expect(find.text('Sem resposta do equipamento'), findsOneWidget);
      expect(find.text('Última leitura'), findsOneWidget);
      final at = c.runtime.health(DemoProject.deviceId)!.value.lastOkAt!;
      expect(find.text(LastReadNote.format(at)), findsOneWidget);
      expect(tester.getRect(find.byKey(const ValueKey('el-op_liga'))), before, reason: 'o botão não muda de lugar');

      clp.silent = false;
      await live(tester, 12000); // a nova tentativa espera até 10 s
      expect(find.textContaining('Online'), findsOneWidget);
      expect(find.text('Última leitura'), findsNothing);
      expect(tester.getRect(find.byKey(const ValueKey('el-op_liga'))), before);
      await shutdown(tester, c);
    });

    test('hora da última leitura: só a hora no mesmo dia, dia e hora depois', () {
      final now = DateTime(2026, 12, 3, 9, 0);
      expect(LastReadNote.format(DateTime(2026, 12, 3, 8, 5, 7), now: now), '08:05:07');
      expect(LastReadNote.format(DateTime(2026, 12, 2, 23, 59, 30), now: now), '02/12 23:59');
    });

    testWidgets('valor de uma visita anterior, esperando a leitura nova, aparece esmaecido', (tester) async {
      Future<bool> dimmed(TagReading r) async {
        await tester.pumpWidget(MaterialApp(
          home: Center(
            child: SizedBox(
              width: 160,
              height: 120,
              child: HmiFrame(label: 'Velocidade', needsTag: false, reading: r, child: const Text('55')),
            ),
          ),
        ));
        return find.ancestor(of: find.text('55'), matching: find.byWidgetPredicate((w) => w is Opacity && w.opacity < 1)).evaluate().isNotEmpty;
      }

      final read = TagReading(value: 55, quality: TagQuality.good, at: DateTime.now());
      expect(await dimmed(read), isFalse);
      expect(await dimmed(read.expire()), isTrue, reason: 'valor velho nunca aparece como atual');
      expect(await dimmed(read.degrade(TagQuality.commLost, 'sem resposta do equipamento')), isTrue);
      expect(await dimmed(TagReading.waiting), isFalse, reason: 'sem valor nenhum: mostra "---" normal');
    });
  });

  testWidgets('teclado numérico: a tecla de apagar é um desenho e apaga', (tester) async {
    final c = await open(tester);
    await tester.tap(find.byKey(const ValueKey('el-op_sp')));
    await live(tester, 500);
    expect(find.byIcon(Icons.backspace_outlined), findsOneWidget);
    for (final k in ['1', '2', '⌫', '5']) {
      await tester.tap(find.byKey(ValueKey('tecla-$k')));
      await tester.pump();
    }
    expect(find.descendant(of: find.byKey(const ValueKey('numpad-visor')), matching: find.text('15')), findsOneWidget);
    await shutdown(tester, c);
  });
}
