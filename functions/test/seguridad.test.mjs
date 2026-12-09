// Pruebas de las reglas de Firestore contra el emulador: cada bloqueo de la
// auditoría de seguridad (rama security-audit) se demuestra con una petición
// real, sin sesión (quien solo tiene el enlace) o con usuarios del emulador.
import assert from 'node:assert/strict';
import { randomBytes, randomUUID } from 'node:crypto';
import test from 'node:test';
import { initializeApp, getApps } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';

const conEmuladores = !!(process.env.FIRESTORE_EMULATOR_HOST &&
  process.env.FIREBASE_AUTH_EMULATOR_HOST);

function valor(v) {
  if (v === null) return { nullValue: null };
  if (typeof v === 'boolean') return { booleanValue: v };
  if (typeof v === 'number') return Number.isInteger(v) ? { integerValue: String(v) } : { doubleValue: v };
  if (typeof v === 'string') return { stringValue: v };
  if (Array.isArray(v)) return { arrayValue: { values: v.map(valor) } };
  return { mapValue: { fields: campos(v) } };
}
const campos = (obj) => Object.fromEntries(Object.entries(obj).map(([k, v]) => [k, valor(v)]));

test('las reglas bloquean los accesos indebidos de la auditoría', { skip: !conEmuladores }, async () => {
  if (!getApps().length) initializeApp();
  const db = getFirestore();
  const auth = getAuth();
  const base = `http://${process.env.FIRESTORE_EMULATOR_HOST}/v1/projects/${process.env.GCLOUD_PROJECT}/databases/(default)/documents`;
  const baseAuth = `http://${process.env.FIREBASE_AUTH_EMULATOR_HOST}`;

  async function sesion({ email = `seg-${randomUUID()}@example.com`, verificado = true } = {}) {
    const password = 'Pruebas-seguridad-26';
    const { uid } = await auth.createUser({ email, password, emailVerified: verificado });
    const r = await fetch(`${baseAuth}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=local`, {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ email, password, returnSecureToken: true }),
    });
    return { uid, email, idToken: (await r.json()).idToken };
  }
  const pedir = (ruta, { usuario, metodo = 'GET', datos, mascara } = {}) => {
    const q = mascara ? '?' + mascara.map((m) => `updateMask.fieldPaths=${m}`).join('&') : '';
    return fetch(`${base}/${ruta}${q}`, {
      method: metodo,
      headers: {
        'Content-Type': 'application/json',
        ...(usuario ? { Authorization: `Bearer ${usuario.idToken}` } : {}),
      },
      ...(datos ? { body: JSON.stringify({ fields: campos(datos) }) } : {}),
    });
  };

  // --- Enlace del contratista desactivable -------------------------------
  const token = randomBytes(16).toString('hex');
  const expediente = {
    tokenInvitado: token, numeroContrato: 'CPS-SEG-1', objetoContrato: 'Objeto',
    creadoPorUid: 'equipo-x', equipoUid: 'equipo-x',
    apartados: [{ id: 'apt-aprobado' }, { id: 'apt-pendiente' }],
    trazabilidad: [],
    decisiones: { 'apt-aprobado': { estado: 'APROBADO', version: 1 } },
  };
  await db.doc(`expedientes_juridicos/${token}`).set(expediente);
  await db.doc(`expedientes_juridicos/${token}/archivos/apt-aprobado`).set({ archivoBase64: 'QUJD' });

  assert.equal((await pedir(`expedientes_juridicos/${token}`)).status, 403,
    'un enlace vigente tampoco abre el expediente a visitantes');

  // Los archivos del expediente quedan privados incluso con un enlace.
  assert.equal((await pedir(`expedientes_juridicos/${token}/archivos/apt-aprobado`, {
    metodo: 'PATCH', datos: { archivoBase64: 'T1RSTw==' },
  })).status, 403, 'no se reemplaza un archivo aprobado');
  assert.equal((await pedir(`expedientes_juridicos/${token}/archivos/apt-pendiente`, {
    metodo: 'PATCH', datos: { archivoBase64: 'TlVFVk8=' },
  })).status, 403, 'el visitante no sube un documento pendiente');

  // Desde el enlace no se tocan las decisiones del equipo ni el propio enlace.
  assert.equal((await pedir(`expedientes_juridicos/${token}`, {
    metodo: 'PATCH', mascara: ['decisiones'],
    datos: { decisiones: { 'apt-pendiente': { estado: 'APROBADO', version: 1 } } },
  })).status, 403, 'el contratista no se aprueba documentos');
  assert.equal((await pedir(`expedientes_juridicos/${token}`, {
    metodo: 'PATCH', mascara: ['enlaceDesactivado'], datos: { enlaceDesactivado: false },
  })).status, 403, 'el contratista no maneja el enlace');

  // El equipo desactiva el enlace: ya no se lee ni se escribe con él.
  await db.doc(`expedientes_juridicos/${token}`).update({ enlaceDesactivado: true });
  assert.equal((await pedir(`expedientes_juridicos/${token}`)).status, 403,
    'enlace desactivado: no se lee');
  assert.equal((await pedir(`expedientes_juridicos/${token}/archivos/apt-aprobado`)).status, 403,
    'enlace desactivado: no se leen sus archivos');
  assert.equal((await pedir(`expedientes_juridicos/${token}/archivos/apt-pendiente`, {
    metodo: 'PATCH', datos: { archivoBase64: 'T1RSTw==' },
  })).status, 403, 'enlace desactivado: no se suben archivos');

  // --- Invitaciones del equipo: solo con el correo verificado ---------------
  const correo = `abogado-${randomUUID()}@example.com`;
  await db.doc(`miembros_equipo/${correo}`).set({ email: correo, masterUid: 'equipo-x', estado: 'activo' });
  const sinVerificar = await sesion({ email: correo, verificado: false });
  assert.equal((await pedir(`miembros_equipo/${correo}`, { usuario: sinVerificar })).status, 403,
    'con el correo sin verificar no se lee la invitación');
  await auth.updateUser(sinVerificar.uid, { emailVerified: true });
  const abogado = await sesion({ email: correo + '.confirmado' });
  await db.doc(`miembros_equipo/${abogado.email}`).set({
    email: abogado.email, masterUid: 'equipo-x', estado: 'activo',
  });
  assert.equal((await pedir(`miembros_equipo/${abogado.email}`, { usuario: abogado })).status, 403,
    'la membresía anterior no abre el módulo mientras está reservado');
  const verificado = await sesion({ email: `otro-${randomUUID()}@example.com` });
  assert.equal((await pedir(`miembros_equipo/${correo}`, { usuario: verificado })).status, 403,
    'nadie lee la invitación de otro correo');

  // --- Perfiles: sin escalar privilegios ni leer los de otros ---------------
  const ana = await sesion();
  const beto = await sesion();
  await db.doc(`usuarios/${ana.uid}`).set({ uid: ana.uid, email: ana.email, rolesActivos: ['contratista'] });
  assert.equal((await pedir(`usuarios/${ana.uid}`, { usuario: beto })).status, 403,
    'no se lee el perfil de otro');
  assert.equal((await pedir(`usuarios/${ana.uid}`, {
    usuario: ana, metodo: 'PATCH', mascara: ['rolesActivos'],
    datos: { rolesActivos: ['contratista', 'equipo_juridico'] },
  })).status, 403, 'no se agrega un rol de pago');
  assert.equal((await pedir(`usuarios/${ana.uid}`, {
    usuario: ana, metodo: 'PATCH', mascara: ['rolesActivos'],
    datos: { rolesActivos: ['contratista', 'juridico_supervision'] },
  })).status, 403, 'no se acumula un rol gratuito');
  assert.equal((await pedir(`usuarios/${ana.uid}`, {
    usuario: ana, metodo: 'PATCH', mascara: ['rolSolicitadoRegistro'],
    datos: { rolSolicitadoRegistro: 'supervisor_contratos' },
  })).status, 403, 'no se cambia a un rol privado');
  assert.equal((await pedir(`usuarios/${beto.uid}`, {
    usuario: beto, metodo: 'PATCH',
    datos: { uid: beto.uid, rolesActivos: [], rolInicialRegistro: 'equipo_juridico' },
  })).status, 403, 'no se crea un perfil con un rol privado');
  assert.equal((await pedir(`usuarios/${ana.uid}`, {
    usuario: ana, metodo: 'PATCH', mascara: ['pagoWompiActivo'], datos: { pagoWompiActivo: true },
  })).status, 403, 'no se marca un pago');
  assert.equal((await pedir(`accesos_planes/${ana.uid}`, {
    usuario: ana, metodo: 'PATCH', datos: { historicos: ['equipo_juridico'] },
  })).status, 403, 'no se escriben vigencias');
  assert.equal((await pedir('limites_cedula/' + ana.uid, { usuario: ana })).status, 403,
    'los límites de intentos son solo del servidor');
});

test('los favoritos de la cuenta solo los lee y escribe su dueño', { skip: !conEmuladores }, async () => {
  if (!getApps().length) initializeApp();
  const auth = getAuth();
  const proyecto = process.env.GCLOUD_PROJECT;
  const raiz = `projects/${proyecto}/databases/(default)/documents`;
  const base = `http://${process.env.FIRESTORE_EMULATOR_HOST}/v1/${raiz}`;
  const baseAuth = `http://${process.env.FIREBASE_AUTH_EMULATOR_HOST}`;
  async function sesion() {
    const email = `fav-${randomUUID()}@example.com`;
    const password = 'Pruebas-favoritos-26';
    const { uid } = await auth.createUser({ email, password, emailVerified: true });
    const r = await fetch(`${baseAuth}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=local`, {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ email, password, returnSecureToken: true }),
    });
    return { uid, idToken: (await r.json()).idToken };
  }
  // Igual que el SDK: lista + marca de tiempo del servidor.
  const guardar = (usuario, uid, tipo, items, extra = {}) => fetch(`${base}:commit`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${usuario.idToken}` },
    body: JSON.stringify({
      writes: [{
        update: { name: `${raiz}/usuarios/${uid}/favoritos/${tipo}`, fields: campos({ items, ...extra }) },
        updateTransforms: [{ fieldPath: 'actualizado', setToServerValue: 'REQUEST_TIME' }],
      }],
    }),
  });
  const leer = (usuario, uid, tipo) => fetch(`${base}/usuarios/${uid}/favoritos/${tipo}`, {
    headers: { Authorization: `Bearer ${usuario.idToken}` },
  });

  const duena = await sesion();
  const otra = await sesion();
  const item = JSON.stringify({ id: '123', nombre: 'Perfil' });

  assert.equal((await guardar(duena, duena.uid, 'contratistas', [item])).status, 200,
    'la dueña guarda sus favoritos');
  assert.equal((await leer(duena, duena.uid, 'contratistas')).status, 200,
    'la dueña los lee desde otro equipo');
  assert.equal((await leer(otra, duena.uid, 'contratistas')).status, 403,
    'otra cuenta no los lee');
  assert.equal((await guardar(otra, duena.uid, 'contratistas', [item])).status, 403,
    'otra cuenta no los escribe');
  assert.equal((await guardar(duena, duena.uid, 'otros', [item])).status, 403,
    'solo existen los tipos contratos y contratistas');
  assert.equal((await guardar(duena, duena.uid, 'contratos', [item], { extra: 'x' })).status, 403,
    'no se agregan campos ajenos');
  assert.equal((await guardar(duena, duena.uid, 'contratos', Array(301).fill(item))).status, 403,
    'la lista está acotada');
});

test('las señales de control solo se leen con sesión y nadie las escribe', { skip: !conEmuladores }, async () => {
  if (!getApps().length) initializeApp();
  const db = getFirestore();
  const auth = getAuth();
  const base = `http://${process.env.FIRESTORE_EMULATOR_HOST}/v1/projects/${process.env.GCLOUD_PROJECT}/databases/(default)/documents`;
  const baseAuth = `http://${process.env.FIREBASE_AUTH_EMULATOR_HOST}`;
  const email = `senales-${randomUUID()}@example.com`;
  const password = 'Pruebas-senales-26';
  await auth.createUser({ email, password, emailVerified: true });
  const r = await fetch(`${baseAuth}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=local`, {
    method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password, returnSecureToken: true }),
  });
  const { idToken } = await r.json();
  const con = { Authorization: `Bearer ${idToken}`, 'Content-Type': 'application/json' };

  await db.doc('senales/prueba_1').set({ regla: 'pagos_mayores', departamento: 'Cesar' });
  await db.doc('senales_estado/actual').set({ nuevas: 1 });

  assert.equal((await fetch(`${base}/senales/prueba_1`, { headers: con })).status, 200,
    'con sesión se lee una señal');
  assert.equal((await fetch(`${base}/senales`, { headers: con })).status, 200,
    'con sesión se listan');
  assert.equal((await fetch(`${base}/senales_estado/actual`, { headers: con })).status, 200,
    'con sesión se lee la última actualización');
  assert.equal((await fetch(`${base}/senales/prueba_1`)).status, 403, 'sin sesión no se leen');
  assert.equal((await fetch(`${base}/senales?documentId=prueba_2`, {
    method: 'POST', headers: con, body: JSON.stringify({ fields: campos({ regla: 'x' }) }),
  })).status, 403, 'nadie crea señales desde la app');
  assert.equal((await fetch(`${base}/senales/prueba_1`, { method: 'DELETE', headers: con })).status, 403,
    'nadie las borra desde la app');
});
