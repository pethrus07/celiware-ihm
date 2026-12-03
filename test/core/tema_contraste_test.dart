// Contraste das cores do tema (WCAG 2.1, nível AA: 4,5:1 para texto).
//
// A cor de preenchimento de um estado (verde, amarelo, vermelho) não serve
// de letra: no tema claro o amarelo dá 1,7:1 sobre o cartão. Quem escreve com
// cor de estado usa a versão de texto ([Ind.textFor]). Este teste garante que
// essa versão se lê nos dois temas, em cima do fundo, do cartão e do selo de
// comunicação (a cor do estado a 12% sobre o fundo).
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ihm/core/theme/app_theme.dart';

double _channel(double c) => c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
double _luminance(Color c) => 0.2126 * _channel(c.r) + 0.7152 * _channel(c.g) + 0.0722 * _channel(c.b);

double contrast(Color a, Color b) {
  final la = _luminance(a), lb = _luminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  tearDown(() => Ind.use(IndPalette.escuro));

  for (final p in const [IndPalette.escuro, IndPalette.claro]) {
    group('tema ${p.name}', () {
      setUp(() => Ind.use(p));

      test('texto principal e secundário se leem em todas as camadas', () {
        for (final (name, layer) in [('fundo', p.bg), ('cartão', p.surface), ('cartão alto', p.surfaceHigh)]) {
          expect(contrast(p.text, layer), greaterThanOrEqualTo(4.5), reason: 'texto sobre $name');
          expect(contrast(p.textDim, layer), greaterThanOrEqualTo(4.5), reason: 'texto secundário sobre $name');
        }
      });

      test('cor de estado como letra: 4,5:1 no fundo, no cartão e no selo', () {
        for (final (name, fill) in [('ok', p.ok), ('alarme', p.alarm), ('atenção', p.warn), ('aviso', p.info), ('alarme médio', p.alarmMid)]) {
          final ink = Ind.textFor(fill);
          final chip = Color.alphaBlend(fill.withValues(alpha: 0.12), p.bg);
          expect(contrast(ink, p.bg), greaterThanOrEqualTo(4.5), reason: '$name sobre o fundo');
          expect(contrast(ink, p.surface), greaterThanOrEqualTo(4.5), reason: '$name sobre o cartão');
          expect(contrast(ink, chip), greaterThanOrEqualTo(4.5), reason: '$name sobre o selo');
        }
      });

      test('texto do botão principal se lê sobre a cor de destaque', () {
        expect(contrast(p.onAccent, p.accent), greaterThanOrEqualTo(4.5));
      });
    });
  }
}
