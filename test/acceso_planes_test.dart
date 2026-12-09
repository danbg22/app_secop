import 'package:app_secop/services/acceso_planes.dart';
import 'package:flutter_test/flutter_test.dart';

EstadoPlanes estado({
  int pruebaHasta = 0,
  String? prueba = 'persona',
  String inicial = 'persona',
  List<String> roles = const ['persona', 'contratista'],
  Map<String, int> pagos = const {},
  Map<String, Map<String, String>> renovaciones = const {},
  bool admin = false,
}) => EstadoPlanes({
  'ahora': 10000,
  'roles': roles,
  'historicos': [],
  'pagadosHasta': pagos,
  'renovaciones': renovaciones,
  'rolInicial': inicial,
  'pruebaRol': prueba,
  'pruebaHasta': pruebaHasta,
  'graciaEquipoHasta': 0,
  'esAdmin': admin,
});

void main() {
  test('el contador redondea hacia arriba los días de prueba', () {
    final acceso = estado(
      pruebaHasta: 10000 + 30 * Duration.millisecondsPerDay,
    );
    expect(acceso.diasPrueba, 30);
    expect(acceso.roles, contains('persona'));
  });

  test('al vencer se retira el acceso del plan pago y sus roles gratuitos', () {
    final acceso = estado(pruebaHasta: 10000);
    expect(acceso.pruebaVencida, isTrue);
    expect(acceso.roles, isEmpty);
  });

  test('la suscripción activa sustituye la prueba', () {
    final acceso = estado(prueba: null, pagos: {'persona': 90000});
    expect(acceso.enPrueba, isFalse);
    expect(acceso.tieneSuscripcionVigente('persona'), isTrue);
    expect(acceso.roles, contains('persona'));
  });

  test('avisa por el plan de pago manual que vence más pronto', () {
    final acceso = estado(
      prueba: null,
      pagos: {
        'persona': 10000 + 5 * Duration.millisecondsPerDay,
        'equipo_juridico': 10000 + Duration.millisecondsPerDay,
        'supervisor_contratos': 10000,
      },
      renovaciones: {
        'equipo_juridico': {'estado': 'activa'},
      },
    );
    expect(acceso.planPorRenovar, 'persona');
    expect(
      acceso.finPagoMensual('persona')?.millisecondsSinceEpoch,
      10000 + 5 * Duration.millisecondsPerDay,
    );
    expect(
      estado(pagos: {'persona': 10000 + 8 * Duration.millisecondsPerDay})
          .planPorRenovar,
      isNull,
    );
  });

  test('un rol privado anterior no habilita el módulo ni el pago público', () {
    final acceso = estado(
      inicial: 'contratista',
      prueba: 'equipo_juridico',
      pruebaHasta: 12000,
      roles: ['contratista', 'equipo_juridico'],
    );
    expect(acceso.roles, isEmpty);
    expect(acceso.rolInicial, 'persona');
    expect(acceso.rolPrueba, isNull);
    expect(acceso.bloqueoConfirmado, isTrue);
  });

  test('el administrador conserva sus roles privados', () {
    final acceso = estado(
      prueba: null,
      roles: ['persona', 'equipo_juridico', 'contratista'],
      admin: true,
    );
    expect(acceso.roles, {'persona', 'equipo_juridico', 'contratista'});
  });
}
