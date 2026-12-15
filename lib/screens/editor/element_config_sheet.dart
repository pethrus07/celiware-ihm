import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../../app/app_scope.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/image_util.dart';
import '../../models/camera.dart';
import '../../models/hmi_screen.dart';
import '../../models/project.dart';
import '../../models/tag.dart';
import '../../services/runtime/tag_codec.dart';
import '../../widgets/cameras/camera_pick.dart';
import '../../widgets/common/common.dart';
import '../../widgets/hmi/element_catalog.dart';
import '../../widgets/hmi/elements/control_elements.dart';
import '../../widgets/hmi/elements/indicator_elements.dart';
import '../../widgets/hmi/elements/table_element.dart';
import '../../widgets/hmi/hmi_canvas.dart';
import '../../widgets/hmi/hmi_frame.dart';
import '../../widgets/hmi/live_tags.dart';
import '../../widgets/hmi/write_actions.dart';
import '../tags/tag_form_page.dart';
import 'oee_config.dart';
import 'table_config.dart';

part 'element_config_fields.dart';
part 'element_config_tags.dart';

/// Configuração de um elemento: prévia ao vivo no topo, campos do tipo
/// embaixo. Tudo salva na hora (sem botão Salvar).
///
/// Só mostra o que faz sentido para o tipo — botão não pergunta mínimo e
/// máximo; medidor não pergunta cor de "ligado". A lista de variáveis mostra
/// só as compatíveis (o botão de pulso não oferece variável numérica) e tem
/// "Criar variável" ali mesmo, para não precisar sair do editor.
class ElementConfigSheet extends StatelessWidget {
  const ElementConfigSheet({super.key, required this.screenId, required this.elementId, this.panel = false});

  final String screenId;
  final String elementId;

  /// No painel lateral fixo do editor (tablet, TB-4) em vez da folha que sobe.
  final bool panel;

  static Future<void> show(BuildContext context, {required String screenId, required String elementId}) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => ElementConfigSheet(screenId: screenId, elementId: elementId),
      );

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.watch(context);
    final project = scope.controller.project;
    final screen = project.screen(screenId);
    final e = screen?.elements.where((x) => x.id == elementId).firstOrNull;
    if (screen == null || e == null) return const SizedBox(height: 120);
    final info = ElementCatalog.of(e.type);

    void save(HmiElement next) {
      scope.controller.saveScreen(screen.copyWith(elements: [
        for (final x in screen.elements) x.id == next.id ? next : x,
      ]));
    }

    void set(String key, Object? value) => save(e.withProp(key, value));

    // Todas as variáveis ao vivo enquanto a folha está aberta: a lista de
    // escolha mostra o valor de cada uma, o que ajuda a achar a certa.
    // No painel lateral (tablet) a folha fica parada, do tamanho do painel.
    return LiveTags(
      tagIds: {for (final t in project.tags) t.id},
      child: DraggableScrollableSheet(
      expand: panel,
      initialChildSize: panel ? 1 : 0.86,
      minChildSize: panel ? 1 : 0.25,
      maxChildSize: panel ? 1 : 0.96,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: EdgeInsets.fromLTRB(Ind.page, panel ? Ind.page : 0, Ind.page, 40),
        children: [
          Row(children: [
            Icon(info.icon, color: Ind.accent),
            const SizedBox(width: 10),
            Expanded(child: Text(info.name, style: Theme.of(context).textTheme.titleLarge)),
          ]),
          const SizedBox(height: 12),
          _Preview(element: e, bare: ElementCatalog.drawnBare(screen, e)),
          const SizedBox(height: 8),
          ..._fields(context, project, e, info, set, save),
        ],
      ),
      ),
    );
  }

  List<Widget> _fields(BuildContext context, Project project, HmiElement e, ElementInfo info,
      void Function(String, Object?) set, void Function(HmiElement) save) {
    final w = <Widget>[];
    final tag = e.tagId == null ? null : project.tag(e.tagId!);

    final buttonMode = e.type == ElementType.button ? ButtonModeMeta.fromName(e.prop<String>('mode', 'toggle')) : null;
    // Equipamentos que a tela já usa: vêm primeiro na lista de variáveis.
    final screenDevices = {for (final id in project.screen(screenId)?.tagIds ?? const <String>{}) ?project.tag(id)?.deviceId};

    // ── Variável ── ("Ir para tela" e "Abrir câmera" não gravam: não pedem variável)
    if (info.fit != TagFit.none && (buttonMode?.needsTag ?? true)) {
      if (e.type == ElementType.table) {
        w.add(const SectionHeader('Variáveis (até ${TableElement.maxRows})', padding: EdgeInsets.fromLTRB(0, 28, 0, 12)));
        w.add(TableRowsEditor(project: project, element: e, preferDevices: screenDevices, onChanged: (ids) => set('tagIds', ids)));
      } else if (info.multiTag) {
        w.add(const SectionHeader('Variáveis (até 3)', padding: EdgeInsets.fromLTRB(0, 28, 0, 12)));
        w.add(_MultiTagPicker(project: project, selected: e.tagIds.toList(), onChanged: (ids) => set('tagIds', ids)));
      } else {
        final fit = e.type == ElementType.button
            ? (ButtonModeMeta.fromName(e.prop<String>('mode', 'toggle')).needsNumber ? TagFit.number : TagFit.boolean)
            : info.fit;
        w.add(SectionHeader('Variável', padding: const EdgeInsets.fromLTRB(0, 28, 0, 12)));
        w.add(_TagPicker(
          project: project,
          fit: fit,
          selected: tag,
          needsWritable: info.writes,
          preferDevices: screenDevices,
          onChanged: (t) {
            var next = e.withProp('tagId', t.id);
            // Rótulo vazio ou ainda igual ao nome da variável anterior → segue a nova.
            final label = e.props['label'] as String?;
            // "Botão" é o rótulo padrão de quem ainda não tem variável — também é substituído.
            final padrao = ElementCatalog.defaultProps(e.type)['label'];
            if (label == null || label.isEmpty || label == tag?.name || label == padrao) {
              next = next.withProp('label', t.name);
            }
            save(next);
          },
        ));
      }
    }

    // ── Texto do elemento ──
    if (e.type != ElementType.label && e.type != ElementType.image) {
      w.add(const SizedBox(height: 16));
      w.add(_TextProp(key: ValueKey('rotulo-${tag?.id}'), label: e.type == ElementType.table ? 'Título (opcional)' : 'Rótulo', value: e.prop<String>('label', ''), onChanged: (v) => set('label', v)));
    }

    switch (e.type) {
      case ElementType.button:
        final mode = buttonMode!;
        w.add(const SectionHeader('Como o botão age', padding: EdgeInsets.fromLTRB(0, 28, 0, 12)));
        w.add(ChoiceCards<ButtonMode>(
          options: const [
            ChoiceOption(value: ButtonMode.toggle, title: 'Liga / desliga', icon: Icons.toggle_on_outlined),
            ChoiceOption(value: ButtonMode.momentary, title: 'Pulso', icon: Icons.touch_app_outlined),
            ChoiceOption(value: ButtonMode.set, title: 'Só liga', icon: Icons.power_settings_new_rounded),
            ChoiceOption(value: ButtonMode.reset, title: 'Só desliga', icon: Icons.power_off_outlined),
            ChoiceOption(value: ButtonMode.value, title: 'Grava valor', icon: Icons.onetwothree_rounded),
            ChoiceOption(value: ButtonMode.screen, title: 'Ir para tela', icon: Icons.arrow_forward_rounded),
            ChoiceOption(value: ButtonMode.camera, title: 'Abrir câmera', icon: Icons.videocam_outlined),
          ],
          selected: mode,
          onChanged: (m) {
            var next = e.withProp('mode', m.name);
            // Trocou entre modo de bit, numérico e "ir para tela": a variável
            // atual pode não servir mais — solta para escolher de novo.
            if (tag != null && (m.needsNumber != mode.needsNumber || !m.needsTag)) next = next.withProp('tagId', null);
            if (!m.isBit) next = next.withProp('feedbackTagId', null);
            if (!m.needsTag && next.props['label'] == tag?.name) next = next.withProp('label', '');
            if (m != ButtonMode.camera) next = next.withProp('cameraId', null);
            save(next);
          },
        ));
        if (mode == ButtonMode.camera) {
          w.add(const SectionHeader('Abre a câmera', padding: EdgeInsets.fromLTRB(0, 28, 0, 12)));
          w.add(CameraPick(
            project: project,
            selected: e.props['cameraId'] as String?,
            preferDevices: {...screenDevices.whereType<String>()},
            onChanged: (id) {
              var next = e.withProp('cameraId', id);
              final label = e.props['label'] as String?;
              final old = project.camera(e.props['cameraId'] as String? ?? '')?.name;
              // A câmera pode ter acabado de nascer ("Nova câmera"): o nome vem do projeto de agora.
              final name = AppScope.of(context).controller.project.camera(id)?.name;
              if (name != null && (label == null || label.isEmpty || label == old || label == 'Botão')) next = next.withProp('label', name);
              save(next);
            },
          ));
          break;
        }
        if (mode == ButtonMode.screen) {
          w.add(const SectionHeader('Abre a tela', padding: EdgeInsets.fromLTRB(0, 28, 0, 12)));
          w.add(_ScreenPick(
            project: project,
            currentScreenId: screenId,
            selected: e.props['goTo'] as String?,
            onChanged: (id) {
              var next = e.withProp('goTo', id);
              final label = e.props['label'] as String?;
              final old = project.screen(e.props['goTo'] as String? ?? '')?.name;
              if (id != null && (label == null || label.isEmpty || label == old || label == 'Botão')) {
                next = next.withProp('label', project.screen(id)?.name ?? '');
              }
              save(next);
            },
          ));
          break;
        }
        if (mode.isBit) {
          w.add(const SectionHeader('Retorno da máquina', padding: EdgeInsets.fromLTRB(0, 28, 0, 12)));
          w.add(_FeedbackPick(project: project, selectedId: e.props['feedbackTagId'] as String?, commandId: tag?.id, onChanged: (id) => set('feedbackTagId', id)));
        }
        if (mode == ButtonMode.value) {
          w.add(const SizedBox(height: 12));
          w.add(_NumProp(label: 'Valor gravado ao tocar', value: e.props['value'] as num?, onChanged: (v) => set('value', v)));
        }
        w.add(_ColorProp(label: 'Cor quando ligado', value: e.prop<String>('color', 'green'), onChanged: (v) => set('color', v)));
      case ElementType.lamp:
        w.add(const SizedBox(height: 12));
        w.add(Row(children: [
          Expanded(child: _TextProp(label: 'Texto ligado', value: e.prop<String>('onText', 'LIGADO'), onChanged: (v) => set('onText', v))),
          const SizedBox(width: 10),
          Expanded(child: _TextProp(label: 'Texto desligado', value: e.prop<String>('offText', 'DESLIGADO'), onChanged: (v) => set('offText', v))),
        ]));
        final lampStyle = LampStyleMeta.fromName(e.props['style'] as String?);
        w.add(const SectionHeader('Como acende', padding: EdgeInsets.fromLTRB(0, 28, 0, 12)));
        w.add(ChoiceCards<LampStyle>(
          options: const [
            ChoiceOption(value: LampStyle.hp, title: 'Alto desempenho', subtitle: 'Brilho e palavra; cor só no anormal', icon: Icons.brightness_high_outlined),
            ChoiceOption(value: LampStyle.classic, title: 'Painel clássico', subtitle: 'Acende na cor escolhida', icon: Icons.circle),
          ],
          selected: lampStyle,
          onChanged: (s) => set('style', s == LampStyle.classic ? 'classic' : null),
        ));
        w.add(_ColorProp(
          label: lampStyle == LampStyle.hp ? 'Cor (vermelho e amarelo acendem na cor)' : 'Cor acesa',
          value: e.prop<String>('color', 'green'),
          onChanged: (v) => set('color', v),
        ));
      case ElementType.input:
        w.add(const SectionHeader('Limites de segurança', padding: EdgeInsets.fromLTRB(0, 28, 0, 12)));
        w.add(Text('O operador não consegue digitar fora desta faixa.', style: TextStyle(color: Ind.textDim)));
        w.add(const SizedBox(height: 10));
        w.add(_MinMax(e: e, set: set));
      case ElementType.bar:
        // Sem "cor da barra": neutra, como o arco do medidor; cor só nas faixas.
        w.add(const SectionHeader('Escala e faixas', padding: EdgeInsets.fromLTRB(0, 28, 0, 12)));
        w.add(_MinMax(e: e, set: set, defaults: (0, 100)));
        w.add(const SizedBox(height: Ind.space));
        w.add(Text('A barra fica amarela e vermelha a partir destes valores. Vazio = sem faixa.', style: TextStyle(color: Ind.textDim)));
        w.add(const SizedBox(height: 10));
        w.add(Row(children: [
          Expanded(child: _NumProp(key: const ValueKey('faixa-atencao-barra'), label: 'Atenção', value: e.props['warn'] as num?, onChanged: (v) => set('warn', v), color: Ind.warn)),
          const SizedBox(width: 10),
          Expanded(child: _NumProp(key: const ValueKey('faixa-alarme-barra'), label: 'Alarme', value: e.props['alarm'] as num?, onChanged: (v) => set('alarm', v), color: Ind.alarm)),
        ]));
      case ElementType.gauge:
        w.add(const SectionHeader('Escala e faixas', padding: EdgeInsets.fromLTRB(0, 28, 0, 12)));
        w.add(_MinMax(e: e, set: set, defaults: (0, 100)));
        // "A partir de" vai na frase: no rótulo, metade da largura do
        // celular, virava "Atenção a partir…".
        w.add(const SizedBox(height: Ind.space));
        w.add(Text('O arco fica amarelo e vermelho a partir destes valores. Vazio = sem faixa.', style: TextStyle(color: Ind.textDim)));
        w.add(const SizedBox(height: 10));
        w.add(Row(children: [
          Expanded(child: _NumProp(key: const ValueKey('faixa-atencao'), label: 'Atenção', value: e.props['warn'] as num?, onChanged: (v) => set('warn', v), color: Ind.warn)),
          const SizedBox(width: 10),
          Expanded(child: _NumProp(key: const ValueKey('faixa-alarme-medidor'), label: 'Alarme', value: e.props['alarm'] as num?, onChanged: (v) => set('alarm', v), color: Ind.alarm)),
        ]));
      case ElementType.multistate:
        w.add(const SectionHeader('Estados', padding: EdgeInsets.fromLTRB(0, 28, 0, 12)));
        w.add(Text('Para cada código que o equipamento manda, o texto e a cor que aparecem.', style: TextStyle(color: Ind.textDim)));
        w.add(const SizedBox(height: 10));
        w.add(_StatesEditor(states: [for (final s in (e.props['states'] as List? ?? const [])) if (s is Map) Map<String, dynamic>.from(s)], onChanged: (v) => set('states', v)));
      case ElementType.trend:
        final win = e.prop<num>('windowSec', 120).toInt();
        w.add(const SectionHeader('Janela de tempo', padding: EdgeInsets.fromLTRB(0, 28, 0, 12)));
        w.add(Wrap(spacing: 8, children: [
          for (final (s, t) in [(30, '30 s'), (60, '1 min'), (120, '2 min'), (300, '5 min'), (600, '10 min')])
            ChoiceChip(label: Text(t), selected: win == s, onSelected: (_) => set('windowSec', s)),
        ]));
        w.add(const SectionHeader('Escala vertical (vazio = automática)', padding: EdgeInsets.fromLTRB(0, 28, 0, 12)));
        w.add(_MinMax(e: e, set: set));
      case ElementType.label:
        w.add(const SizedBox(height: 12));
        w.add(_TextProp(label: 'Texto', value: e.prop<String>('text', ''), onChanged: (v) => set('text', v), maxLines: 3));
        w.add(const SectionHeader('Tamanho', padding: EdgeInsets.fromLTRB(0, 28, 0, 12)));
        w.add(Wrap(spacing: 8, children: [
          for (final (v, t) in [('s', 'Pequeno'), ('m', 'Médio'), ('l', 'Grande')])
            ChoiceChip(label: Text(t), selected: e.prop<String>('size', 'm') == v, onSelected: (_) => set('size', v)),
          const SizedBox(width: 12),
          for (final (v, t) in [('left', 'À esquerda'), ('center', 'Centralizado')])
            ChoiceChip(label: Text(t), selected: e.prop<String>('align', 'left') == v, onSelected: (_) => set('align', v)),
        ]));
      case ElementType.image:
        final byValue = e.prop<String>('source', 'fixed') == 'byValue';
        w.add(const SizedBox(height: 12));
        w.add(ChoiceCards<bool>(
          options: const [
            ChoiceOption(value: false, title: 'Fixa', subtitle: 'Foto, esquema, logotipo', icon: Icons.image_outlined),
            ChoiceOption(value: true, title: 'Muda com a variável', subtitle: 'Uma imagem por etapa', icon: Icons.burst_mode_outlined),
          ],
          selected: byValue,
          onChanged: (v) => set('source', v ? 'byValue' : 'fixed'),
        ));
        if (byValue) {
          w.add(const SectionHeader('Variável da etapa', padding: EdgeInsets.fromLTRB(0, 28, 0, 12)));
          w.add(_TagPicker(project: project, fit: TagFit.scalar, selected: tag, preferDevices: screenDevices, onChanged: (t) => set('tagId', t.id)));
          w.add(const SectionHeader('Imagens', padding: EdgeInsets.fromLTRB(0, 28, 0, 12)));
          w.add(Text('Quando a variável vale o código, a tela mostra a imagem dele. Um PDF vira uma imagem por página: página 1 = código 1.',
              style: TextStyle(color: Ind.textDim, height: 1.35)));
          w.add(const SizedBox(height: 12));
          w.add(_ImagesEditor(
            images: [for (final i in (e.props['images'] as List? ?? const [])) if (i is Map) Map<String, dynamic>.from(i)],
            onChanged: (v) => set('images', v),
          ));
        } else {
          w.add(const SizedBox(height: 16));
          w.add(FilledButton.icon(
            onPressed: () => _pickImage(context, set),
            icon: const Icon(Icons.photo_library_outlined),
            label: Text(e.props['data'] == null ? 'Escolher imagem' : 'Trocar imagem'),
          ));
        }
        w.add(const SizedBox(height: 12));
        w.add(Wrap(spacing: 8, children: [
          for (final (v, t) in [('contain', 'Mostrar inteira'), ('cover', 'Preencher o espaço')])
            ChoiceChip(label: Text(t), selected: e.prop<String>('fit', 'contain') == v, onSelected: (_) => set('fit', v)),
        ]));
      case ElementType.table:
        w.addAll(tableTextFields(project, e, set));
      case ElementType.oee:
        // Origem, escala, uma variável por vaga e faixas: oee_config.dart.
        w.addAll(oeeFields(project, e, save,
            picker: (selected, onChanged) =>
                _TagPicker(project: project, fit: TagFit.number, selected: selected, preferDevices: screenDevices, onChanged: onChanged)));
      case ElementType.barChart:
        final axis = e.prop<String>('axis', 'hour');
        w.add(const SectionHeader('Embaixo de cada barra', padding: EdgeInsets.fromLTRB(0, 28, 0, 12)));
        w.add(Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (v, t) in [('hour', 'Hora · a última é a de agora'), ('index', 'Posição · 1, 2, 3…')])
            ChoiceChip(key: ValueKey('eixo-$v'), label: Text(t), selected: axis == v, onSelected: (_) => set('axis', v)),
        ]));
      case ElementType.value:
      case ElementType.unknown:
        break;
    }

    if (tag != null && info.writes && !tag.canWrite && (buttonMode?.needsTag ?? true)) {
      w.add(const SizedBox(height: 16));
      w.add(_Hint(icon: Icons.lock_outline_rounded, color: Ind.warn,
          text: '"${tag.name}" está como só leitura. Para este elemento gravar, abra a variável e marque "Pode ser alterada pela tela".'));
    }

    // ── Ao tocar, abrir tela ── (botão e ajuste: o toque já grava)
    if (e.type != ElementType.button && e.type != ElementType.input && project.screens.length > 1) {
      w.add(const SectionHeader('Ao tocar, abrir a tela', padding: EdgeInsets.fromLTRB(0, 28, 0, 12)));
      w.add(_ScreenPick(
        project: project,
        currentScreenId: screenId,
        selected: e.props['goTo'] as String?,
        allowNone: true,
        onChanged: (id) => set('goTo', id),
      ));
    }

    // ── Posição e tamanho ── (ajuste fino sem arrastar: na grade fina a célula
    // tem ~30 dp e o arrasto fica impreciso). Recolhido: quase nunca precisa.
    // Na extra-fina o editor tem também as setas na barra de baixo, com a
    // tela à vista (_NudgeBar em screen_editor_page.dart).
    final screen = project.screen(screenId);
    // ── Mais opções ── "Fundo transparente": só numa tela com imagem de
    // fundo (sem ela não há o que ver através) e só nos tipos que mostram um
    // estado ou um número (ElementCatalog.transparentTypes).
    if (screen?.background != null && ElementCatalog.transparentTypes.contains(e.type)) {
      w.add(const SizedBox(height: 20));
      w.add(_MoreOptions(element: e, onTransparent: (v) => set('transparent', v ? true : null)));
    }
    if (screen != null) {
      w.add(SizedBox(height: screen.background != null && ElementCatalog.transparentTypes.contains(e.type) ? 0 : 20));
      w.add(_GeometryEditor(screen: screen, element: e, onChanged: save));
    }
    return w;
  }

  static Future<void> _pickImage(BuildContext context, void Function(String, Object?) set) async {
    try {
      final files = await FilePicker.pickFiles(type: FileType.image);
      if (files.isEmpty) return;
      final b64 = await shrinkToBase64Png(await files.first.readAsBytes());
      set('data', b64);
    } catch (e) {
      if (context.mounted) WriteActions.toast(context, 'Não consegui abrir a imagem.', error: true);
    }
  }
}
