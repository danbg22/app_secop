import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_service.dart';

/// Favoritos (contratos y perfiles de contratistas) de la cuenta. Se guardan
/// en Firestore (`usuarios/{uid}/favoritos/{tipo}`) para verlos en cualquier
/// equipo, con una copia local por usuario para mostrarlos sin esperar.
class FavoritesService {
  static const String _legacyContratosKey = 'contratos_favoritos';
  static const String _legacyContratistasKey = 'favoritos_contratistas';

  /// Identificador único de un contrato. Un mismo proceso de compra puede
  /// tener varios contratos, por eso se prioriza `id_contrato`.
  static String idContrato(dynamic contrato) {
    if (contrato is! Map) return '';
    String v(String key) => (contrato[key] ?? '').toString().trim();

    final id = v('id_contrato');
    if (id.isNotEmpty) return id;
    final proceso = v('proceso_de_compra');
    final referencia = v('referencia_del_contrato');
    if (proceso.isNotEmpty || referencia.isNotEmpty) {
      return '$proceso|$referencia|${v('documento_proveedor')}';
    }
    return '${v('nombre_entidad')}|${v('descripcion_del_proceso')}';
  }

  // ---------------------------------------------------------------------------
  // Contratos
  // ---------------------------------------------------------------------------

  static Future<List<Map<String, dynamic>>> contratos() async {
    final prefs = await SharedPreferences.getInstance();
    return _decodificar(await _leer(prefs, _legacyContratosKey));
  }

  static Future<Set<String>> idsContratos() async {
    final lista = await contratos();
    return lista.map(idContrato).where((id) => id.isNotEmpty).toSet();
  }

  /// Agrega o quita el contrato. Devuelve `true` si quedó guardado.
  static Future<bool> alternarContrato(Map contrato) async {
    final prefs = await SharedPreferences.getInstance();
    final id = idContrato(contrato);
    final lista = await _leer(prefs, _legacyContratosKey);
    final antes = lista.length;
    lista.removeWhere((raw) => idContrato(_decodificarUno(raw)) == id);
    final guardado = lista.length == antes;
    if (guardado) lista.add(json.encode(contrato));
    await _guardar(prefs, _legacyContratosKey, lista);
    return guardado;
  }

  static Future<void> eliminarContrato(String id) async {
    final prefs = await SharedPreferences.getInstance();
    final lista = await _leer(prefs, _legacyContratosKey)
      ..removeWhere((raw) => idContrato(_decodificarUno(raw)) == id);
    await _guardar(prefs, _legacyContratosKey, lista);
  }

  // ---------------------------------------------------------------------------
  // Perfiles de contratistas
  // ---------------------------------------------------------------------------

  static Future<List<Map<String, dynamic>>> contratistas() async {
    final prefs = await SharedPreferences.getInstance();
    return _decodificar(await _leer(prefs, _legacyContratistasKey));
  }

  static Future<bool> esContratistaFavorito(String id) async {
    final lista = await contratistas();
    return lista.any((p) => p['id']?.toString() == id);
  }

  /// Agrega o quita el perfil. Devuelve `true` si quedó guardado.
  static Future<bool> alternarContratista({
    required String id,
    required String nombre,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final lista = await _leer(prefs, _legacyContratistasKey);
    final antes = lista.length;
    lista.removeWhere((raw) => _decodificarUno(raw)?['id']?.toString() == id);
    final guardado = lista.length == antes;
    if (guardado) lista.add(json.encode({'id': id, 'nombre': nombre}));
    await _guardar(prefs, _legacyContratistasKey, lista);
    return guardado;
  }

  static Future<void> eliminarContratista(String id) async {
    final prefs = await SharedPreferences.getInstance();
    final lista = await _leer(prefs, _legacyContratistasKey)
      ..removeWhere((raw) => _decodificarUno(raw)?['id']?.toString() == id);
    await _guardar(prefs, _legacyContratistasKey, lista);
  }

  // ---------------------------------------------------------------------------
  // Almacenamiento
  // ---------------------------------------------------------------------------

  static String _scopedKey(String legacyKey) =>
      '${legacyKey}_${AuthService.getActiveUserStorageScope()}';

  /// Máximo de favoritos por tipo (un documento de Firestore admite 1 MB).
  static const int maximo = 300;

  static DocumentReference<Map<String, dynamic>>? _remoto(String legacyKey) {
    try {
      if (Firebase.apps.isEmpty) return null;
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return null;
      return FirebaseFirestore.instance
          .collection('usuarios')
          .doc(uid)
          .collection('favoritos')
          .doc(legacyKey == _legacyContratosKey ? 'contratos' : 'contratistas');
    } catch (_) {
      return null;
    }
  }

  static Future<void> _subir(String legacyKey, List<String> lista) async {
    final doc = _remoto(legacyKey);
    if (doc == null) return;
    try {
      await doc
          .set({
            'items': lista.length > maximo
                ? lista.sublist(lista.length - maximo)
                : lista,
            'actualizado': FieldValue.serverTimestamp(),
          })
          .timeout(const Duration(seconds: 8));
    } catch (_) {
      // Queda la copia local; se sube en el próximo cambio.
    }
  }

  static Future<void> _guardar(
    SharedPreferences prefs,
    String legacyKey,
    List<String> lista,
  ) async {
    await prefs.setStringList(_scopedKey(legacyKey), lista);
    await _subir(legacyKey, lista);
  }

  /// Lee la lista de la cuenta. La copia en Firestore manda; si la cuenta aún
  /// no tiene favoritos en la nube, se suben los que hay en este equipo.
  static Future<List<String>> _leer(
    SharedPreferences prefs,
    String legacyKey,
  ) async {
    final local = await _leerLocal(prefs, legacyKey);
    final doc = _remoto(legacyKey);
    if (doc == null) return local;
    try {
      final snap = await doc.get().timeout(const Duration(seconds: 6));
      final items = snap.data()?['items'];
      final sincronizado = '${_scopedKey(legacyKey)}_nube';
      if (snap.exists && items is List) {
        var remota = [
          for (final i in items)
            if (i is String) i,
        ];
        // La primera vez en este equipo se unen las dos listas para no
        // perder lo que se guardó aquí antes de sincronizar.
        if (prefs.getBool(sincronizado) != true && local.isNotEmpty) {
          final ids = remota.map(_clave).toSet();
          final nuevos = local.where((raw) => !ids.contains(_clave(raw)));
          if (nuevos.isNotEmpty) {
            remota = [...remota, ...nuevos];
            await _subir(legacyKey, remota);
          }
        }
        await prefs.setStringList(_scopedKey(legacyKey), remota);
        await prefs.setBool(sincronizado, true);
        return remota;
      }
      if (local.isNotEmpty) await _subir(legacyKey, local);
      await prefs.setBool(sincronizado, true);
    } catch (_) {
      // Sin conexión o sin permiso: se usa la copia local.
    }
    return local;
  }

  /// Copia local del usuario activo. La primera vez traslada al usuario los
  /// favoritos guardados con la clave global anterior (sin aislamiento).
  static Future<List<String>> _leerLocal(
    SharedPreferences prefs,
    String legacyKey,
  ) async {
    final scoped = _scopedKey(legacyKey);
    final actual = prefs.getStringList(scoped);
    if (actual != null) return List<String>.of(actual);

    final legado = prefs.getStringList(legacyKey);
    if (legado == null || scoped.endsWith('_anon')) return <String>[];
    await prefs.setStringList(scoped, legado);
    await prefs.remove(legacyKey);
    return List<String>.of(legado);
  }

  /// Identifica un favorito guardado (contrato o perfil) para comparar listas.
  static String _clave(String raw) {
    final m = _decodificarUno(raw);
    if (m == null) return raw;
    final id = m['id']?.toString();
    return id != null && id.isNotEmpty && m.length <= 2 ? id : idContrato(m);
  }

  static Map<String, dynamic>? _decodificarUno(String raw) {
    try {
      final decoded = json.decode(raw);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      return null;
    }
  }

  static List<Map<String, dynamic>> _decodificar(List<String> lista) =>
      lista.map(_decodificarUno).whereType<Map<String, dynamic>>().toList();
}
