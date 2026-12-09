import 'package:flutter/material.dart';

import '../../tema/cristal.dart';
import '../gestion_contractual/estilo_contractual.dart';
import 'senales_mosaico.dart';

class AlertasSection extends StatelessWidget {
  const AlertasSection({super.key});

  @override
  Widget build(BuildContext context) {
    final mobile = MediaQuery.sizeOf(context).width < 768;
    return ColoredBox(
      color: Cristal.vidrioSuave,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          mobile ? 16 : 40,
          mobile ? 18 : 26,
          mobile ? 16 : 40,
          36,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Alertas',
                  style: EstiloContractual.titulo.copyWith(
                    fontSize: mobile ? 26 : 32,
                  ),
                ),
                const SizedBox(height: 8),
                const SenalesMosaico(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
