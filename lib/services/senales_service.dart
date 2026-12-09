import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../utils/nit.dart';

/// Señal de control guardada por la revisión diaria (`generarSenales`).
class SenalDetectada {
  const SenalDetectada({
    required this.id,
    required this.regla,
    required this.entidad,
    required this.nitEntidad,
    required this.departamento,
    required this.ciudad,
    required this.contratista,
    required this.documentoContratista,
    required this.referencia,
    required this.objeto,
    required this.modalidad,
    required this.valor,
    required this.fechaFirma,
    required this.detalle,
    required this.contrato,
    required this.contratos,
  });

  final String id;
  final String regla;
  final String entidad;
  final String nitEntidad;
  final String departamento;
  final String ciudad;
  final String contratista;
  final String documentoContratista;
  final String referencia;
  final String objeto;
  final String modalidad;
  final num valor;
  final DateTime? fechaFirma;
  final Map<String, dynamic> detalle;

  /// Fila del contrato para abrir su detalle.
  final Map<String, dynamic>? contrato;

  /// Día de firma (fecha de calendario en UTC, sin corrimiento de zona).
  DateTime? get diaFirma {
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})')
        .firstMatch('${contrato?['fecha_de_firma'] ?? ''}');
    if (m != null) {
      return DateTime.utc(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
    }
    final f = fechaFirma?.toUtc();
    return f == null ? null : DateTime.utc(f.year, f.month, f.day);
  }

  /// Contratos del grupo (posible fraccionamiento).
  final List<Map<String, dynamic>> contratos;

  static Map<String, dynamic> _mapa(Object? v) => v is Map
      ? v.map((k, valor) => MapEntry(k.toString(), valor))
      : <String, dynamic>{};

  factory SenalDetectada.desdeMapa(String id, Map<String, dynamic> d) {
    String texto(String k) => (d[k] ?? '').toString();
    final firma = d['fechaFirma'];
    final lista = d['contratos'];
    return SenalDetectada(
      id: id,
      regla: texto('regla'),
      entidad: texto('entidad'),
      nitEntidad: texto('nitEntidad'),
      departamento: texto('departamento'),
      ciudad: texto('ciudad'),
      contratista: texto('contratista'),
      documentoContratista: texto('documentoContratista'),
      referencia: texto('referencia'),
      objeto: texto('objeto'),
      modalidad: texto('modalidad'),
      valor: d['valor'] is num ? d['valor'] as num : 0,
      fechaFirma: firma is Timestamp
          ? firma.toDate()
          : firma is DateTime
          ? firma
          : null,
      detalle: _mapa(d['detalle']),
      contrato: d['contrato'] is Map ? _mapa(d['contrato']) : null,
      contratos: lista is List
          ? [
              for (final c in lista)
                if (c is Map) _mapa(c),
            ]
          : const [],
    );
  }
}

class PaginaSenales {
  const PaginaSenales(this.senales, this.ultimo, {required this.hayMas});

  final List<SenalDetectada> senales;
  final DocumentSnapshot<Map<String, dynamic>>? ultimo;
  final bool hayMas;
}

/// Lee las señales de control que genera la función diaria.
class SenalesService {
  static const tamanoPagina = 24;

  /// Señales fijas para pruebas y capturas (sin Firestore).
  @visibleForTesting
  static List<SenalDetectada>? fijas;
  @visibleForTesting
  static DateTime? revisionFija;

  static CollectionReference<Map<String, dynamic>> get _coleccion =>
      FirebaseFirestore.instance.collection('senales');

  /// Señales más recientes por fecha de firma, filtradas por departamento,
  /// tipo de señal o entidad (los índices compuestos están en
  /// `firestore.indexes.json`).
  static Future<PaginaSenales> pagina({
    String? departamento,
    String? regla,
    String? nitEntidad,
    int? anio,
    DocumentSnapshot<Map<String, dynamic>>? despues,
    int limite = tamanoPagina,
  }) async {
    final nits = nitEntidad == null ? null : _variantesNitEntidad(nitEntidad);
    if (nits?.isEmpty ?? false) {
      return const PaginaSenales([], null, hayMas: false);
    }
    final prueba = fijas;
    if (prueba != null) {
      final filtradas = prueba
          .where(
            (s) =>
                (departamento == null || s.departamento == departamento) &&
                (regla == null || s.regla == regla) &&
                (nits == null || nits.contains(s.nitEntidad)) &&
                (anio == null || s.diaFirma?.year == anio),
          )
          .toList();
      return PaginaSenales(filtradas, null, hayMas: false);
    }
    Query<Map<String, dynamic>> q = _coleccion;
    if (nits != null) q = q.where('nitEntidad', whereIn: nits);
    if (departamento != null) {
      q = q.where('departamento', isEqualTo: departamento);
    }
    if (regla != null) q = q.where('regla', isEqualTo: regla);
    if (anio != null) {
      q = q
          .where(
            'fechaFirma',
            isGreaterThanOrEqualTo: Timestamp.fromDate(DateTime.utc(anio)),
          )
          .where(
            'fechaFirma',
            isLessThan: Timestamp.fromDate(DateTime.utc(anio + 1)),
          );
    }
    q = q.orderBy('fechaFirma', descending: true);
    if (despues != null) q = q.startAfterDocument(despues);
    final r = await q.limit(limite).get();
    return PaginaSenales(
      [for (final d in r.docs) SenalDetectada.desdeMapa(d.id, d.data())],
      r.docs.isEmpty ? despues : r.docs.last,
      hayMas: r.docs.length == limite,
    );
  }

  static List<String> _variantesNitEntidad(String entrada) {
    final nit = entrada.trim();
    if (!RegExp(r'^\d[\d. -]*$').hasMatch(nit)) return const [];
    final formas = Nit.formasNumericas(nit);
    final base = formas.firstOrNull;
    if (base == null || base.length < 8 || base.length > 10) return const [];
    if (base.length != 9) return {...formas, nit}.toList();
    final puntos =
        '${base.substring(0, 3)}.${base.substring(3, 6)}.${base.substring(6)}';
    return {
      ...Nit.formas(base),
      puntos,
      '$puntos-${Nit.digitoVerificacion(base)}',
      nit,
    }.toList();
  }

  /// Fecha de la última revisión diaria, o null si aún no ha corrido.
  static Future<DateTime?> ultimaRevision() async {
    if (fijas != null) return revisionFija;
    final d = await FirebaseFirestore.instance
        .doc('senales_estado/actual')
        .get();
    final v = d.data()?['ultimaEjecucion'];
    return v is Timestamp ? v.toDate() : null;
  }
}
