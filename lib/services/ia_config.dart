/// Configuración compartida de los modelos de Gemini (Firebase AI Logic).
class IaConfig {
  IaConfig._();

  /// Modelo usado por el Copiloto IA y el análisis de documentos. Google
  /// retira versiones antiguas para proyectos nuevos: si Gemini responde 404
  /// "no longer available", actualizar aquí.
  static const String modeloGemini = 'gemini-3.8-flash';

  /// Copiloto IA visible para los usuarios. Está oculto mientras tanto; para
  /// lanzarlo, cambiar a `true` (o compilar con
  /// `--dart-define=COPILOTO_IA=true`). Apagado, la app tampoco llama a
  /// Gemini en el análisis de documentos.
  static const bool copilotoVisible = bool.fromEnvironment('COPILOTO_IA');
}
