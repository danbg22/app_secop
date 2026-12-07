import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/senales_control.dart';
import '../services/datos_abiertos.dart';
import '../tema/cristal.dart';
import '../utils/anios_secop.dart';
import 'detalle_screen.dart';
import 'gestion_contractual/estilo_contractual.dart';

const _contratos = 'jbjy-vk9h';
const _archivos = 'dmgg-8hin';

/// Primer año con documentos consultables por proceso.
const _primerAnioDocumentos = 2026;

final _miles = NumberFormat.decimalPattern('es_CO');
String _pesos(num v) => '\$ ${_miles.format(v.round())}';

/// Una tarjeta de control interno: qué se mide, con qué norma se contrasta
/// y cómo se obtienen sus contratos.
class _Indicador {
  const _Indicador({
    required this.id,
    required this.titulo,
    required this.explicacion,
    required this.norma,
    required this.color,
    required this.icono,
    this.condicion,
  });

  final String id;
  final String titulo;
  final String explicacion;
  final String norma;
  final Color color;
  final IconData icono;

  /// Condición SoQL que marca un contrato (indicadores de conteo).
  final String? condicion;
}

String _norma(String id) => SenalControl.porId(id)?.norma ?? '';

final _indicadores = <_Indicador>[
  const _Indicador(
    id: 'directa',
    titulo: 'Contratación directa',
    explicacion:
        'Parte del valor contratado sin competencia de ofertas. La modalidad '
        'directa es excepcional; una proporción alta merece revisar sus '
        'causales.',
    norma: 'Ley 1150 de 2007, art. 2 num. 4 · Decreto 1082 de 2015',
    color: Color(0xFF3E63DD),
    icono: Icons.how_to_reg_outlined,
  ),
  _Indicador(
    id: 'inicio_antes_firma',
    titulo: 'Inicio antes de la firma',
    explicacion:
        'Contratos con fecha de inicio anterior a la firma. Puede ser un error '
        'de registro o un hecho cumplido.',
    norma: _norma('inicio_antes_firma'),
    color: const Color(0xFFE5484D),
    icono: Icons.event_busy_outlined,
    condicion: 'date_trunc_ymd(fecha_de_inicio_del_contrato) < date_trunc_ymd(fecha_de_firma)',
  ),
  _Indicador(
    id: 'pagos_mayores',
    titulo: 'Pagos mayores que el valor',
    explicacion:
        'Lo pagado supera el valor registrado. Puede faltar registrar una '
        'adición con su respaldo presupuestal.',
    norma: _norma('pagos_mayores'),
    color: const Color(0xFFF76B15),
    icono: Icons.trending_up_rounded,
    condicion:
        'valor_pagado > valor_del_contrato * 1.02 AND valor_del_contrato > 0',
  ),
  const _Indicador(
    id: 'conflicto',
    titulo: 'Posible conflicto de interés',
    explicacion:
        'El contratista tiene el mismo documento que el supervisor o el '
        'ordenador del gasto del contrato.',
    norma: 'Ley 1474 de 2011, arts. 83 y 84 · Ley 80 de 1993, art. 8 · Ley 1437 de 2011, art. 11',
    color: Color(0xFF8E4EC6),
    icono: Icons.visibility_off_outlined,
    condicion:
        '(documento_proveedor = n_mero_de_documento_supervisor OR '
        'documento_proveedor = n_mero_de_documento_ordenador_del_gasto) '
        'AND length(documento_proveedor) >= 5',
  ),
  const _Indicador(
    id: 'sin_supervisor',
    titulo: 'Sin supervisor registrado',
    explicacion:
        'Contratos sin supervisor identificado. Todo contrato debe tener '
        'quien vigile su ejecución.',
    norma: 'Ley 1474 de 2011, arts. 83 y 84',
    color: Color(0xFF12A594),
    icono: Icons.person_off_outlined,
    condicion: "(upper(nombre_supervisor) like '%NO DEFINID%' OR nombre_supervisor IS NULL)",
  ),
  const _Indicador(
    id: 'sin_cierre',
    titulo: 'Sin acta de cierre',
    explicacion:
        'Contratos cuyo plazo ya terminó y no figuran cerrados: siguen en '
        'ejecución, modificados o terminados sin el acta de cierre o '
        'liquidación.',
    norma: 'Ley 80 de 1993, art. 60 · Ley 1150 de 2007, art. 11 · Decreto 1082 de 2015, art. 2.2.1.1.2.4.3',
    color: Color(0xFFFFB224),
    icono: Icons.assignment_late_outlined,
  ),
  const _Indicador(
    id: 'documentos',
    titulo: 'Contratos recientes sin documentos',
    explicacion:
        'De los 50 contratos firmados más recientes, los que no tienen '
        'documentos cargados en SECOP II este año.',
    norma: 'Decreto 1082 de 2015, art. 2.2.1.1.1.7.1 · Directiva Presidencial 08 de 2026',
    color: Color(0xFF00A2C7),
    icono: Icons.folder_off_outlined,
  ),
];

/// Resultado de un indicador: lo que se muestra en la tarjeta y, si ya se
/// tienen, los contratos que lo componen.
class _Resultado {
  const _Resultado({
    required this.cifra,
    required this.detalle,
    required this.casos,
    this.filas,
  });

  final String cifra;
  final String detalle;

  /// Contratos para revisar (0: sin casos).
  final int casos;
  final List<Map<String, dynamic>>? filas;
}

/// Pestaña Control interno del perfil de una entidad: siete tarjetas con
/// alertas preliminares sobre sus contratos de un año, cada una con la
/// norma para contrastar. Se calculan al abrir, contando en SECOP II.
class ControlInternoPanel extends StatefulWidget {
  const ControlInternoPanel({super.key, required this.whereEntidad});

  /// Condición SoQL de los contratos de la entidad en un año.
  final String Function(int anio) whereEntidad;

  @override
  State<ControlInternoPanel> createState() => _ControlInternoPanelState();
}

class _ControlInternoPanelState extends State<ControlInternoPanel> {
  late int _anio = AniosSecop.actual;
  final Map<String, _Resultado> _resultados = {};
  final Set<String> _fallidos = {};
  int _consulta = 0;

  @override
  void initState() {
    super.initState();
    _calcular();
  }

  String get _base => widget.whereEntidad(_anio);

  /// Plazo vencido y sin estado Cerrado.
  String get _sinCierre {
    final hoy = DateFormat("yyyy-MM-dd'T'00:00:00.000").format(DateTime.now());
    return "fecha_de_fin_del_contrato < '$hoy' AND estado_contrato != 'Cerrado'";
  }

  String? _condicion(_Indicador i) =>
      i.id == 'sin_cierre' ? _sinCierre : i.condicion;

  void _calcular() {
    final consulta = ++_consulta;
    setState(() {
      _resultados.clear();
      _fallidos.clear();
    });
    for (final i in _indicadores) {
      unawaited(
        _medir(i)
            .then((r) {
              if (mounted && consulta == _consulta) {
                setState(() => _resultados[i.id] = r);
              }
            })
            .catchError((_) {
              if (mounted && consulta == _consulta) {
                setState(() => _fallidos.add(i.id));
              }
            }),
      );
    }
  }

  Future<_Resultado> _medir(_Indicador i) async {
    switch (i.id) {
      case 'directa':
        return _medirDirecta();
      case 'inicio_antes_firma':
        return _medirInicio(i);
      case 'documentos':
        return _medirDocumentos();
      case 'sin_cierre':
        return _medirSinCierre();
    }
    final filas = await DatosAbiertos.filas(_contratos, {
      r'$select': 'count(*) as n',
      r'$where': '$_base AND ${_condicion(i)}',
    });
    final n = int.tryParse('${filas.firstOrNull?['n'] ?? 0}') ?? 0;
    return _Resultado(
      cifra: _miles.format(n),
      detalle: n == 1 ? 'contrato para revisar' : 'contratos para revisar',
      casos: n,
    );
  }

  Future<_Resultado> _medirSinCierre() async {
    final filas = await DatosAbiertos.filas(_contratos, {
      r'$select': 'estado_contrato, count(*) as n',
      r'$where': '$_base AND $_sinCierre',
      r'$group': 'estado_contrato',
    });
    final porEstado = <String, int>{};
    for (final f in filas) {
      final estado = '${f['estado_contrato'] ?? 'Sin estado'}'.toLowerCase();
      porEstado[estado] =
          (porEstado[estado] ?? 0) + (int.tryParse('${f['n'] ?? 0}') ?? 0);
    }
    final total = porEstado.values.fold<int>(0, (a, b) => a + b);
    final orden = porEstado.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final desglose = orden
        .take(3)
        .map((e) => '${_miles.format(e.value)} ${e.key}')
        .join(' · ');
    return _Resultado(
      cifra: _miles.format(total),
      detalle: total == 0
          ? 'contratos pendientes de cierre'
          : 'pendientes de cierre · $desglose',
      casos: total,
    );
  }

  Future<_Resultado> _medirDirecta() async {
    final filas = await DatosAbiertos.filas(_contratos, {
      r'$select': 'modalidad_de_contratacion, count(*) as n, sum(valor_del_contrato) as v',
      r'$where': _base,
      r'$group': 'modalidad_de_contratacion',
    });
    var total = 0.0, directa = 0.0;
    var n = 0, nDirecta = 0;
    for (final f in filas) {
      final v = double.tryParse('${f['v'] ?? 0}') ?? 0;
      final c = int.tryParse('${f['n'] ?? 0}') ?? 0;
      total += v;
      n += c;
      if ('${f['modalidad_de_contratacion']}'.toLowerCase().contains(
        'directa',
      )) {
        directa += v;
        nDirecta += c;
      }
    }
    final pct = total == 0 ? 0 : (directa / total * 100).round();
    return _Resultado(
      cifra: '$pct %',
      detalle:
          'del valor · ${_miles.format(nDirecta)} de ${_miles.format(n)} contratos',
      // Se marca para revisar cuando la mitad o más del valor es directa.
      casos: pct >= 50 ? nDirecta : 0,
    );
  }

  Future<_Resultado> _medirInicio(_Indicador i) async {
    final filas = await DatosAbiertos.filas(_contratos, {
      r'$where': '$_base AND ${i.condicion}',
      r'$order': 'fecha_de_firma DESC',
      r'$limit': '500',
    });
    // Un año exacto de diferencia suele ser el año mal digitado.
    final casos = filas.where((f) {
      final inicio = DateTime.tryParse(
        '${f['fecha_de_inicio_del_contrato'] ?? ''}',
      );
      final firma = DateTime.tryParse('${f['fecha_de_firma'] ?? ''}');
      if (inicio == null || firma == null) return false;
      final d = firma.difference(inicio).inDays;
      return d >= 1 && d <= 200;
    }).toList();
    return _Resultado(
      cifra: _miles.format(casos.length),
      detalle: casos.length == 1
          ? 'contrato para revisar'
          : 'contratos para revisar',
      casos: casos.length,
      filas: casos,
    );
  }

  Future<_Resultado> _medirDocumentos() async {
    if (_anio < _primerAnioDocumentos) {
      return const _Resultado(
        cifra: '—',
        detalle: 'disponible para contratos desde 2026',
        casos: 0,
      );
    }
    final recientes = await DatosAbiertos.filas(_contratos, {
      r'$where': _base,
      r'$order': 'fecha_de_firma DESC',
      r'$limit': '50',
    });
    final procesos = {
      for (final f in recientes)
        if ('${f['proceso_de_compra'] ?? ''}'.startsWith('CO1.'))
          '${f['proceso_de_compra']}',
    };
    if (procesos.isEmpty) {
      return const _Resultado(
        cifra: '0',
        detalle: 'contratos firmados este año',
        casos: 0,
      );
    }
    final conDocumentos = await DatosAbiertos.filas(_archivos, {
      r'$select': 'proceso, count(*) as n',
      r'$where':
          'proceso in (${procesos.map((p) => "'${p.replaceAll("'", "''")}'").join(',')})',
      r'$group': 'proceso',
      r'$limit': '100',
    });
    final con = {for (final f in conDocumentos) '${f['proceso']}'};
    final sin = recientes
        .where((f) => !con.contains('${f['proceso_de_compra'] ?? ''}'))
        .toList();
    return _Resultado(
      cifra: '${sin.length} de ${recientes.length}',
      detalle: 'sin documentos cargados',
      casos: sin.length,
      filas: sin,
    );
  }

  Future<List<Map<String, dynamic>>> _filasDe(_Indicador i) async {
    final previas = _resultados[i.id]?.filas;
    if (previas != null) return previas;
    final condicion = i.id == 'directa'
        ? "lower(modalidad_de_contratacion) like '%directa%'"
        : _condicion(i);
    return DatosAbiertos.filas(_contratos, {
      r'$where': '$_base AND $condicion',
      r'$order': 'valor_del_contrato DESC',
      r'$limit': '100',
    });
  }

  void _abrir(_Indicador i) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Color.alphaBlend(Cristal.flotante, Cristal.fondo),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _ListaIndicador(
        indicador: i,
        resultado: _resultados[i.id]!,
        filas: _filasDe(i),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final anios = AniosSecop.disponibles.take(5).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Control interno',
          style: EstiloContractual.titulo.copyWith(fontSize: 24),
        ),
        const SizedBox(height: 6),
        Text(
          'Alertas preliminares sobre los contratos de la entidad. Son casos '
          'para revisar, no conclusiones: cada tarjeta indica la norma que '
          'conviene contrastar.',
          style: EstiloContractual.subtitulo,
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final a in anios)
              ChoiceChip(
                label: Text('$a'),
                selected: a == _anio,
                showCheckmark: false,
                labelStyle: TextStyle(
                  color: Cristal.texto,
                  fontWeight: a == _anio ? FontWeight.w800 : FontWeight.w600,
                ),
                selectedColor: Cristal.acentoVidrio,
                backgroundColor: Cristal.vidrio,
                side: BorderSide(
                  color: a == _anio ? Cristal.acentoBorde : Cristal.borde,
                ),
                shape: const StadiumBorder(),
                onSelected: (_) {
                  if (a == _anio) return;
                  setState(() => _anio = a);
                  _calcular();
                },
              ),
          ],
        ),
        const SizedBox(height: 18),
        LayoutBuilder(
          builder: (context, c) {
            final columnas = c.maxWidth >= 1000
                ? 3
                : c.maxWidth >= 620
                ? 2
                : 1;
            const espacio = 14.0;
            final ancho = (c.maxWidth - espacio * (columnas - 1)) / columnas;
            return Wrap(
              spacing: espacio,
              runSpacing: espacio,
              children: [
                for (final i in _indicadores)
                  SizedBox(
                    width: ancho,
                    child: _TarjetaIndicador(
                      indicador: i,
                      resultado: _resultados[i.id],
                      fallo: _fallidos.contains(i.id),
                      onTap:
                          _resultados[i.id] != null &&
                              (i.id == 'directa' ||
                                  _resultados[i.id]!.casos > 0)
                          ? () => _abrir(i)
                          : null,
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _TarjetaIndicador extends StatelessWidget {
  const _TarjetaIndicador({
    required this.indicador,
    required this.resultado,
    required this.fallo,
    required this.onTap,
  });

  final _Indicador indicador;
  final _Resultado? resultado;
  final bool fallo;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tono = Cristal.brillante(indicador.color);
    final r = resultado;
    final sinCasos = r != null && r.casos == 0;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Cristal.radioTarjeta),
        child: Ink(
          height: 248,
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
          decoration: BoxDecoration(
            color: Color.alphaBlend(
              tono.withValues(alpha: Cristal.esClaro ? 0.09 : 0.13),
              Cristal.vidrio,
            ),
            borderRadius: BorderRadius.circular(Cristal.radioTarjeta),
            border: Border.all(color: tono.withValues(alpha: 0.42)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: tono.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(indicador.icono, size: 18, color: tono),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      indicador.titulo,
                      style: TextStyle(
                        color: Cristal.texto,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (fallo)
                Text(
                  'No se pudo calcular. Cambia de año o vuelve a abrir la pestaña.',
                  style: TextStyle(color: Cristal.textoMedio, fontSize: 13),
                )
              else if (r == null)
                SizedBox(
                  height: 44,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: tono,
                      ),
                    ),
                  ),
                )
              else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      r.cifra,
                      style: TextStyle(
                        color: tono,
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.6,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        r.detalle,
                        maxLines: 2,
                        style: TextStyle(
                          color: Cristal.textoCuerpo,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              if (r != null && indicador.id == 'directa' && r.casos > 0) ...[
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(
                      Icons.error_outline_rounded,
                      size: 15,
                      color: Cristal.ambar,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'Proporción alta: conviene revisar',
                      style: TextStyle(
                        color: Cristal.ambar,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ],
              if (sinCasos && indicador.id != 'directa' && r.cifra != '—') ...[
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(
                      Icons.check_circle_outline_rounded,
                      size: 15,
                      color: Cristal.verde,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'Sin casos detectados',
                      style: TextStyle(
                        color: Cristal.verde,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              Expanded(
                child: Text(
                  indicador.explicacion,
                  overflow: TextOverflow.fade,
                  style: TextStyle(
                    color: Cristal.textoMedio,
                    fontSize: 12.5,
                    height: 1.4,
                  ),
                ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.gavel_rounded, size: 14, color: tono),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      indicador.norma,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Cristal.textoCuerpo,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        height: 1.35,
                      ),
                    ),
                  ),
                  if (onTap != null)
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: Cristal.textoMedio,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ListaIndicador extends StatelessWidget {
  const _ListaIndicador({
    required this.indicador,
    required this.resultado,
    required this.filas,
  });

  final _Indicador indicador;
  final _Resultado resultado;
  final Future<List<Map<String, dynamic>>> filas;

  @override
  Widget build(BuildContext context) {
    final tono = Cristal.brillante(indicador.color);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(indicador.icono, color: tono),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      indicador.titulo,
                      style: TextStyle(
                        color: Cristal.texto,
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cerrar',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded, color: Cristal.textoMedio),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                indicador.explicacion,
                style: TextStyle(
                  color: Cristal.textoCuerpo,
                  fontSize: 13.5,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.gavel_rounded, size: 16, color: tono),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Norma para contrastar: ${indicador.norma}',
                      style: TextStyle(
                        color: Cristal.texto,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Flexible(
                child: FutureBuilder<List<Map<String, dynamic>>>(
                  future: filas,
                  builder: (context, s) {
                    if (s.hasError) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Text(
                          'No se pudieron cargar los contratos. Vuelve a intentarlo.',
                          style: TextStyle(color: Cristal.textoMedio),
                        ),
                      );
                    }
                    if (!s.hasData) {
                      return const Padding(
                        padding: EdgeInsets.symmetric(vertical: 32),
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }
                    final lista = s.data!;
                    return ListView.separated(
                      shrinkWrap: true,
                      itemCount: lista.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, k) =>
                          _FilaContrato(fila: lista[k]),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilaContrato extends StatelessWidget {
  const _FilaContrato({required this.fila});

  final Map<String, dynamic> fila;

  @override
  Widget build(BuildContext context) {
    final valor = num.tryParse('${fila['valor_del_contrato'] ?? 0}') ?? 0;
    final firma = DateTime.tryParse('${fila['fecha_de_firma'] ?? ''}');
    return Material(
      color: Cristal.vidrio,
      borderRadius: BorderRadius.circular(Cristal.radioCampo),
      child: InkWell(
        borderRadius: BorderRadius.circular(Cristal.radioCampo),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => DetalleContratoScreen(contrato: fila),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${fila['proveedor_adjudicado'] ?? 'Sin contratista'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Cristal.texto,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${fila['objeto_del_contrato'] ?? fila['descripcion_del_proceso'] ?? ''}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Cristal.textoMedio,
                        fontSize: 12.5,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      [
                        _pesos(valor),
                        if (firma != null)
                          'firmado el ${DateFormat('d/MM/y').format(firma)}',
                      ].join(' · '),
                      style: TextStyle(
                        color: Cristal.textoCuerpo,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right_rounded, color: Cristal.acento),
            ],
          ),
        ),
      ),
    );
  }
}
