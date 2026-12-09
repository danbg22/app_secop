import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/auth_service.dart';
import '../services/consent_service.dart';
import '../services/juridico_contratacion_service.dart';
import '../services/payment_service.dart';
import '../utils/document_file_picker.dart';
import 'gestion_contractual/estilo_contractual.dart';
import 'supervision/informes_contratista_view.dart';
import '../tema/cristal.dart';

class PortalContratistaInvitadoScreen extends StatelessWidget {
  const PortalContratistaInvitadoScreen({
    super.key,
    required this.token,
    this.desdeCuenta = false,
    this.alIngresar,
  });

  final String token;

  /// Lo abre el Contratista desde su cuenta (Supervisión de contratos): el
  /// nombre y la cédula salen de su perfil y entra sin volver a escribirlos.
  final bool desdeCuenta;

  /// Se llama cuando el contratista entra al contrato (para guardarlo en su
  /// cuenta).
  final ValueChanged<ExpedienteContratoPs>? alIngresar;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: AuthService.authStateVersion,
    builder: (context, _) {
      if (PaymentService.modulosRestringidos &&
          !AuthService.isActiveUserAdmin) {
        return Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Este enlace no está disponible.'),
                TextButton(
                  onPressed: () =>
                      Navigator.of(context).pushReplacementNamed('/portada'),
                  child: const Text('Volver a Contrata Legal'),
                ),
              ],
            ),
          ),
        );
      }
      return _PortalContratistaActivo(
        token: token,
        desdeCuenta: desdeCuenta,
        alIngresar: alIngresar,
      );
    },
  );
}

class _PortalContratistaActivo extends StatefulWidget {
  const _PortalContratistaActivo({
    required this.token,
    required this.desdeCuenta,
    required this.alIngresar,
  });

  final String token;
  final bool desdeCuenta;
  final ValueChanged<ExpedienteContratoPs>? alIngresar;

  @override
  State<_PortalContratistaActivo> createState() =>
      _PortalContratistaInvitadoScreenState();
}

class _PortalContratistaInvitadoScreenState
    extends State<_PortalContratistaActivo> {
  final NumberFormat _monedaFormat = NumberFormat.currency(
    locale: 'es_CO',
    symbol: r'$',
    decimalDigits: 0,
  );

  final TextEditingController _nombreController = TextEditingController();
  final TextEditingController _cedulaController = TextEditingController();

  ExpedienteContratoPs? _expediente;
  bool _cargando = true;
  bool _accesoValidado = false;
  bool _validandoIngreso = false;

  /// Autorización de tratamiento de datos (Ley 1581 de 2012): sin ella no
  /// se ingresa al contrato.
  bool _autorizaDatos = false;
  String? _apartadoSubiendoId;
  String? _mensajeErrorIngreso;
  bool _trazabilidadAbierta = true;
  Timer? _sincronizadorContinuo;

  String _contratistaNombreActivo = '';
  String _contratistaCedulaActiva = '';

  String get _tokenEfectivo {
    final limpio = widget.token.trim();
    if (limpio.isNotEmpty) return limpio;
    return JuridicoContratacionService.extraerTokenInvitadoDeUri(Uri.base);
  }

  @override
  void initState() {
    super.initState();
    JuridicoContratacionService.expedientesVersion.addListener(
      _sincronizarCambios,
    );
    JuridicoContratacionService.activarTiempoRealContratista(_tokenEfectivo);
    _cargarContratoInicial();
    _sincronizadorContinuo = Timer.periodic(
      const Duration(seconds: 2),
      (_) => _sincronizarCambios(),
    );
  }

  @override
  void dispose() {
    _sincronizadorContinuo?.cancel();
    JuridicoContratacionService.expedientesVersion.removeListener(
      _sincronizarCambios,
    );
    _nombreController.dispose();
    _cedulaController.dispose();
    super.dispose();
  }

  Future<void> _sincronizarCambios() async {
    // Llamado por el aviso de cambios del servicio: no se relee el
    // almacenamiento para no disparar otra notificación.
    final actualizado =
        await JuridicoContratacionService.obtenerExpedientePorTokenInvitado(
          _tokenEfectivo,
          releerAlmacenamiento: false,
        );
    if (!mounted || actualizado == null) return;
    setState(() => _expediente = actualizado);
  }

  Future<void> _cargarContratoInicial() async {
    final exp =
        await JuridicoContratacionService.obtenerExpedientePorTokenInvitado(
          _tokenEfectivo,
        );
    if (!mounted) return;
    setState(() {
      _expediente = exp;
      _cargando = false;
    });
    if (exp != null && widget.desdeCuenta) await _entrarConLaCuenta();
  }

  /// Con cuenta de Contratista: nombre y cédula del perfil. La cuenta ya
  /// aceptó esta misma versión de la política de datos (AuthGate no deja
  /// entrar sin aceptarla), así que la autorización queda marcada.
  Future<void> _entrarConLaCuenta() async {
    var cedula = '';
    try {
      final perfil = await AuthService.getActiveUserProfile();
      cedula = '${perfil['documento'] ?? ''}'.trim();
    } catch (_) {}
    final nombre = AuthService.getActiveUserDisplayName().trim();
    if (!mounted) return;
    _nombreController.text = nombre;
    _cedulaController.text = cedula;
    setState(() => _autorizaDatos = true);
    if (nombre.contains(' ') && cedula.length >= 5) {
      await _ingresarAlContrato();
    }
  }

  Future<void> _ingresarAlContrato() async {
    final exp = _expediente;
    if (exp == null || _validandoIngreso) return;

    setState(() {
      _validandoIngreso = true;
      _mensajeErrorIngreso = null;
    });

    try {
      final validado =
          await JuridicoContratacionService.validarEIngresarContratistaInvitado(
            tokenInvitado: exp.tokenInvitado,
            nombreCompleto: _nombreController.text,
            cedula: _cedulaController.text,
            autorizaTratamientoDatos: _autorizaDatos,
          );
      if (!mounted) return;
      setState(() {
        _expediente = validado;
        _contratistaNombreActivo = _nombreController.text.trim();
        _contratistaCedulaActiva = _cedulaController.text.trim();
        _accesoValidado = true;
        _validandoIngreso = false;
      });
      widget.alIngresar?.call(validado);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _validandoIngreso = false;
        _mensajeErrorIngreso = e.toString().replaceFirst(
          'Invalid argument(s): ',
          '',
        );
      });
    }
  }

  Future<void> _seleccionarYSubirArchivo(
    ExpedienteContratoPs exp,
    ApartadoDocumentoContrato apartado,
  ) async {
    if (_apartadoSubiendoId != null) return;

    final picked = await pickContractDocumentFile();
    if (picked == null || !mounted) return;

    if (!picked.isValid) {
      _mostrarMensaje(
        picked.errorMessage ?? 'El archivo seleccionado no es válido.',
        esError: true,
      );
      return;
    }

    setState(() => _apartadoSubiendoId = apartado.id);
    try {
      final actualizado =
          await JuridicoContratacionService.subirDocumentoContratistaInvitado(
            tokenInvitado: exp.tokenInvitado,
            apartadoId: apartado.id,
            archivo: picked,
            contratistaNombre: _contratistaNombreActivo,
            contratistaCedula: _contratistaCedulaActiva,
          );
      if (!mounted) return;
      setState(() {
        _expediente = actualizado;
        _apartadoSubiendoId = null;
      });
      _mostrarMensaje('Documento "${apartado.nombre}" cargado correctamente.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _apartadoSubiendoId = null);
      _mostrarMensaje(
        e
            .toString()
            .replaceFirst('Invalid argument(s): ', '')
            .replaceFirst('Bad state: ', ''),
        esError: true,
      );
    }
  }

  Future<void> _verDocumentoCargado(
    ExpedienteContratoPs exp,
    ApartadoDocumentoContrato apartado,
  ) async {
    final abierto = await JuridicoContratacionService.abrirDocumentoEnPestana(
      expediente: exp,
      apartado: apartado,
    );
    if (abierto) return;
    final descargado =
        await JuridicoContratacionService.descargarDocumentoIndividual(
          expediente: exp,
          apartado: apartado,
        );
    if (!descargado) {
      _mostrarMensaje(
        'No fue posible obtener el archivo. Revisa tu conexión e inténtalo de nuevo.',
        esError: true,
      );
    }
  }

  void _mostrarMensaje(String texto, {bool esError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: esError ? const Color(0xFFB91C1C) : Cristal.flotante,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          content: Text(
            texto,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.sizeOf(context).width < 768;

    return SelectionArea(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.desdeCuenta)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    isMobile ? 16 : 28,
                    isMobile ? 12 : 18,
                    16,
                    0,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: PildoraVolver(
                      etiqueta: 'Mis contratos',
                      onTap: () => Navigator.of(context).maybePop(),
                    ),
                  ),
                ),
              Expanded(
                child: _cargando || (widget.desdeCuenta && _validandoIngreso)
                    ? const Center(child: CircularProgressIndicator())
                    : _expediente == null
                    ? _buildEnlaceNoValido()
                    : !_accesoValidado
                    ? _buildPantallaIngresoContratista(_expediente!, isMobile)
                    : _buildExpedienteContratistaView(_expediente!, isMobile),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEnlaceNoValido() {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Container(
          margin: const EdgeInsets.all(20),
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: Cristal.vidrio,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Cristal.borde),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset(
                Cristal.logo,
                height: 46,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.high,
              ),
              const SizedBox(height: 18),
              Text(
                'Enlace de contrato no encontrado',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Cristal.texto,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Verifica que hayas copiado completo el enlace enviado por el equipo jurídico de la entidad contratante. Si el equipo desactivó el enlace, pídele que lo active de nuevo.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Cristal.textoSuave,
                  fontSize: 13.5,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Paso 1: Ingreso limpio y rápido mostrando arriba el número y objeto del contrato
  /// y solicitando únicamente nombre completo y número de cédula.
  Widget _buildPantallaIngresoContratista(
    ExpedienteContratoPs exp,
    bool isMobile,
  ) {
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: isMobile ? 16 : 24,
          vertical: 28,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: Container(
            padding: EdgeInsets.all(isMobile ? 22 : 30),
            decoration: BoxDecoration(
              color: Cristal.vidrio,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Cristal.borde),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Image.asset(
                    Cristal.logo,
                    height: 50,
                    fit: BoxFit.contain,
                    filterQuality: FilterQuality.high,
                  ),
                ),
                const SizedBox(height: 20),

                // Resumen superior del contrato al que está ingresando
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Cristal.vidrioSuave,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Cristal.borde),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        exp.entidadNombre,
                        style: TextStyle(
                          color: Cristal.textoSuave,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Contrato ${exp.numeroContrato}',
                        style: TextStyle(
                          color: Cristal.texto,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        exp.objetoContrato,
                        style: TextStyle(
                          color: Cristal.textoCuerpo,
                          fontSize: 13,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),

                Text(
                  'Ingreso del contratista',
                  style: TextStyle(
                    color: Cristal.texto,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Ingresa tu nombre completo y número de cédula para cargar o subsanar los documentos de este contrato.',
                  style: TextStyle(
                    color: Cristal.textoSuave,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 18),

                Text(
                  'Nombre completo',
                  style: TextStyle(
                    color: Cristal.textoCuerpo,
                    fontSize: 12.8,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _nombreController,
                  textInputAction: TextInputAction.next,
                  style: TextStyle(fontSize: 14, color: Cristal.texto),
                  decoration: InputDecoration(
                    hintText: 'Ej.: ${exp.contratistaNombreEsperado}',
                    hintStyle: TextStyle(
                      color: Cristal.textoTenue,
                      fontSize: 13.5,
                    ),
                    filled: true,
                    fillColor: Cristal.campo,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: Cristal.borde),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: Cristal.borde),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(
                        color: Cristal.acentoClaro,
                        width: 1.4,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                Text(
                  'Número de cédula',
                  style: TextStyle(
                    color: Cristal.textoCuerpo,
                    fontSize: 12.8,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _cedulaController,
                  keyboardType: TextInputType.number,
                  onSubmitted: (_) => _ingresarAlContrato(),
                  style: TextStyle(fontSize: 14, color: Cristal.texto),
                  decoration: InputDecoration(
                    hintText: 'Ingresa tu número de documento sin puntos',
                    hintStyle: TextStyle(
                      color: Cristal.textoTenue,
                      fontSize: 13.5,
                    ),
                    filled: true,
                    fillColor: Cristal.campo,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: Cristal.borde),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: Cristal.borde),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(
                        color: Cristal.acentoClaro,
                        width: 1.4,
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 14),
                _casillaAutorizacionDatos(),

                if (_mensajeErrorIngreso != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Cristal.rojoVidrio,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Cristal.rojoBorde),
                    ),
                    child: Text(
                      _mensajeErrorIngreso!,
                      style: TextStyle(
                        color: Cristal.rojo,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 20),

                FilledButton(
                  onPressed: _validandoIngreso || !_autorizaDatos
                      ? null
                      : _ingresarAlContrato,
                  style: FilledButton.styleFrom(
                    backgroundColor: Cristal.acento,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  child: const Text(
                    'Ingresar al contrato',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Casilla de autorización del tratamiento de datos, con la política a
  /// un toque. Quien ingresa la marca cada vez: no se presume aceptada.
  Widget _casillaAutorizacionDatos() {
    // Material (no Container con color) para que la casilla muestre su
    // efecto al tocarla.
    return Material(
      color: Cristal.campo,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: Cristal.borde),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CheckboxListTile(
              value: _autorizaDatos,
              onChanged: _validandoIngreso
                  ? null
                  : (v) => setState(() {
                      _autorizaDatos = v ?? false;
                      if (_autorizaDatos) _mensajeErrorIngreso = null;
                    }),
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
              dense: true,
              activeColor: Cristal.acento,
              title: Text(
                ConsentService.textoCasilla,
                style: TextStyle(
                  color: Cristal.texto,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
              subtitle: Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  'Incluye tu cédula, dirección, celular, cuenta bancaria y los '
                  'documentos del contrato, que verá el equipo jurídico que te '
                  'envió este enlace.',
                  style: TextStyle(
                    color: Cristal.textoSuave,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: TextButton.icon(
                onPressed: _verPoliticaDatos,
                icon: const Icon(Icons.policy_outlined, size: 17),
                label: const Text(
                  'Leer la política de datos',
                  style: TextStyle(fontSize: 12.8, fontWeight: FontWeight.w700),
                ),
                style: TextButton.styleFrom(
                  foregroundColor: Cristal.acentoClaro,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _verPoliticaDatos() async {
    final acepta = await mostrarDialogoCristal<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Política de privacidad y tratamiento de datos personales',
          style: TextStyle(
            color: Cristal.texto,
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560, maxHeight: 440),
          child: SingleChildScrollView(
            child: Text(
              ConsentService.textoPolitica,
              style: TextStyle(
                color: Cristal.textoCuerpo,
                fontSize: 13.5,
                height: 1.5,
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cerrar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(backgroundColor: Cristal.acento),
            child: const Text('Autorizo'),
          ),
        ],
      ),
    );
    if (acepta == true && mounted) {
      setState(() {
        _autorizaDatos = true;
        _mensajeErrorIngreso = null;
      });
    }
  }

  /// Paso 2: Vista limpia de cargue y subsanación de documentos del contratista.
  Widget _buildExpedienteContratistaView(
    ExpedienteContratoPs exp,
    bool isMobile,
  ) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        isMobile ? 16 : 28,
        isMobile ? 16 : 24,
        isMobile ? 16 : 28,
        40,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Encabezado limpio con logo y perfil del contratista
              Container(
                padding: EdgeInsets.all(isMobile ? 16 : 22),
                decoration: BoxDecoration(
                  color: Cristal.vidrio,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Cristal.borde),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Image.asset(
                          Cristal.logo,
                          height: 36,
                          fit: BoxFit.contain,
                          filterQuality: FilterQuality.high,
                        ),
                        const Spacer(),
                        if (!isMobile) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0x1F10B981),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: Cristal.verdeBorde),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.circle,
                                  size: 7,
                                  color: Cristal.legible(
                                    const Color(0xFF34D399),
                                  ),
                                ),
                                SizedBox(width: 6),
                                Text(
                                  'Sincronización en tiempo real',
                                  style: TextStyle(
                                    color: Cristal.legible(
                                      const Color(0xFF34D399),
                                    ),
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        TextButton.icon(
                          onPressed: () {
                            setState(() => _accesoValidado = false);
                          },
                          icon: Icon(
                            Icons.logout_rounded,
                            size: 16,
                            color: Cristal.textoSuave,
                          ),
                          label: Text(
                            'Salir',
                            style: TextStyle(
                              color: Cristal.textoSuave,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Divider(height: 1, color: Cristal.borde),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 12,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Contrato ${exp.numeroContrato}',
                          style: TextStyle(
                            color: Cristal.texto,
                            fontSize: isMobile ? 18 : 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Cristal.vidrioSuave,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            '${exp.totalCargados} de ${exp.totalApartados} documentos cargados',
                            style: TextStyle(
                              color: Cristal.texto,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${exp.entidadNombre} · ${exp.dependencia}${exp.valorContratoCop > 0 ? " · ${_monedaFormat.format(exp.valorContratoCop)} (${exp.plazoEjecucion})" : ""}',
                      style: TextStyle(color: Cristal.textoSuave, fontSize: 13),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      exp.objetoContrato,
                      style: TextStyle(
                        color: Cristal.textoCuerpo,
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Contratista: $_contratistaNombreActivo · CC $_contratistaCedulaActiva',
                      style: TextStyle(
                        color: Cristal.texto,
                        fontSize: 12.8,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),

              // Informes mensuales (solo si el supervisor ya configuró los informes)
              InformesContratistaView(
                expediente: exp,
                contratistaNombre: _contratistaNombreActivo,
              ),

              // Aviso claro cuando hay documentos devueltos con observaciones
              if (exp.totalPorSubsanar > 0) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Cristal.ambarVidrio,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Cristal.ambarBorde),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        color: Cristal.ambar,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          exp.totalPorSubsanar == 1
                              ? 'Tienes 1 documento devuelto por el equipo jurídico. Revisa la observación indicada abajo y sube el archivo corregido.'
                              : 'Tienes ${exp.totalPorSubsanar} documentos devueltos por el equipo jurídico. Revisa las observaciones indicadas abajo y sube los archivos corregidos.',
                          style: TextStyle(
                            color: Cristal.ambar,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 16),

              // Lista limpia de documentos requeridos
              Container(
                decoration: BoxDecoration(
                  color: Cristal.vidrio,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Cristal.borde),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(20, 18, 20, 14),
                      child: Text(
                        'Documentos requeridos',
                        style: TextStyle(
                          color: Cristal.texto,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Divider(height: 1, color: Cristal.borde),
                    for (var i = 0; i < exp.apartados.length; i++) ...[
                      if (i > 0) Divider(height: 1, color: Cristal.borde),
                      _buildFilaDocumentoContratista(
                        exp,
                        exp.apartados[i],
                        isMobile,
                      ),
                    ],
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // Trazabilidad limpia colapsable
              Container(
                decoration: BoxDecoration(
                  color: Cristal.vidrio,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Cristal.borde),
                ),
                child: Column(
                  children: [
                    InkWell(
                      hoverDuration: Cristal.micro,
                      onTap: () => setState(
                        () => _trazabilidadAbierta = !_trazabilidadAbierta,
                      ),
                      borderRadius: BorderRadius.circular(16),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 15,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Trazabilidad (${exp.trazabilidad.length} eventos)',
                                style: TextStyle(
                                  color: Cristal.texto,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Icon(
                              _trazabilidadAbierta
                                  ? Icons.keyboard_arrow_up_rounded
                                  : Icons.keyboard_arrow_down_rounded,
                              color: Cristal.textoSuave,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_trazabilidadAbierta) ...[
                      Divider(height: 1, color: Cristal.borde),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
                        child: Column(
                          children: [
                            for (final ev in exp.trazabilidad)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      margin: const EdgeInsets.only(top: 5),
                                      width: 7,
                                      height: 7,
                                      decoration: const BoxDecoration(
                                        color: Color(0xFF2563EB),
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            JuridicoContratacionService.formatearFechaHumana(
                                              ev.fechaIso,
                                            ),
                                            style: TextStyle(
                                              color: Cristal.textoSuave,
                                              fontSize: 11.5,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${ev.actorNombre} · ${ev.titulo}',
                                            style: TextStyle(
                                              color: Cristal.texto,
                                              fontSize: 12.8,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          if (ev.detalle.trim().isNotEmpty)
                                            Text(
                                              ev.detalle,
                                              style: TextStyle(
                                                color: Cristal.textoSuave,
                                                fontSize: 12,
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
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilaDocumentoContratista(
    ExpedienteContratoPs exp,
    ApartadoDocumentoContrato ap,
    bool isMobile,
  ) {
    final subiendoEste = _apartadoSubiendoId == ap.id;

    final (Color dot, Color bg, Color fg) = switch (ap.estado) {
      EstadoDocumentoJuridico.enRevision => (
        Cristal.verde,
        Cristal.verdeVidrio,
        Cristal.verde,
      ),
      EstadoDocumentoJuridico.subsanadoEnRevision => (
        Cristal.legible(const Color(0xFF38BDF8)),
        Cristal.azulVidrio,
        Cristal.legible(const Color(0xFF38BDF8)),
      ),
      EstadoDocumentoJuridico.aprobado => (
        Cristal.legible(const Color(0xFF34D399)),
        const Color(0x2410B981),
        Cristal.legible(const Color(0xFF34D399)),
      ),
      EstadoDocumentoJuridico.devueltoSubsanar => (
        Cristal.ambar,
        Cristal.ambarVidrio,
        Cristal.ambar,
      ),
      EstadoDocumentoJuridico.pendiente => (
        Cristal.textoTenue,
        Cristal.vidrioSuave,
        Cristal.textoMedio,
      ),
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                ap.nombre,
                style: TextStyle(
                  color: Cristal.texto,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8.5,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: dot,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      ap.estado.etiquetaCorta,
                      style: TextStyle(
                        color: fg,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (ap.descripcion.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              ap.descripcion,
              style: TextStyle(color: Cristal.textoSuave, fontSize: 12.3),
            ),
          ],

          // Si fue devuelto, mostrar con total claridad qué debe corregir
          if (ap.requiereSubsanacion &&
              ap.observacionJuridica != null &&
              ap.observacionJuridica!.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: Cristal.ambarVidrio,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Cristal.ambarBorde),
              ),
              child: Text(
                'Observación para corregir: ${ap.observacionJuridica}',
                style: TextStyle(
                  color: Cristal.ambar,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  height: 1.38,
                ),
              ),
            ),
          ],

          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              color: Cristal.vidrioSuave,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: ap.requiereSubsanacion ? Cristal.ambar : Cristal.borde,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: ap.tieneArchivoCargado
                        ? Cristal.rojoVidrio
                        : Cristal.vidrioFuerte,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    ap.tieneArchivoCargado ? ap.formatoCorto : 'PDF',
                    style: TextStyle(
                      color: ap.tieneArchivoCargado
                          ? Cristal.rojo
                          : Cristal.textoSuave,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ap.tieneArchivoCargado
                            ? (ap.archivoNombre ?? 'Documento cargado')
                            : 'Ningún archivo cargado aún',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: ap.tieneArchivoCargado
                              ? Cristal.texto
                              : Cristal.textoSuave,
                          fontSize: 13.2,
                          fontWeight: ap.tieneArchivoCargado
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                      if (ap.tieneArchivoCargado)
                        Text(
                          '${ap.formatoCorto}${ap.tamanoFormateado.isNotEmpty ? " · ${ap.tamanoFormateado}" : ""}',
                          style: TextStyle(
                            color: Cristal.textoSuave,
                            fontSize: 11.8,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (ap.tieneArchivoCargado) ...[
                  OutlinedButton(
                    onPressed: () => _verDocumentoCargado(exp, ap),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Cristal.texto,
                      backgroundColor: Cristal.vidrio,
                      side: BorderSide(color: Cristal.bordeFuerte),
                      minimumSize: const Size(54, 34),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: const Text(
                      'Ver',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                if (!ap.estaAprobado)
                  FilledButton(
                    onPressed: subiendoEste
                        ? null
                        : () => _seleccionarYSubirArchivo(exp, ap),
                    style: FilledButton.styleFrom(
                      backgroundColor: ap.requiereSubsanacion
                          ? Cristal.legible(const Color(0xFFD97706))
                          : Cristal.acento,
                      minimumSize: const Size(80, 34),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 8,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: Text(
                      subiendoEste
                          ? 'Subiendo...'
                          : ap.requiereSubsanacion
                          ? 'Subir corrección'
                          : ap.tieneArchivoCargado
                          ? 'Cambiar'
                          : 'Subir',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
