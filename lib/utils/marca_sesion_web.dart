import 'package:web/web.dart' as web;

/// Cookie de sesión (sin fecha de vencimiento): la comparten todas las
/// pestañas y el navegador la borra al cerrarse. Sirve para saber si la
/// sesión de quien no marcó "Mantener la sesión iniciada" sigue en el mismo
/// uso del navegador.
const _nombre = 'cl_sesion_activa';

bool hayMarcaDeSesion() =>
    web.document.cookie.split(';').any((c) => c.trim() == '$_nombre=1');

void marcarSesion() {
  web.document.cookie = '$_nombre=1; path=/; SameSite=Lax; Secure';
}

void borrarMarcaDeSesion() {
  web.document.cookie = '$_nombre=; path=/; Max-Age=0; SameSite=Lax; Secure';
}
