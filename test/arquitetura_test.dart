// As camadas de `lib/` só apontam para baixo (ARQUITETURA §2.1):
//
//   core  ←  models  ←  services  ←  widgets  ←  screens
//
// `core` (protocolos, tema) não conhece ninguém; `models` só o `core`;
// `services` não conhece interface; `widgets` não conhece tela. `app` junta
// tudo e fica de fora da regra.
//
// O que já fura a regra hoje está listado em [known], arquivo por arquivo.
// A lista só encolhe: importação nova fora da ordem quebra o teste, e
// exceção que deixou de existir também (para sair da lista).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Camada → camadas que ela não pode importar.
const forbidden = <String, Set<String>>{
  'core': {'models', 'services', 'widgets', 'screens', 'app'},
  'models': {'services', 'widgets', 'screens', 'app'},
  'services': {'widgets', 'screens', 'app'},
  'widgets': {'screens'},
};

/// Exceções conhecidas ("quem importa -> o que importa").
const known = <String>{
  // Motores que leem o projeto aberto direto do controlador.
  'lib/services/alarms/alarm_engine.dart -> lib/app/project_controller.dart',
  'lib/services/logging/data_logger.dart -> lib/app/project_controller.dart',
  'lib/services/rules/rule_engine.dart -> lib/app/project_controller.dart',
  'lib/services/voice/voice_announcer.dart -> lib/app/project_controller.dart',
  // Componentes que abrem uma tela ao tocar.
  'lib/widgets/alarms/alarm_widgets.dart -> lib/screens/alarms_page.dart',
  'lib/widgets/alarms/alarm_widgets.dart -> lib/screens/shell.dart',
  'lib/widgets/cameras/camera_pick.dart -> lib/screens/cameras/camera_form_page.dart',
  'lib/widgets/hmi/elements/control_elements.dart -> lib/screens/cameras/camera_view_page.dart',
};

String layerOf(String path) {
  final parts = path.split('/');
  return parts.length > 2 ? parts[1] : 'raiz';
}

/// "a/b/../c" → "a/c".
String normalize(String path) {
  final out = <String>[];
  for (final p in path.split('/')) {
    if (p == '..') {
      out.removeLast();
    } else if (p != '.' && p.isNotEmpty) {
      out.add(p);
    }
  }
  return out.join('/');
}

void main() {
  test('nenhuma camada importa de cima', () {
    final directive = RegExp(r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''');
    final found = <String>{};
    final files = Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'));
    for (final file in files) {
      final path = file.path.replaceAll(r'\', '/');
      final blocked = forbidden[layerOf(path)];
      if (blocked == null) continue;
      for (final line in file.readAsLinesSync()) {
        final uri = directive.firstMatch(line)?.group(1);
        if (uri == null || uri.startsWith('dart:')) continue;
        final String target;
        if (uri.startsWith('package:ihm/')) {
          target = 'lib/${uri.substring('package:ihm/'.length)}';
        } else if (uri.startsWith('package:')) {
          continue;
        } else {
          target = normalize('${path.substring(0, path.lastIndexOf('/'))}/$uri');
        }
        if (blocked.contains(layerOf(target))) found.add('$path -> $target');
      }
    }
    expect(files, isNotEmpty);
    expect(found.difference(known), isEmpty, reason: 'importação nova contra a ordem das camadas');
    expect(known.difference(found), isEmpty, reason: 'exceção que já não existe: tire da lista');
  });
}
