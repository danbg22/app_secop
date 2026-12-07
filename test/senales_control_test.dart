import 'dart:io';

import 'package:app_secop/data/senales_control.dart';
import 'package:app_secop/services/senales_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('el catálogo cubre cada regla que guarda la función diaria', () {
    final fuente = File('functions/senales.mjs').readAsStringSync();
    final ids = {
      ...RegExp(r"id: '([a-z_]+)'").allMatches(fuente).map((m) => m[1]!),
      ...RegExp(r"base\('([a-z_]+)'").allMatches(fuente).map((m) => m[1]!),
    };
    expect(ids, isNotEmpty);
    for (final id in ids) {
      expect(SenalControl.porId(id), isNotNull, reason: id);
    }
    for (final s in SenalControl.catalogo) {
      expect(s.norma, isNotEmpty, reason: s.id);
      expect(ids, contains(s.id));
    }
  });

  test('una señal se lee con su día de firma sin corrimiento', () {
    final s = SenalDetectada.desdeMapa('x', {
      'regla': 'inicio_antes_firma',
      'entidad': 'Municipio',
      'valor': 1500000,
      'fechaFirma': DateTime.utc(2026, 11, 12, 12),
      'detalle': {'fechaInicio': '2026-11-10T00:00:00.000'},
      'contrato': {'fecha_de_firma': '2026-11-12T00:00:00.000'},
    });
    expect(s.diaFirma, DateTime.utc(2026, 11, 12));
    expect(s.detalle['fechaInicio'], startsWith('2026-11-10'));
    expect(s.contratos, isEmpty);
    expect(s.valor, 1500000);
  });
}
