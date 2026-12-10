import 'package:flutter/material.dart';

/// Tipo de señal de control que la revisión diaria detecta en los contratos.
/// Cada una es un caso para revisar, no la afirmación de una falta: el texto
/// dice qué se observó y qué norma conviene contrastar.
class SenalControl {
  const SenalControl({
    required this.id,
    required this.titulo,
    required this.corto,
    required this.explicacion,
    required this.norma,
    required this.color,
    required this.icono,
  });

  /// Igual al campo `regla` que guarda la función `generarSenales`.
  final String id;
  final String titulo;

  /// Nombre breve para la leyenda y los filtros.
  final String corto;
  final String explicacion;
  final String norma;

  /// Tono base; se pasa por `Cristal.brillante` al pintarlo.
  final Color color;
  final IconData icono;

  static const catalogo = <SenalControl>[
    SenalControl(
      id: 'inicio_antes_firma',
      titulo: 'Inicio registrado antes de la firma',
      corto: 'Inicio antes de firmar',
      explicacion:
          'La fecha de inicio registrada es anterior a la firma del contrato. '
          'Revise el acta de inicio y el registro presupuestal para confirmar '
          'las fechas.',
      norma: 'Ley 80 de 1993, art. 41 · Decreto 111 de 1996, art. 71',
      color: Color(0xFFE5484D),
      icono: Icons.event_busy_outlined,
    ),
    SenalControl(
      id: 'pagos_mayores',
      titulo: 'Pagos por encima del valor del contrato',
      corto: 'Pagos por encima del valor',
      explicacion:
          'Lo pagado supera el valor registrado del contrato. Revise las '
          'modificaciones y los pagos para comprobar si falta registrar una adición.',
      norma: 'Ley 80 de 1993, art. 40 parágrafo · Decreto 111 de 1996, art. 71',
      color: Color(0xFFF76B15),
      icono: Icons.trending_up_rounded,
    ),
    SenalControl(
      id: 'contratista_supervisor',
      titulo: 'El contratista figura como su propio supervisor',
      corto: 'Mismo contratista y supervisor',
      explicacion:
          'SECOP muestra el mismo documento para el contratista y el supervisor. '
          'Revise el expediente para confirmar quién quedó a cargo de la supervisión.',
      norma: 'Ley 1474 de 2011, arts. 83 y 84 · Ley 1437 de 2011, art. 11',
      color: Color(0xFF8E4EC6),
      icono: Icons.visibility_off_outlined,
    ),
    SenalControl(
      id: 'contratista_ordenador',
      titulo: 'El contratista figura como quien autoriza el gasto',
      corto: 'Mismo documento al autorizar',
      explicacion:
          'SECOP muestra el mismo documento para el contratista y la persona '
          'que autoriza el gasto. Revise el expediente para confirmar quién lo autorizó.',
      norma: 'Ley 80 de 1993, art. 8 · Ley 1437 de 2011, art. 11',
      color: Color(0xFFD6409F),
      icono: Icons.how_to_reg_outlined,
    ),
    SenalControl(
      id: 'posible_fraccionamiento',
      titulo: 'Varios contratos con el mismo proveedor en un día',
      corto: 'Varios contratos en un día',
      explicacion:
          'La entidad firmó tres o más contratos directos o de mínima cuantía '
          'con el mismo proveedor en un día. Compare lo que se contrató en cada '
          'caso para saber si correspondía a una misma compra.',
      norma: 'Ley 80 de 1993, art. 24 · Ley 1150 de 2007, art. 2',
      color: Color(0xFFFFB224),
      icono: Icons.call_split_rounded,
    ),
    SenalControl(
      id: 'ley_garantias',
      titulo: 'Contratos directos en época electoral',
      corto: 'Ley de Garantías',
      explicacion:
          'La entidad firmó contratos directos durante la Ley de Garantías. '
          'Revise cuándo empezó cada proceso y en qué excepción se apoyó, '
          'si corresponde.',
      norma: 'Ley 996 de 2005, art. 33',
      color: Color(0xFF00A2C7),
      icono: Icons.how_to_vote_outlined,
    ),
    SenalControl(
      id: 'sin_supervisor',
      titulo: 'Pagos sin supervisor registrado',
      corto: 'Pagos sin supervisor registrado',
      explicacion:
          'La entidad tiene contratos en ejecución, firmados ese año, con '
          'pagos y con el nombre y el documento del supervisor vacíos o sin '
          'definir. Revise quién fue designado para supervisar cada uno.',
      norma: 'Ley 1474 de 2011, arts. 83 y 84',
      color: Color(0xFF0F9C8C),
      icono: Icons.person_search_outlined,
    ),
    SenalControl(
      id: 'plazo_vencido',
      titulo: 'Plazo vencido y contrato en ejecución',
      corto: 'Plazo vencido',
      explicacion:
          'La entidad tiene contratos, firmados ese año, que figuran en '
          'ejecución aunque su fecha de fin pasó hace 30 días o más. Revise '
          'si hubo prórrogas o si falta actualizar su estado o cerrarlos.',
      norma: 'Colombia Compra Eficiente · Guía de gestión contractual SECOP II',
      color: Color(0xFF436FD5),
      icono: Icons.timer_off_outlined,
    ),
    SenalControl(
      id: 'fin_antes_inicio',
      titulo: 'Fecha de fin anterior a la de inicio',
      corto: 'Fin antes del inicio',
      explicacion:
          'SECOP muestra una fecha de fin anterior a la de inicio. '
          'Compare las fechas registradas con el contrato y sus modificaciones.',
      norma: 'SECOP II · Fechas registradas en el expediente',
      color: Color(0xFFAC5C3D),
      icono: Icons.date_range_outlined,
    ),
  ];

  static SenalControl? porId(String? id) {
    for (final s in catalogo) {
      if (s.id == id) return s;
    }
    return null;
  }
}
