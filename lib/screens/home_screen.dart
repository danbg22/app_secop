import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/seguimiento_service.dart';
import '../utils/estado_vista.dart';
import '../widgets/collapsible_side_menu.dart';
import '../widgets/ayuda_plataforma.dart';
import '../widgets/user_profile_header_action.dart';
import '../widgets/vigencia_plan_banner.dart';
import 'favoritos_screen.dart';
import 'soporte_buzon_screen.dart';
import 'sections/contratistas_section.dart';
import 'sections/contratos_section.dart';
import 'sections/procesos_section.dart';
import 'sections/entidades_section.dart';
import 'sections/equipo_juridico_section.dart';
import 'sections/inicio_section.dart';
import 'sections/oportunidades_paa_section.dart';
import 'sections/alertas_section.dart';
import 'sections/seguimiento_section.dart';
import 'sections/supervision_contratos_section.dart';
import '../tema/cristal.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.initialIndex = 0});

  final int initialIndex;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final TextEditingController _searchController = TextEditingController();
  late int _selectedIndex;

  List<int> _resolverIndicesPermitidos() {
    return CollapsibleSideMenu.obtenerIndicesVisiblesPorRol();
  }

  /// Pestaña "Más" de la barra inferior: abre las secciones que no caben.
  static const int _indiceMas = -1;

  /// Barra inferior del celular: hasta 5 pestañas. Si hay más secciones,
  /// quedan 4 fijas (Inicio, Contratos, Procesos y la del rol de trabajo, o
  /// las siguientes en importancia) y "Más" con las demás.
  List<int> _resolverMobileTabIndices() {
    final permitidos = _resolverIndicesPermitidos();
    if (permitidos.length <= 5) return permitidos;
    final orden = <int>[
      0,
      2,
      CollapsibleSideMenu.indiceProcesos,
      ...[
        8,
        CollapsibleSideMenu.indiceSupervision,
        9,
      ].where(permitidos.contains).take(1),
      3,
      4,
      CollapsibleSideMenu.indiceAlertas,
      CollapsibleSideMenu.indiceSeguimiento,
      7,
      ...permitidos,
    ];
    final principales = <int>[];
    for (final i in orden) {
      if (permitidos.contains(i) && !principales.contains(i)) {
        principales.add(i);
      }
      if (principales.length == 4) break;
    }
    return [...principales, _indiceMas];
  }

  List<int> _seccionesEnMas() {
    final fijas = _resolverMobileTabIndices();
    return [
      for (final i in _resolverIndicesPermitidos())
        if (!fijas.contains(i)) i,
    ];
  }

  int _effectiveSelectedIndex() {
    final permitidos = _resolverIndicesPermitidos();
    if (permitidos.contains(_selectedIndex)) {
      return _selectedIndex;
    }
    return permitidos.first;
  }

  @override
  void initState() {
    super.initState();
    _selectedIndex = widget.initialIndex;
    EstadoVista.guardar('panel', {'seccion': _effectiveSelectedIndex()});
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _onItemTapped(int index) {
    setState(() => _selectedIndex = index);
    EstadoVista.guardar('panel', {'seccion': _effectiveSelectedIndex()});
    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
      Navigator.of(context).pop();
    }
  }

  /// Las búsquedas viven en sus secciones (Contratos, Entidades y
  /// Contratistas): una búsqueda general lleva a Contratistas.
  void _handleUniversalSearch(String query) => _onItemTapped(4);

  Future<void> _cerrarSesion() async {
    await AuthService.signOut();
    if (!mounted) return;
    Navigator.of(
      context,
      rootNavigator: true,
    ).pushNamedAndRemoveUntil('/portada', (route) => false);
  }

  /// Favoritos refleja lo que se marcó en otras secciones y Gestión tiene
  /// su propia sincronización periódica: se construyen de nuevo al entrar.
  /// Las demás conservan lo buscado y sus resultados (ver [SeccionesVivas]).
  static const Set<int> _seccionesQueSeRecrean = {7, 8};

  Widget _buildCurrentView(int activeIndex, int selectedIndex) {
    switch (activeIndex) {
      case 0:
        return InicioSection(
          activa: selectedIndex == 0,
          searchController: _searchController,
          onSearchSubmitted: _handleUniversalSearch,
          onNavigateToSection: _onItemTapped,
          onLogout: _cerrarSesion,
        );
      case CollapsibleSideMenu.indiceSoporteAdmin:
        return const Expanded(child: BandejaSoporteSection());
      case CollapsibleSideMenu.indiceProcesos:
        return const Expanded(child: ProcesosSection());
      case 2:
        return ContratosSection(
          topSearchController: _searchController,
          onTopSearchSubmitted: _handleUniversalSearch,
          onLogout: _cerrarSesion,
        );
      case 3:
        return const EntidadesSection();
      case 4:
        return ContratistasSection(onLogout: _cerrarSesion);
      case CollapsibleSideMenu.indiceAlertas:
        return const Expanded(child: AlertasSection());
      case CollapsibleSideMenu.indiceSeguimiento:
        return Expanded(child: SeguimientoSection(onIrASeccion: _onItemTapped));
      case 7:
        return Expanded(child: FavoritosScreen(onLogout: _cerrarSesion));
      case 8:
        return Expanded(child: EquipoJuridicoSection(onLogout: _cerrarSesion));
      case 9:
        return const Expanded(child: OportunidadesPaaSection());
      case CollapsibleSideMenu.indiceSupervision:
        return Expanded(
          child: SupervisionContratosSection(onLogout: _cerrarSesion),
        );
      default:
        return Expanded(
          child: Center(
            child: Text(
              'Pantalla ${CollapsibleSideMenu.opcionesMenu[activeIndex].titulo}',
            ),
          ),
        );
    }
  }

  BottomNavigationBarItem _buildMobileNavItem(int sectionIdx) {
    switch (sectionIdx) {
      case _indiceMas:
        final seguimientoEnMas = _seccionesEnMas().contains(
          CollapsibleSideMenu.indiceSeguimiento,
        );
        final nuevos = seguimientoEnMas ? SeguimientoService.totalNuevos : 0;
        return BottomNavigationBarItem(
          icon: Badge(
            isLabelVisible: nuevos > 0,
            smallSize: 8,
            child: const Icon(Icons.more_horiz_rounded),
          ),
          activeIcon: Icon(Icons.more_horiz_rounded, color: Cristal.dorado),
          label: 'Más',
        );
      case CollapsibleSideMenu.indiceProcesos:
        return BottomNavigationBarItem(
          icon: Icon(Icons.pending_actions_outlined),
          activeIcon: Icon(
            Icons.pending_actions_rounded,
            color: Cristal.dorado,
          ),
          label: 'Procesos',
        );
      case CollapsibleSideMenu.indiceSoporteAdmin:
        return BottomNavigationBarItem(
          icon: Icon(Icons.inbox_outlined),
          activeIcon: Icon(Icons.inbox_rounded, color: Cristal.dorado),
          label: 'Soporte',
        );
      case 0:
        return BottomNavigationBarItem(
          icon: Icon(Icons.home_outlined),
          activeIcon: Icon(Icons.home_rounded, color: Cristal.dorado),
          label: 'Inicio',
        );
      case 2:
        return BottomNavigationBarItem(
          icon: Icon(Icons.description_outlined),
          activeIcon: Icon(Icons.description_rounded, color: Cristal.dorado),
          label: 'Contratos',
        );
      case 3:
        return BottomNavigationBarItem(
          icon: Icon(Icons.account_balance_outlined),
          activeIcon: Icon(
            Icons.account_balance_rounded,
            color: Cristal.dorado,
          ),
          label: 'Entidades',
        );
      case 4:
        return BottomNavigationBarItem(
          icon: Icon(Icons.people_outline),
          activeIcon: Icon(Icons.people_alt_rounded, color: Cristal.dorado),
          label: 'Contratistas',
        );
      case CollapsibleSideMenu.indiceAlertas:
        return BottomNavigationBarItem(
          icon: const Icon(Icons.notifications_none_rounded),
          activeIcon: Icon(Icons.notifications_rounded, color: Cristal.dorado),
          label: 'Alertas',
        );
      case CollapsibleSideMenu.indiceSeguimiento:
        final nuevos = SeguimientoService.totalNuevos;
        return BottomNavigationBarItem(
          icon: Badge(
            isLabelVisible: nuevos > 0,
            label: Text(nuevos > 99 ? '99+' : '$nuevos'),
            child: const Icon(Icons.visibility_outlined),
          ),
          activeIcon: Icon(Icons.visibility_rounded, color: Cristal.dorado),
          label: 'Seguimiento',
        );
      case 7:
        return BottomNavigationBarItem(
          icon: Icon(Icons.star_border_rounded),
          activeIcon: Icon(Icons.star_rounded, color: Cristal.dorado),
          label: 'Favoritos',
        );
      case 8:
        return BottomNavigationBarItem(
          icon: Icon(Icons.gavel_outlined),
          activeIcon: Icon(Icons.gavel_rounded, color: Cristal.dorado),
          label: 'Gestión',
        );
      case 9:
        return BottomNavigationBarItem(
          icon: Icon(Icons.event_note_outlined),
          activeIcon: Icon(Icons.event_note_rounded, color: Cristal.dorado),
          label: 'Proyección',
        );
      case CollapsibleSideMenu.indiceSupervision:
        return BottomNavigationBarItem(
          icon: Icon(Icons.assignment_turned_in_outlined),
          activeIcon: Icon(
            Icons.assignment_turned_in_rounded,
            color: Cristal.dorado,
          ),
          label: 'Supervisión',
        );
      default:
        return const BottomNavigationBarItem(
          icon: Icon(Icons.circle_outlined),
          label: 'Sección',
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: AuthService.authStateVersion,
      builder: (context, _, _) => ListenableBuilder(
        // El número de novedades de Seguimiento en la barra inferior.
        listenable: SeguimientoService.cambios,
        builder: (context, _) => _construir(context),
      ),
    );
  }

  Future<void> _mostrarMenuMovil(int activo, {List<int>? soloEstas}) async {
    final opcion = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      backgroundColor: Cristal.flotante,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final indice in soloEstas ?? _resolverIndicesPermitidos())
              ListTile(
                leading: Icon(CollapsibleSideMenu.opcionesMenu[indice].icono),
                trailing:
                    indice == CollapsibleSideMenu.indiceSeguimiento &&
                        SeguimientoService.totalNuevos > 0
                    ? Badge(
                        label: Text(
                          SeguimientoService.totalNuevos > 99
                              ? '99+'
                              : '${SeguimientoService.totalNuevos}',
                        ),
                      )
                    : null,
                title: Text(CollapsibleSideMenu.opcionesMenu[indice].titulo),
                selected: activo == indice,
                selectedColor: Cristal.dorado,
                onTap: () => Navigator.pop(context, indice),
              ),
          ],
        ),
      ),
    );
    if (mounted && opcion != null) _onItemTapped(opcion);
  }

  Widget _seccionActiva(int indice) => SeccionesVivas(
    activa: indice,
    construir: (seccion) => _buildCurrentView(seccion, indice),
    recrear: _seccionesQueSeRecrean,
  );

  Widget _construir(BuildContext context) {
    final isMobile = MediaQuery.sizeOf(context).width < 768;
    final activeIndex = _effectiveSelectedIndex();
    final mobileTabs = _resolverMobileTabIndices();
    final int activeBottomIdx = () {
      final found = mobileTabs.indexOf(activeIndex);
      if (found >= 0) return found;
      final mas = mobileTabs.indexOf(_indiceMas);
      return mas >= 0 ? mas : 0;
    }();

    Widget mainContent;
    if (isMobile) {
      mainContent = Scaffold(
        key: _scaffoldKey,
        backgroundColor: Colors.transparent,
        drawer: null,
        drawerEnableOpenDragGesture: false,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          automaticallyImplyLeading: false,
          leading: AuthService.hasActiveRole('persona')
              ? IconButton(
                  tooltip: 'Abrir menú de secciones',
                  icon: const Icon(Icons.menu_rounded),
                  onPressed: () => _mostrarMenuMovil(activeIndex),
                )
              : null,
          titleSpacing: 16,
          title: Row(
            children: [
              Image.asset(
                Cristal.logo,
                height: 34,
                fit: BoxFit.contain,
                alignment: Alignment.centerLeft,
                filterQuality: FilterQuality.high,
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  CollapsibleSideMenu.opcionesMenu[activeIndex].titulo,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Cristal.texto,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Ayuda',
              icon: const Icon(Icons.help_outline_rounded, size: 18),
              visualDensity: VisualDensity.compact,
              onPressed: () => AyudaPlataforma.mostrar(context),
            ),
            UserProfileHeaderAction(onLogout: _cerrarSesion),
            const SizedBox(width: 8),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Container(height: 1, color: Cristal.borde),
          ),
        ),
        body: Column(
          children: [
            const VigenciaPlanBanner(),
            Expanded(child: _seccionActiva(activeIndex)),
          ],
        ),
        bottomNavigationBar:
            mobileTabs.length >= 2 &&
                (mobileTabs.contains(activeIndex) ||
                    mobileTabs.contains(_indiceMas))
            ? DecoratedBox(
                decoration: BoxDecoration(
                  color: Cristal.vidrioSuave,
                  border: Border(top: BorderSide(color: Cristal.borde)),
                ),
                child: BottomNavigationBar(
                  currentIndex: activeBottomIdx,
                  onTap: (bottomIdx) {
                    if (bottomIdx < 0 || bottomIdx >= mobileTabs.length) {
                      return;
                    }
                    if (mobileTabs[bottomIdx] == _indiceMas) {
                      _mostrarMenuMovil(
                        activeIndex,
                        soloEstas: _seccionesEnMas(),
                      );
                    } else {
                      _onItemTapped(mobileTabs[bottomIdx]);
                    }
                  },
                  type: BottomNavigationBarType.fixed,
                  backgroundColor: Colors.transparent,
                  selectedItemColor: Cristal.dorado,
                  unselectedItemColor: Cristal.textoTenue,
                  selectedLabelStyle: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                  unselectedLabelStyle: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                  ),
                  items: [
                    for (final idx in mobileTabs) _buildMobileNavItem(idx),
                  ],
                ),
              )
            : null,
      );
    } else {
      mainContent = Scaffold(
        key: _scaffoldKey,
        backgroundColor: Colors.transparent,
        body: Row(
          children: [
            CollapsibleSideMenu(
              selectedIndex: activeIndex,
              onItemSelected: _onItemTapped,
              onLogout: _cerrarSesion,
            ),
            Expanded(
              child: Column(
                children: [
                  const VigenciaPlanBanner(),
                  Expanded(child: _seccionActiva(activeIndex)),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return SelectionArea(child: mainContent);
  }
}
