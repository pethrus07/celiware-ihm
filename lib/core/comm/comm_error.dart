/// Falha de comunicação com um equipamento — de qualquer protocolo.
///
/// O motor ([DeviceSession]) e as telas tratam falha por aqui, sem saber se
/// por baixo é Modbus, MQTT ou Siemens: queda vira "sem comunicação" com o
/// último valor esmaecido, e [userMessage] é o que o operador lê. Cada
/// protocolo tem as suas subclasses (ex.: `ModbusError`).
library;

abstract class CommError implements Exception {
  const CommError(this.message);

  /// Detalhe técnico, para o log.
  final String message;

  /// Texto curto para o operador (pt-BR, sem jargão de socket).
  String get userMessage;

  /// O aparelho foi achado e recusou a conexão (porta ou serviço errados) —
  /// diferente de IP errado ou rede fora, que só estoura o tempo.
  bool get refused => false;

  /// Numa **escrita**: o pedido pode ter chegado ao equipamento, só a
  /// resposta é que não veio (tempo-limite, conexão caiu no meio). Quem
  /// mostra o erro não pode dizer "não gravou" — diz que não houve
  /// confirmação e manda conferir o valor antes de repetir. Falso quando é
  /// certo que nada foi gravado (não conectou, o equipamento recusou).
  bool get uncertain => false;

  @override
  String toString() => '$runtimeType: $message';
}

/// Erro que nenhum protocolo previu (resposta que o driver não soube ler,
/// estado impossível). Tratado como falha de comunicação para a tela nunca
/// congelar num valor "bom" nem a escrita falhar em silêncio; o detalhe vai
/// para o log.
class UnexpectedCommError extends CommError {
  const UnexpectedCommError(super.message);

  static const String text = 'erro inesperado na comunicação';

  @override
  String get userMessage => text;

  /// Não dá para saber em que ponto parou.
  @override
  bool get uncertain => true;
}
