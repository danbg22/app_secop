// Pruebas de las funciones puras del generador diario de señales.
import assert from 'node:assert/strict';
import test from 'node:test';
import {
  AGRUPADAS, REGLAS, diasEntre, documentoValido, enLeyDeGarantias, esEntidadPublica, idDoc,
  inicioCobertura, mesAnterior, rangoMes, senales,
} from '../senales.mjs';

test('diasEntre cuenta días calendario e ignora la hora', () => {
  assert.equal(diasEntre('2026-03-01T00:00:00.000', '2026-03-05T18:30:00.000'), 4);
  assert.equal(diasEntre('2026-03-05', '2026-03-01'), -4);
  assert.equal(diasEntre(null, '2026-03-01'), null);
  assert.equal(diasEntre('sin fecha', '2026-03-01'), null);
});

test('documentoValido exige al menos cinco dígitos', () => {
  assert.equal(documentoValido('1.065.123.456'), true);
  assert.equal(documentoValido('900123456-1'), true);
  assert.equal(documentoValido('0'), false);
  assert.equal(documentoValido('00000'), false);
  assert.equal(documentoValido('No Definido'), false);
  assert.equal(documentoValido(undefined), false);
});

test('esEntidadPublica reconoce entidades y no a personas o empresas', () => {
  assert.equal(esEntidadPublica('MUNICIPIO DE VALLEDUPAR'), true);
  assert.equal(esEntidadPublica('E.S.E. Hospital Rosario Pumarejo'), true);
  assert.equal(esEntidadPublica('Universidad Popular del Cesar'), true);
  assert.equal(esEntidadPublica('Nataly Vergara'), false);
  assert.equal(esEntidadPublica('Materiales y Suministros del Oriente SAS'), false);
});

test('idDoc arma un id estable y apto para Firestore', () => {
  assert.equal(idDoc('pagos_mayores', 'CO1.PCCNTR.123'), 'pagos_mayores_CO1.PCCNTR.123');
  assert.equal(idDoc('posible_fraccionamiento', '800 1/23', 'a b', '2026-11-02'),
    'posible_fraccionamiento_800123_ab_2026-11-02');
  assert.ok(!idDoc('x', '/'.repeat(10)).includes('/'));
});

test('enLeyDeGarantias usa los periodos electorales', () => {
  assert.deepEqual(enLeyDeGarantias('2026-03-15T00:00:00'), { desde: '2026-01-31', hasta: '2026-06-21' });
  assert.ok(enLeyDeGarantias('2026-06-21'));
  assert.equal(enLeyDeGarantias('2026-06-22'), null);
  assert.equal(enLeyDeGarantias('2026-01-30'), null);
  assert.equal(enLeyDeGarantias(null), null);
});

test('inicio antes de la firma descarta años mal digitados', () => {
  const regla = REGLAS.find((r) => r.id === 'inicio_antes_firma');
  assert.equal(regla.cumple({ fecha_de_inicio_del_contrato: '2026-10-01', fecha_de_firma: '2026-10-15' }), true);
  assert.equal(regla.cumple({ fecha_de_inicio_del_contrato: '2025-10-15', fecha_de_firma: '2026-10-15' }), false);
  assert.equal(regla.cumple({ fecha_de_inicio_del_contrato: '2026-10-15', fecha_de_firma: '2026-10-15' }), false);
});

test('cada regla tiene un id único', () => {
  const ids = REGLAS.map((r) => r.id);
  assert.equal(new Set(ids).size, ids.length);
});

test('los pagos sin supervisor exigen ejecución, pagos y ambos datos vacíos', () => {
  const regla = AGRUPADAS.find((r) => r.id === 'sin_supervisor');
  const where = regla.where(Date.parse('2026-12-09T10:30:00Z'));
  assert.match(where, /estado_contrato = 'En ejecución'/);
  assert.match(where, /valor_pagado > 0/);
  assert.match(where, /nombre_supervisor is null/);
  assert.match(where, /n_mero_de_documento_supervisor is null/);
});

test('el plazo vencido exige 30 días desde el fin', () => {
  const regla = AGRUPADAS.find((r) => r.id === 'plazo_vencido');
  assert.ok(regla.where(Date.parse('2026-12-09T10:30:00Z')).includes("'2026-11-10T00:00:00'"));
});

test('una fecha de fin anterior se distingue de un contrato de un día', () => {
  const regla = REGLAS.find((r) => r.id === 'fin_antes_inicio');
  const contrato = { fecha_de_inicio_del_contrato: '2026-10-14', fecha_de_fin_del_contrato: '2026-10-13' };
  assert.equal(regla.cumple(contrato), true);
  assert.equal(regla.cumple({ ...contrato, fecha_de_fin_del_contrato: '2026-10-14' }), false);
  assert.equal(regla.cumple({ ...contrato, fecha_de_fin_del_contrato: null }), false);
});

test('las reglas masivas dan una señal por entidad y año, desde cinco contratos', async () => {
  const servicio = senales({
    db: { collection() {} },
    ahora: () => Date.parse('2026-12-09T10:30:00Z'),
    fetchImpl: async (url) => {
      assert.equal(url.pathname, '/resource/jbjy-vk9h.json');
      assert.match(url.searchParams.get('$where'), /'2025-01-01T00:00:00'/);
      assert.match(url.searchParams.get('$where'), /'2026-11-10T00:00:00'/);
      return new Response(JSON.stringify([
        { nit_entidad: '892300548', nombre_entidad: 'MUNICIPIO A', departamento: 'Cesar', ciudad: 'Valledupar', n: '4', total: '100', ultima: '2025-12-20T00:00:00.000' },
        { nit_entidad: '892300548', nombre_entidad: 'ALCALDIA A', departamento: 'Cesar', ciudad: 'Valledupar', n: '3', total: '50', ultima: '2025-11-02T00:00:00.000' },
        { nit_entidad: '800000001', nombre_entidad: 'MUNICIPIO B', departamento: 'Cesar', ciudad: 'Codazzi', n: '2', total: '10', ultima: '2025-05-01T00:00:00.000' },
      ]), { status: 200 });
    },
  });
  const r = await servicio.agrupadas(AGRUPADAS.find((x) => x.id === 'plazo_vencido'), 2025);
  assert.equal(r.length, 1, 'la entidad con menos de cinco no genera señal');
  assert.equal(r[0].id, 'plazo_vencido_892300548_2025');
  assert.equal(r[0].datos.detalle.cantidad, 7);
  assert.equal(r[0].datos.valor, 150);
  assert.equal(r[0].datos.detalle.anio, 2025);
  assert.match(r[0].datos.detalle.consulta, /^nit_entidad = '892300548' AND /);
  assert.equal(r[0].datos.fechaFirma.toDate().toISOString().slice(0, 10), '2025-12-20');
});
