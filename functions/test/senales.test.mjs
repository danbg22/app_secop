// Pruebas de las funciones puras del generador diario de señales.
import assert from 'node:assert/strict';
import test from 'node:test';
import {
  REGLAS, diasEntre, documentoValido, enLeyDeGarantias, esEntidadPublica, idDoc,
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

test('los pagos sin supervisor exigen ejecución, monto y ambos datos ausentes', () => {
  const regla = REGLAS.find((r) => r.id === 'sin_supervisor');
  const contrato = {
    estado_contrato: 'En ejecución',
    valor_pagado: '2300000',
    nombre_supervisor: ' No Definido ',
  };
  assert.equal(regla.cumple(contrato), true);
  assert.equal(regla.cumple({ ...contrato, estado_contrato: 'terminado' }), false);
  assert.equal(regla.cumple({ ...contrato, valor_pagado: '0' }), false);
  assert.equal(regla.cumple({ ...contrato, n_mero_de_documento_supervisor: '99123456' }), false);
  assert.equal(regla.cumple({ ...contrato, nombre_supervisor: 'Supervisor registrado' }), false);
});

test('el plazo vencido exige 30 días y rechaza fechas incompatibles', () => {
  const regla = REGLAS.find((r) => r.id === 'plazo_vencido');
  const hoy = Date.parse('2026-12-09T10:30:00Z');
  const contrato = {
    estado_contrato: 'En ejecución',
    fecha_de_inicio_del_contrato: '2026-10-14',
    fecha_de_fin_del_contrato: '2026-11-09T16:20:00',
  };
  assert.equal(regla.cumple(contrato, hoy), true);
  assert.equal(regla.cumple({ ...contrato, fecha_de_fin_del_contrato: '2026-11-10' }, hoy), false);
  assert.equal(regla.cumple({ ...contrato, estado_contrato: 'Cerrado' }, hoy), false);
  assert.equal(regla.cumple({ ...contrato, fecha_de_inicio_del_contrato: '2026-11-11' }, hoy), false);
  assert.ok(regla.where(hoy).includes("'2026-11-10T00:00:00'"));
});

test('una fecha de fin anterior se distingue de un contrato de un día', () => {
  const regla = REGLAS.find((r) => r.id === 'fin_antes_inicio');
  const contrato = { fecha_de_inicio_del_contrato: '2026-10-14', fecha_de_fin_del_contrato: '2026-10-13' };
  assert.equal(regla.cumple(contrato), true);
  assert.equal(regla.cumple({ ...contrato, fecha_de_fin_del_contrato: '2026-10-14' }), false);
  assert.equal(regla.cumple({ ...contrato, fecha_de_fin_del_contrato: null }), false);
});

test('el generador conserva las fechas y el estado de una alerta de plazo', async () => {
  const contrato = {
    id_contrato: 'CO1.PCCNTR.test',
    nit_entidad: '892300548',
    estado_contrato: 'En ejecución',
    fecha_de_firma: '2026-10-01',
    fecha_de_inicio_del_contrato: '2026-10-14',
    fecha_de_fin_del_contrato: '2026-11-09',
    n_mero_de_cuenta: 'no guardar',
  };
  const servicio = senales({
    db: { collection() {} },
    ahora: () => Date.parse('2026-12-09T10:30:00Z'),
    fetchImpl: async (url) => {
      assert.equal(url.pathname, '/resource/jbjy-vk9h.json');
      assert.match(url.searchParams.get('$where'), /'2026-11-10T00:00:00'/);
      return new Response(JSON.stringify([contrato]), { status: 200 });
    },
  });
  const [s] = await servicio.porRegla(
    REGLAS.find((r) => r.id === 'plazo_vencido'), rangoMes('2026-10'),
  );
  assert.equal(s.id, 'plazo_vencido_CO1.PCCNTR.test');
  assert.equal(s.datos.nitEntidad, contrato.nit_entidad);
  assert.equal(s.datos.detalle.fechaFin, contrato.fecha_de_fin_del_contrato);
  assert.equal(s.datos.detalle.estado, contrato.estado_contrato);
  assert.equal(s.datos.contrato.n_mero_de_cuenta, undefined);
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
