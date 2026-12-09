// ignore_for_file: depend_on_referenced_packages

import 'package:app_secop/screens/sections/inicio_section.dart';
import 'package:app_secop/services/admin_access.dart';
import 'package:app_secop/services/payment_service.dart';
import 'package:app_secop/widgets/collapsible_side_menu.dart';
import 'package:app_secop/widgets/custom_app_bar.dart';
import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _AuthPrueba extends FirebaseAuthPlatform {
  @override
  UserPlatform? currentUser;

  @override
  Stream<UserPlatform?> authStateChanges() => Stream.value(currentUser);

  @override
  FirebaseAuthPlatform delegateFor({required FirebaseApp app}) => this;

  @override
  FirebaseAuthPlatform setInitialValues({
    InternalUserDetails? currentUser,
    String? languageCode,
  }) => this;
}

class _SegundoFactor extends MultiFactorPlatform {
  _SegundoFactor(super.auth);
}

class _UsuarioPrueba extends UserPlatform {
  _UsuarioPrueba(
    _AuthPrueba auth, {
    required String correo,
    required bool verificado,
  }) : super(
         auth,
         _SegundoFactor(auth),
         InternalUserDetails(
           userInfo: InternalUserInfo(
             uid: 'prueba',
             email: correo,
             isAnonymous: false,
             isEmailVerified: verificado,
           ),
           providerData: [],
         ),
       );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final auth = _AuthPrueba();

  setUpAll(() async {
    setupFirebaseCoreMocks();
    FirebaseAuthPlatform.instance = auth;
    await Firebase.initializeApp();
  });

  setUp(() {
    auth.currentUser = null;
    CollapsibleSideMenu.reiniciarParaSesion();
  });

  test('los módulos de trabajo se muestran al administrador verificado', () {
    const modulos = [8, 9, CollapsibleSideMenu.indiceSupervision];
    final correoAdmin = AdminAccess.correosAdministradores.first;
    auth.currentUser = _UsuarioPrueba(
      auth,
      correo: correoAdmin,
      verificado: false,
    );
    expect(
      CollapsibleSideMenu.obtenerIndicesVisiblesPorRol().where(
        modulos.contains,
      ),
      isEmpty,
    );

    auth.currentUser = _UsuarioPrueba(
      auth,
      correo: correoAdmin,
      verificado: true,
    );
    final indices = CollapsibleSideMenu.obtenerIndicesVisiblesPorRol();
    expect(indices, containsAll(modulos));
    expect(
      indices.indexOf(CollapsibleSideMenu.indiceSeguimiento),
      indices.indexOf(CollapsibleSideMenu.indiceAlertas) + 1,
    );
  });

  testWidgets('Inicio enlaza Alertas, Seguimiento y Favoritos', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    auth.currentUser = _UsuarioPrueba(
      auth,
      correo: AdminAccess.correosAdministradores.first,
      verificado: true,
    );
    final buscador = TextEditingController();
    addTearDown(buscador.dispose);
    final destinos = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              InicioSection(
                activa: false,
                searchController: buscador,
                onSearchSubmitted: (_) {},
                onNavigateToSection: destinos.add,
                onLogout: () {},
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final titulo in ['Alertas', 'Seguimiento', 'Favoritos']) {
      final tarjeta = find.text(titulo);
      await tester.ensureVisible(tarjeta);
      await tester.pumpAndSettle();
      await tester.tap(tarjeta);
    }
    expect(destinos, [
      CollapsibleSideMenu.indiceAlertas,
      CollapsibleSideMenu.indiceSeguimiento,
      7,
    ]);
    expect(
      PaymentService.usuarioTienePermiso(
        rolesActivos: ['persona'],
        permiso: 'favoritos',
      ),
      isTrue,
    );
  });

  testWidgets(
    'la barra abre con el perfil recogido y lo restablece por sesión',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                CollapsibleSideMenu(
                  selectedIndex: 0,
                  onItemSelected: (_) {},
                  onLogout: () {},
                ),
                const Expanded(child: SizedBox.shrink()),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Inicio'), findsOneWidget);
      expect(find.text('Mi perfil'), findsNothing);

      await tester.tap(find.byTooltip('Desplegar perfil'));
      await tester.pumpAndSettle();
      expect(find.text('Mi perfil'), findsOneWidget);
      expect(find.text('Mi suscripción'), findsOneWidget);
      expect(find.text('Cerrar sesión'), findsOneWidget);

      CollapsibleSideMenu.reiniciarParaSesion();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Desplegar perfil'), findsOneWidget);
      expect(find.text('Mi perfil'), findsNothing);

      await tester.tap(find.byTooltip('Ocultar barra lateral'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('collapsed-logo-bubble')));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Desplegar perfil'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('el menú de cuenta abre la bandeja personal de soporte', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        routes: {
          '/mis-solicitudes': (_) =>
              const Scaffold(body: Text('Solicitudes enviadas')),
        },
        home: const Scaffold(body: CustomUserHeaderActions()),
      ),
    );
    await tester.tap(find.byTooltip('Opciones de cuenta'));
    await tester.pumpAndSettle();
    expect(find.text('Mi suscripción'), findsOneWidget);
    expect(find.text('Acumular / Añadir rol'), findsNothing);
    await tester.tap(find.text('Mensajes de soporte'));
    await tester.pumpAndSettle();
    expect(find.text('Solicitudes enviadas'), findsOneWidget);
  });
}
