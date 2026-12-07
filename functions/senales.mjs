// Señales de control: cada día revisa los contratos recientes de SECOP II y
// guarda en Firestore (`senales`) los casos que una regla marca para revisar.
// Cada señal es independiente; ninguna afirma una falta, solo indica qué
// revisar. Los textos y las normas que se muestran viven en la app
// (lib/data/senales_control.dart); aquí solo va el identificador de la regla.
import { FieldValue, Timestamp } from 'firebase-admin/firestore';

const BASE = 'https://www.datos.gov.co/resource/';
const CONTRATOS = 'jbjy-vk9h';
const CRONOGRAMA = 'f3ev-294c';
const DIA = 86400000;
export const VENTANA_DIAS = 60;
export const RETENCION_DIAS = 150;

// Datos bancarios del contratista: no se copian.
const SIN_COPIAR = new Set(['nombre_del_banco', 'tipo_de_cuenta', 'n_mero_de_cuenta']);

// Cuatro meses antes de la primera vuelta presidencial y hasta la segunda
// (igual que BanderasControl.leyDeGarantias en la app).
export const LEY_DE_GARANTIAS = [
  { desde: '2018-01-27', hasta: '2018-06-17' },
  { desde: '2022-01-29', hasta: '2022-06-19' },
  { desde: '2026-01-31', hasta: '2026-06-21' },
];

// Reglas que se evalúan con una condición sobre cada contrato.
export const REGLAS = [
  {
    id: 'inicio_antes_firma',
    where: 'date_trunc_ymd(fecha_de_inicio_del_contrato) < date_trunc_ymd(fecha_de_firma)',
    // Un año exacto de diferencia suele ser el año mal digitado.
    cumple: (c) => {
      const d = diasEntre(c.fecha_de_inicio_del_contrato, c.fecha_de_firma);
      return d !== null && d >= 1 && d <= 200;
    },
  },
  {
    id: 'pagos_mayores',
    where: 'valor_pagado > valor_del_contrato * 1.02 AND valor_del_contrato > 0',
    cumple: () => true,
  },
  {
    id: 'contratista_supervisor',
    where: 'documento_proveedor = n_mero_de_documento_supervisor AND length(documento_proveedor) >= 5',
    cumple: (c) => documentoValido(c.documento_proveedor),
  },
  {
    id: 'contratista_ordenador',
    where: 'documento_proveedor = n_mero_de_documento_ordenador_del_gasto AND length(documento_proveedor) >= 5',
    cumple: (c) => documentoValido(c.documento_proveedor),
  },
];

const fechaIso = (ms) => new Date(ms).toISOString().slice(0, 10);

export function diasEntre(a, b) {
  const x = Date.parse(String(a ?? '').slice(0, 10));
  const y = Date.parse(String(b ?? '').slice(0, 10));
  return Number.isNaN(x) || Number.isNaN(y) ? null : Math.round((y - x) / DIA);
}

export const documentoValido = (doc) => /^\d{5,}$/.test(String(doc ?? '').replace(/[.\s-]/g, ''));

// Contratistas que son entidades públicas: varios convenios el mismo día con
// ellas son normales.
const PUBLICO = /\b(MUNICIPIO|ALCALD|DEPARTAMENTO|GOBERNACI|UNIVERSIDAD|BANCO DE LA REP|MINISTERIO|INSTITUTO|CORPORACI[OÓ]N AUT[OÓ]NOMA|E\.?S\.?E\b|EMPRESA SOCIAL DEL ESTADO|HOSPITAL|FONDO|AGENCIA|SUPERINTENDENCIA|POLIC[IÍ]A|EJ[EÉ]RCITO|ARMADA|SERVICIO NACIONAL|NACI[OÓ]N|DISTRITO|CONCEJO|PERSONER[IÍ]A|CONTRALOR[IÍ]A|ESCUELA SUPERIOR)/i;
export const esEntidadPublica = (nombre) => PUBLICO.test(String(nombre ?? ''));

// Modalidades directas que por naturaleza se repiten (convenios con otras
// entidades, arrendamientos, convenios solidarios).
const JUSTIFICACION_NORMAL = /interadministrativ|solidar|2166|pr[eé]stamo de uso|arrendamiento/i;

export const idDoc = (...partes) =>
  partes.map((p) => String(p).replace(/[^A-Za-z0-9._-]/g, '')).join('_').slice(0, 400);

export function enLeyDeGarantias(fecha) {
  const f = String(fecha ?? '').slice(0, 10);
  return LEY_DE_GARANTIAS.find((p) => f >= p.desde && f <= p.hasta) ?? null;
}

function copia(c) {
  return Object.fromEntries(Object.entries(c).filter(([k, v]) =>
    !SIN_COPIAR.has(k) && v !== null && typeof v !== 'object'));
}

function base(regla, c) {
  // Mediodía UTC: el día no se corre al mostrarlo en hora de Colombia.
  const firma = Date.parse(`${String(c.fecha_de_firma ?? '').slice(0, 10)}T12:00:00Z`);
  return {
    regla,
    entidad: c.nombre_entidad ?? '',
    nitEntidad: String(c.nit_entidad ?? ''),
    departamento: c.departamento ?? '',
    ciudad: c.ciudad ?? '',
    contratista: c.proveedor_adjudicado ?? '',
    documentoContratista: String(c.documento_proveedor ?? ''),
    idContrato: c.id_contrato ?? '',
    referencia: c.referencia_del_contrato ?? '',
    objeto: String(c.objeto_del_contrato || c.descripcion_del_proceso || '').slice(0, 400),
    modalidad: c.modalidad_de_contratacion ?? '',
    valor: Number(c.valor_del_contrato ?? 0) || 0,
    fechaFirma: Timestamp.fromMillis(Number.isNaN(firma) ? Date.now() : firma),
  };
}

export function senales({ db, fetchImpl = fetch, ahora = () => Date.now() }) {
  const coleccion = db.collection('senales');

  async function soql(dataset, params) {
    const url = new URL(`${BASE}${dataset}.json`);
    for (const [k, v] of Object.entries(params)) url.searchParams.set(k, v);
    const r = await fetchImpl(url, {
      headers: { Accept: 'application/json', 'User-Agent': 'ContrataLegal/1.0' },
      signal: AbortSignal.timeout(120000),
    });
    if (!r.ok) throw new Error(`${dataset} respondió ${r.status}`);
    return r.json();
  }

  const ventana = () => `fecha_de_firma >= '${fechaIso(ahora() - VENTANA_DIAS * DIA)}'`;

  async function porReglas() {
    const encontradas = [];
    for (const regla of REGLAS) {
      const filas = await soql(CONTRATOS, {
        $where: `${ventana()} AND ${regla.where}`,
        $order: 'fecha_de_firma DESC',
        $limit: '3000',
      });
      for (const c of filas) {
        if (!c.id_contrato || !regla.cumple(c)) continue;
        encontradas.push({
          id: idDoc(regla.id, c.id_contrato),
          datos: {
            ...base(regla.id, c),
            detalle: {
              fechaInicio: c.fecha_de_inicio_del_contrato ?? null,
              valorPagado: Number(c.valor_pagado ?? 0) || 0,
              supervisor: c.nombre_supervisor ?? null,
              ordenador: c.nombre_ordenador_del_gasto ?? null,
            },
            contrato: copia(c),
          },
        });
      }
    }
    return encontradas;
  }

  // Tres o más contratos directos o de mínima cuantía de la misma entidad
  // con el mismo contratista, firmados el mismo día.
  async function fraccionamiento() {
    const grupos = await soql(CONTRATOS, {
      $select: 'nit_entidad, documento_proveedor, date_trunc_ymd(fecha_de_firma) as dia, count(*) as n',
      $where: `${ventana()} AND modalidad_de_contratacion in ('Contratación directa', 'Mínima cuantía') AND length(documento_proveedor) >= 5`,
      $group: 'nit_entidad, documento_proveedor, dia',
      $having: 'count(*) >= 3',
      $limit: '400',
    });
    const encontradas = [];
    for (const g of grupos) {
      if (!documentoValido(g.documento_proveedor)) continue;
      const dia = String(g.dia).slice(0, 10);
      const filas = await soql(CONTRATOS, {
        $where: `nit_entidad = '${g.nit_entidad}' AND documento_proveedor = '${String(g.documento_proveedor).replace(/'/g, "''")}' AND date_trunc_ymd(fecha_de_firma) = '${dia}'`,
        $limit: '60',
      });
      const propios = filas.filter((c) =>
        !JUSTIFICACION_NORMAL.test(String(c.justificacion_modalidad_de ?? '')) &&
        !esEntidadPublica(c.proveedor_adjudicado));
      if (propios.length < 3) continue;
      const total = propios.reduce((s, c) => s + (Number(c.valor_del_contrato ?? 0) || 0), 0);
      encontradas.push({
        id: idDoc('posible_fraccionamiento', g.nit_entidad, g.documento_proveedor, dia),
        datos: {
          ...base('posible_fraccionamiento', propios[0]),
          valor: total,
          detalle: { cantidad: propios.length, total },
          // Fila completa de cada uno para abrir su detalle en la app.
          contratos: propios.slice(0, 30).map(copia),
          contrato: copia(propios[0]),
        },
      });
    }
    return encontradas;
  }

  // Contratación directa firmada en Ley de Garantías, salvo que el proceso
  // se haya publicado o previsto firmar antes del periodo (demora de la
  // firma electrónica).
  async function leyDeGarantias() {
    const desdeVentana = fechaIso(ahora() - VENTANA_DIAS * DIA);
    const hoy = fechaIso(ahora());
    const periodos = LEY_DE_GARANTIAS.filter((p) => p.hasta >= desdeVentana && p.desde <= hoy);
    const encontradas = [];
    for (const p of periodos) {
      const desde = p.desde > desdeVentana ? p.desde : desdeVentana;
      const filas = await soql(CONTRATOS, {
        $where: `fecha_de_firma between '${desde}' and '${p.hasta}T23:59:59' AND modalidad_de_contratacion = 'Contratación directa'`,
        $order: 'fecha_de_firma DESC',
        $limit: '3000',
      });
      const portafolios = [...new Set(filas.map((c) => c.proceso_de_compra).filter((x) => /^CO1\.[A-Z]+\.\d+$/.test(x ?? '')))];
      const inicios = new Map();
      for (let i = 0; i < portafolios.length; i += 40) {
        const lote = portafolios.slice(i, i + 40);
        const crono = await soql(CRONOGRAMA, {
          $select: 'proceso_de_compra, fecha_de_publicaci_n, firma_del_contrato',
          $where: `proceso_de_compra in (${lote.map((x) => `'${x}'`).join(',')})`,
          $limit: '500',
        });
        for (const f of crono) {
          const previas = [inicios.get(f.proceso_de_compra), f.fecha_de_publicaci_n, f.firma_del_contrato]
            .map((x) => String(x ?? '').slice(0, 10)).filter(Boolean).sort();
          if (previas.length) inicios.set(f.proceso_de_compra, previas[0]);
        }
      }
      for (const c of filas) {
        if (!c.id_contrato) continue;
        const inicio = inicios.get(c.proceso_de_compra);
        if (inicio && inicio < p.desde) continue;
        encontradas.push({
          id: idDoc('ley_garantias', c.id_contrato),
          datos: { ...base('ley_garantias', c), detalle: { inicioProceso: inicio ?? null }, contrato: copia(c) },
        });
      }
    }
    return encontradas;
  }

  async function guardar(encontradas) {
    let nuevas = 0;
    for (let i = 0; i < encontradas.length; i += 300) {
      const lote = encontradas.slice(i, i + 300);
      const refs = lote.map((s) => coleccion.doc(s.id));
      const existentes = await db.getAll(...refs);
      const batch = db.batch();
      lote.forEach((s, j) => {
        const datos = { ...s.datos, actualizada: FieldValue.serverTimestamp() };
        if (!existentes[j].exists) {
          nuevas++;
          datos.detectada = FieldValue.serverTimestamp();
        }
        batch.set(refs[j], datos, { merge: true });
      });
      await batch.commit();
    }
    return nuevas;
  }

  async function limpiar() {
    const limite = Timestamp.fromMillis(ahora() - RETENCION_DIAS * DIA);
    let borradas = 0;
    for (;;) {
      const viejas = await coleccion.where('fechaFirma', '<', limite).limit(400).get();
      if (viejas.empty) return borradas;
      const batch = db.batch();
      viejas.docs.forEach((d) => batch.delete(d.ref));
      await batch.commit();
      borradas += viejas.size;
    }
  }

  async function ejecutar() {
    const conteos = {};
    const errores = [];
    const todas = [];
    for (const [nombre, paso] of [['reglas', porReglas], ['fraccionamiento', fraccionamiento], ['garantias', leyDeGarantias]]) {
      try {
        todas.push(...await paso());
      } catch (e) {
        // Una fuente caída no detiene las demás reglas.
        errores.push(`${nombre}: ${e.message}`);
      }
    }
    for (const s of todas) conteos[s.datos.regla] = (conteos[s.datos.regla] ?? 0) + 1;
    const nuevas = await guardar(todas);
    const borradas = await limpiar();
    await db.collection('senales_estado').doc('actual').set({
      ultimaEjecucion: FieldValue.serverTimestamp(),
      conteos, nuevas, borradas, errores,
    });
    return { conteos, nuevas, borradas, errores };
  }

  return { ejecutar, porReglas, fraccionamiento, leyDeGarantias };
}
