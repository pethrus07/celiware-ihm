import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ihm/core/comm/comm_error.dart';
import 'package:ihm/core/modbus/modbus_client.dart';
import 'package:ihm/core/modbus/modbus_client_tcp.dart';
import 'package:ihm/core/modbus/modbus_memory.dart';
import 'package:ihm/core/modbus/modbus_pdu.dart';
import 'package:ihm/core/modbus/modbus_tcp_server.dart';
import 'package:ihm/models/device.dart';
import 'package:ihm/models/project.dart';
import 'package:ihm/models/tag.dart';
import 'package:ihm/services/runtime/device_session.dart';
import 'package:ihm/services/runtime/drivers/device_driver.dart';
import 'package:ihm/services/runtime/hmi_runtime.dart';
import 'package:ihm/services/runtime/tag_codec.dart';
import 'package:ihm/services/runtime/tag_store.dart';

/// Confiabilidade de chão de fábrica, de ponta a ponta: o motor inteiro
/// ([HmiRuntime]) falando Modbus TCP por socket de verdade com o simulador
/// em Dart ([ModbusTcpServer]), que o teste liga, desliga, atrasa e conta.
///
/// O que se garante aqui:
///   • CLP desligado → o último valor fica, marcado "sem comunicação", com a
///     hora da última leitura boa; religado → volta sozinho;
///   • valor velho nunca aparece como atual (reabrir a tela, voltar do
///     segundo plano, erro inesperado na leitura);
///   • uma escrita é um pedido só, confirmado pelo eco; quando o CLP não
///     responde a tempo o erro diz que não houve confirmação e o app não
///     repete sozinho; fora da faixa nem sai do celular.
void main() {
  late ModbusMemory memory;
  late ModbusTcpServer server;
  late HmiRuntime runtime;
  late int port;

  const tag = Tag(id: 'v', name: 'Velocidade', deviceId: 'd1', address: 2, writable: true);
  const coil = Tag(id: 'liga', name: 'Liga', deviceId: 'd1', area: ModbusArea.coil, address: 0, dataType: TagDataType.bool, writable: true);
  const staleAfter = Duration(milliseconds: 250);

  ModbusClient client(Device d) => ModbusClientTcp(
        host: d.host,
        port: d.port,
        unitId: d.unitId,
        responseTimeout: Duration(milliseconds: d.timeoutMs),
        connectionTimeout: const Duration(milliseconds: 800),
      );

  Device device() => Device(id: 'd1', name: 'CLP', host: '127.0.0.1', port: port, pollMs: 30, timeoutMs: 250);

  setUp(() async {
    memory = ModbusMemory(holdingRegisters: 16, coils: 16)..pokeRegister(ModbusArea.holdingRegister, 2, 55);
    server = ModbusTcpServer(memory);
    await server.start();
    port = server.port;
    runtime = HmiRuntime(clientFactory: client, staleAfter: staleAfter);
    await runtime.apply(Project(devices: [device()], tags: const [tag, coil]));
  });

  tearDown(() async {
    await runtime.dispose();
    await server.stop();
  });

  Future<TagReading> until(String tagId, bool Function(TagReading) test, {int seconds = 6}) async {
    final n = runtime.watch(tagId);
    if (test(n.value)) return n.value;
    final c = Completer<TagReading>();
    void l() {
      if (test(n.value) && !c.isCompleted) c.complete(n.value);
    }

    n.addListener(l);
    try {
      return await c.future.timeout(Duration(seconds: seconds), onTimeout: () => fail('$tagId ficou em ${n.value.quality} (${n.value.value}) "${n.value.message}"'));
    } finally {
      n.removeListener(l);
    }
  }

  Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

  group('CLP desligado e religado', () {
    test('queda: último valor, marcado sem comunicação, com a hora da última leitura; religado, volta sozinho', () async {
      runtime.subscribe(['v']);
      await until('v', (r) => r.isGood);
      await wait(100);
      final health = runtime.health('d1')!;
      expect(health.value.online, isTrue);
      expect(health.value.lastOkAt, isNotNull);

      final before = DateTime.now();
      await server.stop(); // desligaram o CLP
      final lost = await until('v', (r) => r.quality == TagQuality.commLost);
      expect(lost.value, 55, reason: 'o último valor fica na tela, nunca um zero falso');
      expect(lost.isStale, isTrue);
      expect(lost.at, isNotNull);
      expect(lost.at!.isAfter(before), isFalse, reason: 'a hora é a da última leitura boa, não a da queda');
      expect(health.value.online, isFalse);
      expect(health.value.message, isNotEmpty);
      expect(health.value.lastOkAt, isNotNull);
      expect(health.value.lastOkAt!.isAfter(before), isFalse, reason: 'o selo guarda quando foi a última varredura boa');

      // O valor muda na máquina enquanto ela esteve fora do ar.
      memory.pokeRegister(ModbusArea.holdingRegister, 2, 80);
      await wait(600);
      expect(runtime.watch('v').value.value, 55, reason: 'sem comunicação, o app não inventa valor');
      expect(runtime.watch('v').value.quality, TagQuality.commLost);

      await server.start(port: port); // religaram
      final back = await until('v', (r) => r.isGood, seconds: 12);
      expect(back.value, 80);
      expect(back.isStale, isFalse);
      expect(health.value.online, isTrue);
      expect(health.value.message, isEmpty);
    });

    test('equipamento que nunca respondeu: sem comunicação e sem valor inventado', () async {
      await server.stop();
      runtime.subscribe(['v']);
      final r = await until('v', (r) => r.quality == TagQuality.commLost);
      expect(r.value, isNull, reason: 'nunca leu: não há número para mostrar, nem zero');
      expect(runtime.health('d1')!.value.lastOkAt, isNull);
      expect(runtime.health('d1')!.value.message, isNotEmpty);
    });

    test('resposta atrasada além do tempo-limite: sem comunicação; a resposta velha não vira valor de outro pedido', () async {
      runtime.subscribe(['v']);
      await until('v', (r) => r.isGood);
      server.responseDelay = const Duration(milliseconds: 600); // rede ruim
      await until('v', (r) => r.quality == TagQuality.commLost);
      memory.pokeRegister(ModbusArea.holdingRegister, 2, 91);
      server.responseDelay = Duration.zero;
      final back = await until('v', (r) => r.isGood, seconds: 12);
      expect(back.value, 91);
    });
  });

  group('valor velho nunca aparece como atual', () {
    test('reabrir a tela com o CLP desligado: o valor antigo já chega marcado, nunca como bom', () async {
      final sub = runtime.subscribe(['v']);
      await until('v', (r) => r.isGood);
      sub.cancel(); // saiu da tela
      await server.stop();
      await wait(staleAfter.inMilliseconds + 150);

      final seen = <TagQuality>[];
      final n = runtime.watch('v');
      void l() => seen.add(n.value.quality);
      n.addListener(l);
      runtime.subscribe(['v']); // voltou para a tela
      final first = n.value;
      expect(first.isGood, isFalse, reason: 'leitura de antes não é leitura de agora');
      expect(first.isStale, isTrue);
      expect(first.value, 55, reason: 'o último valor continua à vista, esmaecido');
      await until('v', (r) => r.quality == TagQuality.commLost);
      n.removeListener(l);
      expect(seen, isNot(contains(TagQuality.good)));
    });

    test('reabrir logo em seguida (leitura ainda recente): continua boa, sem piscar', () async {
      final sub = runtime.subscribe(['v']);
      await until('v', (r) => r.isGood);
      sub.cancel();
      runtime.subscribe(['v']);
      expect(runtime.watch('v').value.isGood, isTrue);
    });

    test('voltar do segundo plano: o que estava na tela espera a leitura nova', () async {
      runtime.subscribe(['v']);
      await until('v', (r) => r.isGood);
      await runtime.pause(); // app em segundo plano
      memory.pokeRegister(ModbusArea.holdingRegister, 2, 12);
      await wait(staleAfter.inMilliseconds + 150);
      runtime.resume();
      final r = runtime.watch('v').value;
      if (!r.isGood) {
        expect(r.isStale, isTrue);
        expect(r.value, 55);
      } else {
        expect(r.value, 12, reason: 'se já está bom, é porque já leu de novo');
      }
      expect((await until('v', (r) => r.isGood)).value, 12);
    });

    test('erro inesperado na leitura não mata a varredura: marca sem comunicação e segue tentando', () async {
      final store = TagStore();
      final driver = _FakeDriver();
      final session = DeviceSession(device: const Device(id: 'd', name: 'D', host: 'x', pollMs: 20), store: store, driverFactory: (_) => driver);
      addTearDown(session.dispose);
      addTearDown(store.dispose);
      session.setTags(const [Tag(id: 't', name: 'T', deviceId: 'd')]);
      session.start();
      await wait(150);
      expect(store.read('t').isGood, isTrue);

      driver.explode = true; // resposta que o driver não soube ler
      await wait(300);
      final r = store.read('t');
      expect(r.quality, TagQuality.commLost, reason: 'antes ficava "bom" para sempre, com a varredura morta');
      expect(r.value, isNotNull);
      expect(session.health.value.online, isFalse);
      expect(session.health.value.message, contains('inesperado'));

      driver.explode = false;
      final at = driver.scans;
      await wait(1600); // a espera depois da falha é de 1 s
      expect(driver.scans, greaterThan(at), reason: 'o laço continua vivo');
      expect(store.read('t').isGood, isTrue);
    });
  });

  group('escrita no CLP', () {
    int writes() => server.requests.where((fc) => fc == ModbusPdu.writeSingleRegister || fc == ModbusPdu.writeMultipleRegisters || fc == ModbusPdu.writeSingleCoil).length;

    test('uma escrita é um pedido só, confirmado pelo eco; a leitura seguinte traz o valor', () async {
      runtime.subscribe(['v']);
      await until('v', (r) => r.isGood);
      await runtime.write('v', 123);
      expect(memory.register(ModbusArea.holdingRegister, 2), 123);
      expect(writes(), 1);
      expect((await until('v', (r) => r.value == 123)).isGood, isTrue);
      await wait(200);
      expect(writes(), 1, reason: 'nada regrava por conta própria');
    });

    test('CLP gravou mas respondeu tarde: o erro diz que não houve confirmação e o app não repete', () async {
      server.responseDelay = const Duration(milliseconds: 600);
      Object? error;
      try {
        await runtime.write('v', 77);
      } catch (e) {
        error = e;
      }
      expect(error, isA<CommError>());
      expect((error! as CommError).uncertain, isTrue, reason: 'sem resposta não é "não gravou": o pedido pode ter chegado');
      await wait(900);
      expect(memory.register(ModbusArea.holdingRegister, 2), 77, reason: 'neste caso chegou e foi gravado');
      expect(writes(), 1, reason: 'repetir sozinho seria gravar duas vezes');
    });

    test('CLP desligado: a escrita falha com certeza (não saiu do celular)', () async {
      await server.stop();
      Object? error;
      try {
        await runtime.write('liga', true);
      } catch (e) {
        error = e;
      }
      expect(error, isA<CommError>());
      expect((error! as CommError).uncertain, isFalse);
      expect(memory.bit(ModbusArea.coil, 0), isFalse);
    });

    test('fora da faixa do tipo ou com vírgula em inteiro: recusa antes de sair do celular', () async {
      await expectLater(runtime.write('v', 70000), throwsA(isA<TagValueError>()));
      await expectLater(runtime.write('v', -1), throwsA(isA<TagValueError>()));
      await expectLater(runtime.write('v', 1.5), throwsA(isA<TagValueError>()));
      await expectLater(runtime.write('v', double.nan), throwsA(isA<TagValueError>()));
      await expectLater(runtime.write('v', double.infinity), throwsA(isA<TagValueError>()));
      await wait(100);
      expect(writes(), 0);
      expect(memory.register(ModbusArea.holdingRegister, 2), 55);
    });

    test('erro inesperado ao gravar vira falha de comunicação com texto, não exceção solta', () async {
      final store = TagStore();
      final driver = _FakeDriver()..explode = true;
      final session = DeviceSession(device: const Device(id: 'd', name: 'D', host: 'x', pollMs: 20), store: store, driverFactory: (_) => driver);
      addTearDown(session.dispose);
      addTearDown(store.dispose);
      Object? error;
      try {
        await session.write(const Tag(id: 't', name: 'T', deviceId: 'd', writable: true), 1);
      } catch (e) {
        error = e;
      }
      expect(error, isA<CommError>());
      expect((error! as CommError).userMessage, contains('inesperado'));
      expect((error as CommError).uncertain, isTrue, reason: 'não dá para saber em que ponto parou');
    });
  });
}

/// Driver que publica um contador e, quando mandado, estoura com um erro que
/// não é de comunicação (o defeito que nenhum protocolo deveria ter, mas que
/// não pode congelar a tela se tiver).
class _FakeDriver extends DeviceDriver {
  final _state = ValueNotifier(ModbusLinkState.connected);
  int scans = 0;
  bool explode = false;

  @override
  ValueListenable<ModbusLinkState> get state => _state;
  @override
  Future<void> connect() async {}
  @override
  Future<void> disconnect() async {}
  @override
  Future<void> dispose() async {}
  @override
  Future<void> ping() async {}
  @override
  Future<Object> readOnce(Tag tag) async => scans;

  @override
  Future<int> scan(List<Tag> tags, TagStore store, {required bool Function() stillCurrent}) async {
    scans++;
    if (explode) throw RangeError('resposta menor que o esperado');
    for (final t in tags) {
      store.publish(t.id, TagReading(value: scans, quality: TagQuality.good, at: DateTime.now()));
    }
    return 1;
  }

  @override
  Future<void> write(Tag tag, Object value) async {
    if (explode) throw StateError('driver em estado impossível');
  }
}
