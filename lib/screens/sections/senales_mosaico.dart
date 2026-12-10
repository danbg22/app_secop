import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../data/senales_control.dart';
import '../../services/datos_abiertos.dart';
import '../../services/procesos_secop_service.dart';
import '../../services/senales_service.dart';
import '../../tema/cristal.dart';
import '../../utils/anios_secop.dart';
import '../detalle_screen.dart';
import '../gestion_contractual/estilo_contractual.dart';

final _miles = NumberFormat.decimalPattern('es_CO');
final _millones = NumberFormat('#,##0.#', 'es_CO');

/// "$ 48,5 M" para millones; el valor completo por debajo.
String _pesos(num v) {
  if (v.abs() >= 1000000) {
    return '\$ ${_millones.format(v / 1000000)} M';
  }
  return _pesosCompletos(v);
}

String _pesosCompletos(num v) => '\$ ${_miles.format(v.round())}';

const _meses = [
  'ene',
  'feb',
  'mar',
  'abr',
  'may',
  'jun',
  'jul',
  'ago',
  'sep',
  'oct',
  'nov',
  'dic',
];

/// Día de calendario de una fecha de SECOP II (sin hora ni zona).
DateTime? _diaDe(Object? iso) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch('${iso ?? ''}');
  if (m == null) return null;
  return DateTime.utc(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
}

String _fecha(DateTime f) => '${f.day} ${_meses[f.month - 1]} ${f.year}';

String _fechaHora(DateTime f) {
  final h = f.hour % 12 == 0 ? 12 : f.hour % 12;
  final m = f.minute.toString().padLeft(2, '0');
  return '${f.day} ${_meses[f.month - 1]}, $h:$m ${f.hour < 12 ? 'a. m.' : 'p. m.'}';
}

/// Alertas publicadas para todo el país o para el NIT de una entidad.
class SenalesMosaico extends StatefulWidget {
  const SenalesMosaico({super.key, this.nitEntidad});

  /// null consulta el país. Un NIT vacío indica una entidad sin identificar.
  final String? nitEntidad;

  @override
  State<SenalesMosaico> createState() => _SenalesMosaicoState();
}

class _SenalesMosaicoState extends State<SenalesMosaico> {
  String? _departamento;
  String? _regla;
  int? _anio;
  int _consulta = 0;
  final List<SenalDetectada> _senales = [];
  PaginaSenales? _ultima;
  bool _cargando = false;
  String? _error;
  DateTime? _revision;

  bool get _nacional => widget.nitEntidad == null;
  bool get _sinNit => widget.nitEntidad == '';

  @override
  void initState() {
    super.initState();
    if (_sinNit) return;
    _cargar(reiniciar: true);
    SenalesService.ultimaRevision()
        .then((f) {
          if (mounted) setState(() => _revision = f);
        })
        .catchError((_) {});
  }

  @override
  void didUpdateWidget(covariant SenalesMosaico oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.nitEntidad == widget.nitEntidad) return;
    _departamento = null;
    _cargar(reiniciar: true);
  }

  Future<void> _cargar({bool reiniciar = false}) async {
    if (_cargando && !reiniciar) return;
    final consulta = ++_consulta;
    setState(() {
      _cargando = !_sinNit;
      _error = null;
      if (reiniciar) {
        _senales.clear();
        _ultima = null;
      }
    });
    if (_sinNit) return;
    try {
      final p = await SenalesService.pagina(
        nitEntidad: widget.nitEntidad,
        departamento: _nacional ? _departamento : null,
        regla: _regla,
        anio: _anio,
        despues: _ultima?.ultimo,
      );
      if (!mounted || consulta != _consulta) return;
      setState(() {
        _senales.addAll(p.senales);
        _ultima = p;
      });
    } catch (_) {
      if (mounted && consulta == _consulta) {
        setState(() => _error = 'No pudimos cargar las alertas.');
      }
    } finally {
      if (mounted && consulta == _consulta) {
        setState(() => _cargando = false);
      }
    }
  }

  void _filtrar({String? departamento, String? regla, int? anio}) {
    if (departamento == _departamento && regla == _regla && anio == _anio) {
      return;
    }
    _departamento = departamento;
    _regla = regla;
    _anio = anio;
    _cargar(reiniciar: true);
  }

  @override
  Widget build(BuildContext context) {
    if (_sinNit) {
      return const _Aviso(
        icono: Icons.badge_outlined,
        titulo: 'Se necesita el NIT de la entidad para consultar sus alertas.',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Contratos desde ${AniosSecop.actual - 4} con datos que conviene verificar en SECOP.',
          style: EstiloContractual.subtitulo,
        ),
        if (_revision != null) ...[
          const SizedBox(height: 6),
          Text(
            'Última revisión el ${_fechaHora(_revision!)}',
            style: TextStyle(color: Cristal.textoSuave, fontSize: 12),
          ),
        ],
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: Cristal.vidrioDeco(radio: Cristal.radioTarjeta),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 16,
                runSpacing: 12,
                children: [
                  _FiltroLista<int>(
                    titulo: 'Año de firma',
                    valor: _anio == null ? 'Todos los años' : '$_anio',
                    icono: Icons.calendar_today_outlined,
                    opciones: {
                      0: 'Todos los años',
                      for (final a in AniosSecop.disponibles.take(5)) a: '$a',
                    },
                    onElegir: (a) => _filtrar(
                      departamento: _departamento,
                      regla: _regla,
                      anio: a == 0 ? null : a,
                    ),
                  ),
                  if (_nacional)
                    _FiltroLista<String>(
                      titulo: 'Departamento',
                      valor: _departamento ?? 'Todos los departamentos',
                      icono: Icons.place_outlined,
                      opciones: {
                        '': 'Todos los departamentos',
                        for (final d in ProcesosSecopService.departamentos)
                          d: d,
                      },
                      onElegir: (d) => _filtrar(
                        departamento: d.isEmpty ? null : d,
                        regla: _regla,
                        anio: _anio,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Divider(height: 1, color: Cristal.borde),
              const SizedBox(height: 14),
              Text(
                'Tipo de alerta',
                style: TextStyle(
                  color: Cristal.texto,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 10),
              _FiltrosPorTipo(
                seleccionado: _regla,
                onElegir: (r) => _filtrar(
                  departamento: _departamento,
                  regla: r,
                  anio: _anio,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        if (_error != null)
          _Aviso(
            icono: Icons.cloud_off_outlined,
            titulo: _error!,
            accion: 'Reintentar',
            onAccion: () => _cargar(reiniciar: _senales.isEmpty),
          ),
        if (_senales.isEmpty && _cargando)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 48),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_senales.isEmpty && _error == null)
          _Aviso(
            icono: Icons.verified_outlined,
            titulo: _departamento == null && _regla == null && _anio == null
                ? (_nacional
                      ? 'Aún no hay alertas publicadas.'
                      : 'No hay alertas publicadas para esta entidad.')
                : 'No hay alertas con estos filtros.',
          )
        else if (_senales.isNotEmpty) ...[
          _Mosaico(senales: _senales),
          if ((_ultima?.hayMas ?? false) && _error == null) ...[
            const SizedBox(height: 18),
            Center(
              child: OutlinedButton(
                onPressed: _cargando ? null : _cargar,
                style: EstiloContractual.botonSecundario(),
                child: Text(
                  _cargando ? 'Cargando…' : 'Ver más alertas',
                  style: EstiloContractual.etiquetaBoton,
                ),
              ),
            ),
          ],
        ],
      ],
    );
  }
}

class _FiltroLista<T> extends StatelessWidget {
  const _FiltroLista({
    required this.titulo,
    required this.valor,
    required this.icono,
    required this.opciones,
    required this.onElegir,
  });

  final String titulo;
  final String valor;
  final IconData icono;
  final Map<T, String> opciones;
  final ValueChanged<T> onElegir;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          titulo,
          style: TextStyle(
            color: Cristal.texto,
            fontSize: 13,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        PopupMenuButton<T>(
          tooltip: titulo,
          onSelected: onElegir,
          constraints: const BoxConstraints(maxHeight: 420),
          itemBuilder: (_) => [
            for (final opcion in opciones.entries)
              PopupMenuItem(value: opcion.key, child: Text(opcion.value)),
          ],
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Cristal.vidrioSuave,
              borderRadius: BorderRadius.circular(Cristal.radioCampo),
              border: Border.all(color: Cristal.bordeFuerte),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icono, size: 16, color: Cristal.acentoClaro),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    valor,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Cristal.texto, fontSize: 13),
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.expand_more_rounded,
                  size: 16,
                  color: Cristal.textoMedio,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _FiltrosPorTipo extends StatelessWidget {
  const _FiltrosPorTipo({required this.seleccionado, required this.onElegir});

  final String? seleccionado;
  final ValueChanged<String?> onElegir;

  @override
  Widget build(BuildContext context) {
    final tipos = [
      (null, 'Todas', Icons.grid_view_rounded, Cristal.acentoClaro),
      for (final s in SenalControl.catalogo)
        (s.id, s.corto, s.icono, Cristal.brillante(s.color)),
    ];
    return LayoutBuilder(
      builder: (context, caja) {
        const espacio = 8.0;
        final columnas = ((caja.maxWidth + espacio) / 151).floor().clamp(1, 5);
        final ancho = (caja.maxWidth - (columnas - 1) * espacio) / columnas;
        return Wrap(
          spacing: espacio,
          runSpacing: espacio,
          children: [
            for (final (id, titulo, icono, tono) in tipos)
              SizedBox(
                width: ancho,
                child: Semantics(
                  selected: seleccionado == id,
                  button: true,
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => onElegir(seleccionado == id ? null : id),
                      child: Ink(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: tono.withValues(
                            alpha: seleccionado == id ? 0.21 : 0.09,
                          ),
                          border: Border.all(
                            color: seleccionado == id
                                ? tono
                                : tono.withValues(alpha: 0.40),
                          ),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 40),
                          child: Row(
                            children: [
                              Container(
                                width: 27,
                                height: 27,
                                decoration: BoxDecoration(
                                  color: tono.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Icon(icono, color: tono, size: 16),
                              ),
                              const SizedBox(width: 7),
                              Expanded(
                                child: Text(
                                  titulo,
                                  style: TextStyle(
                                    color: Cristal.texto,
                                    fontSize: 12.2,
                                    height: 1.2,
                                    fontWeight: seleccionado == id
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Columnas de alto libre: cada tarjeta mide lo que su contenido.
class _Mosaico extends StatelessWidget {
  const _Mosaico({required this.senales});

  final List<SenalDetectada> senales;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final columnas = c.maxWidth >= 920
            ? 3
            : c.maxWidth >= 600
            ? 2
            : 1;
        const espacio = 14.0;
        final grupos = List.generate(columnas, (_) => <SenalDetectada>[]);
        for (var i = 0; i < senales.length; i++) {
          grupos[i % columnas].add(senales[i]);
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var k = 0; k < columnas; k++) ...[
              if (k > 0) const SizedBox(width: espacio),
              Expanded(
                child: Column(
                  children: [
                    for (final s in grupos[k]) ...[
                      TarjetaSenal(key: ValueKey(s.id), senal: s),
                      const SizedBox(height: espacio),
                    ],
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Tarjeta sombreada con el color de su tipo de señal.
class TarjetaSenal extends StatelessWidget {
  const TarjetaSenal({super.key, required this.senal});

  final SenalDetectada senal;

  String? get _hecho {
    final d = senal.detalle;
    switch (senal.regla) {
      case 'inicio_antes_firma':
        final inicio = _diaDe(d['fechaInicio']);
        final firma = senal.diaFirma;
        if (inicio == null || firma == null) return null;
        final dias = firma.difference(inicio).inDays;
        return 'Inicio el ${_fecha(inicio)}, $dias ${dias == 1 ? 'día' : 'días'} antes de la firma';
      case 'pagos_mayores':
        final pagado = d['valorPagado'];
        if (pagado is! num) return null;
        return 'Pagado ${_pesos(pagado)} · Valor registrado ${_pesos(senal.valor)}';
      case 'contratista_supervisor':
        return 'Supervisor registrado: ${d['supervisor'] ?? senal.contratista}';
      case 'contratista_ordenador':
        return 'Responsable del gasto: ${d['ordenador'] ?? senal.contratista}';
      case 'sin_supervisor':
        final n = d['cantidad'];
        return '$n contratos firmados en ${d['anio']} con pagos y sin supervisor, por ${_pesos(senal.valor)}';
      case 'plazo_vencido':
        final n = d['cantidad'];
        return '$n contratos firmados en ${d['anio']} siguen en ejecución con el plazo vencido, por ${_pesos(senal.valor)}';
      case 'fin_antes_inicio':
        final fin = _diaDe(d['fechaFin']);
        final inicio = _diaDe(d['fechaInicio']);
        return fin == null || inicio == null
            ? null
            : 'Inicio el ${_fecha(inicio)} · Fin el ${_fecha(fin)}';
      case 'posible_fraccionamiento':
        final n = d['cantidad'];
        return '$n contratos el mismo día por ${_pesos(senal.valor)} en total';
      case 'ley_garantias':
        final n = d['cantidad'];
        final desde = _diaDe(d['desde']);
        final hasta = _diaDe(d['hasta']);
        final periodo = desde == null || hasta == null
            ? ''
            : ' entre el ${_fecha(desde)} y el ${_fecha(hasta)}';
        return '$n ${n == 1 ? 'contrato directo' : 'contratos directos'}$periodo por ${_pesos(senal.valor)}';
    }
    return null;
  }

  void _abrir(BuildContext context) {
    final tipo = SenalControl.porId(senal.regla);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Color.alphaBlend(Cristal.flotante, Cristal.fondo),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _DetalleSenal(senal: senal, tipo: tipo),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tipo = SenalControl.porId(senal.regla);
    final tono = Cristal.brillante(tipo?.color ?? Cristal.textoMedio);
    final hecho = _hecho;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _abrir(context),
        borderRadius: BorderRadius.circular(Cristal.radioTarjeta),
        child: Ink(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
          decoration: BoxDecoration(
            color: Color.alphaBlend(
              tono.withValues(alpha: Cristal.esClaro ? 0.09 : 0.13),
              Cristal.vidrio,
            ),
            borderRadius: BorderRadius.circular(Cristal.radioTarjeta),
            border: Border.all(color: tono.withValues(alpha: 0.42), width: 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: tono.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(
                      tipo?.icono ?? Icons.flag_outlined,
                      size: 17,
                      color: tono,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      tipo?.titulo ?? 'Contrato para revisar',
                      style: TextStyle(
                        color: tono,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                senal.entidad,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Cristal.texto,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  height: 1.25,
                ),
              ),
              if (senal.contratista.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  senal.contratista,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Cristal.textoCuerpo,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (hecho != null) ...[
                const SizedBox(height: 10),
                Text(
                  hecho,
                  style: TextStyle(
                    color: Cristal.texto,
                    fontSize: 13.5,
                    height: 1.35,
                  ),
                ),
              ],
              if (senal.objeto.isNotEmpty &&
                  senal.regla != 'posible_fraccionamiento') ...[
                const SizedBox(height: 8),
                Text(
                  senal.objeto,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Cristal.textoMedio,
                    fontSize: 12.5,
                    height: 1.4,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(
                    Icons.place_outlined,
                    size: 14,
                    color: Cristal.textoSuave,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      [
                        senal.ciudad,
                        senal.departamento,
                      ].where((t) => t.isNotEmpty).toSet().join(', '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Cristal.textoSuave, fontSize: 12),
                    ),
                  ),
                  if (senal.diaFirma != null)
                    Text(
                      _fecha(senal.diaFirma!),
                      style: TextStyle(color: Cristal.textoSuave, fontSize: 12),
                    ),
                ],
              ),
              if (tipo != null) ...[
                const SizedBox(height: 10),
                Divider(height: 1, color: tono.withValues(alpha: 0.25)),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.gavel_rounded, size: 14, color: tono),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        tipo.norma,
                        style: TextStyle(
                          color: Cristal.textoCuerpo,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DetalleSenal extends StatelessWidget {
  const _DetalleSenal({required this.senal, required this.tipo});

  final SenalDetectada senal;
  final SenalControl? tipo;

  void _verContrato(BuildContext context, Map<String, dynamic> fila) {
    Navigator.of(context).pop();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DetalleContratoScreen(contrato: fila),
      ),
    );
  }

  Widget _fila(BuildContext context, Map<String, dynamic> f) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Material(
      color: Cristal.vidrio,
      borderRadius: BorderRadius.circular(Cristal.radioCampo),
      child: InkWell(
        borderRadius: BorderRadius.circular(Cristal.radioCampo),
        onTap: () => _verContrato(context, f),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${f['referencia_del_contrato'] ?? f['id_contrato'] ?? ''}',
                      style: TextStyle(
                        color: Cristal.texto,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${f['objeto_del_contrato'] ?? f['descripcion_del_proceso'] ?? ''}',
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
                      _pesosCompletos(
                        num.tryParse('${f['valor_del_contrato'] ?? 0}') ?? 0,
                      ),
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
              Text(
                'Ver detalle',
                style: TextStyle(
                  color: Cristal.acento,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: Cristal.acento),
            ],
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final tono = Cristal.brillante(tipo?.color ?? Cristal.textoMedio);
    final consulta = senal.detalle['consulta'];
    final filas = senal.contratos.isNotEmpty
        ? senal.contratos
        : [if (senal.contrato != null) senal.contrato!];
    final porConsultar = consulta is String && consulta.isNotEmpty
        ? DatosAbiertos.filas('jbjy-vk9h', {
            r'$where': consulta,
            r'$order': 'valor_del_contrato DESC',
            r'$limit': '100',
          })
        : null;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(tipo?.icono ?? Icons.flag_outlined, color: tono),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      tipo?.titulo ?? 'Contrato para revisar',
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
              const SizedBox(height: 12),
              if (tipo != null) ...[
                Text(
                  tipo!.explicacion,
                  style: TextStyle(
                    color: Cristal.textoCuerpo,
                    fontSize: 14,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: tono.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(Cristal.radioAviso),
                    border: Border.all(color: tono.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.gavel_rounded, size: 18, color: tono),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Referencia · ${tipo!.norma}',
                          style: TextStyle(
                            color: Cristal.texto,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Text(
                senal.entidad,
                style: TextStyle(
                  color: Cristal.texto,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (senal.contratista.isNotEmpty)
                Text(
                  'Contratista: ${senal.contratista}',
                  style: TextStyle(color: Cristal.textoMedio, fontSize: 13.5),
                ),
              const SizedBox(height: 14),
              Text(
                filas.length == 1 && porConsultar == null
                    ? 'Contrato'
                    : 'Contratos',
                style: EstiloContractual.seccion,
              ),
              const SizedBox(height: 8),
              if (porConsultar != null)
                FutureBuilder<List<Map<String, dynamic>>>(
                  future: porConsultar,
                  builder: (context, r) {
                    if (r.hasError) {
                      return Text(
                        'No se pudieron cargar los contratos. Vuelve a intentarlo.',
                        style: TextStyle(color: Cristal.textoMedio),
                      );
                    }
                    if (!r.hasData) {
                      return const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }
                    return Column(
                      children: [for (final f in r.data!) _fila(context, f)],
                    );
                  },
                )
              else
                for (final f in filas) _fila(context, f),
            ],
          ),
        ),
      ),
    );
  }
}

class _Aviso extends StatelessWidget {
  const _Aviso({
    required this.icono,
    required this.titulo,
    this.accion,
    this.onAccion,
  });

  final IconData icono;
  final String titulo;
  final String? accion;
  final VoidCallback? onAccion;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: EstiloContractual.tarjeta(),
      child: Row(
        children: [
          Icon(icono, color: Cristal.textoMedio, size: 28),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              titulo,
              style: TextStyle(
                color: Cristal.texto,
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                height: 1.4,
              ),
            ),
          ),
          if (accion != null) ...[
            const SizedBox(width: 12),
            OutlinedButton(
              onPressed: onAccion,
              style: EstiloContractual.botonSecundario(),
              child: Text(accion!, style: EstiloContractual.etiquetaBoton),
            ),
          ],
        ],
      ),
    );
  }
}
