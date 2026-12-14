import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/errors/error_widget_app.dart';
import 'core/logging/log_bridge.dart';
import 'features/hosteleria/presentation/hosteleria_app.dart';

/// Punto de entrada de Lycoris Hosteleria (independiente de inventario y POS).
///
/// En **release mode** usa PostgreSQL compartido con el POS (si está configurado).
/// En **debug mode** o sin Postgres configurado, usa SQLite local (`.db` junto al ejecutable).
///
/// Build: `flutter build windows --release -t lib/main_hosteleria.dart`.
void main() {
  runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      // Que un error de render se vea como un aviso legible en vez de un
      // cuadro gris sin explicación (ver core/errors/error_widget_app.dart).
      instalarErrorWidgetDeApp();
      await LogBridge.instance.start();

      runApp(
        const ProviderScope(
          child: HosteleriaApp(),
        ),
      );
    },
    (error, stackTrace) {
      LogBridge.instance.push('$error\n$stackTrace');
    },
    zoneSpecification: ZoneSpecification(
      print: (self, parent, zone, line) {
        parent.print(zone, line);
        LogBridge.instance.push(line);
      },
    ),
  );
}