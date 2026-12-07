import 'dart:async';

import '../../utils/estado_vista.dart';
import '../../widgets/campo_busqueda.dart';
import '../../widgets/archivo_entidad_secop_i.dart';

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/colombia_entities_database.dart';
import '../../data/logos_entidades.dart';
import '../../services/auth_service.dart';
import '../../services/busqueda_personas.dart';
import '../../services/secop_i_procesos_service.dart';
import '../../services/security_service.dart';
import '../../utils/anios_secop.dart';
import '../../utils/app_scroll_behavior.dart';
import '../../utils/nit.dart';
import '../../widgets/user_profile_header_action.dart';
import '../perfil_entidad_screen.dart';
import '../procesos_secop_i_screen.dart';
import '../../tema/cristal.dart';
import '../../services/datos_abiertos.dart';

enum EntityEmblemType {
  alcaldiaCoatOfArms,
  haciendaSeal,
  saludHeartEcg,
  obrasHardHat,
  educacionShield,
  deporteGreenLeaf,
  culturaMasks,
  serviciosWaterDrop,
}

/// Lugar de una entidad con regionales (SENA, ICBF, INVÍAS, Ministerio del
/// Trabajo) en los resultados: la principal reúne todas sus cuentas; cada
/// regional, solo las de su departamento.
enum NivelEntidad { principal, regional }

class EntitySummaryRecord {
  const EntitySummaryRecord({
    required this.name,
    required this.nit,
    required this.location,
    required this.municipio,
    required this.departamento,
    required this.category,
    required this.emblemType,
    required this.contractsCount,
    required this.contractsFormatted,
    required this.amountMillions,
    required this.amountFormatted,
    required this.dependenciesCount,
    required this.uniqueContractors,
    required this.secopKeywords,
    this.isDependency = false,
    this.topShieldInRanking = false,
    this.nivel,
    this.raiz,
    this.contratistasConfirmados = true,
  });

  factory EntitySummaryRecord.desdeCatalogo(EntidadCatalogo entidad) =>
      EntitySummaryRecord(
        name: entidad.name,
        nit: entidad.nit,
        location: '${entidad.municipio}, ${entidad.departamento}',
        municipio: entidad.municipio,
        departamento: entidad.departamento,
        category: entidad.category,
        emblemType: _EntidadesSectionStatefulState._classifyEmblem(
          entidad.name,
        ),
        contractsCount: 0,
        contractsFormatted: '—',
        amountMillions: 0,
        amountFormatted: '—',
        dependenciesCount: 0,
        uniqueContractors: 0,
        contratistasConfirmados: false,
        secopKeywords: entidad.secopKeywords,
      );

  EntitySummaryRecord conContratistas(int? contratistas) => EntitySummaryRecord(
    name: name,
    nit: nit,
    location: location,
    municipio: municipio,
    departamento: departamento,
    category: category,
    emblemType: emblemType,
    contractsCount: contractsCount,
    contractsFormatted: contractsFormatted,
    amountMillions: amountMillions,
    amountFormatted: amountFormatted,
    dependenciesCount: dependenciesCount,
    uniqueContractors: contratistas ?? uniqueContractors,
    contratistasConfirmados: contratistas != null || contratistasConfirmados,
    secopKeywords: secopKeywords,
    isDependency: isDependency,
    topShieldInRanking: topShieldInRanking,
    nivel: nivel,
    raiz: raiz,
  );

  final String name;
  final String nit;
  final String location;
  final String municipio;
  final String departamento;
  final String category;
  final EntityEmblemType emblemType;
  final int contractsCount;
  final String contractsFormatted;
  final double amountMillions;
  final String amountFormatted;
  final int dependenciesCount;
  final int uniqueContractors;
  final bool contratistasConfirmados;
  final List<String> secopKeywords;
  final bool isDependency;
  final bool topShieldInRanking;

  /// Principal o regional (null para las entidades sin regionales).
  final NivelEntidad? nivel;

  /// Nombre de la principal a la que pertenece una regional (y el de la
  /// principal misma), para mostrarlas juntas.
  final String? raiz;

  bool get esRegional => nivel == NivelEntidad.regional;

  /// Nombre para la lista: una regional va bajo su principal, así que basta
  /// con la sigla y la regional ("SENA · Regional Cesar").
  String get nombreEnLista {
    if (!esRegional) return name;
    final abre = name.lastIndexOf('(');
    if (abre < 0 || !name.endsWith(')')) return name;
    final parte = name.substring(abre + 1, name.length - 1);
    final raizNombre = name.substring(0, abre).trim();
    final guion = raizNombre.lastIndexOf(' - ');
    return guion < 0
        ? parte
        : '${raizNombre.substring(guion + 3).trim()} · $parte';
  }
}

class _CachedEntitiesBundle {
  const _CachedEntitiesBundle({
    required this.entities,
    required this.totalEntities,
    required this.totalContracts,
    required this.totalAmountMillions,
    required this.totalUniqueContractors,
    required this.periodo,
    required this.timestamp,
  });

  final List<EntitySummaryRecord> entities;
  final int totalEntities;
  final int totalContracts;
  final double totalAmountMillions;
  final int? totalUniqueContractors;
  final String periodo;
  final DateTime timestamp;
}

class EntidadesSection extends StatelessWidget {
  const EntidadesSection({super.key});

  @override
  Widget build(BuildContext context) {
    return const _EntidadesSectionStateful();
  }
}

class _EntidadesSectionStateful extends StatefulWidget {
  const _EntidadesSectionStateful();

  @override
  State<_EntidadesSectionStateful> createState() =>
      _EntidadesSectionStatefulState();
}

class _EntidadesSectionStatefulState extends State<_EntidadesSectionStateful> {
  // Caché estática en memoria de consultas reales a SECOP II
  static final Map<String, _CachedEntitiesBundle> _queryCache = {};
  static final Map<String, Future<_CachedEntitiesBundle?>> _inFlightQueries =
      {};

  final TextEditingController _searchController = TextEditingController();

  String _selectedTab = 'Todas';
  static const _ordenes = {
    'Más relevantes',
    'Mayor valor',
    'Más contratos',
    'Nombre A-Z',
  };
  String _sortBy = 'Más relevantes';
  String _consultaActiva = '';

  void _guardarVista() => EstadoVista.guardar('entidades', {
    'consulta': _consultaActiva,
    'orden': _sortBy,
  });

  // Todas las cifras salen de consultas agregadas a SECOP II. El catálogo
  // `ColombiaEntitiesDatabase` solo se usa como índice de nombres, siglas y
  // NIT para la búsqueda: sus cifras no corresponden a SECOP y no se muestran.
  bool _buscandoEntidades = false;
  bool _cargandoRanking = true;
  List<EntitySummaryRecord> _activeEntities = const [];
  List<EntitySummaryRecord> _topContractingEntities = const [];

  int _kpiTotalEntities = 0;
  int _kpiTotalContracts = 0;
  double _kpiTotalAmountMillions = 0;
  int? _kpiUniqueContractors;
  String? _errorConsulta;
  String? _errorRanking;
  int _versionBusqueda = 0;
  Future<void>? _rankingEnCurso;
  int? _contratistasRanking;
  static const _vigenciaBusqueda = Duration(hours: 1);

  /// Entidades sin contratos en SECOP II que sí publicaron procesos en
  /// SECOP I (régimen especial). Solo se consultan si SECOP II no tiene nada.
  List<EntidadSecopI> _entidadesSecopI = const [];

  /// Periodo de las cifras mostradas (vigencia actual o histórico).
  String _kpiPeriodo = 'Vigencia ${AniosSecop.actual}';

  @override
  void initState() {
    super.initState();
    final vista = EstadoVista.leer('entidades');
    final consulta = vista['consulta'];
    if (vista['orden'] case final String orden when _ordenes.contains(orden)) {
      _sortBy = orden;
    }
    if (consulta is String && consulta.isNotEmpty) {
      _searchController.text = consulta;
      _cargandoRanking = false;
      _runFastEntitiesQuery();
    } else {
      _fetchLiveTopEntitiesAcrossColombia();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool get _enRanking => _consultaActiva.isEmpty;
  bool get _isLoadingLive => _enRanking ? _cargandoRanking : _buscandoEntidades;
  String? get _errorVisible => _enRanking ? _errorRanking : _errorConsulta;

  void _recalculateKpisFromList(
    List<EntitySummaryRecord> list, {
    int? contratistasUnicos,
  }) {
    _kpiTotalEntities = list.length;
    _kpiTotalContracts = list.fold<int>(0, (s, e) => s + e.contractsCount);
    _kpiTotalAmountMillions = list.fold<double>(
      0,
      (s, e) => s + e.amountMillions,
    );
    _kpiUniqueContractors = contratistasUnicos;
  }

  static String _normalizar(String texto) {
    return texto
        .toUpperCase()
        .replaceAll('Á', 'A')
        .replaceAll('É', 'E')
        .replaceAll('Í', 'I')
        .replaceAll('Ó', 'O')
        .replaceAll('Ú', 'U')
        .replaceAll('Ü', 'U')
        .replaceAll('À', 'A')
        .replaceAll('È', 'E')
        .replaceAll('Ì', 'I')
        .replaceAll('Ò', 'O')
        .replaceAll('Ù', 'U');
  }

  static String _formatIntWithDots(int n) {
    return n.toString().replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (Match m) => '${m[1]}.',
    );
  }

  static String _formatMillions(double millions) {
    if (millions >= 1) {
      final rounded = millions.round();
      return '\$ ${_formatIntWithDots(rounded)} M';
    }
    final cop = (millions * 1000000).round();
    return '\$ ${_formatIntWithDots(cop)}';
  }

  /// Verifica si un nombre crudo de SECOP II corresponde a una Secretaría o dependencia interna
  /// para NO tratarla nunca como una entidad independiente con perfil propio.
  static bool _isSecretariaOrDependency(String rawName) {
    final norm = _normalizar(rawName).trim();
    if (norm.startsWith('SENA ') || norm == 'SENA') {
      return false; // Se consolida en Servicio Nacional de Aprendizaje - SENA
    }
    if (norm.contains('ALCALDIA MAYOR DE BOGOTA') ||
        norm.contains('ALCALDÍA MAYOR DE BOGOTÁ') ||
        norm.contains('DISTRITO CAPITAL DE BOGOTA') ||
        norm.contains('ALCALDIA DE BOGOTA') ||
        norm.contains('SECRETARIA GENERAL DE LA ALCALDIA MAYOR DE BOGOTA') ||
        norm.contains('ALCALDÍA DE BOGOTÁ')) {
      return false; // Es la Alcaldía Mayor de Bogotá D.C.
    }
    if (norm.contains('MINISTERIO DEL TRABAJO') ||
        norm.contains('MINISTERIO DE TRABAJO') ||
        norm.contains('MINTRABAJO')) {
      return false; // Ministerio del Trabajo y territoriales
    }
    if (norm.contains('UNIVERSIDAD INDUSTRIAL DE SANTANDER') ||
        norm.contains('UIS')) {
      return false; // Universidad Industrial de Santander
    }
    if (norm.contains('UNIVERSIDAD') ||
        norm.contains('INSTITUCION UNIVERSITARIA')) {
      return false; // Universidades públicas colombianas
    }
    if (norm.contains('SECRETARIA') ||
        norm.contains('SUBSECRETARIA') ||
        norm.startsWith('(SECRETARIA') ||
        norm.contains('GRUPO DE APOYO')) {
      return true;
    }
    return false;
  }

  static EntityEmblemType _classifyEmblem(String rawName) {
    final norm = _normalizar(rawName);
    if (norm.contains('ALCALDIA') ||
        norm.contains('MUNICIPIO') ||
        norm.contains('DISTRITO') ||
        norm.contains('GOBERNACION') ||
        norm.contains('DEPARTAMENTO')) {
      return EntityEmblemType.alcaldiaCoatOfArms;
    }
    if (norm.contains('SALUD') ||
        norm.contains('HOSPITAL') ||
        norm.contains('E.S.E') ||
        norm.contains('ESE ') ||
        norm.contains('CLINIC') ||
        norm.contains('SUBRED') ||
        norm.contains('INVIMA')) {
      return EntityEmblemType.saludHeartEcg;
    }
    if (norm.contains('OBRAS') ||
        norm.contains('INFRAESTRUCTURA') ||
        norm.contains('INVIAS') ||
        norm.contains('VIVIENDA') ||
        norm.contains('FONVISOCIAL') ||
        norm.contains('IDU') ||
        norm.contains('ANI') ||
        norm.contains('TRANSPORTE')) {
      return EntityEmblemType.obrasHardHat;
    }
    if (norm.contains('EDUCACION') ||
        norm.contains('UNIVERSIDAD') ||
        norm.contains('INSTITUCION UNIVERSITARIA') ||
        norm.contains('SENA') ||
        norm.contains('COLEGIO') ||
        norm.contains('ICBF') ||
        norm.contains('APRENDIZAJE')) {
      return EntityEmblemType.educacionShield;
    }
    if (norm.contains('DEPORTE') ||
        norm.contains('RECREACION') ||
        norm.contains('INDUPAL') ||
        norm.contains('AMBIENT') ||
        norm.contains('CORPO') ||
        norm.contains('TIERRAS') ||
        norm.contains('CAR ') ||
        norm.contains('CVC')) {
      return EntityEmblemType.deporteGreenLeaf;
    }
    if (norm.contains('CULTURA') ||
        norm.contains('TURISMO') ||
        norm.contains('ARTES')) {
      return EntityEmblemType.culturaMasks;
    }
    if (norm.contains('SERVICIOS PUBLICOS') ||
        norm.contains('EMDUPAR') ||
        norm.contains('ACUEDUCTO') ||
        norm.contains('AGUAS') ||
        norm.contains('EMCALI')) {
      return EntityEmblemType.serviciosWaterDrop;
    }
    return EntityEmblemType.haciendaSeal;
  }

  static String _beautifyEntityName(String raw) {
    final clean = raw
        .replaceAll('*', '')
        .replaceAll('(OFICIAL)', '')
        .replaceAll('- OFICIAL', '')
        .trim();
    if (clean.isEmpty) return 'Entidad Pública';
    final upper = _normalizar(clean);

    if (upper.startsWith('SENA ') ||
        upper == 'SENA' ||
        upper.contains('SERVICIO NACIONAL DE APRENDIZAJE')) {
      return 'Servicio Nacional de Aprendizaje - SENA';
    }
    if (upper.startsWith('ICBF ') ||
        upper == 'ICBF' ||
        upper.contains('BIENESTAR FAMILIAR')) {
      return 'Instituto Colombiano de Bienestar Familiar - ICBF';
    }
    if (upper == 'INVIAS' || upper.contains('INSTITUTO NACIONAL DE VIAS')) {
      return 'Instituto Nacional de Vías - INVIAS';
    }
    if (upper.contains('BOGOTA') &&
        (upper.contains('ALCALDIA') ||
            upper.contains('DISTRITO CAPITAL') ||
            upper.contains('SECRETARIA GENERAL'))) {
      return 'Alcaldía Mayor de Bogotá D.C.';
    }
    if (upper.contains('UNIVERSIDAD INDUSTRIAL DE SANTANDER') ||
        upper == 'UIS') {
      return 'Universidad Industrial de Santander - UIS';
    }
    if (upper.contains('MINISTERIO DEL TRABAJO') ||
        upper.contains('MINTRABAJO') ||
        upper.contains('MINISTERIO DE TRABAJO')) {
      if (upper.contains('ANTIOQUIA')) {
        return 'Ministerio del Trabajo - Dirección Territorial Antioquia';
      }
      if (upper.contains('VALLE')) {
        return 'Ministerio del Trabajo - Dirección Territorial Valle del Cauca';
      }
      if (upper.contains('ATLANTICO')) {
        return 'Ministerio del Trabajo - Dirección Territorial Atlántico';
      }
      if (upper.contains('SANTANDER')) {
        return 'Ministerio del Trabajo - Dirección Territorial Santander';
      }
      if (upper.contains('BOLIVAR')) {
        return 'Ministerio del Trabajo - Dirección Territorial Bolívar';
      }
      if (upper.contains('CESAR')) {
        return 'Ministerio del Trabajo - Dirección Territorial Cesar';
      }
      return 'Ministerio del Trabajo';
    }
    if (upper.contains(
          'DISTRITO ESPECIAL INDUSTRIAL Y PORTUARIO DE BARRANQUILLA',
        ) ||
        upper.contains('ALCALDIA DISTRITAL DE BARRANQUILLA')) {
      return 'Alcaldía Distrital de Barranquilla';
    }
    if (upper.contains('DISTRITO TURISTICO Y CULTURAL DE CARTAGENA') ||
        upper.contains('ALCALDIA MAYOR DE CARTAGENA')) {
      return 'Alcaldía Distrital de Cartagena de Indias';
    }
    if (upper.contains('ALCALDIA DISTRITAL DE SANTA MARTA') ||
        upper.contains('ALCALDIA DE SANTA MARTA')) {
      return 'Alcaldía Distrital de Santa Marta';
    }
    if (upper == 'ALCALDIA MUNICIPAL DE VALLEDUPAR' ||
        upper == 'MUNICIPIO DE VALLEDUPAR') {
      return 'Alcaldía Municipal de Valledupar';
    }

    const lowercaseWords = {
      'de',
      'del',
      'la',
      'las',
      'el',
      'los',
      'y',
      'e',
      'en',
      'para',
      'por',
      'con',
    };
    const acronyms = {
      'S.A.',
      'S.A.S.',
      'E.S.P.',
      'E.S.E.',
      'ESE',
      'SENA',
      'ICBF',
      'INVIAS',
      'ANI',
      'ANT',
      'DIAN',
      'DNP',
      'DANE',
      'UNP',
      'UIS',
      'ITM',
      'CAR',
      'IPS',
      'EPS',
      'IDU',
      'IDRD',
      'DPS',
      'ICA',
      'IGAC',
      'INVIMA',
      'INPEC',
      'USPEC',
      'UNGRD',
      'MINTIC',
      'CVC',
      'CRA',
      'CAM',
      'CVS',
      'CAS',
      'CDMB',
      'CRQ',
      'CDA',
      'D.C.',
    };
    final words = clean.split(RegExp(r'\s+'));
    final formatted = <String>[];
    for (var i = 0; i < words.length; i++) {
      final w = words[i];
      if (w.isEmpty) continue;
      final wUp = w.toUpperCase();
      if (acronyms.contains(wUp)) {
        formatted.add(wUp);
        continue;
      }
      final wLow = w.toLowerCase();
      if (i > 0 && lowercaseWords.contains(wLow)) {
        formatted.add(wLow);
      } else {
        formatted.add(wLow[0].toUpperCase() + wLow.substring(1));
      }
    }
    return formatted.join(' ');
  }

  /// Actualiza en segundo plano las entidades más contratantes reales de Colombia desde SECOP II (Vigencia 2026)
  // Excluye valores atípicos por errores de digitación en SECOP (contratos
  // individuales de 500 mil millones o más).
  static const String _filtroValorValido =
      'valor_del_contrato > 0 AND valor_del_contrato < 500000000000';
  static const String _selectAgregadoEntidad =
      'nombre_entidad,nit_entidad,ciudad,departamento,orden,'
      'count(*) as contratos,sum(valor_del_contrato) as total_valor';
  static const String _groupAgregadoEntidad =
      'nombre_entidad,nit_entidad,ciudad,departamento,orden';

  static String _filtroPeriodo({required bool soloVigencia}) {
    if (!soloVigencia) {
      return "fecha_de_firma >= '${AniosSecop.primero}-01-01T00:00:00.000'";
    }
    final anio = AniosSecop.actual;
    return "fecha_de_firma >= '$anio-01-01T00:00:00.000' AND "
        "fecha_de_firma < '${anio + 1}-01-01T00:00:00.000'";
  }

  static Future<List<dynamic>> _consultarSecop(
    Map<String, String> params, {
    bool estricto = false,
    bool ranking = false,
  }) async {
    try {
      final resp = await DatosAbiertos.obtener(
        DatosAbiertos.uri('jbjy-vk9h', params),
        timeout: const Duration(seconds: 12),
        cache: ranking ? const Duration(hours: 6) : DatosAbiertos.ttlPorDefecto,
        // Agregados ($group) que tardan unos segundos de por sí: el
        // respaldo solo si la consulta se quedó colgada.
        respaldoTras: const Duration(seconds: 7),
      );
      return DatosAbiertos.decodificar(resp);
    } catch (_) {
      if (estricto) rethrow;
      return const [];
    }
  }

  /// Totales reales por entidad (contratos, valor y contratistas distintos).
  static Future<List<dynamic>> _consultarAgregadoEntidades(
    String condicion, {
    required bool soloVigencia,
    int limite = 20,
    String? textoCompleto,
    bool ranking = false,
  }) {
    return _consultarSecop(
      {
        // Con texto completo ($q) no se ordena en el servidor (lo vuelve
        // lento); quien llama ordena.
        if (textoCompleto != null && textoCompleto.isNotEmpty)
          r'$q': textoCompleto
        else
          r'$order': 'total_valor DESC',
        r'$select': _selectAgregadoEntidad,
        r'$where':
            '$_filtroValorValido AND ${_filtroPeriodo(soloVigencia: soloVigencia)} AND ($condicion)',
        r'$group': _groupAgregadoEntidad,
        r'$limit': '$limite',
      },
      estricto: true,
      ranking: ranking,
    );
  }

  /// Contratistas distintos por NIT y en total (sin contar dos veces a quien
  /// contrata con varias entidades). Se consulta aparte porque dentro del
  /// agregado por entidad `count(distinct)` hace la consulta 10 veces más lenta.
  static Future<(Map<String, int>, int?)> _contarContratistas(
    List<EntitySummaryRecord> entidades, {
    required bool soloVigencia,
  }) async {
    final nits = entidades
        .map((e) => e.nit.replaceAll(RegExp(r'[^0-9]'), ''))
        .where((n) => n.length >= 6)
        .toSet()
        .toList();
    if (nits.isEmpty) return (const <String, int>{}, null);
    final where =
        '$_filtroValorValido AND ${_filtroPeriodo(soloVigencia: soloVigencia)} '
        'AND nit_entidad in (${nits.join(',')})';
    final resultados = await Future.wait([
      _consultarSecop({
        r'$select':
            'nit_entidad,count(distinct documento_proveedor) as contratistas',
        r'$where': where,
        r'$group': 'nit_entidad',
        r'$limit': '${nits.length}',
      }),
      _consultarSecop({
        r'$select': 'count(distinct documento_proveedor) as contratistas',
        r'$where': where,
      }),
    ]);
    final porNit = <String, int>{
      for (final r in resultados[0].whereType<Map>())
        '${r['nit_entidad']}': int.tryParse('${r['contratistas']}') ?? 0,
    };
    final total = resultados[1].isNotEmpty && resultados[1].first is Map
        ? int.tryParse('${(resultados[1].first as Map)['contratistas']}')
        : null;
    return (porNit, total);
  }

  static String _claveRegional(String nit, String departamento) =>
      '${nit.replaceAll(RegExp(r'[^0-9]'), '')}|${_normalizar(departamento)}';

  /// Contratistas distintos de cada regional (NIT + departamento).
  static Future<Map<String, int>> _contarContratistasPorRegional(
    List<EntitySummaryRecord> regionales, {
    required bool soloVigencia,
  }) async {
    final nits = regionales
        .map((e) => e.nit.replaceAll(RegExp(r'[^0-9]'), ''))
        .where((n) => n.length >= 6)
        .toSet()
        .toList();
    if (nits.isEmpty) return const {};
    final filas = await _consultarSecop({
      r'$select': 'nit_entidad,departamento,count(distinct documento_proveedor) as contratistas',
      r'$where':
          '$_filtroValorValido AND ${_filtroPeriodo(soloVigencia: soloVigencia)} '
          'AND nit_entidad in (${nits.join(',')})',
      r'$group': 'nit_entidad,departamento',
      r'$limit': '500',
    });
    return {
      for (final r in filas.whereType<Map>())
        _claveRegional('${r['nit_entidad']}', '${r['departamento'] ?? ''}'):
            int.tryParse('${r['contratistas']}') ?? 0,
    };
  }

  /// De mayor a menor valor, pero cada principal va antes que el resto y
  /// seguida de sus regionales.
  static List<EntitySummaryRecord> _principalYRegionalesPrimero(
    List<EntitySummaryRecord> entidades,
  ) {
    int porValor(EntitySummaryRecord a, EntitySummaryRecord b) =>
        b.amountMillions.compareTo(a.amountMillions);
    final principales =
        entidades.where((e) => e.nivel == NivelEntidad.principal).toList()
          ..sort(porValor);
    final regionales = entidades.where((e) => e.esRegional).toList()
      ..sort(porValor);
    final resto = entidades.where((e) => e.nivel == null).toList()
      ..sort(porValor);
    final ubicadas = <EntitySummaryRecord>{};
    final orden = <EntitySummaryRecord>[];
    for (final p in principales) {
      orden.add(p);
      for (final r in regionales) {
        if (r.raiz == p.raiz && ubicadas.add(r)) orden.add(r);
      }
    }
    // Regionales sin su principal ("sena cesar"): también adelante.
    orden.addAll(regionales.where((r) => !ubicadas.contains(r)));
    return [...orden, ...resto];
  }

  Future<void> _fetchLiveTopEntitiesAcrossColombia() => _rankingEnCurso ??=
      _cargarRanking().whenComplete(() => _rankingEnCurso = null);

  Future<void> _cargarRanking() async {
    if (!_cargandoRanking) {
      setState(() {
        _cargandoRanking = true;
        _errorRanking = null;
      });
    }
    try {
      final rawList = await _consultarAgregadoEntidades(
        "upper(nombre_entidad) NOT LIKE '%SECRETAR%'",
        soloVigencia: true,
        ranking: true,
      );
      final ranking = _parseAndConsolidateSecopEntities(rawList, '')
        ..sort((a, b) => b.amountMillions.compareTo(a.amountMillions));
      if (!mounted) return;
      setState(() {
        _cargandoRanking = false;
        _topContractingEntities = ranking;
        if (_enRanking) _aplicarRanking();
      });

      final (porNit, unicos) = await _contarContratistas(
        ranking.take(10).toList(),
        soloVigencia: true,
      );
      if (!mounted) return;
      setState(() {
        _contratistasRanking = unicos;
        _topContractingEntities = [
          for (final entidad in ranking)
            entidad.conContratistas(
              porNit[entidad.nit.replaceAll(RegExp(r'[^0-9]'), '')],
            ),
        ];
        if (_enRanking) _aplicarRanking();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _cargandoRanking = false;
        if (_topContractingEntities.isEmpty) {
          _errorRanking = 'No pudimos cargar el ranking de SECOP II.';
        }
      });
    }
  }

  void _aplicarRanking() {
    _entidadesSecopI = const [];
    _activeEntities = _topContractingEntities.take(10).toList();
    _recalculateKpisFromList(
      _activeEntities,
      contratistasUnicos: _contratistasRanking,
    );
    _kpiPeriodo = 'Vigencia ${AniosSecop.actual}';
  }

  // El directorio está disponible desde el primer fotograma y sigue siendo
  // navegable si SECOP tarda o la consulta del ranking falla.
  Widget _accesosDirectosEntidades() {
    final buscando = _consultaActiva.isNotEmpty;
    final consultas = buscando
        ? _buscarEnCatalogo(_consultaActiva).take(8).map((e) => (e.name, e))
        : [
            for (final alias in [
              'SENA',
              'ICBF',
              'INVÍAS',
              'EMDUPAR',
              'UIS',
              'UPC',
              'Universidad Nacional',
            ])
              if (ColombiaEntitiesDatabase.entidadExacta(alias)
                  case final entidad?)
                (alias, entidad),
          ];
    if (consultas.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            buscando
                ? 'Coincidencias del directorio'
                : 'Acceso directo a entidades',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final (nombre, entidad) in consultas)
                ActionChip(
                  avatar: const Icon(Icons.account_balance_outlined, size: 16),
                  label: Text(
                    nombre,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  tooltip: entidad.name,
                  onPressed: () => _openEntityProfile(
                    EntitySummaryRecord.desdeCatalogo(entidad),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// Busca en el catálogo de nombres y siglas para obtener los NIT candidatos.
  List<EntidadCatalogo> _buscarEnCatalogo(String rawQuery) {
    final clean = _normalizar(rawQuery.trim());
    if (clean.isEmpty) return const [];
    final exacta = ColombiaEntitiesDatabase.entidadExacta(rawQuery);
    if (exacta != null) return [exacta];

    const connectors = {
      'DE',
      'DEL',
      'LA',
      'LAS',
      'EL',
      'LOS',
      'EN',
      'Y',
      'PARA',
      'POR',
      'MUNICIPAL',
      'DISTRITAL',
      'DEPARTAMENTAL',
    };

    final rawTokens = clean
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    final sigTokens = rawTokens.where((t) => !connectors.contains(t)).toList();
    final tokens = sigTokens.isNotEmpty ? sigTokens : rawTokens;

    final pool = ColombiaEntitiesDatabase.allEntities;

    return pool.where((entity) {
      final searchable = _normalizar(
        '${entity.name} ${entity.municipio} ${entity.departamento} ${entity.nit} ${entity.category} ${entity.secopKeywords.join(" ")}',
      );
      if (clean.length == 1) {
        return _normalizar(entity.name).startsWith(clean) ||
            entity.secopKeywords.any((k) => _normalizar(k).startsWith(clean)) ||
            _normalizar(entity.municipio).startsWith(clean) ||
            _normalizar(entity.departamento).startsWith(clean);
      }
      return tokens.every((t) => searchable.contains(t));
    }).toList();
  }

  /// Búsqueda explícita (Enter o "Buscar").
  void _buscarEntidades() {
    if (_searchController.text.trim().isEmpty) {
      _mostrarRankingNacional();
      return;
    }
    _runFastEntitiesQuery();
  }

  void _onSearchChanged(String value) {
    if (value.trim().isEmpty) {
      _mostrarRankingNacional();
    } else {
      setState(() {});
    }
  }

  void _mostrarRankingNacional() {
    _versionBusqueda++;
    _consultaActiva = '';
    _guardarVista();
    setState(() {
      _buscandoEntidades = false;
      _aplicarRanking();
    });
    if (_topContractingEntities.isEmpty) _fetchLiveTopEntitiesAcrossColombia();
  }

  void _aplicarBusqueda(_CachedEntitiesBundle bundle) {
    _entidadesSecopI = const [];
    _activeEntities = bundle.entities;
    _kpiTotalEntities = bundle.totalEntities;
    _kpiTotalContracts = bundle.totalContracts;
    _kpiTotalAmountMillions = bundle.totalAmountMillions;
    _kpiUniqueContractors = bundle.totalUniqueContractors;
    _kpiPeriodo = bundle.periodo;
    _buscandoEntidades = false;
    _errorConsulta = null;
  }

  Future<void> _runFastEntitiesQuery() async {
    final queryText = _searchController.text.trim();
    if (queryText.isEmpty) return;

    final version = ++_versionBusqueda;
    bool vigente() => mounted && version == _versionBusqueda;
    final cambioConsulta = _consultaActiva != queryText;
    _consultaActiva = queryText;
    _guardarVista();
    final cacheKey = _normalizar(queryText);
    final cached = _queryCache[cacheKey];
    if (cached != null &&
        DateTime.now().difference(cached.timestamp) < _vigenciaBusqueda) {
      setState(() => _aplicarBusqueda(cached));
      return;
    }

    setState(() {
      _buscandoEntidades = true;
      _errorConsulta = null;
      if (cambioConsulta) {
        _activeEntities = const [];
        _entidadesSecopI = const [];
        _recalculateKpisFromList(const []);
      }
    });

    _CachedEntitiesBundle? bundle;
    var falloSecopII = false;
    try {
      bundle = await _inFlightQueries.putIfAbsent(
        cacheKey,
        () => _executeUnfilteredSecopEntitySearch(queryText).whenComplete(() {
          _inFlightQueries.remove(cacheKey);
        }),
      );
    } catch (_) {
      falloSecopII = true;
    }
    if (!vigente()) return;
    if (bundle != null) {
      final resultado = bundle;
      setState(() => _aplicarBusqueda(resultado));
      final completo = await _completarBusqueda(cacheKey, resultado);
      if (vigente() && completo != null) {
        setState(() => _aplicarBusqueda(completo));
      }
      return;
    }

    var secopI = const <EntidadSecopI>[];
    var falloSecopI = false;
    try {
      secopI = await SecopIProcesosService.buscarEntidades(
        queryText,
        nitsCatalogo: _buscarEnCatalogo(queryText).map((e) => e.nit).toList(),
        reportarErrores: true,
      );
    } catch (_) {
      falloSecopI = true;
    }
    if (!vigente()) return;
    final conDirectorio = _buscarEnCatalogo(queryText).isNotEmpty;
    setState(() {
      _activeEntities = const [];
      _entidadesSecopI = secopI;
      _recalculateKpisFromList(const []);
      _buscandoEntidades = false;
      _errorConsulta = secopI.isNotEmpty || !(falloSecopII || falloSecopI)
          ? null
          : conDirectorio
          ? 'El perfil está disponible. Las cifras de SECOP no se pudieron confirmar en esta consulta.'
          : 'No pudimos consultar las entidades en SECOP.';
    });
  }

  /// Con [conRegionales], las entidades con regionales aparecen dos veces:
  /// la principal (todas sus cuentas) y cada regional (las de su
  /// departamento).
  List<EntitySummaryRecord> _parseAndConsolidateSecopEntities(
    List<dynamic> rawList,
    String cleanQuery, {
    bool conRegionales = false,
  }) {
    final Map<String, EntitySummaryRecord> consolidated = {};

    // Si el usuario escribe en la búsqueda una regional específica (ej. "sena atlantico", "sena cesar", "icbf guajira"),
    // mostramos también las regionales desglosadas por departamento.
    final bool queryAsksForRegional =
        cleanQuery.contains('REGIONAL') ||
        cleanQuery.contains('SECCIONAL') ||
        cleanQuery.contains('ATLANTICO') ||
        cleanQuery.contains('CESAR') ||
        cleanQuery.contains('GUAJIRA') ||
        cleanQuery.contains('BOLIVAR') ||
        cleanQuery.contains('MAGDALENA') ||
        cleanQuery.contains('ANTIOQUIA') ||
        cleanQuery.contains('VALLE') ||
        cleanQuery.contains('SANTANDER') ||
        cleanQuery.contains('CORDOBA') ||
        cleanQuery.contains('SUCRE') ||
        cleanQuery.contains('TOLIMA') ||
        cleanQuery.contains('HUILA') ||
        cleanQuery.contains('META') ||
        cleanQuery.contains('BOYACA') ||
        cleanQuery.contains('CAUCA') ||
        cleanQuery.contains('NARINO') ||
        cleanQuery.contains('RISARALDA') ||
        cleanQuery.contains('QUINDIO') ||
        cleanQuery.contains('CALDAS');

    final buscaSecretarias =
        cleanQuery.contains('SECRETAR') ||
        cleanQuery.contains('GRUPO DE APOYO');
    for (final item in rawList) {
      if (item is! Map) continue;
      final rawName = (item['nombre_entidad'] ?? '').toString().trim();
      final nitRaw = (item['nit_entidad'] ?? '').toString().trim();

      final entityEffectiveName = rawName;
      final entityEffectiveNit = nitRaw;

      if (entityEffectiveName.isEmpty) continue;

      // Las secretarías se agrupan en su entidad, salvo que se busquen por
      // su nombre ("secretaría de educación").
      if (!buscaSecretarias && _isSecretariaOrDependency(entityEffectiveName)) {
        continue;
      }

      final cityRaw = (item['ciudad'] ?? '').toString().trim();
      final deptRaw = (item['departamento'] ?? '').toString().trim();
      final ordenRaw = (item['orden'] ?? '').toString().trim();

      final city = (cityRaw.isEmpty || cityRaw == 'No Definido')
          ? 'Colombia'
          : cityRaw;
      final dept = (deptRaw.isEmpty || deptRaw == 'No Definido')
          ? (ordenRaw.isNotEmpty ? ordenRaw : 'Colombia')
          : deptRaw;

      // Soporta tanto respuestas agrupadas ($group) como contratos individuales ($q)
      final int contracts;
      final double rawVal;
      final int contractors;

      if (item.containsKey('contratos')) {
        contracts = int.tryParse(item['contratos'].toString()) ?? 1;
        rawVal = double.tryParse((item['total_valor'] ?? '0').toString()) ?? 0;
        contractors =
            int.tryParse((item['contratistas'] ?? '0').toString()) ?? 0;
      } else {
        contracts = 1;
        rawVal =
            double.tryParse((item['valor_del_contrato'] ?? '0').toString()) ??
            0;
        contractors = 1;
      }

      if (contracts <= 0 || rawVal <= 0) continue;

      final millions = rawVal / 1000000;

      final prettyName = _beautifyEntityName(entityEffectiveName);
      final isMultiRegionalRoot =
          prettyName == 'Servicio Nacional de Aprendizaje - SENA' ||
          prettyName == 'Instituto Colombiano de Bienestar Familiar - ICBF' ||
          prettyName == 'Instituto Nacional de Vías - INVIAS' ||
          prettyName == 'Ministerio del Trabajo';

      // Nombre de la regional de esta cuenta. En Bogotá solo las cuentas que
      // se nombran regionales lo son: las demás son la sede nacional.
      String? regionalName;
      if (isMultiRegionalRoot && dept != 'Colombia' && dept.isNotEmpty) {
        final normEnt = _normalizar(entityEffectiveName);
        final nombraRegional =
            normEnt.contains('REGIONAL') ||
            normEnt.contains('SECCIONAL') ||
            normEnt.contains('TERRITORIAL');
        if (!_normalizar(dept).contains('BOGOTA') || nombraRegional) {
          regionalName = prettyName == 'Ministerio del Trabajo'
              ? 'Ministerio del Trabajo (Dirección Territorial $dept)'
              : '$prettyName (Regional $dept)';
        }
      }

      void agregar(String nombre, NivelEntidad? nivel) {
        // Dos entidades con el mismo nombre (alcaldías de municipios
        // homónimos) no se funden: la llave incluye el NIT.
        final nit9 = entityEffectiveNit.replaceAll(RegExp(r'[^0-9]'), '');
        final normPretty = nivel == null
            ? '${_normalizar(nombre)}|${nit9.length > 9 ? nit9.substring(0, 9) : nit9}'
            : _normalizar(nombre);
        final existing = consolidated[normPretty];
        final esPrincipal = nivel == NivelEntidad.principal;
        if (existing == null) {
          final emblem = _classifyEmblem(entityEffectiveName);
          consolidated[normPretty] = EntitySummaryRecord(
            name: nombre,
            nit:
                entityEffectiveNit.isNotEmpty &&
                    entityEffectiveNit != 'No Definido'
                ? (entityEffectiveNit == '8999990341'
                      ? '899999034'
                      : entityEffectiveNit)
                : 'Verificado SECOP II',
            location: esPrincipal
                ? 'Colombia · Orden Nacional (Regionales)'
                : (city != 'Colombia' && dept != 'Colombia'
                      ? '$city, $dept · ${ordenRaw.isNotEmpty ? ordenRaw : "Territorial"}'
                      : '$dept · ${ordenRaw.isNotEmpty ? ordenRaw : "Nacional"}'),
            municipio: esPrincipal ? 'Bogotá' : city,
            departamento: esPrincipal ? 'Distrito Capital de Bogotá' : dept,
            category: ordenRaw.isNotEmpty
                ? 'Orden $ordenRaw'
                : 'Entidad Pública',
            emblemType: emblem,
            contractsCount: contracts,
            contractsFormatted: _formatIntWithDots(contracts),
            amountMillions: millions,
            amountFormatted: _formatMillions(millions),
            // SECOP II no publica dependencias de la entidad.
            dependenciesCount: 0,
            uniqueContractors: contractors,
            contratistasConfirmados: false,
            secopKeywords: isMultiRegionalRoot
                ? [
                    prettyName.contains('SENA') ? 'SENA' : 'ICBF',
                    entityEffectiveName,
                  ]
                : [entityEffectiveName],
            nivel: nivel,
            raiz: nivel == null ? null : prettyName,
          );
        } else {
          final mergedContracts = existing.contractsCount + contracts;
          final mergedMillions = existing.amountMillions + millions;
          final mergedContractors = existing.uniqueContractors + contractors;
          consolidated[normPretty] = EntitySummaryRecord(
            name: existing.name,
            nit: existing.nit,
            location: existing.location,
            municipio: existing.municipio,
            departamento: existing.departamento,
            category: existing.category,
            emblemType: existing.emblemType,
            contractsCount: mergedContracts,
            contractsFormatted: _formatIntWithDots(mergedContracts),
            amountMillions: mergedMillions,
            amountFormatted: _formatMillions(mergedMillions),
            dependenciesCount: existing.dependenciesCount,
            uniqueContractors: mergedContractors,
            contratistasConfirmados: false,
            secopKeywords: existing.secopKeywords,
            nivel: existing.nivel,
            raiz: existing.raiz,
          );
        }
      }

      if (!isMultiRegionalRoot) {
        agregar(prettyName, null);
      } else if (queryAsksForRegional) {
        // "sena cesar": solo llegan las cuentas de esa regional; una
        // principal con ellas sumaría solo una parte.
        agregar(
          regionalName ?? prettyName,
          regionalName == null ? NivelEntidad.principal : NivelEntidad.regional,
        );
      } else {
        agregar(prettyName, NivelEntidad.principal);
        if (conRegionales && regionalName != null) {
          agregar(regionalName, NivelEntidad.regional);
        }
      }
    }

    return consolidated.values.toList();
  }

  /// Consulta rápida y sin bloqueos a SECOP II integrando base de datos oficial y API en vivo.
  Future<_CachedEntitiesBundle?> _executeUnfilteredSecopEntitySearch(
    String queryText,
  ) async {
    final clean = _normalizar(queryText.trim());
    if (clean.isEmpty) return null;

    const conectores = {
      'DE',
      'DEL',
      'LA',
      'LAS',
      'EL',
      'LOS',
      'EN',
      'Y',
      'PARA',
      'POR',
    };
    final tokens = SecurityService.sanitizeSoqlToken(clean, maxLength: 100)
        .split(RegExp(r'\s+'))
        .map(
          (t) =>
              BusquedaPersonas.normalizar(t)
                  .replaceAll(RegExp(r'[^A-Z0-9]'), ''),
        )
        .where((t) => t.length >= 2 && !conectores.contains(t))
        .take(5)
        .toList();
    // Siglas y nombres conocidos ("SENA", "UIS", "UPC") se traducen al NIT
    // con el catálogo, en las formas en que SECOP lo guarda (con y sin
    // dígito de verificación: la UPC es 8923002856 en SECOP II).
    // Un NIT escrito directamente también se busca por NIT, aunque la
    // entidad no esté en el catálogo.
    final digitosEscritos = queryText.replaceAll(RegExp(r'[^0-9]'), '');
    final nitEscrito =
        digitosEscritos.length >= 8 &&
            digitosEscritos.length <= 10 &&
            RegExp(r'^[0-9.\-\s]+$').hasMatch(queryText.trim())
        ? Nit.formasNumericas(digitosEscritos)
        : const <String>[];
    final nitsCatalogo = [
      ...nitEscrito,
      ..._buscarEnCatalogo(queryText).expand((e) => Nit.formasNumericas(e.nit)),
    ].where((n) => RegExp(r'^\d{8,10}$').hasMatch(n)).toSet().take(10).toList();
    // El nombre se busca con el índice de texto completo ($q) más un filtro
    // por la columna del nombre que tolera tildes. Un LIKE solo, sin
    // índice, recorría todo SECOP II y podía pasar de un minuto.
    final exacta = ColombiaEntitiesDatabase.entidadExacta(queryText);
    final texto = exacta == null && nitEscrito.isEmpty
        ? BusquedaPersonas.textoCompleto(tokens)
        : '';
    // En SECOP II muchas alcaldías figuran como "MUNICIPIO DE ..." y las
    // gobernaciones como "DEPARTAMENTO DE ...": se busca también así.
    const sinonimos = {'ALCALDIA': 'MUNICIPIO', 'GOBERNACION': 'DEPARTAMENTO'};
    final alternos = texto.isNotEmpty && tokens.any(sinonimos.containsKey)
        ? [for (final t in tokens) sinonimos[t] ?? t]
        : const <String>[];
    Future<List<dynamic>> consultar(bool soloVigencia) async {
      final consultas = [
        if (texto.isNotEmpty)
          _consultarAgregadoEntidades(
            BusquedaPersonas.whereTodasLasPalabras('nombre_entidad', tokens),
            soloVigencia: soloVigencia,
            limite: 500,
            textoCompleto: texto,
          ),
        if (alternos.isNotEmpty)
          _consultarAgregadoEntidades(
            BusquedaPersonas.whereTodasLasPalabras('nombre_entidad', alternos),
            soloVigencia: soloVigencia,
            limite: 500,
            textoCompleto: BusquedaPersonas.textoCompleto(alternos),
          ),
        if (nitsCatalogo.isNotEmpty)
          _consultarAgregadoEntidades(
            'nit_entidad in (${nitsCatalogo.join(',')})',
            soloVigencia: soloVigencia,
            limite: 500,
          ),
      ];
      final partes = await Future.wait(
        consultas.map(
          (f) => f.then<List<dynamic>?>((filas) => filas, onError: (_) => null),
        ),
      );
      final vistos = <(Object?, Object?, Object?, Object?, Object?)>{};
      final filas = [
        for (final parte in partes)
          for (final fila in parte ?? const [])
            if (fila is Map &&
                vistos.add((
                  fila['nombre_entidad'],
                  fila['nit_entidad'],
                  fila['departamento'],
                  fila['ciudad'],
                  fila['orden'],
                )))
              fila,
      ];
      if (filas.isEmpty && partes.any((parte) => parte == null)) {
        throw const DatosAbiertosException('Consulta de entidades incompleta.');
      }
      return filas;
    }

    if (texto.isEmpty && nitsCatalogo.isEmpty) return null;
    final vigentes = await consultar(true);
    final soloVigencia = vigentes.isNotEmpty;
    final rawList = soloVigencia ? vigentes : await consultar(false);
    final consolidado = _parseAndConsolidateSecopEntities(
      rawList,
      clean,
      conRegionales: true,
    );
    if (consolidado.isEmpty) return null;
    final periodo = soloVigencia
        ? 'Vigencia ${AniosSecop.actual}'
        : 'Histórico desde ${AniosSecop.primero}';
    final sinRepetir = consolidado.where((e) => !e.esRegional);
    return _CachedEntitiesBundle(
      entities: _principalYRegionalesPrimero(consolidado),
      totalEntities: sinRepetir.length,
      totalContracts: sinRepetir.fold(0, (acc, e) => acc + e.contractsCount),
      totalAmountMillions: sinRepetir.fold(
        0,
        (acc, e) => acc + e.amountMillions,
      ),
      totalUniqueContractors: null,
      periodo: periodo,
      timestamp: DateTime.now(),
    );
  }

  static final _conteosEnVuelo = <String, Future<_CachedEntitiesBundle?>>{};

  Future<_CachedEntitiesBundle?> _completarBusqueda(
    String clave,
    _CachedEntitiesBundle bundle,
  ) => _conteosEnVuelo.putIfAbsent(
    clave,
    () => _contarBusqueda(bundle)
        .then<_CachedEntitiesBundle?>((resultado) {
          _queryCache.removeWhere(
            (_, entrada) =>
                DateTime.now().difference(entrada.timestamp) >=
                _vigenciaBusqueda,
          );
          _queryCache[clave] = resultado;
          return resultado;
        }, onError: (_) => null)
        .whenComplete(() {
          _conteosEnVuelo.remove(clave);
        }),
  );

  Future<_CachedEntitiesBundle> _contarBusqueda(
    _CachedEntitiesBundle bundle,
  ) async {
    final entidades = bundle.entities;
    final soloVigencia = bundle.periodo.startsWith('Vigencia ');
    final principales = _contarContratistas(
      entidades.where((e) => !e.esRegional).take(60).toList(),
      soloVigencia: soloVigencia,
    );
    final regionales = _contarContratistasPorRegional(
      entidades.where((e) => e.esRegional).toList(),
      soloVigencia: soloVigencia,
    );
    final ((porNit, unicos), porRegional) = await (
      principales,
      regionales,
    ).wait;
    return _CachedEntitiesBundle(
      entities: [
        for (final e in entidades)
          e.conContratistas(
            e.esRegional
                ? porRegional[_claveRegional(e.nit, e.departamento)]
                : porNit[e.nit.replaceAll(RegExp(r'[^0-9]'), '')],
          ),
      ],
      totalEntities: bundle.totalEntities,
      totalContracts: bundle.totalContracts,
      totalAmountMillions: bundle.totalAmountMillions,
      totalUniqueContractors: bundle.totalEntities <= 60 ? unicos : null,
      periodo: bundle.periodo,
      timestamp: bundle.timestamp,
    );
  }

  List<EntitySummaryRecord> get _filteredAndSortedEntities {
    final list = List<EntitySummaryRecord>.from(_activeEntities);

    switch (_sortBy) {
      case 'Mayor valor':
        list.sort((a, b) => b.amountMillions.compareTo(a.amountMillions));
        break;
      case 'Más contratos':
        list.sort((a, b) => b.contractsCount.compareTo(a.contractsCount));
        break;
      case 'Nombre A-Z':
        list.sort((a, b) => a.name.compareTo(b.name));
        break;
      case 'Más relevantes':
      default:
        break;
    }
    return list;
  }

  /// Entidades más contratantes reales de cualquier orden en Colombia.
  /// Se mantiene fija con el ranking nacional incluso cuando el usuario realiza una búsqueda en la barra.
  List<EntitySummaryRecord> get _top5Entities {
    final sorted = List<EntitySummaryRecord>.from(_topContractingEntities)
      ..sort((a, b) => b.amountMillions.compareTo(a.amountMillions));
    return sorted.take(5).toList();
  }

  // ===========================================================================
  // NAVEGACIÓN AL PERFIL DE CADA ENTIDAD Y COMPARADOR SIN FILTROS
  // ===========================================================================

  void _openEntityProfile(EntitySummaryRecord entity) {
    PerfilEntidadScreen.abrir(context, entity);
  }

  void _showCompareEntitiesModal() {
    final pool = _topContractingEntities.isNotEmpty
        ? _topContractingEntities
        : _activeEntities;
    if (pool.isEmpty && _activeEntities.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Espera a que carguen las entidades para compararlas.'),
        ),
      );
      return;
    }
    final initialA = _activeEntities.isNotEmpty
        ? _activeEntities.first
        : pool.first;
    final initialB = _activeEntities.length > 1
        ? _activeEntities[1]
        : pool.firstWhere(
            (e) => e.name != initialA.name,
            orElse: () => pool.first,
          );

    mostrarDialogoCristal<void>(
      context: context,
      builder: (dialogContext) {
        return _CompareEntitiesUnfilteredDialog(
          initialEntityA: initialA,
          initialEntityB: initialB,
          searchSeedEntities: (_) => const <EntitySummaryRecord>[],
          fetchLiveSearchBundle: (consulta) async {
            try {
              final bundle = await _executeUnfilteredSecopEntitySearch(
                consulta,
              );
              if (bundle == null) return null;
              return await _completarBusqueda(
                    _normalizar(consulta.trim()),
                    bundle,
                  ) ??
                  bundle;
            } catch (_) {
              return null;
            }
          },
          ensureCatalogReady: () async {},
          getCatalog: () => _topContractingEntities,
          onOpenProfile: (selectedEntity) {
            Navigator.pop(dialogContext);
            _openEntityProfile(selectedEntity);
          },
        );
      },
    );
  }

  // ===========================================================================
  // WIDGETS DE INTERFAZ DE LA SECCIÓN ENTIDADES
  // ===========================================================================

  Future<void> _handleLogout() async {
    await AuthService.signOut();
    if (!mounted) return;
    Navigator.of(
      context,
      rootNavigator: true,
    ).pushNamedAndRemoveUntil('/portada', (route) => false);
  }

  Widget _buildTopRightProfileBar() {
    return UserProfileHeaderAction(onLogout: _handleLogout);
  }

  Widget _buildHeaderLeftWithCallout() {
    final bool isMobile = MediaQuery.sizeOf(context).width < 750;
    if (isMobile) {
      return Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Entidades',
              style: TextStyle(
                color: Cristal.texto,
                fontSize: 28,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.5,
                height: 1.05,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Explora las entidades que contratan con el Estado y descubre cómo se distribuyen los recursos públicos.',
              style: TextStyle(
                color: Cristal.textoCuerpo,
                fontSize: 13,
                fontWeight: FontWeight.w500,
                height: 1.35,
              ),
            ),
          ],
        ),
      );
    }

    return SizedBox(
      height: 122,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Entidades',
                    style: TextStyle(
                      color: Cristal.texto,
                      fontSize: 37,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.6,
                      height: 1.05,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Explora las entidades que contratan con el Estado y descubre\ncómo se distribuyen los recursos públicos.',
                    style: TextStyle(
                      color: Cristal.textoCuerpo,
                      fontSize: 13.8,
                      fontWeight: FontWeight.w500,
                      height: 1.36,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            right: 45,
            top: 12,
            child: IgnorePointer(
              child: Transform.rotate(
                angle: -0.11,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Conoce quién contrata,\nqué contrata y en qué\nse invierte',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Cristal.texto,
                        fontSize: 13.5,
                        fontStyle: FontStyle.italic,
                        fontWeight: FontWeight.w700,
                        height: 1.24,
                      ),
                    ),
                    const SizedBox(height: 3),
                    CustomPaint(
                      size: const Size(68, 7),
                      painter: _YellowSwooshPainter(),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Barra única de consulta general de entidades verificables en SECOP II (sin filtros de ubicación ni año).
  Widget _buildSearchAndFiltersCard() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: Cristal.vidrio,
        borderRadius: BorderRadius.circular(15),
      ),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 48,
              child: CampoBusqueda(
                controller: _searchController,
                // Se consulta al presionar Enter o "Buscar", no mientras se
                // escribe. Al borrar todo vuelve el ranking nacional.
                onChanged: _onSearchChanged,
                onSubmitted: (_) => _buscarEntidades(),
                textInputAction: TextInputAction.search,
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                decoration: InputDecoration(
                  hintText: 'Escribe la entidad y presiona Enter (ej. SENA, Alcaldía de Santa Marta, INVIAS, ICBF...)',
                  hintStyle: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    color: CampoBusqueda.tinta,
                    size: 20,
                  ),
                  suffixIcon: _buscandoEntidades && !_enRanking
                      ? Padding(
                          padding: EdgeInsets.all(11),
                          child: SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Cristal.acentoClaro,
                            ),
                          ),
                        )
                      : ValueListenableBuilder<TextEditingValue>(
                          valueListenable: _searchController,
                          builder: (context, valor, _) => valor.text.isEmpty
                              ? const SizedBox.shrink()
                              : IconButton(
                                  tooltip: 'Limpiar búsqueda',
                                  onPressed: () {
                                    _searchController.clear();
                                    _onSearchChanged('');
                                  },
                                  icon: Icon(
                                    Icons.close_rounded,
                                    size: 18,
                                    color: CampoBusqueda.tinta,
                                  ),
                                ),
                        ),
                  filled: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 0,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(11),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(11),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(11),
                    borderSide: BorderSide(
                      color: Cristal.bordeFuerte,
                      width: 1,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            height: 48,
            child: FilledButton.icon(
              onPressed:
                  _buscandoEntidades &&
                      _consultaActiva == _searchController.text.trim()
                  ? null
                  : _buscarEntidades,
              icon: const Icon(Icons.search_rounded, size: 18),
              label: const Text('Buscar'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildKpiSummaryRow() {
    Widget kpiCard({
      required Widget iconCircle,
      required String title,
      String? subtitleUnderTitle,
      required String mainValue,
      required String trendPercent,
      required String trendComparison,
      double valueFontSize = 25,
    }) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        decoration: BoxDecoration(
          color: Cristal.vidrio,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            iconCircle,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Cristal.textoCuerpo,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      height: 1.15,
                    ),
                  ),
                  if (subtitleUnderTitle != null)
                    Text(
                      subtitleUnderTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Cristal.textoSuave,
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        height: 1.15,
                      ),
                    ),
                  const SizedBox(height: 4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      mainValue,
                      style: TextStyle(
                        color: Cristal.texto,
                        fontSize: valueFontSize,
                        fontWeight: FontWeight.w900,
                        height: 1.1,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text.rich(
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    TextSpan(
                      children: [
                        TextSpan(
                          text: trendPercent,
                          style: TextStyle(
                            color: Cristal.verde,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        TextSpan(
                          text: ' $trendComparison',
                          style: TextStyle(
                            color: Cristal.textoSuave,
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    Widget doubleRingIcon({
      required Color outerColor,
      required Color innerColor,
      required Widget child,
    }) {
      return Container(
        width: 48,
        height: 48,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: outerColor, shape: BoxShape.circle),
        child: Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: innerColor, shape: BoxShape.circle),
          child: child,
        ),
      );
    }

    // Mientras llega la primera respuesta no se muestran ceros como dato.
    final sinDatos =
        (_isLoadingLive || _errorVisible != null) &&
        _kpiTotalEntities == 0 &&
        _kpiTotalContracts == 0;
    final card1 = kpiCard(
      iconCircle: doubleRingIcon(
        outerColor: Cristal.azulVidrio,
        innerColor: const Color(0x473B82F6),
        child: Icon(
          Icons.account_balance_rounded,
          color: Cristal.acentoClaro,
          size: 20,
        ),
      ),
      title: 'Entidades',
      subtitleUnderTitle: 'mostradas · $_kpiPeriodo',
      mainValue: sinDatos ? '—' : '$_kpiTotalEntities',
      trendPercent: 'SECOP II',
      trendComparison: _errorVisible != null
          ? 'Sin respuesta de SECOP'
          : sinDatos
          ? 'consultando…'
          : 'Datos Abiertos',
    );
    final card2 = kpiCard(
      iconCircle: doubleRingIcon(
        outerColor: Cristal.azulVidrio,
        innerColor: const Color(0x473B82F6),
        child: Icon(
          Icons.description_outlined,
          color: Cristal.acentoClaro,
          size: 20,
        ),
      ),
      title: 'Total de contratos',
      mainValue: sinDatos ? '—' : _formatIntWithDots(_kpiTotalContracts),
      trendPercent: 'SECOP II',
      trendComparison: 'registrados',
    );
    final card3 = kpiCard(
      iconCircle: doubleRingIcon(
        outerColor: Cristal.verdeVidrio,
        innerColor: const Color(0x4722C55E),
        child: Container(
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Cristal.verde,
            shape: BoxShape.circle,
          ),
          child: Text(
            '\$',
            style: TextStyle(
              color: Cristal.tinta,
              fontSize: 13,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ),
      title: 'Valor contratado',
      mainValue: sinDatos ? '—' : _formatMillions(_kpiTotalAmountMillions),
      valueFontSize: 21,
      trendPercent: 'SECOP II',
      trendComparison: 'consolidado',
    );
    final card4 = kpiCard(
      iconCircle: doubleRingIcon(
        outerColor: const Color(0x248B5CF6),
        innerColor: const Color(0x478B5CF6),
        child: const Icon(
          Icons.people_outline_rounded,
          color: Color(0xFF818CF8),
          size: 20,
        ),
      ),
      title: 'Contratistas únicos',
      mainValue: _kpiUniqueContractors == null
          ? '—'
          : _formatIntWithDots(_kpiUniqueContractors!),
      trendPercent: 'SECOP II',
      trendComparison: 'adjudicados',
    );

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Cristal.vidrioSuave,
        borderRadius: BorderRadius.circular(20),
      ),
      child: LayoutBuilder(
        builder: (context, kpiConstraints) {
          if (kpiConstraints.maxWidth >= 860) {
            return Row(
              children: [
                Expanded(child: card1),
                const SizedBox(width: 10),
                Expanded(child: card2),
                const SizedBox(width: 10),
                Expanded(child: card3),
                const SizedBox(width: 10),
                Expanded(child: card4),
              ],
            );
          }

          return HorizontalWebScroll(
            child: Row(
              children: [
                SizedBox(width: 228, child: card1),
                const SizedBox(width: 10),
                SizedBox(width: 228, child: card2),
                const SizedBox(width: 10),
                SizedBox(width: 228, child: card3),
                const SizedBox(width: 10),
                SizedBox(width: 228, child: card4),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildCategoryTab({required IconData icon, required String label}) {
    final bool selected = _selectedTab == label;
    return InkWell(
      hoverDuration: Cristal.micro,
      onTap: () => setState(() => _selectedTab = label),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.only(right: 22, top: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 16,
                  color: selected ? Cristal.texto : Cristal.textoSuave,
                ),
                const SizedBox(width: 7),
                Text(
                  label,
                  style: TextStyle(
                    color: selected ? Cristal.texto : Cristal.textoSuave,
                    fontSize: 12.8,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              height: 3,
              width: selected ? 68 : 0,
              decoration: BoxDecoration(
                color: Cristal.acento,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEntityRowItem(EntitySummaryRecord entity) {
    Widget metricCell({
      required IconData icon,
      required String value,
      required String subtitle,
      int flex = 2,
    }) {
      return Expanded(
        flex: flex,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: Cristal.textoMedio),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Cristal.texto,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Padding(
              padding: const EdgeInsets.only(left: 22),
              child: Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Cristal.textoSuave,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final bool isMobileRow = MediaQuery.sizeOf(context).width < 700;
    // Las regionales van un poco adentro, bajo su principal.
    final sangria = entity.esRegional ? (isMobileRow ? 18.0 : 34.0) : 0.0;

    Widget nombre({required double tamano, required int lineas}) => Row(
      children: [
        Flexible(
          child: Text(
            entity.nombreEnLista,
            maxLines: lineas,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Cristal.texto,
              fontSize: tamano,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        if (entity.nivel case final nivel?) ...[
          const SizedBox(width: 8),
          _EtiquetaNivel(nivel: nivel),
        ],
      ],
    );

    return Material(
      color: Colors.transparent,
      child: InkWell(
        hoverDuration: Cristal.micro,
        onTap: () => _openEntityProfile(entity),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            (isMobileRow ? 14 : 22) + sangria,
            isMobileRow ? 14 : 17,
            isMobileRow ? 14 : 22,
            isMobileRow ? 14 : 17,
          ),
          child: isMobileRow
              ? Row(
                  children: [
                    EntityBrandScope(
                      entityName: entity.name,
                      nit: entity.nit,
                      child: EntityEmblemWidget(
                        type: entity.emblemType,
                        size: 40,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          nombre(tamano: 14, lineas: 2),
                          const SizedBox(height: 3),
                          Text(
                            '${entity.location} · NIT ${entity.nit}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Cristal.textoSuave,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${entity.contractsFormatted} cont. · ${entity.amountFormatted}',
                            style: TextStyle(
                              color: Cristal.acentoClaro,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: Cristal.textoMedio,
                      size: 20,
                    ),
                  ],
                )
              : Row(
                  children: [
                    EntityBrandScope(
                      entityName: entity.name,
                      nit: entity.nit,
                      child: EntityEmblemWidget(
                        type: entity.emblemType,
                        size: 48,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      flex: 4,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          nombre(tamano: 15, lineas: 2),
                          const SizedBox(height: 3),
                          Text(
                            '${entity.location} · NIT ${entity.nit}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Cristal.textoSuave,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    metricCell(
                      icon: Icons.account_balance_outlined,
                      value: entity.contractsFormatted,
                      subtitle: 'Contratos',
                      flex: 2,
                    ),
                    const SizedBox(width: 10),
                    metricCell(
                      icon: Icons.monetization_on_outlined,
                      value: entity.amountFormatted,
                      subtitle: 'Valor contratado',
                      flex: 3,
                    ),
                    const SizedBox(width: 10),
                    metricCell(
                      icon: Icons.person_outline_rounded,
                      value: entity.contratistasConfirmados
                          ? _formatIntWithDots(entity.uniqueContractors)
                          : '—',
                      subtitle: 'Contratistas',
                      flex: 2,
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: Cristal.textoMedio,
                      size: 20,
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  /// Qué significan las etiquetas Principal y Regional.
  Widget _buildLeyendaNiveles() {
    final estilo = TextStyle(
      color: Cristal.textoSuave,
      fontSize: 12,
      height: 1.4,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
      child: Wrap(
        spacing: 18,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _EtiquetaNivel(nivel: NivelEntidad.principal),
              SizedBox(width: 8),
              Text(
                'La entidad completa: sede nacional y todas sus regionales',
                style: estilo,
              ),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _EtiquetaNivel(nivel: NivelEntidad.regional),
              SizedBox(width: 8),
              Text('Solo los contratos de esa regional', style: estilo),
            ],
          ),
        ],
      ),
    );
  }

  /// Tarjeta principal de entidades con únicamente la pestaña "Todas" (sin Alcaldías, Secretarías ni Institutos).
  Widget _buildEntitiesMainTableCard() {
    final entities = _filteredAndSortedEntities;

    return Container(
      decoration: BoxDecoration(
        color: Cristal.vidrio,
        borderRadius: BorderRadius.circular(16),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 16, 0),
            child: Row(
              children: [
                Expanded(
                  child: HorizontalWebScroll(
                    child: Row(
                      children: [
                        _buildCategoryTab(
                          icon: Icons.account_balance_outlined,
                          label: 'Todas',
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Ordenar por:',
                        style: TextStyle(
                          color: Cristal.textoSuave,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        height: 32,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: Cristal.vidrioSuave,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Cristal.borde),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            value: _sortBy,
                            isDense: true,
                            icon: Padding(
                              padding: EdgeInsets.only(left: 6),
                              child: Icon(
                                Icons.keyboard_arrow_down_rounded,
                                size: 16,
                                color: Cristal.textoMedio,
                              ),
                            ),
                            style: TextStyle(
                              fontFamily: 'Inter',
                              color: Cristal.texto,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'Más relevantes',
                                child: Text('Más relevantes'),
                              ),
                              DropdownMenuItem(
                                value: 'Mayor valor',
                                child: Text('Mayor valor'),
                              ),
                              DropdownMenuItem(
                                value: 'Más contratos',
                                child: Text('Más contratos'),
                              ),
                              DropdownMenuItem(
                                value: 'Nombre A-Z',
                                child: Text('Nombre A-Z'),
                              ),
                            ],
                            onChanged: (val) {
                              if (val != null) {
                                setState(() => _sortBy = val);
                                _guardarVista();
                              }
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (_isLoadingLive)
            LinearProgressIndicator(
              minHeight: 2,
              color: Cristal.acentoClaro,
              backgroundColor: Cristal.vidrioFuerte,
            )
          else
            Divider(height: 1, color: Cristal.borde),
          if (entities.isNotEmpty && !_enRanking)
            if (ColombiaEntitiesDatabase.entidadExacta(_consultaActiva)
                case final entidad?)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: ArchivoEntidadSecopI(
                  key: ValueKey(entidad.nit),
                  nit: entidad.nit,
                  nombre: entidad.name,
                ),
              ),
          if (entities.any((e) => e.nivel != null)) _buildLeyendaNiveles(),
          if (entities.isEmpty &&
              (_consultaActiva.isNotEmpty || _topContractingEntities.isEmpty))
            _accesosDirectosEntidades(),
          if (entities.isEmpty &&
              !_isLoadingLive &&
              _entidadesSecopI.isNotEmpty)
            _buildEntidadesSecopI()
          else if (entities.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 42, horizontal: 20),
              child: Column(
                children: [
                  Icon(
                    Icons.account_balance_outlined,
                    size: 40,
                    color: Cristal.textoTenue,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _isLoadingLive
                        ? 'Consultando entidades verificadas en SECOP II...'
                        : (_errorVisible ??
                              (_buscarEnCatalogo(_consultaActiva).isNotEmpty
                                  ? 'Puedes abrir la entidad desde el directorio.'
                                  : 'No se encontraron entidades en SECOP II ni en SECOP I con ese criterio.')),
                    style: TextStyle(
                      color: Cristal.texto,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (!_isLoadingLive &&
                      !_enRanking &&
                      _errorVisible == null) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Si es una entidad de régimen especial (por ejemplo, una universidad pública), puede publicar su contratación en su propio portal.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Cristal.textoSuave,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  if (!_isLoadingLive)
                    TextButton.icon(
                      onPressed: () {
                        if (_errorVisible != null) {
                          if (_enRanking) {
                            _mostrarRankingNacional();
                          } else {
                            _buscarEntidades();
                          }
                          return;
                        }
                        _searchController.clear();
                        _onSearchChanged('');
                      },
                      icon: const Icon(Icons.refresh, size: 16),
                      label: Text(
                        _errorVisible == null
                            ? 'Restaurar vista de entidades'
                            : 'Volver a consultar',
                      ),
                    ),
                ],
              ),
            )
          else
            for (var i = 0; i < entities.length; i++) ...[
              _buildEntityRowItem(entities[i]),
              if (i < entities.length - 1)
                Divider(
                  height: 1,
                  indent: 20,
                  endIndent: 20,
                  color: Cristal.borde,
                ),
            ],
        ],
      ),
    );
  }

  Widget _buildEntidadesSecopI() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          margin: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Cristal.ambarVidrio,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Cristal.ambarBorde),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Procesos publicados en SECOP I (régimen especial)',
                style: TextStyle(
                  color: Cristal.ambar,
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                ),
              ),
              SizedBox(height: 4),
              Text(
                'SECOP I reúne convocatorias y registros históricos de contratos. Abre el archivo para consultar el estado y los campos disponibles.',
                style: TextStyle(color: Cristal.ambar, fontSize: 12.5),
              ),
            ],
          ),
        ),
        for (final e in _entidadesSecopI)
          Material(
            type: MaterialType.transparency,
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 20,
                vertical: 4,
              ),
              leading: Icon(
                Icons.account_balance_outlined,
                color: Cristal.texto,
              ),
              title: Text(
                e.nombre,
                style: TextStyle(
                  color: Cristal.texto,
                  fontWeight: FontWeight.w800,
                  fontSize: 13.5,
                ),
              ),
              subtitle: Text(
                '${_formatIntWithDots(e.procesos)} procesos · '
                '${_formatMillions(e.valorEstimado / 1000000)} estimados · ${e.periodo}'
                '${e.nit.isNotEmpty ? ' · NIT ${e.nit}' : ''}',
                style: const TextStyle(fontSize: 12),
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ProcesosSecopIScreen(entidad: e),
                ),
              ),
            ),
          ),
        const SizedBox(height: 8),
      ],
    );
  }

  /// Columna derecha: Entidades más contratantes (de cualquier orden en Colombia) + Comparar entidades
  /// Ranking y comparador. [enFila]: uno al lado del otro, bajo la tabla,
  /// cuando no hay espacio para una columna aparte.
  Widget _buildRightSideColumn({bool enFila = false}) {
    final top5 = _top5Entities;

    final tarjetas = <Widget>[
      // TARJETA 1: Entidades más contratantes (Reales de SECOP II en cualquier orden)
      Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
        decoration: BoxDecoration(
          color: Cristal.vidrio,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: Cristal.ambarVidrio,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Icon(
                    Icons.star_rounded,
                    color: Cristal.ambar,
                    size: 17,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Entidades más contratantes',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Cristal.texto,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                InkWell(
                  hoverDuration: Cristal.micro,
                  onTap: () {
                    setState(() {
                      _sortBy = 'Mayor valor';
                    });
                  },
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Text(
                      'Ver todas →',
                      style: TextStyle(
                        color: Cristal.acentoClaro,
                        fontSize: 11.8,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (top5.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  _cargandoRanking
                      ? 'Consultando el ranking en SECOP II...'
                      : _consultaActiva.isNotEmpty
                      ? 'El ranking se consulta en la vista general.'
                      : 'No fue posible cargar el ranking de SECOP II.',
                  style: TextStyle(color: Cristal.textoSuave, fontSize: 12.5),
                ),
              ),
            for (var index = 0; index < top5.length; index++) ...[
              if (index > 0) Divider(height: 14, color: Cristal.borde),
              InkWell(
                hoverDuration: Cristal.micro,
                onTap: () => _openEntityProfile(top5[index]),
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Container(
                        width: 22,
                        height: 22,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: index == 0
                              ? Cristal.ambarVidrio
                              : Cristal.vidrioSuave,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '${index + 1}',
                          style: TextStyle(
                            color: Cristal.texto,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 9),
                      EntityBrandScope(
                        entityName: top5[index].name,
                        nit: top5[index].nit,
                        child: EntityEmblemWidget(
                          type: top5[index].emblemType,
                          size: 35,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              top5[index].name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Cristal.texto,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                Text(
                                  '${top5[index].contractsFormatted} contratos',
                                  style: TextStyle(
                                    color: Cristal.textoSuave,
                                    fontSize: 11.2,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Flexible(
                                  child: Text(
                                    top5[index].amountFormatted,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Cristal.texto,
                                      fontSize: 12.2,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      // TARJETA 2: Comparar entidades
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Cristal.vidrio,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Cristal.borde),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: Cristal.azulVidrio,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    Icons.compare_arrows_rounded,
                    color: Cristal.texto,
                    size: 18,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Comparar entidades',
                    style: TextStyle(
                      color: Cristal.texto,
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Cristal.ambarVidrio,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'SECOP II',
                    style: TextStyle(
                      color: Cristal.ambar,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Busca sin filtros cualquier par de entidades verificadas de SECOP II y compara su valor contratado, contratos y contratistas.',
                        style: TextStyle(
                          color: Cristal.textoMedio,
                          fontSize: 11.6,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 36,
                        child: ElevatedButton.icon(
                          onPressed: _showCompareEntitiesModal,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Cristal.acento,
                            foregroundColor: Cristal.blanco,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(20),
                            ),
                          ),
                          icon: const Icon(Icons.analytics_outlined, size: 16),
                          label: const Text(
                            'Seleccionar entidades →',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                const _EntityBarIllustration(),
              ],
            ),
          ],
        ),
      ),
    ];
    if (enFila) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: tarjetas[0]),
          const SizedBox(width: 16),
          Expanded(child: tarjetas[1]),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [tarjetas[0], const SizedBox(height: 16), tarjetas[1]],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: SingleChildScrollView(
        child: Stack(
          children: [
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 195,
              child: FotoAmbiente.cabecera(),
            ),
            LayoutBuilder(
              builder: (context, area) => Padding(
                padding: EdgeInsets.fromLTRB(
                  MediaQuery.sizeOf(context).width < 900 ? 14 : 26,
                  16,
                  MediaQuery.sizeOf(context).width < 900 ? 14 : 26,
                  28,
                ),
                // La columna del ranking y el comparador solo va al lado si
                // le deja a la tabla espacio de sobra; si no, va debajo y la
                // tabla ocupa todo el ancho.
                child: area.maxWidth < 1240
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (MediaQuery.sizeOf(context).width >= 768) ...[
                            Align(
                              alignment: Alignment.centerRight,
                              child: _buildTopRightProfileBar(),
                            ),
                            const SizedBox(height: 6),
                          ],
                          _buildHeaderLeftWithCallout(),
                          const SizedBox(height: 10),
                          _buildSearchAndFiltersCard(),
                          const SizedBox(height: 12),
                          _buildKpiSummaryRow(),
                          const SizedBox(height: 14),
                          _buildEntitiesMainTableCard(),
                          const SizedBox(height: 18),
                          _buildRightSideColumn(
                            enFila: MediaQuery.sizeOf(context).width >= 900,
                          ),
                        ],
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 69,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _buildHeaderLeftWithCallout(),
                                const SizedBox(height: 10),
                                _buildSearchAndFiltersCard(),
                                const SizedBox(height: 14),
                                _buildKpiSummaryRow(),
                                const SizedBox(height: 14),
                                _buildEntitiesMainTableCard(),
                              ],
                            ),
                          ),
                          const SizedBox(width: 20),
                          Expanded(
                            flex: 31,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: _buildTopRightProfileBar(),
                                ),
                                const SizedBox(height: 36),
                                _buildRightSideColumn(),
                              ],
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// EMBLEMAS Y ESCUDOS INSTITUCIONALES EN HD (DISEÑO FIEL A CADA ENTIDAD)
// =============================================================================

class EntityBrandScope extends InheritedWidget {
  const EntityBrandScope({
    super.key,
    required this.entityName,
    this.nit = '',
    required super.child,
  });

  final String entityName;
  final String nit;

  static EntityBrandScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<EntityBrandScope>();
  }

  @override
  bool updateShouldNotify(covariant EntityBrandScope oldWidget) =>
      oldWidget.entityName != entityName || oldWidget.nit != nit;
}

class EntityEmblemWidget extends StatelessWidget {
  const EntityEmblemWidget({
    super.key,
    required this.type,
    this.size = 42,
    this.usarLogoOriginal = true,
  });

  final EntityEmblemType type;
  final double size;

  /// Si el logo original no carga, se dibuja el emblema genérico.
  final bool usarLogoOriginal;

  static String _norm(String s) {
    return s
        .toUpperCase()
        .replaceAll('Á', 'A')
        .replaceAll('É', 'E')
        .replaceAll('Í', 'I')
        .replaceAll('Ó', 'O')
        .replaceAll('Ú', 'U')
        .replaceAll('Ü', 'U');
  }

  @override
  Widget build(BuildContext context) {
    final scope = EntityBrandScope.maybeOf(context);
    final normName = _norm(scope?.entityName ?? '');
    final nitClean = (scope?.nit ?? '').replaceAll(RegExp(r'[^0-9]'), '');

    final logo = usarLogoOriginal
        ? LogosEntidades.buscar(nombre: scope?.entityName ?? '', nit: nitClean)
        : null;
    if (logo != null) {
      return Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(size * 0.06),
        decoration: BoxDecoration(
          color: Cristal.vidrio,
          borderRadius: BorderRadius.circular(size * 0.22),
        ),
        child: Image.asset(
          logo.asset,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
          semanticLabel: 'Logo de ${scope?.entityName ?? 'la entidad'}',
          errorBuilder: (_, _, _) => EntityEmblemWidget(
            type: type,
            size: size * 0.88,
            usarLogoOriginal: false,
          ),
        ),
      );
    }

    if (RegExp(r'\bSENA\b').hasMatch(normName) ||
        normName.contains('APRENDIZAJE') ||
        nitClean.startsWith('899999034')) {
      return SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _SenaOfficialHdPainter()),
      );
    }

    if (normName.contains('ICBF') ||
        normName.contains('BIENESTAR FAMILIAR') ||
        nitClean.startsWith('899999239')) {
      return SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _IcbfOfficialHdPainter()),
      );
    }

    if (normName.contains('INVIAS') ||
        normName.contains('NACIONAL DE VIAS') ||
        nitClean.startsWith('800215807')) {
      return SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _InviasOfficialHdPainter()),
      );
    }

    if (normName.contains('AGENCIA NACIONAL DE TIERRAS') ||
        normName.endsWith(' - ANT') ||
        nitClean.startsWith('900948953')) {
      return SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _AntOfficialHdPainter()),
      );
    }

    if (normName.contains('BARRANQUILLA') || nitClean.startsWith('890102018')) {
      return SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _BarranquillaCoatOfArmsHdPainter()),
      );
    }

    if (normName.contains('CARTAGENA') || nitClean.startsWith('890480184')) {
      return SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _CartagenaCoatOfArmsHdPainter()),
      );
    }

    if (normName.contains('SANTA MARTA') || nitClean.startsWith('891780009')) {
      return SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _SantaMartaCoatOfArmsHdPainter()),
      );
    }

    if (normName.contains('VALLEDUPAR') || nitClean.startsWith('800098911')) {
      return SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _ValleduparCoatOfArmsHdPainter()),
      );
    }

    if (normName.contains('MINISTERIO') ||
        normName.contains('NACIONAL') ||
        normName.contains('POLICIA') ||
        normName.contains('FISCALIA') ||
        normName.contains('CONTRALORIA') ||
        normName.contains('PROCURADURIA') ||
        normName.contains('DIAN') ||
        normName.contains('DNP') ||
        normName.contains('DANE') ||
        normName.contains('UNGRD')) {
      return SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _ColombiaNationalEntityHdPainter(label: normName),
        ),
      );
    }

    switch (type) {
      case EntityEmblemType.alcaldiaCoatOfArms:
        return SizedBox(
          width: size,
          height: size,
          child: CustomPaint(painter: _CoatOfArmsPainter()),
        );
      case EntityEmblemType.haciendaSeal:
        return Container(
          width: size,
          height: size,
          padding: EdgeInsets.all(size * 0.08),
          decoration: BoxDecoration(
            color: Cristal.vidrio,
            shape: BoxShape.circle,
            border: Border.all(color: Cristal.acentoClaro, width: 2.2),
          ),
          child: Container(
            decoration: BoxDecoration(
              color: Cristal.acento,
              shape: BoxShape.circle,
              border: Border.all(color: Cristal.acentoBorde, width: 1.4),
            ),
            child: Icon(
              Icons.account_balance_rounded,
              color: const Color(0xFFFDE68A),
              size: size * 0.42,
            ),
          ),
        );
      case EntityEmblemType.saludHeartEcg:
        return Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: Cristal.acento,
            shape: BoxShape.circle,
          ),
          child: Center(
            child: Icon(
              Icons.monitor_heart_rounded,
              color: Cristal.blanco,
              size: size * 0.56,
            ),
          ),
        );
      case EntityEmblemType.obrasHardHat:
        return SizedBox(
          width: size,
          height: size,
          child: CustomPaint(painter: _InviasOfficialHdPainter()),
        );
      case EntityEmblemType.educacionShield:
        return SizedBox(
          width: size,
          height: size,
          child: CustomPaint(painter: _NavyGoldShieldPainter()),
        );
      case EntityEmblemType.deporteGreenLeaf:
        return SizedBox(
          width: size,
          height: size,
          child: CustomPaint(painter: _AntOfficialHdPainter()),
        );
      case EntityEmblemType.culturaMasks:
        return Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: Cristal.azulVidrio,
            shape: BoxShape.circle,
          ),
          child: Center(
            child: Icon(
              Icons.theater_comedy_rounded,
              color: Cristal.texto,
              size: size * 0.58,
            ),
          ),
        );
      case EntityEmblemType.serviciosWaterDrop:
        return Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: Cristal.azulVidrio,
            shape: BoxShape.circle,
          ),
          child: Center(
            child: Icon(
              Icons.water_drop_rounded,
              color: const Color(0xFF38BDF8),
              size: size * 0.56,
            ),
          ),
        );
    }
  }
}

/// Logo institucional HD del SENA (triada geométrica naranja/verde oficial + tipografía SENA)
class _SenaOfficialHdPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final center = Offset(w / 2, h / 2);

    canvas.drawCircle(center, w / 2, Paint()..color = const Color(0xFFFFFBF5));
    canvas.drawCircle(
      center,
      (w / 2) - 1.2,
      Paint()
        ..color = const Color(0xFFEA580C)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.045,
    );

    const senaOrange = Color(0xFFFF671F);
    const senaGreen = Color(0xFF00843D);

    // Punto superior (cabeza del isotipo SENA)
    canvas.drawCircle(
      Offset(w * 0.50, h * 0.21),
      w * 0.075,
      Paint()..color = senaOrange,
    );

    // Tres brazos geométricos del isotipo SENA con apertura central
    final leftWing = Path()
      ..moveTo(w * 0.46, h * 0.30)
      ..lineTo(w * 0.20, h * 0.30)
      ..lineTo(w * 0.33, h * 0.43)
      ..lineTo(w * 0.24, h * 0.64)
      ..lineTo(w * 0.46, h * 0.47)
      ..close();
    canvas.drawPath(leftWing, Paint()..color = senaOrange);

    final rightWing = Path()
      ..moveTo(w * 0.54, h * 0.30)
      ..lineTo(w * 0.80, h * 0.30)
      ..lineTo(w * 0.67, h * 0.43)
      ..lineTo(w * 0.76, h * 0.64)
      ..lineTo(w * 0.54, h * 0.47)
      ..close();
    canvas.drawPath(rightWing, Paint()..color = senaOrange);

    final bottomTriangle = Path()
      ..moveTo(w * 0.50, h * 0.51)
      ..lineTo(w * 0.31, h * 0.67)
      ..lineTo(w * 0.69, h * 0.67)
      ..close();
    canvas.drawPath(bottomTriangle, Paint()..color = senaGreen);

    // Sigla SENA en la base
    final tp = TextPainter(
      text: TextSpan(
        text: 'SENA',
        style: TextStyle(
          color: senaGreen,
          fontSize: w * 0.19,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.6,
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset((w - tp.width) / 2, h * 0.71));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Logo institucional HD del ICBF (Bienestar Familiar: arco protector verde y figuras familiares)
class _IcbfOfficialHdPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final center = Offset(w / 2, h / 2);

    canvas.drawCircle(center, w / 2, Paint()..color = const Color(0xFFF0FDF4));
    canvas.drawCircle(
      center,
      (w / 2) - 1.2,
      Paint()
        ..color = const Color(0xFF16A34A)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.045,
    );

    // Techo / arco de hogar verde institucional
    final roof = Path()
      ..moveTo(w * 0.22, h * 0.42)
      ..quadraticBezierTo(w * 0.50, h * 0.14, w * 0.78, h * 0.42);
    canvas.drawPath(
      roof,
      Paint()
        ..color = const Color(0xFF009640)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.085
        ..strokeCap = StrokeCap.round,
    );

    // Dos figuras humanas cálidas (rojo/naranja y verde)
    canvas.drawCircle(
      Offset(w * 0.39, h * 0.41),
      w * 0.065,
      Paint()..color = const Color(0xFFE11D48),
    );
    canvas.drawCircle(
      Offset(w * 0.61, h * 0.43),
      w * 0.058,
      Paint()..color = const Color(0xFFF59E0B),
    );

    final bodyLeft = Path()
      ..moveTo(w * 0.28, h * 0.64)
      ..quadraticBezierTo(w * 0.39, h * 0.48, w * 0.50, h * 0.64)
      ..close();
    canvas.drawPath(bodyLeft, Paint()..color = const Color(0xFF009640));

    final bodyRight = Path()
      ..moveTo(w * 0.49, h * 0.64)
      ..quadraticBezierTo(w * 0.61, h * 0.50, w * 0.72, h * 0.64)
      ..close();
    canvas.drawPath(bodyRight, Paint()..color = const Color(0xFFE11D48));

    final tp = TextPainter(
      text: TextSpan(
        text: 'ICBF',
        style: TextStyle(
          color: const Color(0xFF065F46),
          fontSize: w * 0.185,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.6,
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset((w - tp.width) / 2, h * 0.70));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Logo institucional HD del INVÍAS (perspectiva vial naranja/azul oscuro + sigla INVÍAS)
class _InviasOfficialHdPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final center = Offset(w / 2, h / 2);

    canvas.drawCircle(center, w / 2, Paint()..color = const Color(0xFFFFF7ED));
    canvas.drawCircle(
      center,
      (w / 2) - 1.2,
      Paint()
        ..color = const Color(0xFFEA580C)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.045,
    );

    // Sol / horizonte naranja
    canvas.drawArc(
      Rect.fromLTWH(w * 0.24, h * 0.18, w * 0.52, h * 0.42),
      math.pi,
      math.pi,
      true,
      Paint()..color = const Color(0xFFF97316),
    );

    // Vía en perspectiva azul oscuro con línea central blanca/amarilla
    final road = Path()
      ..moveTo(w * 0.44, h * 0.34)
      ..lineTo(w * 0.56, h * 0.34)
      ..lineTo(w * 0.76, h * 0.66)
      ..lineTo(w * 0.24, h * 0.66)
      ..close();
    canvas.drawPath(road, Paint()..color = const Color(0xFF1A2B4C));

    canvas.drawLine(
      Offset(w * 0.50, h * 0.37),
      Offset(w * 0.50, h * 0.64),
      Paint()
        ..color = const Color(0xFFFACC15)
        ..strokeWidth = w * 0.038
        ..strokeCap = StrokeCap.round,
    );

    final tp = TextPainter(
      text: TextSpan(
        text: 'INVÍAS',
        style: TextStyle(
          color: const Color(0xFF1A2B4C),
          fontSize: w * 0.16,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.3,
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset((w - tp.width) / 2, h * 0.71));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Logo institucional HD de la Agencia Nacional de Tierras - ANT
class _AntOfficialHdPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final center = Offset(w / 2, h / 2);

    canvas.drawCircle(center, w / 2, Paint()..color = const Color(0xFFF0FDF4));
    canvas.drawCircle(
      center,
      (w / 2) - 1.2,
      Paint()
        ..color = const Color(0xFF15803D)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.045,
    );

    // Sol dorado
    canvas.drawCircle(
      Offset(w * 0.50, h * 0.31),
      w * 0.12,
      Paint()..color = const Color(0xFFFBBF24),
    );

    // Surcos de tierra verdes
    final hillLeft = Path()
      ..moveTo(w * 0.18, h * 0.58)
      ..quadraticBezierTo(w * 0.38, h * 0.38, w * 0.62, h * 0.64)
      ..lineTo(w * 0.18, h * 0.64)
      ..close();
    canvas.drawPath(hillLeft, Paint()..color = const Color(0xFF16A34A));

    final hillRight = Path()
      ..moveTo(w * 0.36, h * 0.64)
      ..quadraticBezierTo(w * 0.62, h * 0.40, w * 0.82, h * 0.64)
      ..close();
    canvas.drawPath(hillRight, Paint()..color = const Color(0xFF15803D));

    final tp = TextPainter(
      text: TextSpan(
        text: 'ANT',
        style: TextStyle(
          color: const Color(0xFF14532D),
          fontSize: w * 0.19,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.7,
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset((w - tp.width) / 2, h * 0.70));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Escudo heráldico HD de Barranquilla (bandera cuadrilonga verde, roja y amarilla con estrella de 8 puntas)
class _BarranquillaCoatOfArmsHdPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final center = Offset(w / 2, h / 2);

    canvas.drawCircle(center, w / 2, Paint()..color = const Color(0xFFFFFBEB));

    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.16, h * 0.20, w * 0.68, h * 0.60),
      Radius.circular(w * 0.08),
    );
    canvas.drawRRect(rect, Paint()..color = const Color(0xFF15803D));

    final midRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.25, h * 0.29, w * 0.50, h * 0.42),
      Radius.circular(w * 0.05),
    );
    canvas.drawRRect(midRect, Paint()..color = const Color(0xFFDC2626));

    final innerRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.34, h * 0.37, w * 0.32, h * 0.26),
      Radius.circular(w * 0.03),
    );
    canvas.drawRRect(innerRect, Paint()..color = const Color(0xFFFACC15));

    // Estrella blanca central
    canvas.drawCircle(center, w * 0.08, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Escudo heráldico HD de Cartagena de Indias
class _CartagenaCoatOfArmsHdPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final center = Offset(w / 2, h / 2);

    canvas.drawCircle(center, w / 2, Paint()..color = const Color(0xFFFFFBEB));

    final shield = Path()
      ..moveTo(w * 0.22, h * 0.22)
      ..lineTo(w * 0.78, h * 0.22)
      ..lineTo(w * 0.78, h * 0.54)
      ..quadraticBezierTo(w * 0.78, h * 0.78, w * 0.50, h * 0.88)
      ..quadraticBezierTo(w * 0.22, h * 0.78, w * 0.22, h * 0.54)
      ..close();

    canvas.drawPath(shield, Paint()..color = const Color(0xFFFEF3C7));
    canvas.drawPath(
      shield,
      Paint()
        ..color = const Color(0xFFD97706)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.05,
    );

    // Cruz colonial e insignia verde/roja/amarilla
    canvas.drawLine(
      Offset(w * 0.50, h * 0.30),
      Offset(w * 0.50, h * 0.75),
      Paint()
        ..color = const Color(0xFFB45309)
        ..strokeWidth = w * 0.07
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      Offset(w * 0.33, h * 0.45),
      Offset(w * 0.67, h * 0.45),
      Paint()
        ..color = const Color(0xFF15803D)
        ..strokeWidth = w * 0.065
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Escudo heráldico HD de Santa Marta (azul celeste y blanco con torre dorada)
class _SantaMartaCoatOfArmsHdPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final shield = Path()
      ..moveTo(w * 0.22, h * 0.18)
      ..lineTo(w * 0.78, h * 0.18)
      ..lineTo(w * 0.78, h * 0.54)
      ..quadraticBezierTo(w * 0.78, h * 0.79, w * 0.50, h * 0.89)
      ..quadraticBezierTo(w * 0.22, h * 0.79, w * 0.22, h * 0.54)
      ..close();

    canvas.save();
    canvas.clipPath(shield);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, h * 0.53),
      Paint()..color = const Color(0xFF0284C7),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, h * 0.53, w, h * 0.47),
      Paint()..color = Colors.white,
    );
    // Torre dorada central
    canvas.drawRect(
      Rect.fromLTWH(w * 0.41, h * 0.34, w * 0.18, h * 0.34),
      Paint()..color = const Color(0xFFF59E0B),
    );
    canvas.restore();

    canvas.drawPath(
      shield,
      Paint()
        ..color = const Color(0xFF0369A1)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.05,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Escudo heráldico HD de Valledupar (azul, blanco y rojo con corona mural dorada)
class _ValleduparCoatOfArmsHdPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final shield = Path()
      ..moveTo(w * 0.22, h * 0.22)
      ..lineTo(w * 0.78, h * 0.22)
      ..lineTo(w * 0.78, h * 0.54)
      ..quadraticBezierTo(w * 0.78, h * 0.79, w * 0.50, h * 0.89)
      ..quadraticBezierTo(w * 0.22, h * 0.79, w * 0.22, h * 0.54)
      ..close();

    canvas.save();
    canvas.clipPath(shield);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, h * 0.44),
      Paint()..color = const Color(0xFF1D4ED8),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, h * 0.44, w, h * 0.18),
      Paint()..color = Colors.white,
    );
    canvas.drawRect(
      Rect.fromLTWH(0, h * 0.62, w, h * 0.38),
      Paint()..color = const Color(0xFFDC2626),
    );
    canvas.restore();

    canvas.drawPath(
      shield,
      Paint()
        ..color = const Color(0xFFD97706)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.05,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Escudo institucional HD de Entidades del Orden Nacional (Tricolor República de Colombia)
class _ColombiaNationalEntityHdPainter extends CustomPainter {
  _ColombiaNationalEntityHdPainter({required this.label});

  final String label;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final center = Offset(w / 2, h / 2);

    canvas.drawCircle(center, w / 2, Paint()..color = const Color(0xFFF8FAFC));

    final shield = Path()
      ..moveTo(w * 0.22, h * 0.18)
      ..lineTo(w * 0.78, h * 0.18)
      ..lineTo(w * 0.78, h * 0.54)
      ..quadraticBezierTo(w * 0.78, h * 0.79, w * 0.50, h * 0.89)
      ..quadraticBezierTo(w * 0.22, h * 0.79, w * 0.22, h * 0.54)
      ..close();

    canvas.save();
    canvas.clipPath(shield);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, h * 0.50),
      Paint()..color = const Color(0xFFFACC15),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, h * 0.50, w, h * 0.20),
      Paint()..color = const Color(0xFF1D4ED8),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, h * 0.70, w, h * 0.30),
      Paint()..color = const Color(0xFFDC2626),
    );
    canvas.restore();

    canvas.drawPath(
      shield,
      Paint()
        ..color = const Color(0xFF1A2B4C)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.05,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _CoatOfArmsPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final bgPaint = Paint()..color = const Color(0xFFFFFBEB);
    canvas.drawCircle(Offset(w / 2, h / 2), w / 2, bgPaint);

    final laurelPaint = Paint()
      ..color = const Color(0xFF16A34A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.08
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromLTWH(w * 0.14, h * 0.18, w * 0.72, h * 0.68),
      0.3,
      math.pi - 0.6,
      false,
      laurelPaint,
    );

    final crownPaint = Paint()..color = const Color(0xFFF59E0B);
    final crownPath = Path()
      ..moveTo(w * 0.28, h * 0.26)
      ..lineTo(w * 0.24, h * 0.13)
      ..lineTo(w * 0.38, h * 0.20)
      ..lineTo(w * 0.50, h * 0.10)
      ..lineTo(w * 0.62, h * 0.20)
      ..lineTo(w * 0.76, h * 0.13)
      ..lineTo(w * 0.72, h * 0.26)
      ..close();
    canvas.drawPath(crownPath, crownPaint);

    final leftShield = Path()
      ..moveTo(w * 0.50, h * 0.27)
      ..lineTo(w * 0.27, h * 0.27)
      ..lineTo(w * 0.27, h * 0.55)
      ..quadraticBezierTo(w * 0.27, h * 0.76, w * 0.50, h * 0.84)
      ..close();
    canvas.drawPath(leftShield, Paint()..color = const Color(0xFFDC2626));

    final rightShield = Path()
      ..moveTo(w * 0.50, h * 0.27)
      ..lineTo(w * 0.73, h * 0.27)
      ..lineTo(w * 0.73, h * 0.55)
      ..quadraticBezierTo(w * 0.73, h * 0.76, w * 0.50, h * 0.84)
      ..close();
    canvas.drawPath(rightShield, Paint()..color = const Color(0xFFFBBF24));

    final blueBand = Path()
      ..moveTo(w * 0.50, h * 0.52)
      ..lineTo(w * 0.73, h * 0.52)
      ..lineTo(w * 0.70, h * 0.67)
      ..lineTo(w * 0.50, h * 0.67)
      ..close();
    canvas.drawPath(blueBand, Paint()..color = const Color(0xFF1D4ED8));

    final fullShield = Path()
      ..moveTo(w * 0.27, h * 0.27)
      ..lineTo(w * 0.73, h * 0.27)
      ..lineTo(w * 0.73, h * 0.55)
      ..quadraticBezierTo(w * 0.73, h * 0.76, w * 0.50, h * 0.84)
      ..quadraticBezierTo(w * 0.27, h * 0.76, w * 0.27, h * 0.55)
      ..close();
    canvas.drawPath(
      fullShield,
      Paint()
        ..color = const Color(0xFFD97706)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _NavyGoldShieldPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final shield = Path()
      ..moveTo(w * 0.20, h * 0.14)
      ..lineTo(w * 0.80, h * 0.14)
      ..lineTo(w * 0.80, h * 0.54)
      ..quadraticBezierTo(w * 0.80, h * 0.79, w * 0.50, h * 0.90)
      ..quadraticBezierTo(w * 0.20, h * 0.79, w * 0.20, h * 0.54)
      ..close();

    canvas.drawPath(shield, Paint()..color = const Color(0xFF1A2B4C));
    canvas.drawPath(
      shield,
      Paint()
        ..color = const Color(0xFFF59E0B)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    final goldPaint = Paint()
      ..color = const Color(0xFFFBBF24)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(
      Offset(w * 0.50, h * 0.26),
      Offset(w * 0.50, h * 0.74),
      goldPaint,
    );
    canvas.drawCircle(Offset(w * 0.50, h * 0.44), w * 0.13, goldPaint);
    canvas.drawLine(
      Offset(w * 0.35, h * 0.34),
      Offset(w * 0.65, h * 0.34),
      goldPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _YellowSwooshPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFFACC15)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;

    final path = Path()
      ..moveTo(2, size.height * 0.75)
      ..quadraticBezierTo(
        size.width * 0.5,
        0,
        size.width - 2,
        size.height * 0.65,
      );
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// =============================================================================
// ILUSTRACIONES (SE PRESERVAN CLASES CONST PARA HOT RELOAD SEGURO)
// =============================================================================

// ignore: unused_element
class _EntityNetworkIllustration extends StatelessWidget {
  const _EntityNetworkIllustration();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 112,
      height: 112,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: const Size(112, 112),
            painter: _NetworkOrbitLinesPainter(),
          ),
          Container(
            width: 38,
            height: 38,
            decoration: const BoxDecoration(
              color: Color(0xFFFACC15),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.account_balance_rounded,
              color: Cristal.tinta,
              size: 20,
            ),
          ),
        ],
      ),
    );
  }
}

class _NetworkOrbitLinesPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final orbitPaint = Paint()
      ..color = Cristal.bordeFuerte
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawCircle(center, 37, orbitPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _EntityBarIllustration extends StatelessWidget {
  const _EntityBarIllustration();

  @override
  Widget build(BuildContext context) {
    const heights = [24.0, 38.0, 50.0, 62.0];
    const colors = [
      Color(0xFFDBEAFE),
      Color(0xFFBFDBFE),
      Color(0xFFFDE68A),
      Color(0xFFFACC15),
    ];

    return SizedBox(
      width: 96,
      height: 68,
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: List.generate(
              4,
              (_) => Container(height: 1, color: Cristal.vidrioSuave),
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              for (var i = 0; i < heights.length; i++)
                Container(
                  width: 14,
                  height: heights[i],
                  decoration: BoxDecoration(
                    color: colors[i],
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(4),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// MODAL FUNCIONAL DE COMPARAR ENTIDADES (SOLO ENTIDADES VERIFICABLES SECOP II)
// =============================================================================

class _CompareEntitiesUnfilteredDialog extends StatefulWidget {
  const _CompareEntitiesUnfilteredDialog({
    required this.initialEntityA,
    required this.initialEntityB,
    required this.searchSeedEntities,
    required this.fetchLiveSearchBundle,
    required this.onOpenProfile,
    this.ensureCatalogReady,
    this.getCatalog,
  });

  final EntitySummaryRecord initialEntityA;
  final EntitySummaryRecord initialEntityB;
  final List<EntitySummaryRecord> Function(String query) searchSeedEntities;
  final Future<_CachedEntitiesBundle?> Function(String query)
  fetchLiveSearchBundle;
  final void Function(EntitySummaryRecord entity) onOpenProfile;
  // Campos preservados para compatibilidad con Hot Reload en la VM de Dart
  final Future<void> Function()? ensureCatalogReady;
  final List<EntitySummaryRecord>? Function()? getCatalog;

  @override
  State<_CompareEntitiesUnfilteredDialog> createState() =>
      _CompareEntitiesUnfilteredDialogState();
}

class _CompareEntitiesUnfilteredDialogState
    extends State<_CompareEntitiesUnfilteredDialog> {
  late EntitySummaryRecord _entityA;
  late EntitySummaryRecord _entityB;

  final TextEditingController _searchCtrlA = TextEditingController();
  final TextEditingController _searchCtrlB = TextEditingController();

  List<EntitySummaryRecord> _suggestionsA = [];
  List<EntitySummaryRecord> _suggestionsB = [];
  bool _loadingLiveA = false;
  bool _loadingLiveB = false;
  Timer? _debounceA;
  Timer? _debounceB;

  @override
  void initState() {
    super.initState();
    _entityA = widget.initialEntityA;
    _entityB = widget.initialEntityB;
  }

  @override
  void dispose() {
    _debounceA?.cancel();
    _debounceB?.cancel();
    _searchCtrlA.dispose();
    _searchCtrlB.dispose();
    super.dispose();
  }

  static String _formatIntWithDots(int n) {
    return n.toString().replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (Match m) => '${m[1]}.',
    );
  }

  void _onSearchQuerySlotA(String text) {
    _debounceA?.cancel();
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _suggestionsA = [];
        _loadingLiveA = false;
      });
      return;
    }

    final local = widget.searchSeedEntities(trimmed);
    setState(() {
      _suggestionsA = local.take(6).toList();
      _loadingLiveA = true;
    });

    _debounceA = Timer(Duration.zero, () async {
      final bundle = await widget.fetchLiveSearchBundle(trimmed);
      if (!mounted || _searchCtrlA.text.trim() != trimmed) return;
      setState(() {
        if (bundle != null && bundle.entities.isNotEmpty) {
          _suggestionsA = bundle.entities.take(8).toList();
        }
        _loadingLiveA = false;
      });
    });
  }

  void _onSearchQuerySlotB(String text) {
    _debounceB?.cancel();
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _suggestionsB = [];
        _loadingLiveB = false;
      });
      return;
    }

    final local = widget.searchSeedEntities(trimmed);
    setState(() {
      _suggestionsB = local.take(6).toList();
      _loadingLiveB = true;
    });

    _debounceB = Timer(Duration.zero, () async {
      final bundle = await widget.fetchLiveSearchBundle(trimmed);
      if (!mounted || _searchCtrlB.text.trim() != trimmed) return;
      setState(() {
        if (bundle != null && bundle.entities.isNotEmpty) {
          _suggestionsB = bundle.entities.take(8).toList();
        }
        _loadingLiveB = false;
      });
    });
  }

  Widget _buildEntitySelectorColumn({
    required String slotLabel,
    required Color accentColor,
    required Color softBgColor,
    required EntitySummaryRecord selectedEntity,
    required TextEditingController controller,
    required List<EntitySummaryRecord> suggestions,
    required bool isLoading,
    required ValueChanged<String> onQueryChanged,
    required ValueChanged<EntitySummaryRecord> onSelectEntity,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: softBgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accentColor.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: accentColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 7),
              Text(
                slotLabel,
                style: TextStyle(
                  color: accentColor,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Cristal.vidrio,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: Cristal.borde),
            ),
            child: Row(
              children: [
                EntityBrandScope(
                  entityName: selectedEntity.name,
                  nit: selectedEntity.nit,
                  child: EntityEmblemWidget(
                    type: selectedEntity.emblemType,
                    size: 38,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        selectedEntity.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Cristal.texto,
                          fontSize: 12.8,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${selectedEntity.location} · NIT ${selectedEntity.nit}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Cristal.textoSuave,
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 9),
          SizedBox(
            height: 36,
            child: CampoBusqueda(
              controller: controller,
              // Se consulta al presionar Enter, no mientras se escribe.
              onChanged: (valor) {
                if (valor.trim().isEmpty) onQueryChanged('');
              },
              onSubmitted: onQueryChanged,
              textInputAction: TextInputAction.search,
              style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.w600),
              decoration: InputDecoration(
                hintText: 'Escribe otra entidad y presiona Enter (ej. SENA, Santa Marta...)',
                hintStyle: TextStyle(
                  color: CampoBusqueda.tinta,
                  fontSize: 11.5,
                ),
                prefixIcon: const Icon(Icons.search_rounded, size: 17),
                suffixIcon: isLoading
                    ? const Padding(
                        padding: EdgeInsets.all(10),
                        child: SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : (controller.text.isNotEmpty
                          ? IconButton(
                              padding: EdgeInsets.zero,
                              onPressed: () {
                                controller.clear();
                                onQueryChanged('');
                              },
                              icon: const Icon(Icons.close, size: 15),
                            )
                          : null),
                filled: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 0,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(9),
                  borderSide: BorderSide(color: Cristal.bordeFuerte),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(9),
                  borderSide: BorderSide(color: Cristal.bordeFuerte),
                ),
              ),
            ),
          ),
          if (suggestions.isNotEmpty) ...[
            const SizedBox(height: 6),
            Container(
              constraints: const BoxConstraints(maxHeight: 150),
              decoration: BoxDecoration(
                color: Cristal.vidrio,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Cristal.bordeFuerte),
              ),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: suggestions.length,
                separatorBuilder: (_, _) =>
                    Divider(height: 1, color: Cristal.borde),
                itemBuilder: (context, idx) {
                  final item = suggestions[idx];
                  return InkWell(
                    hoverDuration: Cristal.micro,
                    onTap: () {
                      controller.clear();
                      onSelectEntity(item);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          EntityBrandScope(
                            entityName: item.name,
                            nit: item.nit,
                            child: EntityEmblemWidget(
                              type: item.emblemType,
                              size: 26,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Cristal.texto,
                                    fontSize: 11.8,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  '${item.location} · ${item.amountFormatted}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Cristal.textoSuave,
                                    fontSize: 10.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildComparisonMetricCard({
    required String title,
    required IconData icon,
    required String valueA,
    required String valueB,
    required double ratioA,
    required double ratioB,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Cristal.vidrioSuave,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: Cristal.borde),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: Cristal.texto),
              const SizedBox(width: 7),
              Text(
                title,
                style: TextStyle(
                  color: Cristal.texto,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              SizedBox(
                width: 135,
                child: Text(
                  _entityA.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Cristal.textoMedio,
                    fontSize: 11.2,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: ratioA.clamp(0.06, 1.0),
                    minHeight: 10,
                    backgroundColor: Cristal.vidrioFuerte,
                    color: Cristal.acentoClaro,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 110,
                child: Text(
                  valueA,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    color: Cristal.acentoClaro,
                    fontSize: 12.2,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              SizedBox(
                width: 135,
                child: Text(
                  _entityB.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Cristal.textoMedio,
                    fontSize: 11.2,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: ratioB.clamp(0.06, 1.0),
                    minHeight: 10,
                    backgroundColor: Cristal.vidrioFuerte,
                    color: Cristal.ambar,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 110,
                child: Text(
                  valueB,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    color: Cristal.ambar,
                    fontSize: 12.2,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final maxAmount = math.max(
      _entityA.amountMillions,
      _entityB.amountMillions,
    );
    final maxContracts = math.max(
      _entityA.contractsCount,
      _entityB.contractsCount,
    );
    final maxContractors = math.max(
      _entityA.uniqueContractors,
      _entityB.uniqueContractors,
    );

    final avgA = _entityA.contractsCount > 0
        ? (_entityA.amountMillions / _entityA.contractsCount)
        : 0.0;
    final avgB = _entityB.contractsCount > 0
        ? (_entityB.amountMillions / _entityB.contractsCount)
        : 0.0;
    final maxAvg = math.max(avgA, avgB);

    return Dialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: Cristal.bordeFuerte),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760, maxHeight: 680),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: Cristal.azulVidrio,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.compare_arrows_rounded,
                      color: Cristal.texto,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Comparador nacional y territorial de entidades (SECOP II)',
                          style: TextStyle(
                            color: Cristal.texto,
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Busca cualquier entidad verificada en SECOP II sin filtros y compara sus indicadores reales.',
                          style: TextStyle(
                            color: Cristal.textoSuave,
                            fontSize: 12.2,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: _buildEntitySelectorColumn(
                              slotLabel: 'ENTIDAD 1',
                              accentColor: Cristal.acentoClaro,
                              softBgColor: Cristal.azulVidrio,
                              selectedEntity: _entityA,
                              controller: _searchCtrlA,
                              suggestions: _suggestionsA,
                              isLoading: _loadingLiveA,
                              onQueryChanged: _onSearchQuerySlotA,
                              onSelectEntity: (entity) {
                                setState(() {
                                  _entityA = entity;
                                  _suggestionsA = [];
                                });
                              },
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: _buildEntitySelectorColumn(
                              slotLabel: 'ENTIDAD 2',
                              accentColor: Cristal.ambar,
                              softBgColor: Cristal.ambarVidrio,
                              selectedEntity: _entityB,
                              controller: _searchCtrlB,
                              suggestions: _suggestionsB,
                              isLoading: _loadingLiveB,
                              onQueryChanged: _onSearchQuerySlotB,
                              onSelectEntity: (entity) {
                                setState(() {
                                  _entityB = entity;
                                  _suggestionsB = [];
                                });
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      _buildComparisonMetricCard(
                        title: 'Valor total contratado en SECOP II',
                        icon: Icons.monetization_on_outlined,
                        valueA: _entityA.amountFormatted,
                        valueB: _entityB.amountFormatted,
                        ratioA: maxAmount > 0
                            ? _entityA.amountMillions / maxAmount
                            : 0.5,
                        ratioB: maxAmount > 0
                            ? _entityB.amountMillions / maxAmount
                            : 0.5,
                      ),
                      _buildComparisonMetricCard(
                        title: 'Total de contratos suscritos',
                        icon: Icons.description_outlined,
                        valueA: '${_entityA.contractsFormatted} cont.',
                        valueB: '${_entityB.contractsFormatted} cont.',
                        ratioA: maxContracts > 0
                            ? _entityA.contractsCount / maxContracts
                            : 0.5,
                        ratioB: maxContracts > 0
                            ? _entityB.contractsCount / maxContracts
                            : 0.5,
                      ),
                      _buildComparisonMetricCard(
                        title: 'Contratistas únicos adjudicados',
                        icon: Icons.people_outline_rounded,
                        valueA: _entityA.contratistasConfirmados
                            ? '${_formatIntWithDots(_entityA.uniqueContractors)} prov.'
                            : '—',
                        valueB: _entityB.contratistasConfirmados
                            ? '${_formatIntWithDots(_entityB.uniqueContractors)} prov.'
                            : '—',
                        ratioA: maxContractors > 0
                            ? _entityA.uniqueContractors / maxContractors
                            : 0.5,
                        ratioB: maxContractors > 0
                            ? _entityB.uniqueContractors / maxContractors
                            : 0.5,
                      ),
                      _buildComparisonMetricCard(
                        title: 'Valor promedio por contrato',
                        icon: Icons.calculate_outlined,
                        valueA: '\$ ${avgA.toStringAsFixed(1)} M',
                        valueB: '\$ ${avgB.toStringAsFixed(1)} M',
                        ratioA: maxAvg > 0 ? avgA / maxAvg : 0.5,
                        ratioB: maxAvg > 0 ? avgB / maxAvg : 0.5,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  ElevatedButton(
                    onPressed: () => Navigator.pop(context),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Cristal.acento,
                      foregroundColor: Cristal.blanco,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 22,
                        vertical: 10,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                    child: const Text(
                      'Cerrar',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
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

/// Etiqueta "Principal" o "Regional" de una entidad con regionales.
class _EtiquetaNivel extends StatelessWidget {
  const _EtiquetaNivel({required this.nivel});

  final NivelEntidad nivel;

  @override
  Widget build(BuildContext context) {
    final principal = nivel == NivelEntidad.principal;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: principal ? Cristal.doradoVidrio : Cristal.acentoVidrio,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: principal ? Cristal.doradoBorde : Cristal.acentoBorde,
        ),
      ),
      child: Text(
        principal ? 'Principal' : 'Regional',
        style: TextStyle(
          color: principal ? Cristal.dorado : Cristal.acentoClaro,
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}
