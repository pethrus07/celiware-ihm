import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';

import '../../core/comm/comm_error.dart';
import '../../core/link/byte_link.dart';
import '../../core/modbus/modbus_client.dart';
import '../../core/modbus/modbus_client_serial.dart';
import '../../core/modbus/modbus_client_simulated.dart';
import '../../core/modbus/modbus_client_tcp.dart';
import '../../core/serial/usb_serial_link.dart';
import '../../models/device.dart';
import '../../models/tag.dart';
import '../demo/demo_process.dart';
import '../net/local_network.dart';
import 'drivers/device_driver.dart';
import 'tag_codec.dart';
import 'tag_store.dart';

/// Saúde da comunicação com um equipamento, para o selo na interface.
@immutable
class DeviceHealth {
  const DeviceHealth({
    this.link = ModbusLinkState.disconnected,
    this.message = '',
    this.lastScanMs,
    this.blocks = 0,
    this.lastOkAt,
  });

  final ModbusLinkState link;

  /// Último erro de comunicação (vazio quando está tudo bem).
  final String message;

  /// Quanto levou a última varredura completa — mede a rede de verdade.
  final int? lastScanMs;

  /// Quantas leituras cada varredura faz (depois do agrupamento).
  final int blocks;

  /// Quando terminou a última varredura boa — a tela mostra "última leitura
  /// 14:32:05" ao lado do motivo da queda. Nulo: nunca leu.
  final DateTime? lastOkAt;

  bool get online => link == ModbusLinkState.connected && message.isEmpty;
}

/// Varredura contínua de **um** equipamento, qualquer que seja o protocolo.
///
/// Laço: pede ao [DeviceDriver] para ler as variáveis em uso e publicar no
/// [TagStore] → espera [Device.pollMs] → repete. Sem variável em uso, o laço
/// dorme (não gera tráfego à toa).
///
/// O que é de protocolo (agrupar leituras, decodificar, achar o endereço
/// errado de um bloco) mora no driver. Aqui fica o que vale para todos:
///   • **sem resposta / sem conexão** (`CommError`) → todas as variáveis
///     ficam [TagQuality.commLost] mantendo o último valor, e o laço tenta de
///     novo com espera crescente (1 s, 2 s, 4 s… até 10 s) para não martelar
///     uma rede que caiu;
///   • **erro que nenhum protocolo previu** (resposta que o driver não soube
///     ler) → tratado igual a uma queda: sem isso o laço morria calado e a
///     tela ficava parada no último valor, como se fosse o de agora;
///   • **valor velho não é valor atual**: ao voltar a ler (tela reaberta, app
///     de volta do segundo plano), a leitura guardada há mais de
///     [staleLimit] deixa de ser "boa" e espera a leitura nova
///     ([TagReading.expire]) — o valor fica à vista, esmaecido;
///   • saúde da conexão para o selo (online, tempo da varredura, leituras,
///     hora da última varredura boa).
///
/// Escritas passam pelo mesmo driver (o transporte serializa com as leituras)
/// e acordam o laço para o resultado aparecer na hora.
class DeviceSession {
  DeviceSession({
    required Device device,
    required this.store,
    ModbusClient Function(Device)? clientFactory,
    DeviceDriver Function(Device)? driverFactory,
    this.staleAfter,
  })  : _device = device,
        _driverFactory = driverFactory ??
            ((d) => DeviceDriver.forDevice(d, clientFactory: clientFactory ?? defaultClientFactory)) {
    _driver = _newDriver(device);
  }

  static final Logger _log = Logger('DeviceSession');

  final TagStore store;
  final DeviceDriver Function(Device) _driverFactory;

  Device _device;
  late DeviceDriver _driver;
  List<Tag> _tags = const [];

  /// Prazo fixo para [staleLimit] (nulo: o padrão, pela varredura).
  final Duration? staleAfter;

  /// Idade a partir da qual uma leitura guardada já não vale como atual
  /// quando a varredura recomeça: três ciclos, com piso de 3 s (trocar de
  /// tela e voltar em seguida não pisca).
  Duration get staleLimit {
    final fixed = staleAfter;
    if (fixed != null) return fixed;
    final cycles = Duration(milliseconds: _device.pollMs * 3);
    return cycles > const Duration(seconds: 3) ? cycles : const Duration(seconds: 3);
  }

  bool _running = false;
  bool _disposed = false;
  int _generation = 0;
  Completer<void>? _wake;
  int _failures = 0;

  final ValueNotifier<DeviceHealth> health = ValueNotifier(const DeviceHealth());

  Device get device => _device;

  /// Cliente Modbus real ou simulado conforme o tipo de equipamento.
  static ModbusClient defaultClientFactory(Device d) {
    if (d.kind == DeviceKind.modbusRtuTcp) {
      // Gateway serial→Ethernet: os bytes RTU/ASCII vão crus pelo socket.
      return ModbusClientSerial(
        link: TcpByteLink(host: d.host, port: d.port, beforeConnect: LocalNetwork.prepare),
        framing: d.framing,
        unitId: d.unitId,
        responseTimeout: Duration(milliseconds: d.timeoutMs),
        label: '${d.host}:${d.port}',
      );
    }
    if (d.isUsb) {
      // Cabo USB-OTG: a porta do adaptador é dividida com os outros
      // equipamentos da mesma linha RS-485 (UsbSerialPool).
      final s = d.serial;
      final label = 'USB ${s.port?.label ?? ''}'.trim();
      return ModbusClientSerial(
        link: UsbSerialPool.acquire(port: s.port, params: s.params, label: label),
        framing: s.framing,
        unitId: d.unitId,
        responseTimeout: Duration(milliseconds: d.timeoutMs),
        discardEcho: s.discardEcho,
        label: label,
      );
    }
    if (d.isDemo) {
      return SimulatedModbusClient(memory: DemoRegistry.forDevice(d.id).memory, unitId: d.unitId);
    }
    return ModbusClientTcp(
      host: d.host,
      port: d.port,
      unitId: d.unitId,
      responseTimeout: Duration(milliseconds: d.timeoutMs),
      // Wi-Fi da máquina sem internet + dados móveis ligados: sem isto a
      // conexão sairia pelo 4G (ver LocalNetwork).
      beforeConnect: LocalNetwork.prepare,
    );
  }

  DeviceDriver _newDriver(Device d) => _driverFactory(d)..onWake = wake;

  // ── Configuração ─────────────────────────────────────────────────────────────

  /// Define quais variáveis deste equipamento estão em uso agora.
  void setTags(List<Tag> tags) {
    final before = _tags;
    _tags = List.unmodifiable(tags);
    _driver.tagsChanged(before, _tags);
    // Variável que volta a ser lida (outra tela a mostrava antes).
    final known = {for (final t in before) t.id};
    _expireOld(_running ? _tags.where((t) => !known.contains(t.id)) : const []);
    if (tags.isEmpty) {
      _setHealth(link: _driver.state.value, blocks: 0);
    }
    wake();
  }

  /// Troca a configuração do equipamento; reabre a conexão só se precisar.
  Future<void> updateDevice(Device next) async {
    final relink = !next.sameLinkAs(_device);
    _device = next;
    if (relink) {
      final old = _driver;
      _driver = _newDriver(next);
      await old.dispose();
      _failures = 0;
    }
    wake();
  }

  // ── Laço ─────────────────────────────────────────────────────────────────────

  void start() {
    if (_running || _disposed) return;
    _running = true;
    _expireOld(_tags);
    if (_device.isDemo) DemoRegistry.forDevice(_device.id).start();
    // Cada start ganha uma geração; um laço antigo que ainda esteja no meio
    // de uma leitura percebe que foi substituído e termina sozinho — sem isso
    // um stop()+start() rápido deixaria dois laços varrendo juntos.
    unawaited(_loop(++_generation));
  }

  Future<void> stop() async {
    if (!_running) {
      // Leitura avulsa ("lendo agora") conecta sem ligar o laço; sem isto a
      // conexão ficava aberta depois de fechar o cadastro (no MQTT, pingando
      // o broker até o app ir para segundo plano).
      await _driver.disconnect();
      return;
    }
    _running = false;
    _generation++;
    wake();
    if (_device.isDemo) DemoRegistry.forDevice(_device.id).stop();
    await _driver.disconnect();
    _setHealth(link: ModbusLinkState.disconnected);
  }

  /// Interrompe a espera e faz uma varredura já.
  void wake() {
    final w = _wake;
    if (w != null && !w.isCompleted) w.complete();
  }

  /// Leituras guardadas de [tags] que já passaram de [staleLimit] deixam de
  /// ser "boas" até a varredura trazer a nova. Só em driver que pergunta:
  /// o de assinatura (MQTT, mensagem crua) tem a regra própria de "sem
  /// mensagem há mais de…".
  void _expireOld(Iterable<Tag> tags) {
    if (!_driver.reportsScanTime) return;
    final limit = DateTime.now().subtract(staleLimit);
    for (final t in tags) {
      final r = store.read(t.id);
      final at = r.at;
      if (r.isGood && at != null && at.isBefore(limit)) store.publish(t.id, r.expire());
    }
  }

  Future<void> _loop(int generation) async {
    bool current() => _running && !_disposed && generation == _generation;
    while (current()) {
      if (_tags.isEmpty) {
        await _sleep(null);
        continue;
      }
      final delay = await _scanOnce(current);
      if (!current()) break;
      await _sleep(delay);
    }
  }

  /// Espera [d] (nulo: até alguém acordar). O relógio é cancelado quando a
  /// espera acaba antes: parar a sessão não deixa temporizador para trás
  /// (a espera de 10 s depois de uma queda ficava viva com a tela fechada).
  Future<void> _sleep(Duration? d) async {
    final w = _wake = Completer<void>();
    final timer = d == null
        ? null
        : Timer(d, () {
            if (!w.isCompleted) w.complete();
          });
    await w.future;
    timer?.cancel();
    if (identical(_wake, w)) _wake = null;
  }

  /// Uma varredura completa. Devolve quanto esperar até a próxima.
  Future<Duration> _scanOnce(bool Function() current) async {
    final driver = _driver;
    final tags = _tags;
    final sw = Stopwatch()..start();
    try {
      final reads = await driver.scan(tags, store, stillCurrent: () => current() && identical(driver, _driver));
      _failures = 0;
      _setHealth(link: driver.state.value, lastScanMs: driver.reportsScanTime ? sw.elapsedMilliseconds : null, blocks: reads, lastOkAt: DateTime.now());
      return Duration(milliseconds: _device.pollMs);
    } on CommError catch (e) {
      _log.warning('${_device.name}: ${e.message}');
      return _failed(driver, tags, e.userMessage);
    } catch (e, st) {
      // Defeito de driver (resposta que ele não soube ler, estado
      // impossível). Sem isto o laço morria aqui e os valores ficavam
      // "bons" para sempre, parados.
      _log.severe('${_device.name}: erro inesperado na varredura: $e', e, st);
      return _failed(driver, tags, UnexpectedCommError.text);
    }
  }

  /// A varredura falhou: o que estava na tela fica, marcado "sem
  /// comunicação" com o motivo, e a próxima tentativa espera mais.
  Duration _failed(DeviceDriver driver, List<Tag> tags, String userMessage) {
    _failures++;
    for (final t in tags) {
      final current = store.read(t.id);
      if (current.quality == TagQuality.addressError || current.quality == TagQuality.configError) continue;
      store.publish(t.id, current.degrade(TagQuality.commLost, userMessage));
    }
    _setHealth(link: driver.state.value, message: userMessage);
    final seconds = [1, 2, 4, 8, 10][(_failures - 1).clamp(0, 4)];
    return Duration(seconds: seconds);
  }

  // ── Leitura avulsa ───────────────────────────────────────────────────────────

  /// Lê uma variável agora, fora da varredura, pela mesma conexão — é o
  /// "lendo agora" do cadastro de variável. Serializa com a varredura (o
  /// transporte faz um pedido por vez), então não disputa a conexão.
  Future<Object> readOnce(Tag tag) => _driver.readOnce(tag);

  // ── Escrita ──────────────────────────────────────────────────────────────────

  /// Grava [value] na variável. Lança [TagValueError] (valor inválido) ou
  /// [CommError] (equipamento recusou / sem conexão) — a tela mostra. Um
  /// erro que não é nenhum dos dois (defeito de driver) sai como
  /// [UnexpectedCommError], para quem chamou nunca ficar sem resposta.
  ///
  /// **Um pedido por escrita**: nada aqui tenta de novo. Sem resposta, o
  /// erro vem com [CommError.uncertain] e quem decide repetir é a pessoa.
  Future<void> write(Tag tag, Object value) async {
    try {
      await _driver.write(tag, value);
    } on TagValueError {
      rethrow;
    } on CommError {
      rethrow;
    } catch (e, st) {
      _log.severe('${_device.name}: erro inesperado ao gravar "${tag.name}": $e', e, st);
      throw UnexpectedCommError('$e');
    } finally {
      // Deu certo ou não, a tela mostra logo o que o equipamento tem.
      wake();
    }
  }

  void _setHealth({required ModbusLinkState link, String message = '', int? lastScanMs, int? blocks, DateTime? lastOkAt}) {
    if (_disposed) return;
    final prev = health.value;
    health.value = DeviceHealth(
      link: link,
      message: message,
      lastScanMs: lastScanMs ?? prev.lastScanMs,
      blocks: blocks ?? prev.blocks,
      lastOkAt: lastOkAt ?? prev.lastOkAt,
    );
  }

  Future<void> dispose() async {
    if (_disposed) return;
    await stop();
    _disposed = true;
    await _driver.dispose();
    health.dispose();
  }
}
