import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/pqrs_bandeja_service.dart';
import '../tema/cristal.dart';

class BotonNotificacionesSoporte extends StatefulWidget {
  const BotonNotificacionesSoporte({super.key}) : enMenu = false;

  const BotonNotificacionesSoporte.enMenu({super.key}) : enMenu = true;

  final bool enMenu;

  @override
  State<BotonNotificacionesSoporte> createState() =>
      _BotonNotificacionesSoporteState();
}

class _BotonNotificacionesSoporteState
    extends State<BotonNotificacionesSoporte> {
  late final _usuarios = FirebaseAuth.instance.authStateChanges();
  String? _uid;
  Stream<List<SolicitudBuzon>>? _mensajes;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: _usuarios,
      initialData: FirebaseAuth.instance.currentUser,
      builder: (context, sesion) {
        final uid = sesion.data?.uid;
        if (_uid != uid) {
          _uid = uid;
          _mensajes = uid == null
              ? null
              : PqrsBandejaService.misSolicitudes(uid);
        }
        if (uid == null) {
          return widget.enMenu ? _contenido(0) : const SizedBox.shrink();
        }
        return StreamBuilder<List<SolicitudBuzon>>(
          stream: _mensajes,
          key: ValueKey(uid),
          builder: (context, snapshot) {
            final nuevas =
                snapshot.data?.where((mensaje) => mensaje.sinLeer).length ?? 0;
            return _contenido(nuevas);
          },
        );
      },
    );
  }

  Widget _contenido(int nuevas) {
    final aviso = Badge(
      isLabelVisible: nuevas > 0,
      label: Text(nuevas > 99 ? '99+' : '$nuevas'),
      child: Icon(
        nuevas == 0
            ? Icons.mark_email_read_outlined
            : Icons.mark_email_unread_rounded,
        size: 18,
        color: nuevas == 0 ? Cristal.texto : Cristal.dorado,
      ),
    );
    if (widget.enMenu) {
      return Row(
        children: [
          aviso,
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              'Mensajes de soporte',
              style: TextStyle(
                color: Cristal.texto,
                fontSize: 13.3,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      );
    }
    return IconButton(
      tooltip: nuevas == 0
          ? 'Mensajes de soporte'
          : 'Soporte · $nuevas sin leer',
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints.tightFor(width: 34, height: 34),
      padding: EdgeInsets.zero,
      icon: aviso,
      onPressed: () => Navigator.of(context).pushNamed('/mis-solicitudes'),
    );
  }
}
