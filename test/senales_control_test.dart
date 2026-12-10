import 'dart:io';

import 'package:app_secop/data/senales_control.dart';
import 'package:app_secop/services/senales_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('el catálogo cubre cada regla que guarda la función diaria', () {
    final fuente = File('functions/senales.mjs').readAsStringSync();
    final ids = {
      ...RegExp(r"id: '([a-z_]+)'").allMatches(fuente).map((m) => m[1]!),
      ...RegExp(r"(?:base|porEntidad)\('([a-z_]+)'")
          .allMatches(fuente)
          .map((m) => m[1]!),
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

  test('la consulta de una entidad admite solo variantes de su NIT', () async {
    SenalesService.fijas = [
      for (final (id, nit, regla) in [
        ('original', '892300548', 'plazo_vencido'),
        ('conDV', '8923005488', 'plazo_vencido'),
        ('conGuion', '892300548-8', 'sin_supervisor'),
        ('conPuntos', '892.300.548-8', 'sin_supervisor'),
        ('otraEntidad', '892300285', 'plazo_vencido'),
        ('sinNit', '', 'plazo_vencido'),
      ])
        SenalDetectada.desdeMapa(id, {
          'nitEntidad': nit,
          'regla': regla,
          'fechaFirma': DateTime.utc(2026, 12, 1, 12),
        }),
    ];
    addTearDown(() => SenalesService.fijas = null);

    final porRegla = await SenalesService.pagina(
      nitEntidad: '892.300.548-8',
      regla: 'plazo_vencido',
      anio: 2026,
    );
    expect(porRegla.senales.map((s) => s.id), ['original', 'conDV']);

    final todas = await SenalesService.pagina(nitEntidad: '892300548');
    expect(todas.senales.map((s) => s.id), [
      'original',
      'conDV',
      'conGuion',
      'conPuntos',
    ]);

    final sinIdentificar = await SenalesService.pagina(nitEntidad: '');
    expect(sinIdentificar.senales, isEmpty);
  });
}
