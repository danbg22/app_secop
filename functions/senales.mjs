// Señales de control: cada día revisa los contratos de SECOP II de los
// últimos cinco años (el año en curso y los cuatro anteriores) y guarda en
// Firestore (`senales`) los casos que una regla marca para revisar. Los
// últimos 60 días se revisan siempre; los meses anteriores se recorren por
// turnos hasta agotar el tiempo de cada ejecución, y al terminar el ciclo
// vuelve a empezar.
// Cada señal es independiente; ninguna afirma una falta, solo indica qué
// revisar. Los textos y las normas que se muestran viven en la app
// (lib/data/senales_control.dart); aquí solo va el identificador de la regla.
import { FieldPath, FieldValue, Timestamp } from 'firebase-admin/firestore';

const BASE = 'https://www.datos.gov.co/resource/';
const CONTRATOS = 'jbjy-vk9h';
const DIA = 86400000;
export const VENTANA_DIAS = 60;
export const ANIOS = 5;
// Tiempo de cada ejecución para recorrer meses anteriores (la función tiene 540 s).
const PRESUPUESTO_MS = 400000;

// Datos bancarios del contratista: no se copian.
const SIN_COPIAR = new Set(['nombre_del_banco', 'tipo_de_cuenta', 'n_mero_de_cuenta']);

// Cuatro meses antes de la primera vuelta presidencial y hasta la segunda
// (igual que BanderasControl.leyDeGarantias en la app).
export const LEY_DE_GARANTIAS = [
  { desde: '2018-01-27', hasta: '2018-06-17' },
  { desde: '2022-01-29', hasta: '2022-06-19' },
  { desde: '2026-01-31', hasta: '2026-06-21' },
];

const ESTADO_EJECUCION = 'En ejecución';
const MARGEN_VENCIMIENTO_DIAS = 30;
const MARCAS_VACIAS = ['', 'no definido', 'no aplica', 'sin definir', 'n/a', '-', '0'];
const sinDatoSoql = (columna) =>
  `(${columna} is null OR lower(trim(${columna})) in (${MARCAS_VACIAS.map((v) => `'${v}'`).join(',')}))`;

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
  {
    id: 'fin_antes_inicio',
    where: 'date_trunc_ymd(fecha_de_fin_del_contrato) < date_trunc_ymd(fecha_de_inicio_del_contrato)',
    cumple: (c) => {
      const plazo = diasEntre(c.fecha_de_inicio_del_contrato, c.fecha_de_fin_del_contrato);
      return plazo !== null && plazo < 0;
    },
  },
];

// Reglas con decenas o cientos de miles de contratos en cinco años (plazo
// vencido, pagos sin supervisor): una señal por entidad y año con cuántos
// contratos cumplen, contados completos. Por contrato, el límite de cada
// consulta dejaba una muestra cortada y tapaba las demás señales.
export const MINIMO_POR_ENTIDAD = 5;
export const AGRUPADAS = [
  {
    id: 'sin_supervisor',
    where: () => `estado_contrato = '${ESTADO_EJECUCION}' AND valor_pagado > 0 AND `
      + sinDatoSoql('nombre_supervisor') + ' AND ' + sinDatoSoql('n_mero_de_documento_supervisor'),
  },
  {
    id: 'plazo_vencido',
    where: (hoy) => `estado_contrato = '${ESTADO_EJECUCION}' AND `
      + `fecha_de_fin_del_contrato < '${fechaIso(hoy - (MARGEN_VENCIMIENTO_DIAS - 1) * DIA)}T00:00:00' `
      + 'AND fecha_de_inicio_del_contrato <= fecha_de_fin_del_contrato',
  },
];

const fechaIso = (ms) => new Date(ms).toISOString().slice(0, 10);

export function diasEntre(a, b) {
  const x = Date.parse(String(a ?? '').slice(0, 10));
  const y = Date.parse(String(b ?? '').slice(0, 10));
  return Number.isNaN(x) || Number.isNaN(y) ? null : Math.round((y - x) / DIA);
}

export const documentoValido = (doc) => {
  const digitos = String(doc ?? '').replace(/[.\s-]/g, '');
  return /^\d{5,}$/.test(digitos) && !/^0+$/.test(digitos);
};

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

/// Primer día cubierto: 1 de enero de hace cuatro años (cinco vigencias).
export const inicioCobertura = (ms) => `${new Date(ms).getUTCFullYear() - (ANIOS - 1)}-01-01`;

/// Mes ('aaaa-mm') anterior a [mes].
export function mesAnterior(mes) {
  const [a, m] = mes.split('-').map(Number);
  return m === 1 ? `${a - 1}-12` : `${a}-${String(m - 1).padStart(2, '0')}`;
}

/// Primer y último día de un mes 'aaaa-mm'.
export function rangoMes(mes) {
  const [a, m] = mes.split('-').map(Number);
  const ultimo = new Date(Date.UTC(a, m, 0)).getUTCDate();
  return { desde: `${mes}-01`, hasta: `${mes}-${String(ultimo).padStart(2, '0')}` };
}

const entre = ({ desde, hasta }) =>
  `fecha_de_firma between '${desde}T00:00:00' and '${hasta}T23:59:59.999'`;

// Contratación directa que la Ley de Garantías no restringe: convenios con
// entidades, arrendamientos, préstamo de uso, urgencia, crédito público.
const EXCEPCIONES_GARANTIAS = ['interadministrativ', 'solidar', '2166', 'arrendamiento',
  'stamo de uso', 'urgencia', 'emergencia', 'dito p']
  .map((t) => `lower(justificacion_modalidad_de) like '%${t}%'`).join(' OR ');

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

  const reciente = () => ({ desde: fechaIso(ahora() - VENTANA_DIAS * DIA), hasta: fechaIso(ahora()) });

  async function porRegla(regla, rango) {
    const encontradas = [];
    const hoy = ahora();
    const condicion = typeof regla.where === 'function' ? regla.where(hoy) : regla.where;
    const filas = await soql(CONTRATOS, {
      $where: `${entre(rango)} AND ${condicion}`,
      $order: 'fecha_de_firma DESC, id_contrato DESC',
      $limit: '3000',
    });
    for (const c of filas) {
      if (!c.id_contrato || !regla.cumple(c, hoy)) continue;
      encontradas.push({
        id: idDoc(regla.id, c.id_contrato),
        datos: {
          ...base(regla.id, c),
          detalle: {
            fechaInicio: c.fecha_de_inicio_del_contrato ?? null,
            fechaFin: c.fecha_de_fin_del_contrato ?? null,
            estado: c.estado_contrato ?? null,
            valorPagado: Number(c.valor_pagado ?? 0) || 0,
            supervisor: c.nombre_supervisor ?? null,
            ordenador: c.nombre_ordenador_del_gasto ?? null,
          },
          contrato: copia(c),
        },
      });
    }
    return encontradas;
  }

  // Tres o más contratos directos o de mínima cuantía de la misma entidad
  // con el mismo contratista, firmados el mismo día.
  async function fraccionamiento(rango = reciente()) {
    const filtro = `${entre(rango)} AND modalidad_de_contratacion in ('Contratación directa', 'Mínima cuantía') AND length(documento_proveedor) >= 5`;
    const grupos = (await soql(CONTRATOS, {
      $select: 'nit_entidad, documento_proveedor, date_trunc_ymd(fecha_de_firma) as dia',
      $where: filtro,
      $group: 'nit_entidad, documento_proveedor, dia',
      $having: 'count(*) >= 3',
      $limit: '2000',
    })).filter((g) => documentoValido(g.documento_proveedor));
    const clave = (nit, doc, dia) => `${nit}|${doc}|${String(dia).slice(0, 10)}`;
    const buscados = new Set(grupos.map((g) => clave(g.nit_entidad, g.documento_proveedor, g.dia)));
    // Las filas de los grupos, trayendo por lotes de contratistas.
    const porGrupo = new Map();
    const documentos = [...new Set(grupos.map((g) => String(g.documento_proveedor)))];
    for (let i = 0; i < documentos.length; i += 40) {
      const lote = documentos.slice(i, i + 40).map((d) => `'${d.replace(/'/g, "''")}'`).join(',');
      const filas = await soql(CONTRATOS, {
        $where: `${filtro} AND documento_proveedor in (${lote})`,
        $limit: '5000',
      });
      for (const c of filas) {
        const k = clave(c.nit_entidad, c.documento_proveedor, c.fecha_de_firma);
        if (!buscados.has(k)) continue;
        if (!porGrupo.has(k)) porGrupo.set(k, []);
        porGrupo.get(k).push(c);
      }
    }
    const encontradas = [];
    for (const [k, filas] of porGrupo) {
      const propios = [...new Map(filas.filter((c) => c.id_contrato)
        .map((c) => [c.id_contrato, c])).values()].filter((c) =>
        !JUSTIFICACION_NORMAL.test(String(c.justificacion_modalidad_de ?? '')) &&
        !esEntidadPublica(c.proveedor_adjudicado));
      if (propios.length < 3) continue;
      const [nit, doc, dia] = k.split('|');
      const total = propios.reduce((s, c) => s + (Number(c.valor_del_contrato ?? 0) || 0), 0);
      encontradas.push({
        id: idDoc('posible_fraccionamiento', nit, doc, dia),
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

  // Una señal por entidad con cuántos contratos cumplen [filtro]. La app
  // consulta la lista con `detalle.consulta` al abrirla.
  async function porEntidad(regla, filtro, { clave, minimo = 1, detalle = {} }) {
    const grupos = await soql(CONTRATOS, {
      $select: 'nit_entidad, nombre_entidad, departamento, ciudad, count(*) as n, sum(valor_del_contrato) as total, max(fecha_de_firma) as ultima',
      $where: filtro,
      $group: 'nit_entidad, nombre_entidad, departamento, ciudad',
      $limit: '50000',
    });
    // Una entidad puede venir con varios nombres o ciudades: se suman.
    const porNit = new Map();
    for (const g of grupos) {
      if (!g.nit_entidad) continue;
      const previo = porNit.get(g.nit_entidad);
      const n = Number(g.n) || 0;
      const total = Number(g.total) || 0;
      if (!previo) {
        porNit.set(g.nit_entidad, { ...g, n, total });
      } else {
        previo.n += n;
        previo.total += total;
        if (String(g.ultima) > String(previo.ultima)) previo.ultima = g.ultima;
      }
    }
    const encontradas = [];
    for (const g of porNit.values()) {
      if (g.n < minimo) continue;
      const nit = String(g.nit_entidad).replace(/'/g, "''");
      encontradas.push({
        id: idDoc(regla, g.nit_entidad, clave),
        datos: {
          ...base(regla, {
            nombre_entidad: g.nombre_entidad, nit_entidad: g.nit_entidad,
            departamento: g.departamento, ciudad: g.ciudad, fecha_de_firma: g.ultima,
          }),
          valor: g.total,
          detalle: {
            ...detalle, cantidad: g.n, total: g.total,
            consulta: `nit_entidad = '${nit}' AND ${filtro}`,
          },
        },
      });
    }
    return encontradas;
  }

  // Contratación directa firmada en Ley de Garantías: una señal por entidad
  // y periodo electoral dentro de la cobertura.
  async function leyDeGarantias() {
    const desde = inicioCobertura(ahora());
    const hoy = fechaIso(ahora());
    const encontradas = [];
    for (const p of LEY_DE_GARANTIAS.filter((x) => x.hasta >= desde && x.desde <= hoy)) {
      const hasta = p.hasta < hoy ? p.hasta : hoy;
      const filtro = `${entre({ desde: p.desde, hasta })} AND modalidad_de_contratacion = 'Contratación directa' AND NOT (${EXCEPCIONES_GARANTIAS})`;
      encontradas.push(...await porEntidad('ley_garantias', filtro, {
        clave: p.desde, detalle: { desde: p.desde, hasta },
      }));
    }
    return encontradas;
  }

  // Reglas agrupadas por entidad y año de firma, en los años de la cobertura.
  async function agrupadas(regla, anio) {
    const hoy = ahora();
    const filtro = `${entre({ desde: `${anio}-01-01`, hasta: `${anio}-12-31` })} AND ${regla.where(hoy)}`;
    return porEntidad(regla.id, filtro, {
      clave: anio, minimo: MINIMO_POR_ENTIDAD, detalle: { anio },
    });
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
    const limite = Timestamp.fromMillis(Date.parse(`${inicioCobertura(ahora())}T00:00:00Z`));
    let borradas = 0;
    // Señales por contrato de reglas que ahora van por entidad
    // ("plazo_vencido_CO1.PCCNTR.…"): se reemplazan por las agrupadas.
    for (const regla of AGRUPADAS) {
      for (;;) {
        const viejas = await coleccion
          .where(FieldPath.documentId(), '>=', `${regla.id}_CO1.`)
          .where(FieldPath.documentId(), '<', `${regla.id}_CO1/`)
          .limit(400).get();
        if (viejas.empty) break;
        const batch = db.batch();
        viejas.docs.forEach((d) => batch.delete(d.ref));
        await batch.commit();
        borradas += viejas.size;
      }
    }
    for (;;) {
      const viejas = await coleccion.where('fechaFirma', '<', limite).limit(400).get();
      if (viejas.empty) return borradas;
      const batch = db.batch();
      viejas.docs.forEach((d) => batch.delete(d.ref));
      await batch.commit();
      borradas += viejas.size;
    }
  }

  async function ejecutar({ reloj = Date.now } = {}) {
    const empezo = reloj();
    const conteos = {};
    const errores = [];
    let nuevas = 0;
    async function paso(nombre, fn) {
      try {
        const encontradas = await fn();
        for (const s of encontradas) conteos[s.datos.regla] = (conteos[s.datos.regla] ?? 0) + 1;
        const guardadas = await guardar(encontradas);
        nuevas += guardadas;
      } catch (e) {
        // Una consulta caída no detiene las demás reglas.
        errores.push(`${nombre}: ${e.message}`);
      }
    }

    async function pasoReglas(rango, periodo) {
      for (let i = 0; i < REGLAS.length; i += 2) {
        await Promise.all(REGLAS.slice(i, i + 2).map((regla) =>
          paso(`${regla.id} ${periodo}`, () => porRegla(regla, rango))));
      }
    }

    await pasoReglas(reciente(), 'reciente');
    await paso('fraccionamiento', () => fraccionamiento());
    await paso('garantias', () => leyDeGarantias());
    const primerAnio = Number(inicioCobertura(ahora()).slice(0, 4));
    const anios = Array.from({ length: ANIOS }, (_, i) => primerAnio + i);
    for (const regla of AGRUPADAS) {
      for (let i = 0; i < anios.length; i += 2) {
        await Promise.all(anios.slice(i, i + 2).map((anio) =>
          paso(`${regla.id} ${anio}`, () => agrupadas(regla, anio))));
      }
    }

    // Meses anteriores por turnos, desde donde quedó la ejecución pasada.
    const estadoRef = db.collection('senales_estado').doc('historico');
    const primerMes = inicioCobertura(ahora()).slice(0, 7);
    // Desde el mes donde empieza la ventana reciente (se solapa un poco: los ids no se repiten).
    const mesReciente = reciente().desde.slice(0, 7);
    let mes = (await estadoRef.get()).data()?.siguienteMes ?? mesReciente;
    if (mes < primerMes || mes > mesReciente) mes = mesReciente;
    const recorridos = [];
    while (reloj() - empezo < PRESUPUESTO_MS) {
      const rango = rangoMes(mes);
      await pasoReglas(rango, mes);
      await paso(`fraccionamiento ${mes}`, () => fraccionamiento(rango));
      recorridos.push(mes);
      mes = mesAnterior(mes);
      if (mes < primerMes) {
        // Ciclo completo: la próxima ejecución empieza de nuevo.
        mes = mesReciente;
        break;
      }
    }
    await estadoRef.set({ siguienteMes: mes, actualizado: FieldValue.serverTimestamp() });

    const borradas = await limpiar();
    await db.collection('senales_estado').doc('actual').set({
      ultimaEjecucion: FieldValue.serverTimestamp(),
      desde: inicioCobertura(ahora()),
      conteos, nuevas, borradas, errores, meses: recorridos,
    });
    return { conteos, nuevas, borradas, errores, meses: recorridos };
  }

  return { ejecutar, porRegla, fraccionamiento, leyDeGarantias, agrupadas };
}
