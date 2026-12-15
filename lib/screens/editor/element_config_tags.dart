// Escolha de variável do editor de elemento: o campo, a lista com busca
// (agrupada por equipamento) e as linhas da lista de várias variáveis.
part of 'element_config_sheet.dart';

class _TagPicker extends StatelessWidget {
  const _TagPicker({required this.project, required this.fit, required this.selected, required this.onChanged, this.needsWritable = false, this.preferDevices = const {}});
  final Project project;
  final TagFit fit;
  final Tag? selected;
  final bool needsWritable;
  final Set<String> preferDevices;
  final ValueChanged<Tag> onChanged;

  // Uma linha só com a variável escolhida; a lista completa abre numa folha
  // própria ao tocar. Listar tudo aqui ocupava a tela inteira.
  @override
  Widget build(BuildContext context) {
    final t = selected;
    final wrongFit = t != null && !fit.accepts(t);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (wrongFit)
          _Hint(icon: Icons.warning_amber_rounded, color: Ind.warn, text: '"${t.name}" não serve aqui: este elemento precisa de ${fit.requirement}.'),
        Material(
          color: t == null ? Ind.accent.withValues(alpha: 0.12) : Ind.surfaceHigh,
          borderRadius: BorderRadius.circular(Ind.radiusSmall),
          child: InkWell(
            key: const ValueKey('escolher-variavel'),
            borderRadius: BorderRadius.circular(Ind.radiusSmall),
            onTap: () async {
              final picked = await _TagChooser.show(context, fit: fit, needsWritable: needsWritable, selectedId: t?.id, preferDevices: preferDevices);
              if (picked != null) onChanged(picked);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
              child: Row(children: [
                Icon(t == null ? Icons.link_rounded : Icons.data_object_rounded, color: t == null ? Ind.accent : Ind.textDim),
                const SizedBox(width: 14),
                Expanded(
                  child: t == null
                      ? Text('Escolher variável', style: TextStyle(color: Ind.accent, fontWeight: FontWeight.w700, fontSize: 16))
                      : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(t.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                          const SizedBox(height: 2),
                          Text(t.addressLabel, style: TextStyle(color: Ind.textMuted, fontSize: 13)),
                        ]),
                ),
                Icon(Icons.chevron_right_rounded, color: Ind.textMuted),
              ]),
            ),
          ),
        ),
      ],
    );
  }
}

/// Folha com a lista de variáveis compatíveis (valor ao vivo em cada uma) e
/// o atalho "Criar variável". Devolve a escolhida.
///
/// Agrupada por equipamento — os da tela que está sendo montada primeiro — e
/// com busca por nome ou endereço a partir de 8 variáveis: numa máquina de
/// verdade são 100+, e uma lista corrida vira caça ao tesouro.
class _TagChooser extends StatefulWidget {
  const _TagChooser({required this.fit, required this.needsWritable, this.selectedId, this.preferDevices = const {}});
  final TagFit fit;
  final bool needsWritable;
  final String? selectedId;
  final Set<String> preferDevices;

  static Future<Tag?> show(BuildContext context,
          {required TagFit fit, required bool needsWritable, String? selectedId, Set<String> preferDevices = const {}}) =>
      showModalBottomSheet<Tag>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => _TagChooser(fit: fit, needsWritable: needsWritable, selectedId: selectedId, preferDevices: preferDevices),
      );

  @override
  State<_TagChooser> createState() => _TagChooserState();
}

class _TagChooserState extends State<_TagChooser> {
  String _query = '';

  static String _plain(String s) => s
      .toLowerCase()
      .replaceAll(RegExp('[áàâã]'), 'a')
      .replaceAll(RegExp('[éê]'), 'e')
      .replaceAll('í', 'i')
      .replaceAll(RegExp('[óôõ]'), 'o')
      .replaceAll('ú', 'u')
      .replaceAll('ç', 'c');

  bool _matches(Tag t) {
    if (_query.isEmpty) return true;
    final q = _plain(_query.trim());
    return _plain(t.name).contains(q) || _plain(t.addressLabel).contains(q);
  }

  @override
  Widget build(BuildContext context) {
    final project = AppScope.watch(context).controller.project;
    final compatible = project.tags.where(widget.fit.accepts).toList();
    final shown = compatible.where(_matches).toList();
    // Equipamentos da tela primeiro, depois os outros na ordem do projeto.
    final devices = [
      ...project.devices.where((d) => widget.preferDevices.contains(d.id)),
      ...project.devices.where((d) => !widget.preferDevices.contains(d.id)),
    ];
    final grouped = devices.length > 1;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(Ind.page, 0, Ind.page, 32),
        children: [
          Text('Escolha a variável', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: Ind.space),
          if (compatible.length >= 8) ...[
            TextField(
              key: const ValueKey('buscar-variavel'),
              onChanged: (v) => setState(() => _query = v),
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Buscar por nome ou endereço'),
            ),
            const SizedBox(height: Ind.space),
          ],
          if (compatible.isEmpty)
            _Hint(icon: Icons.info_outline_rounded, color: Ind.info, text: 'Nenhuma ${widget.fit.requirement} ainda.')
          else if (shown.isEmpty)
            _Hint(icon: Icons.search_off_rounded, color: Ind.info, text: 'Nenhuma variável com "$_query".'),
          for (final d in devices) ...[
            if (grouped && shown.any((t) => t.deviceId == d.id))
              SectionHeader(d.name, padding: const EdgeInsets.fromLTRB(4, 12, 0, 10)),
            for (final t in shown.where((t) => t.deviceId == d.id))
              _TagRow(tag: t, project: project, selected: t.id == widget.selectedId, showDevice: !grouped,
                  warnReadOnly: widget.needsWritable && !t.canWrite, onTap: () => Navigator.pop(context, t)),
          ],
          const SizedBox(height: Ind.spaceSmall),
          OutlinedButton.icon(
            key: const ValueKey('criar-variavel-aqui'),
            onPressed: () async {
              final created = await Navigator.push<Tag>(
                context,
                MaterialPageRoute(builder: (_) => TagFormPage(
                      fit: widget.fit,
                      preferWritable: widget.needsWritable,
                      preferDeviceId: widget.preferDevices.firstOrNull,
                    )),
              );
              if (created != null && context.mounted) Navigator.pop(context, created);
            },
            icon: const Icon(Icons.add_rounded),
            label: const Text('Criar variável'),
          ),
        ],
      ),
    );
  }
}

class _MultiTagPicker extends StatelessWidget {
  const _MultiTagPicker({required this.project, required this.selected, required this.onChanged});
  final Project project;
  final List<String> selected;
  final ValueChanged<List<String>> onChanged;

  @override
  Widget build(BuildContext context) {
    final compatible = project.tags.where(TagFit.number.accepts).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final t in compatible)
          _TagRow(
            tag: t,
            project: project,
            selected: selected.contains(t.id),
            onTap: () {
              final next = [...selected];
              if (next.contains(t.id)) {
                next.remove(t.id);
              } else if (next.length < 3) {
                next.add(t.id);
              } else {
                WriteActions.toast(context, 'O gráfico mostra até 3 curvas.');
                return;
              }
              onChanged(next);
            },
          ),
        if (compatible.isEmpty) _Hint(icon: Icons.info_outline_rounded, color: Ind.info, text: 'Nenhuma variável numérica ainda.'),
      ],
    );
  }
}

class _TagRow extends StatelessWidget {
  const _TagRow({required this.tag, required this.project, required this.selected, required this.onTap, this.warnReadOnly = false, this.showDevice = true});
  final Tag tag;
  final Project project;
  final bool selected;
  final bool warnReadOnly;

  /// Lista agrupada por equipamento já diz de qual é: não repete na linha.
  final bool showDevice;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: selected ? Ind.accent.withValues(alpha: 0.14) : Ind.surfaceHigh,
        borderRadius: BorderRadius.circular(Ind.radiusSmall),
        child: InkWell(
          key: ValueKey('escolher-${tag.id}'),
          borderRadius: BorderRadius.circular(Ind.radiusSmall),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(Ind.radiusSmall),
              border: selected ? Border.all(color: Ind.accent, width: 2) : null,
            ),
            child: Row(children: [
              Icon(selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, color: selected ? Ind.accent : Ind.textMuted, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tag.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text('${showDevice ? '${project.device(tag.deviceId)?.name ?? '?'} · ' : ''}${tag.addressLabel}${warnReadOnly ? ' · só leitura' : ''}',
                      style: TextStyle(color: warnReadOnly ? Ind.warn : Ind.textMuted, fontSize: 12)),
                ]),
              ),
              TagBuilder(tagId: tag.id, builder: (_, t, r) => Text(TagCodec.format(tag, r.value is List ? '[${(r.value as List).length}]' : r.value), style: Ind.number(13, color: Ind.textDim))),
            ]),
          ),
        ),
      ),
    );
  }
}
