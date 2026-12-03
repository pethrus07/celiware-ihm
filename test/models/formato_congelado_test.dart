// O arquivo de quem já usa o app continua abrindo e saindo igual.
//
// `test/fixtures/projeto_demo_1_5_0.json` e `planta_demo_1_5_0.json` são o
// projeto de demonstração gravado pelo código da versão 1.5.0 (projeto
// avulso, `schemaVersion` 1, e planta inteira, `schemaVersion` 2). Ficam
// congelados: este teste lê cada um e grava de novo, e o resultado tem de
// ser o mesmo conteúdo, campo a campo.
//
// Se este teste quebrar, o formato mudou. Mudança que só acrescenta campo
// opcional não quebra (campo ausente não aparece no arquivo). Mudança que
// altera o que já existe pede o caminho do §10.4 da ARQUITETURA: subir a
// versão do arquivo e migrar na leitura. Os arquivos congelados NÃO são
// regravados para o teste passar: entra um arquivo novo, da versão nova, ao
// lado destes.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ihm/models/plant.dart';
import 'package:ihm/services/demo/demo_project.dart';
import 'package:ihm/services/storage/project_repository.dart';

void main() {
  List<int> fixture(String name) => File('test/fixtures/$name').readAsBytesSync();
  Object? parsed(List<int> bytes) => jsonDecode(utf8.decode(bytes));

  test('projeto avulso da 1.5.0: ler e gravar devolve o mesmo conteúdo', () {
    final bytes = fixture('projeto_demo_1_5_0.json');
    final project = ProjectRepository.decode(bytes);
    expect(project.devices, hasLength(2));
    expect(project.tags, hasLength(19));
    expect(project.screens, hasLength(2));
    expect(project.rules, hasLength(1));
    expect(project.recipeTypes, hasLength(1));
    expect(project.recipes, hasLength(2));
    expect(parsed(ProjectRepository.encode(project)), parsed(bytes));
  });

  test('planta inteira da 1.5.0: ler e gravar devolve o mesmo conteúdo', () {
    final bytes = fixture('planta_demo_1_5_0.json');
    final file = ProjectRepository.decodeFile(bytes);
    expect(file, isA<PlantFile>());
    final plant = (file as PlantFile).plant;
    expect(plant.name, 'Fábrica de teste');
    expect(plant.projects.single.id, 'p_demo');
    expect(parsed(ProjectRepository.encodePlant(plant)), parsed(bytes));
  });

  test('projeto avulso abre como planta de um projeto só, sem perder nada', () {
    final bytes = fixture('projeto_demo_1_5_0.json');
    final plant = ProjectRepository.decodePlant(bytes, newProjectId: () => 'p_novo');
    expect(plant.projects.single.id, 'p_novo');
    expect(parsed(ProjectRepository.encode(plant.projects.single.project)), parsed(bytes));
  });

  test('a demonstração de hoje ainda grava o arquivo da 1.5.0', () {
    // Quem mexer na demonstração de propósito regrava este arquivo num
    // commit à parte; mudar o formato sem querer aparece aqui.
    expect(parsed(ProjectRepository.encode(DemoProject.build())), parsed(fixture('projeto_demo_1_5_0.json')));
  });

  test('chave que esta versão não conhece na tela é devolvida ao salvar', () {
    final raw = parsed(fixture('projeto_demo_1_5_0.json')) as Map<String, dynamic>;
    ((raw['screens'] as List).first as Map<String, dynamic>)['campoDoFuturo'] = {'a': 1};
    final again = parsed(ProjectRepository.encode(ProjectRepository.decode(utf8.encode(jsonEncode(raw))))) as Map<String, dynamic>;
    expect(((again['screens'] as List).first as Map)['campoDoFuturo'], {'a': 1});
  });

  test('arquivo de versão mais nova é recusado com aviso, nunca aberto pela metade', () {
    final raw = parsed(fixture('planta_demo_1_5_0.json')) as Map<String, dynamic>;
    raw['schemaVersion'] = Plant.schemaVersion + 1;
    expect(
      () => ProjectRepository.decodeFile(utf8.encode(jsonEncode(raw))),
      throwsA(isA<ProjectFormatError>().having((e) => e.message, 'aviso', contains('Atualize o app'))),
    );
  });
}
