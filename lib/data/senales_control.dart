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
      titulo: 'Ejecución antes de la firma',
      corto: 'Inicio antes de firma',
      explicacion:
          'La fecha de inicio registrada es anterior a la firma del contrato. '
          'Puede ser un error de registro o un hecho cumplido; conviene revisar '
          'el acta de inicio y el registro presupuestal.',
      norma: 'Ley 80 de 1993, art. 41 · Decreto 111 de 1996, art. 71',
      color: Color(0xFFE5484D),
      icono: Icons.event_busy_outlined,
    ),
    SenalControl(
      id: 'pagos_mayores',
      titulo: 'Pagos por encima del valor',
      corto: 'Pagos mayores',
      explicacion:
          'Lo pagado supera el valor registrado del contrato. Puede faltar '
          'registrar una adición; conviene verificar las modificaciones y su '
          'respaldo presupuestal.',
      norma: 'Ley 80 de 1993, art. 40 parágrafo · Decreto 111 de 1996, art. 71',
      color: Color(0xFFF76B15),
      icono: Icons.trending_up_rounded,
    ),
    SenalControl(
      id: 'contratista_supervisor',
      titulo: 'Contratista y supervisor coinciden',
      corto: 'Contratista = supervisor',
      explicacion:
          'El documento del contratista es el mismo del supervisor registrado. '
          'Puede ser un error de digitación; si no lo es, nadie vigila al '
          'contratista de forma independiente.',
      norma: 'Ley 1474 de 2011, arts. 83 y 84 · Ley 1437 de 2011, art. 11',
      color: Color(0xFF8E4EC6),
      icono: Icons.visibility_off_outlined,
    ),
    SenalControl(
      id: 'contratista_ordenador',
      titulo: 'Contratista y ordenador del gasto coinciden',
      corto: 'Contratista = ordenador',
      explicacion:
          'El documento del contratista es el mismo del ordenador del gasto. '
          'Conviene revisar si es un error de registro o un posible conflicto '
          'de interés.',
      norma: 'Ley 80 de 1993, art. 8 · Ley 1437 de 2011, art. 11',
      color: Color(0xFFD6409F),
      icono: Icons.how_to_reg_outlined,
    ),
    SenalControl(
      id: 'posible_fraccionamiento',
      titulo: 'Varios contratos el mismo día',
      corto: 'Posible fraccionamiento',
      explicacion:
          'La entidad firmó tres o más contratos directos o de mínima cuantía '
          'con el mismo contratista el mismo día. Conviene revisar si el objeto '
          'es uno solo dividido para evitar otra modalidad.',
      norma: 'Ley 80 de 1993, art. 24 · Ley 1150 de 2007, art. 2',
      color: Color(0xFFFFB224),
      icono: Icons.call_split_rounded,
    ),
    SenalControl(
      id: 'ley_garantias',
      titulo: 'Contratación directa en Ley de Garantías',
      corto: 'Ley de Garantías',
      explicacion:
          'La entidad firmó contratos directos durante el periodo electoral de '
          'Ley de Garantías. Ya se descartaron convenios interadministrativos, '
          'arrendamientos, urgencias y crédito público; conviene revisar en qué '
          'excepción se apoya cada uno o si el proceso empezó antes del periodo.',
      norma: 'Ley 996 de 2005, art. 33',
      color: Color(0xFF00A2C7),
      icono: Icons.how_to_vote_outlined,
    ),
  ];

  static SenalControl? porId(String? id) {
    for (final s in catalogo) {
      if (s.id == id) return s;
    }
    return null;
  }
}
