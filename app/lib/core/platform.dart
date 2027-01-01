import 'dart:io';

/// Nos testes, permite abrir as telas de computador em qualquer sistema.
bool? debugDesktop;

/// Computador com Windows: mais espaço de tela, placa de vídeo, pastas e atalhos.
bool get desktop => debugDesktop ?? Platform.isWindows;
String get deviceWord => desktop ? 'computador' : 'celular';

/// Maior duração que o aplicativo oferece, em segundos.
int get maxSeconds => desktop ? 480 : 240;
