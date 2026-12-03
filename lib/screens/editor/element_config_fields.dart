// Campos do editor de elemento: prévia, texto, número, faixa, cor, estados,
// tela de destino, retorno, imagens, dica, "Mais opções" e posição na grade.
part of 'element_config_sheet.dart';

/// A prévia usa a própria célula da grade, na proporção real do elemento.
class _Preview extends StatelessWidget {
  const _Preview({required this.element, this.bare = false});
  final HmiElement element;

  /// Sem cartão, como fica sobre a imagem de fundo ([HmiSurface]).
  final bool bare;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final cell = (box.maxWidth / 6).clamp(40.0, 72.0);
      final w = (element.w * cell).clamp(0.0, box.maxWidth);
      final h = (element.h * cell).clamp(40.0, 220.0);
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: Ind.bg, borderRadius: BorderRadius.circular(Ind.radius)),
        child: Column(children: [
          Center(
            child: SizedBox(
              width: w - 24 > 0 ? w - 24 : w,
              height: h,
              child: HmiScreenContext(editMode: true, readOnly: true, confirmWrites: true, child: HmiSurface.wrap(bare: bare, child: HmiElementView(element: element))),
            ),
          ),
        ]),
      );
    });
  }
}

class _TextProp extends StatelessWidget {
  const _TextProp({super.key, required this.label, required this.value, required this.onChanged, this.maxLines = 1});
  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  final int maxLines;

  @override
  Widget build(BuildContext context) => TextFormField(
        initialValue: value,
        maxLines: maxLines,
        decoration: InputDecoration(labelText: label),
        textCapitalization: TextCapitalization.sentences,
        onChanged: onChanged,
      );
}

class _NumProp extends StatelessWidget {
  const _NumProp({super.key, required this.label, required this.value, required this.onChanged, this.color});
  final String label;
  final num? value;
  final ValueChanged<num?> onChanged;
  final Color? color;

  @override
  Widget build(BuildContext context) => TextFormField(
        initialValue: value == null ? '' : value.toString().replaceAll('.', ','),
        keyboardType: const TextInputType.numberWithOptions(signed: true, decimal: true),
        style: Ind.number(17, color: color ?? Ind.text),
        decoration: InputDecoration(labelText: label),
        onChanged: (t) {
          final v = num.tryParse(t.trim().replaceAll(',', '.'));
          onChanged(t.trim().isEmpty ? null : v);
        },
      );
}

class _MinMax extends StatelessWidget {
  const _MinMax({required this.e, required this.set, this.defaults});
  final HmiElement e;
  final void Function(String, Object?) set;
  final (num, num)? defaults;

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(child: _NumProp(label: 'Mínimo', value: (e.props['min'] as num?) ?? defaults?.$1, onChanged: (v) => set('min', v))),
        const SizedBox(width: 10),
        Expanded(child: _NumProp(label: 'Máximo', value: (e.props['max'] as num?) ?? defaults?.$2, onChanged: (v) => set('max', v))),
      ]);
}

class _ColorProp extends StatelessWidget {
  const _ColorProp({required this.label, required this.value, required this.onChanged});
  final String label;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SectionHeader(label, padding: const EdgeInsets.fromLTRB(0, 28, 0, 12)),
      Wrap(spacing: 10, runSpacing: 10, children: [
        for (final c in StateColor.values)
          Tooltip(
            message: c.label,
            child: InkWell(
              key: ValueKey('cor-${c.name}'),
              onTap: () => onChanged(c.name),
              borderRadius: BorderRadius.circular(24),
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: c.color,
                  border: Border.all(color: value == c.name ? Ind.text : Colors.transparent, width: 3),
                ),
                child: value == c.name ? Icon(Icons.check_rounded, color: Ind.bg) : null,
              ),
            ),
          ),
      ]),
      const SizedBox(height: 6),
      Text(StateColorMeta.fromName(value).label, style: TextStyle(color: Ind.textDim, fontSize: 12.5)),
    ]);
  }
}

class _StatesEditor extends StatelessWidget {
  const _StatesEditor({required this.states, required this.onChanged});
  final List<Map<String, dynamic>> states;
  final ValueChanged<List<Map<String, dynamic>>> onChanged;

  @override
  Widget build(BuildContext context) {
    void update(int i, String k, Object? v) {
      final next = [for (final s in states) Map<String, dynamic>.of(s)];
      next[i][k] = v;
      onChanged(next);
    }

    return Column(children: [
      for (var i = 0; i < states.length; i++)
        Padding(
          key: ValueKey('estado-$i-${states.length}'),
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(children: [
            // Largo o bastante para "Código" não virar "Có…", e na mesma
            // altura de linha do campo de texto ao lado (os dois alinhados).
            SizedBox(
              width: 88,
              child: TextFormField(
                key: ValueKey('estado-codigo-$i'),
                initialValue: '${states[i]['value'] ?? ''}',
                keyboardType: TextInputType.number,
                style: Ind.number(16).copyWith(height: 1.5),
                decoration: const InputDecoration(labelText: 'Código', contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 18)),
                onChanged: (t) => update(i, 'value', int.tryParse(t.trim())),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextFormField(
                key: ValueKey('estado-texto-$i'),
                initialValue: '${states[i]['text'] ?? ''}',
                decoration: const InputDecoration(labelText: 'Texto'),
                textCapitalization: TextCapitalization.characters,
                onChanged: (t) => update(i, 'text', t),
              ),
            ),
            const SizedBox(width: 6),
            PopupMenuButton<String>(
              tooltip: 'Cor',
              initialValue: states[i]['color'] as String?,
              onSelected: (c) => update(i, 'color', c),
              itemBuilder: (_) => [
                for (final c in StateColor.values)
                  PopupMenuItem(value: c.name, child: Row(children: [CircleAvatar(radius: 9, backgroundColor: c.color), const SizedBox(width: 10), Text(c.label)])),
              ],
              child: CircleAvatar(radius: 16, backgroundColor: StateColorMeta.fromName(states[i]['color'] as String?).color),
            ),
            IconButton(
              tooltip: 'Tirar estado',
              onPressed: () => onChanged([...states]..removeAt(i)),
              icon: Icon(Icons.close_rounded, color: Ind.textMuted),
            ),
          ]),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () {
            final nextCode = states.isEmpty ? 0 : states.map((s) => (s['value'] as int?) ?? 0).reduce((a, b) => a > b ? a : b) + 1;
            onChanged([...states, {'value': nextCode, 'text': 'ESTADO $nextCode', 'color': 'neutral'}]);
          },
          icon: const Icon(Icons.add_rounded),
          label: const Text('Acrescentar estado'),
        ),
      ),
    ]);
  }
}

/// Escolha de uma das outras telas do projeto.
class _ScreenPick extends StatelessWidget {
  const _ScreenPick({required this.project, required this.currentScreenId, required this.selected, required this.onChanged, this.allowNone = false});
  final Project project;
  final String currentScreenId;
  final String? selected;
  final bool allowNone;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final others = project.screens.where((s) => s.id != currentScreenId).toList();
    if (others.isEmpty) {
      return _Hint(icon: Icons.info_outline_rounded, color: Ind.info, text: 'Crie outra tela para este botão abrir.');
    }
    return Wrap(spacing: 8, runSpacing: 8, children: [
      if (allowNone) ChoiceChip(label: const Text('Nada'), selected: selected == null, onSelected: (_) => onChanged(null)),
      for (final s in others)
        ChoiceChip(key: ValueKey('tela-${s.id}'), label: Text(s.name), selected: selected == s.id, onSelected: (_) => onChanged(s.id)),
    ]);
  }
}

/// Retorno do botão: por padrão acende pela própria variável do comando; com
/// retorno, acende pelo que a máquina confirma.
class _FeedbackPick extends StatelessWidget {
  const _FeedbackPick({required this.project, required this.selectedId, required this.commandId, required this.onChanged});
  final Project project;
  final String? selectedId;
  final String? commandId;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = selectedId == null ? null : project.tag(selectedId!);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(
        t == null
            ? 'O botão acende pela própria variável do comando.'
            : 'O botão grava no comando e só acende quando "${t.name}" confirmar. Comando sem confirmação aparece como aguardando.',
        style: TextStyle(color: Ind.textDim, height: 1.35),
      ),
      const SizedBox(height: 10),
      Material(
        color: Ind.surfaceHigh,
        borderRadius: BorderRadius.circular(Ind.radiusSmall),
        child: InkWell(
          key: const ValueKey('escolher-retorno'),
          borderRadius: BorderRadius.circular(Ind.radiusSmall),
          onTap: () async {
            final picked = await _TagChooser.show(context, fit: TagFit.boolean, needsWritable: false, selectedId: selectedId,
                preferDevices: {if (commandId != null) ?project.tag(commandId!)?.deviceId});
            if (picked != null) onChanged(picked.id == commandId ? null : picked.id);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Row(children: [
              Icon(Icons.keyboard_return_rounded, color: Ind.textDim),
              const SizedBox(width: 14),
              Expanded(
                child: Text(t == null ? 'Mesma variável do comando' : t.name,
                    style: TextStyle(fontWeight: FontWeight.w600, color: t == null ? Ind.textDim : Ind.text)),
              ),
              if (t != null)
                IconButton(tooltip: 'Usar a mesma do comando', onPressed: () => onChanged(null), icon: Icon(Icons.close_rounded, color: Ind.textMuted))
              else
                Icon(Icons.chevron_right_rounded, color: Ind.textMuted),
            ]),
          ),
        ),
      ),
    ]);
  }
}

/// Lista "código → imagem" da imagem por etapa, com importação de fotos
/// (várias de uma vez) e de PDF (uma imagem por página).
class _ImagesEditor extends StatefulWidget {
  const _ImagesEditor({required this.images, required this.onChanged});
  final List<Map<String, dynamic>> images;
  final ValueChanged<List<Map<String, dynamic>>> onChanged;

  /// Acima disso o arquivo do projeto passa de ~10 MB e vai mal por WhatsApp.
  static const maxPages = 40;

  @override
  State<_ImagesEditor> createState() => _ImagesEditorState();
}

class _ImagesEditorState extends State<_ImagesEditor> {
  bool _busy = false;
  String _progress = '';

  List<Map<String, dynamic>> get _images => widget.images;

  int get _nextCode => _images.isEmpty ? 1 : _images.map((s) => (s['value'] as num?)?.toInt() ?? 0).reduce((a, b) => a > b ? a : b) + 1;

  void _update(int i, String k, Object? v) {
    final next = [for (final s in _images) Map<String, dynamic>.of(s)];
    next[i][k] = v;
    widget.onChanged(next);
  }

  Future<void> _addImages() async {
    try {
      // pickFiles (file_picker 13) já aceita várias; pickFile é o de uma só.
      final files = await FilePicker.pickFiles(type: FileType.image);
      if (files.isEmpty) return;
      setState(() => _busy = true);
      var code = _nextCode;
      final added = <Map<String, dynamic>>[];
      for (final f in files) {
        setState(() => _progress = 'Preparando imagem ${added.length + 1} de ${files.length}…');
        added.add({'value': code++, 'data': await shrinkToBase64Png(await f.readAsBytes(), maxSide: 1200)});
      }
      widget.onChanged([..._images, ...added]);
    } catch (_) {
      if (mounted) WriteActions.toast(context, 'Não consegui abrir as imagens.', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// PDF → uma imagem por página, na ordem, com código = número da página.
  /// A página é desenhada pelo próprio Android (pacote printing); a tela não
  /// precisa de leitor de PDF, e o projeto continua um arquivo só.
  Future<void> _importPdf() async {
    try {
      final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['pdf']);
      if (files.isEmpty) return;
      final bytes = await files.first.readAsBytes();
      setState(() {
        _busy = true;
        _progress = 'Abrindo o PDF…';
      });
      final pages = <Map<String, dynamic>>[];
      var truncated = false;
      await for (final page in Printing.raster(bytes, dpi: 110)) {
        if (pages.length >= _ImagesEditor.maxPages) {
          truncated = true;
          break;
        }
        if (mounted) setState(() => _progress = 'Página ${pages.length + 1}…');
        pages.add({'value': pages.length + 1, 'data': await shrinkToBase64Png(await page.toPng(), maxSide: 1200)});
      }
      if (pages.isEmpty) throw const FormatException('PDF sem páginas');
      // PDF substitui a lista: página N = código N só vale se a lista for a do PDF.
      widget.onChanged(pages);
      if (mounted) {
        WriteActions.toast(context, truncated
            ? 'Importei as ${_ImagesEditor.maxPages} primeiras páginas (limite para o projeto não ficar pesado).'
            : '${pages.length} páginas importadas.');
      }
    } catch (_) {
      if (mounted) WriteActions.toast(context, 'Não consegui abrir o PDF.', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _images.fold<int>(0, (n, s) => n + ((s['data'] as String?)?.length ?? 0));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (var i = 0; i < _images.length; i++)
        Padding(
          key: ValueKey('imagem-$i-${_images.length}'),
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Container(
                width: 56,
                height: 56,
                color: Ind.bg,
                child: _images[i]['data'] is String
                    ? Image.memory(base64Decode(_images[i]['data'] as String), fit: BoxFit.cover, gaplessPlayback: true)
                    : Icon(Icons.image_not_supported_outlined, color: Ind.textMuted),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 90,
              child: TextFormField(
                initialValue: '${_images[i]['value'] ?? ''}',
                keyboardType: TextInputType.number,
                style: Ind.number(16),
                decoration: const InputDecoration(labelText: 'Código'),
                onChanged: (t) => _update(i, 'value', int.tryParse(t.trim())),
              ),
            ),
            const Spacer(),
            IconButton(
              tooltip: 'Tirar imagem',
              onPressed: () => widget.onChanged([..._images]..removeAt(i)),
              icon: Icon(Icons.close_rounded, color: Ind.textMuted),
            ),
          ]),
        ),
      if (_busy)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(children: [
            const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4)),
            const SizedBox(width: 12),
            Text(_progress, style: TextStyle(color: Ind.textDim)),
          ]),
        )
      else
        Wrap(spacing: 10, runSpacing: 10, children: [
          FilledButton.tonalIcon(onPressed: _addImages, icon: const Icon(Icons.add_photo_alternate_outlined), label: const Text('Acrescentar imagens')),
          FilledButton.tonalIcon(onPressed: _importPdf, icon: const Icon(Icons.picture_as_pdf_outlined), label: const Text('Importar PDF')),
        ]),
      if (_images.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text('${_images.length} ${_images.length == 1 ? 'imagem' : 'imagens'} · ${(bytes * 0.75 / 1048576).toStringAsFixed(1).replaceAll('.', ',')} MB no projeto',
            style: TextStyle(color: Ind.textMuted, fontSize: 12.5)),
      ],
    ]);
  }
}

class _Hint extends StatelessWidget {
  const _Hint({required this.icon, required this.color, required this.text});
  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(Ind.radiusSmall), border: Border.all(color: color.withValues(alpha: 0.4))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(height: 1.35))),
        ]),
      );
}

/// "Mais opções" do elemento numa tela com imagem de fundo: **Fundo
/// transparente** — sem cartão, pousado no desenho, com o texto contornado
/// para ler sobre qualquer cor. Fechado, o resumo diz como está.
class _MoreOptions extends StatelessWidget {
  const _MoreOptions({required this.element, required this.onTransparent});
  final HmiElement element;
  final ValueChanged<bool> onTransparent;

  @override
  Widget build(BuildContext context) => Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: const ValueKey('mais-opcoes-elemento'),
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 8),
          title: const Text('Mais opções'),
          subtitle: Text(element.transparent ? 'Fundo transparente' : 'Com cartão', style: TextStyle(color: Ind.textMuted, fontSize: 13)),
          children: [
            SwitchListTile(
              key: const ValueKey('fundo-transparente'),
              contentPadding: EdgeInsets.zero,
              value: element.transparent,
              onChanged: onTransparent,
              title: const Text('Fundo transparente'),
              subtitle: const Text('Sem cartão, direto sobre a imagem de fundo.'),
            ),
          ],
        ),
      );
}

/// Mover e redimensionar com toques (−/+ e setas), sempre dentro da grade e
/// sem sobrepor outro elemento — a mesma regra do arrasto.
class _GeometryEditor extends StatelessWidget {
  const _GeometryEditor({required this.screen, required this.element, required this.onChanged});
  final HmiScreen screen;
  final HmiElement element;
  final void Function(HmiElement) onChanged;

  void _try(HmiElement next) {
    if (ElementCatalog.fits(screen, next)) onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final e = element;
    // O mesmo − / + (e as setas no mesmo botão) dos campos numéricos.
    Widget step(String label, int value, HmiElement Function(int delta) change, String key) => StepperCounter(
          label: label,
          value: value,
          keyPrefix: key,
          onDecrease: ElementCatalog.fits(screen, change(-1)) ? () => _try(change(-1)) : null,
          onIncrease: ElementCatalog.fits(screen, change(1)) ? () => _try(change(1)) : null,
        );
    Widget arrow(IconData icon, int dx, int dy, String key) {
      final next = e.copyWith(x: e.x + dx, y: e.y + dy);
      return StepButton(key: ValueKey(key), size: const Size(52, 52), onTap: ElementCatalog.fits(screen, next) ? () => _try(next) : null, icon: icon);
    }

    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        key: const ValueKey('posicao-e-tamanho'),
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 8),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        title: const Text('Posição e tamanho'),
        subtitle: Text('${e.w} × ${e.h} células · coluna ${e.x + 1}, linha ${e.y + 1}', style: TextStyle(color: Ind.textMuted, fontSize: 13)),
        children: [
          step('Largura', e.w, (d) => e.copyWith(w: e.w + d), 'largura'),
          const SizedBox(height: 8),
          step('Altura', e.h, (d) => e.copyWith(h: e.h + d), 'altura'),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: Text('Mover', style: TextStyle(color: Ind.text, fontSize: 16))),
            arrow(Icons.arrow_back_rounded, -1, 0, 'mover-esquerda'),
            const SizedBox(width: 6),
            arrow(Icons.arrow_upward_rounded, 0, -1, 'mover-cima'),
            const SizedBox(width: 6),
            arrow(Icons.arrow_downward_rounded, 0, 1, 'mover-baixo'),
            const SizedBox(width: 6),
            arrow(Icons.arrow_forward_rounded, 1, 0, 'mover-direita'),
          ]),
        ],
      ),
    );
  }
}
