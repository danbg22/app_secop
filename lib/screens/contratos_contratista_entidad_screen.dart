import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/historial_contratista_service.dart';
import '../tema/cristal.dart';
import '../utils/banderas_control.dart';
import '../utils/nit.dart';
import 'detalle_screen.dart';
import 'perfil_contratista_screen.dart';

/// Contratos de un contratista con una entidad (SECOP I y II), desde la
/// pestaña Contratistas del perfil de la entidad. Cada contrato abre su
/// detalle; el perfil completo del contratista queda a un botón.
class ContratosContratistaEntidadScreen extends StatefulWidget {
  const ContratosContratistaEntidadScreen({
    super.key,
    required this.contratista,
    required this.documento,
    required this.entidad,
    required this.nitEntidad,
  });

  final String contratista;
  final String documento;
  final String entidad;
  final String nitEntidad;

  @override
  State<ContratosContratistaEntidadScreen> createState() =>
      _ContratosContratistaEntidadScreenState();
}

class _ContratosContratistaEntidadScreenState
    extends State<ContratosContratistaEntidadScreen> {
  late Future<({List<Map<String, dynamic>> contratos, bool parcial})>
  _contratos = _consultar();

  static final _cop = NumberFormat.currency(
    locale: 'es_CO',
    symbol: r'$',
    decimalDigits: 0,
  );

  Future<({List<Map<String, dynamic>> contratos, bool parcial})>
  _consultar() async {
    final historial = await HistorialContratistaService.consultar(
      nombre: widget.contratista,
      documento: widget.documento,
    );
    final base = Nit.formasNumericas(widget.nitEntidad).firstOrNull;
    final propios = [
      for (final c in historial.contratos)
        if (base != null &&
            Nit.formasNumericas('${c['nit_entidad'] ?? ''}').firstOrNull ==
                base)
          c,
    ];
    return (contratos: propios, parcial: historial.parcial);
  }

  void _verPerfil() => Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => PerfilContratistaScreen(
        nombreContratista: widget.contratista,
        nombreBuscado: widget.contratista,
        nit: widget.documento,
        documentoProveedor: widget.documento,
      ),
    ),
  );

  static double _valor(Map<String, dynamic> c) =>
      double.tryParse('${c['valor_del_contrato'] ?? ''}') ?? 0;

  @override
  Widget build(BuildContext context) {
    final angosto = MediaQuery.sizeOf(context).width < 700;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: FutureBuilder(
          future: _contratos,
          builder: (context, snap) {
            final datos = snap.data;
            final contratos = datos?.contratos ?? const [];
            final total = contratos.fold<double>(0, (s, c) => s + _valor(c));
            return ListView(
              padding: EdgeInsets.fromLTRB(
                angosto ? 16 : 32,
                angosto ? 14 : 22,
                angosto ? 16 : 32,
                36,
              ),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1040),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _encabezado(angosto),
                        const SizedBox(height: 18),
                        if (snap.connectionState != ConnectionState.done)
                          const Padding(
                            padding: EdgeInsets.all(40),
                            child: Center(child: CircularProgressIndicator()),
                          )
                        else if (snap.hasError)
                          _mensaje(
                            'No pudimos consultar los contratos en este momento.',
                            accion: TextButton.icon(
                              onPressed: () =>
                                  setState(() => _contratos = _consultar()),
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('Reintentar'),
                            ),
                          )
                        else ...[
                          _resumen(contratos.length, total, datos!.parcial),
                          const SizedBox(height: 14),
                          if (contratos.isEmpty)
                            _mensaje(
                              'No encontramos contratos de este contratista con la entidad en '
                              'los datos abiertos de SECOP. Puedes revisar su perfil completo.',
                            )
                          else
                            for (final c in contratos) _tarjeta(c),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _encabezado(bool angosto) {
    final titulo = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.contratista,
          style: TextStyle(
            color: Cristal.texto,
            fontSize: angosto ? 20 : 24,
            fontWeight: FontWeight.w800,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          [
            if (widget.documento.isNotEmpty) 'Documento ${widget.documento}',
            'Contratos con ${widget.entidad}',
          ].join(' · '),
          style: TextStyle(color: Cristal.textoMedio, fontSize: 13.5),
        ),
      ],
    );
    final boton = OutlinedButton.icon(
      onPressed: _verPerfil,
      icon: const Icon(Icons.person_search_outlined, size: 18),
      label: const Text('Ver perfil del contratista'),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconButton(
              tooltip: 'Volver',
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            const SizedBox(width: 6),
            Expanded(child: titulo),
            if (!angosto) ...[const SizedBox(width: 12), boton],
          ],
        ),
        if (angosto) ...[
          const SizedBox(height: 12),
          Align(alignment: Alignment.centerLeft, child: boton),
        ],
      ],
    );
  }

  Widget _resumen(int cantidad, double total, bool parcial) => Text(
    [
      cantidad == 1 ? '1 contrato' : '$cantidad contratos',
      if (cantidad > 0) _cop.format(total),
      if (parcial) 'consulta incompleta: alguna fuente no respondió',
    ].join(' · '),
    style: TextStyle(
      color: Cristal.texto,
      fontSize: 14,
      fontWeight: FontWeight.w700,
    ),
  );

  Widget _mensaje(String texto, {Widget? accion}) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: Cristal.vidrio,
      borderRadius: BorderRadius.circular(Cristal.radioTarjeta),
      border: Border.all(color: Cristal.borde),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(texto, style: TextStyle(color: Cristal.textoMedio)),
        ?accion,
      ],
    ),
  );

  Widget _tarjeta(Map<String, dynamic> c) {
    String campo(String k) {
      final v = '${c[k] ?? ''}'.trim();
      return v.toLowerCase() == 'no definido' ? '' : v;
    }

    final firma = BanderasControl.fecha(c['fecha_de_firma']);
    final referencia = campo('referencia_del_contrato');
    final objeto = campo('objeto_del_contrato').isNotEmpty
        ? campo('objeto_del_contrato')
        : campo('descripcion_del_proceso');
    final datos = [
      if (firma != null) 'Firmado ${fechaDiaMesAnio(firma)}',
      if (_valor(c) > 0) _cop.format(_valor(c)),
      if (campo('modalidad_de_contratacion').isNotEmpty)
        campo('modalidad_de_contratacion'),
      if (campo('estado_contrato').isNotEmpty) campo('estado_contrato'),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Cristal.vidrio,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Cristal.radioTarjeta),
          side: BorderSide(color: Cristal.borde),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(Cristal.radioTarjeta),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => DetalleContratoScreen(contrato: c),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (referencia.isNotEmpty)
                        Text(
                          referencia,
                          style: TextStyle(
                            color: Cristal.acentoClaro,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      Text(
                        objeto.isEmpty
                            ? 'Contrato sin objeto publicado'
                            : objeto,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Cristal.texto,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        datos.join(' · '),
                        style: TextStyle(
                          color: Cristal.textoSuave,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(Icons.chevron_right_rounded, color: Cristal.textoSuave),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
