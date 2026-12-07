// Pruebas de las funciones puras del generador diario de señales.
import assert from 'node:assert/strict';
import test from 'node:test';
import {
  REGLAS, diasEntre, documentoValido, enLeyDeGarantias, esEntidadPublica, idDoc,
  inicioCobertura, mesAnterior, rangoMes,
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

test('la cobertura son el año en curso y los cuatro anteriores', () => {
  assert.equal(inicioCobertura(Date.parse('2026-12-07T10:00:00Z')), '2022-01-01');
  assert.equal(inicioCobertura(Date.parse('2027-01-02T10:00:00Z')), '2023-01-01');
});

test('los meses se recorren hacia atrás con sus días', () => {
  assert.equal(mesAnterior('2026-03'), '2026-02');
  assert.equal(mesAnterior('2026-01'), '2025-12');
  assert.deepEqual(rangoMes('2024-02'), { desde: '2024-02-01', hasta: '2024-02-29' });
  assert.deepEqual(rangoMes('2026-12'), { desde: '2026-12-01', hasta: '2026-12-31' });
});
