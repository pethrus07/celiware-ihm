// Fotos das telas principais do app, para conferir com os olhos antes e
// depois de mexer em visual. Não faz parte da suíte (o nome não termina em `_test.dart`):
//
//   CAPTURAS_DIR=C:/pasta CAPTURAS_PREFIXO=antes flutter test test/capturas/capturas.dart
//
// Sem CAPTURAS_DIR não grava nada. Cada foto sai em 360 × 780 dp (o celular
// comum), com as fontes de verdade (IBM Plex e os ícones do Material), a
// máquina de demonstração rodando e o relógio do teste — a mesma tela sai
// igual a cada execução. As telas: primeiro uso, lista de projetos, telas do
// projeto, operação (normal, sem comunicação, confirmação de escrita e
// teclado numérico), editor, equipamentos, cadastro de equipamento,
// variáveis, ferramentas, regras, registros, alarmes, ajustes e Sobre, e a
// pergunta de apagar projeto. As de operação saem também no tema claro.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ihm/app/appearance.dart';
import 'package:ihm/app/project_controller.dart';
import 'package:ihm/core/modbus/modbus_client.dart';
import 'package:ihm/core/modbus/modbus_client_simulated.dart';
import 'package:ihm/core/theme/app_theme.dart';
import 'package:ihm/main.dart';
import 'package:ihm/models/device.dart';
import 'package:ihm/models/project.dart';
import 'package:ihm/screens/devices/device_form_page.dart';
import 'package:ihm/screens/editor/screen_editor_page.dart';
import 'package:ihm/screens/logs/logs_page.dart';
import 'package:ihm/screens/rules/rules_page.dart';
import 'package:ihm/screens/screen_run_page.dart';
import 'package:ihm/screens/settings_page.dart';
import 'package:ihm/screens/shell.dart';
import 'package:ihm/screens/tours.dart';
import 'package:ihm/services/cameras/camera_vault.dart';
import 'package:ihm/services/demo/demo_process.dart';
import 'package:ihm/services/demo/demo_project.dart';
import 'package:ihm/services/runtime/device_session.dart';
import 'package:ihm/services/runtime/hmi_runtime.dart';
import 'package:ihm/widgets/hmi/elements/control_elements.dart';
import 'package:ihm/widgets/hmi/hmi_canvas.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _size = Size(360, 780);

void main() {
  final out = Platform.environment['CAPTURAS_DIR'];
  final prefix = Platform.environment['CAPTURAS_PREFIXO'] ?? 'tela';

  late Directory dir;
  final clients = <SimulatedModbusClient>[];

  setUpAll(() async {
    sqfliteFfiInit();
    final flutterRoot = Platform.environment['FLUTTER_ROOT'];
    for (final (family, files) in [
      ('Plex', ['assets/fonts/IBMPlexSans-400.ttf', 'assets/fonts/IBMPlexSans-500.ttf', 'assets/fonts/IBMPlexSans-600.ttf', 'assets/fonts/IBMPlexSans-700.ttf']),
      ('PlexCondensed', ['assets/fonts/IBMPlexSansCondensed-SemiBold.ttf', 'assets/fonts/IBMPlexSansCondensed-Bold.ttf']),
      ('PlexMono', ['assets/fonts/IBMPlexMono-Regular.ttf', 'assets/fonts/IBMPlexMono-SemiBold.ttf']),
      if (flutterRoot != null) ('MaterialIcons', ['$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']),
    ]) {
      final loader = FontLoader(family);
      for (final f in files) {
        final file = File(f);
        if (file.existsSync()) loader.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
      }
      await loader.load();
    }
  });

  setUp(() async {
    // Registro de dados num SQLite de verdade e cofre de senhas em memória,
    // como nos testes da lista de projetos (trocar de projeto usa os dois).
    databaseFactoryOrNull = databaseFactoryFfiNoIsolate;
    CameraVault.instance = MemoryCameraVault();
    dir = await Directory.systemTemp.createTemp('ihm_capturas');
    clients.clear();
  });

  tearDown(() async {
    databaseFactoryOrNull = null;
    DemoRegistry.discard(DemoProject.deviceId);
    await AppearanceController.instance.set(Appearance.auto);
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
    } on FileSystemException {/* Windows ainda segurando o arquivo — é só a pasta temporária */}
  });

  Future<void> live(WidgetTester tester, int ms) async {
    for (var t = 0; t < ms; t += 100) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Deixa o disco de verdade responder (abrir e criar projeto gravam
  /// arquivo) e redesenha.
  Future<void> settle(WidgetTester tester, {int rounds = 6}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> snap(WidgetTester tester, String name) async {
    if (out == null) return;
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    await tester.runAsync(() async {
      final image = await layer.toImage(Offset.zero & _size, pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('${(Directory(out)..createSync(recursive: true)).path}/$prefix-$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  /// O cliente da demonstração, guardado para o teste "derrubar" a rede.
  ModbusClient factory(Device d) {
    final c = DeviceSession.defaultClientFactory(d);
    if (c is SimulatedModbusClient) clients.add(c);
    return c;
  }

  Future<ProjectController> boot(WidgetTester tester, {bool tours = true, Appearance appearance = Appearance.escuro, bool plant = false}) async {
    SharedPreferences.setMockInitialValues({
      if (tours)
        for (final (id, _, _) in Tours.catalog)
          for (final v in [1, 2]) 'tour:v$v:$id': true,
    });
    await AppearanceController.instance.set(appearance);
    Ind.use(AppearanceController.instance.resolve());
    final runtime = HmiRuntime(clientFactory: factory);
    final controller = ProjectController(library: PlantStore(root: dir), runtime: runtime);
    await tester.runAsync(controller.load);
    tester.view.physicalSize = _size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(CeliwareIhmApp(controller: controller, runtime: runtime));
    await settle(tester);
    if (plant) {
      final first = controller.openId!;
      for (final name in const ['Prensa 2', 'Esteira de saída']) {
        await tester.runAsync(() => controller.createProject(Project(name: name)));
        await settle(tester);
      }
      await tester.runAsync(() => controller.open(first));
      await settle(tester);
    }
    await live(tester, 800);
    return controller;
  }

  Future<void> shutdown(WidgetTester tester, ProjectController c) async {
    await tester.runAsync(c.flush);
    await tester.pumpWidget(const SizedBox());
    final done = c.runtime.dispose();
    await live(tester, 1200);
    await done;
    c.dispose();
  }

  NavigatorState nav(WidgetTester tester) => tester.state<NavigatorState>(find.byType(Navigator).first);

  Future<void> push(WidgetTester tester, Widget page, {int ms = 1200}) async {
    unawaited(nav(tester).push(MaterialPageRoute<void>(builder: (_) => page)));
    await live(tester, ms);
  }

  Future<void> pop(WidgetTester tester) async {
    nav(tester).pop();
    await live(tester, 600);
  }

  testWidgets('primeiro uso', (tester) async {
    final c = await boot(tester, tours: false);
    await live(tester, 1200);
    await snap(tester, 'primeiro-uso');
    await shutdown(tester, c);
  }, skip: out == null);

  testWidgets('projetos, telas e as cinco abas', (tester) async {
    final c = await boot(tester, plant: true);
    await snap(tester, 'telas-do-projeto');
    Shell.active!.showProjectList();
    await live(tester, 600);
    await snap(tester, 'projetos');
    // A pergunta de apagar projeto (ação que não tem volta).
    final other = c.projects.firstWhere((e) => e.id != c.openId);
    await tester.tap(find.byKey(ValueKey('menu-projeto-${other.id}')));
    await live(tester, 600);
    await snap(tester, 'projeto-menu');
    await tester.tap(find.text('Apagar'));
    await live(tester, 600);
    await snap(tester, 'apagar-projeto');
    await tester.tap(find.text('Cancelar'));
    await live(tester, 600);
    Shell.active!.showProjectScreens();
    for (final (i, name) in const [(Shell.devicesTab, 'equipamentos'), (Shell.tagsTab, 'variaveis'), (Shell.toolsTab, 'ferramentas'), (Shell.alarmsTab, 'alarmes')]) {
      Shell.active!.goTo(i);
      await live(tester, 1200);
      await snap(tester, name);
    }
    await shutdown(tester, c);
  }, skip: out == null);

  for (final a in const [Appearance.escuro, Appearance.claro]) {
    testWidgets('operação (${a.name})', (tester) async {
      final c = await boot(tester, appearance: a);
      final s = a == Appearance.claro ? '-claro' : '';
      await push(tester, const ScreenRunPage(screenId: DemoProject.operationScreenId), ms: 2000);
      await snap(tester, 'operacao$s');

      // Confirmação de escrita.
      await tester.tap(find.text('LIGA'));
      await live(tester, 500);
      await snap(tester, 'confirmar-escrita$s');
      await tester.tap(find.text('Cancelar'));
      await live(tester, 500);

      // Teclado numérico do ajuste.
      final input = find.byType(InputElement);
      if (input.evaluate().isNotEmpty) {
        await tester.ensureVisible(input.first);
        await live(tester, 300);
        await tester.tap(input.first);
        await live(tester, 600);
        await snap(tester, 'teclado-numerico$s');
        nav(tester).pop();
        await live(tester, 600);
        // De volta ao topo: as fotos seguintes mostram a faixa de status.
        await tester.drag(find.byType(HmiCanvas), const Offset(0, 900));
        await live(tester, 600);
      }

      // Equipamento parou de responder: o último valor fica, esmaecido.
      for (final cl in clients) {
        cl.failureRate = 1;
      }
      await live(tester, 4000);
      await snap(tester, 'sem-comunicacao$s');
      await tester.tap(find.text('LIGA'), warnIfMissed: false);
      await live(tester, 500);
      if (find.byKey(const ValueKey('confirmar-escrita')).evaluate().isNotEmpty) {
        await tester.tap(find.byKey(const ValueKey('confirmar-escrita')));
        await live(tester, 800);
      }
      await snap(tester, 'escrita-sem-comunicacao$s');
      await live(tester, 4500);
      for (final cl in clients) {
        cl.failureRate = 0;
      }
      await live(tester, 500);
      await pop(tester);

      await push(tester, const ScreenRunPage(screenId: DemoProject.leaderScreenId), ms: 2000);
      await snap(tester, 'lider$s');
      await pop(tester);
      await shutdown(tester, c);
    }, skip: out == null);
  }

  testWidgets('editor, equipamento, regras, registros, ajustes', (tester) async {
    final c = await boot(tester);
    await push(tester, const ScreenEditorPage(screenId: DemoProject.operationScreenId), ms: 1500);
    await snap(tester, 'editor');
    await pop(tester);

    await push(tester, DeviceFormPage(device: c.project.device(DemoProject.deviceId)));
    await snap(tester, 'equipamento-demo');
    await pop(tester);
    if (find.byKey(const ValueKey('descartar')).evaluate().isNotEmpty) {
      await tester.tap(find.byKey(const ValueKey('descartar')));
      await live(tester, 600);
    }

    await push(tester, const DeviceFormPage());
    await snap(tester, 'equipamento-novo');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -600));
    await live(tester, 600);
    await snap(tester, 'equipamento-novo-2');
    await pop(tester);
    if (find.byKey(const ValueKey('descartar')).evaluate().isNotEmpty) {
      await tester.tap(find.byKey(const ValueKey('descartar')));
      await live(tester, 600);
    }

    await push(tester, const RulesPage());
    await snap(tester, 'regras');
    await pop(tester);

    await push(tester, const LogsPage());
    await snap(tester, 'registros');
    await pop(tester);

    await push(tester, const SettingsPage());
    await snap(tester, 'ajustes');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -1200));
    await live(tester, 600);
    await snap(tester, 'sobre');
    await pop(tester);
    await shutdown(tester, c);
  }, skip: out == null);
}
