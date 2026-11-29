import 'package:flutter/widgets.dart';

import 'app/timbre_app.dart';
import 'ble/ble.dart';
import 'core/core.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  final controller = AppController(
    liveBleServiceFactory: (catalog) =>
        UniversalBleEdifierService(catalog: catalog),
  );
  await controller.initialize(launchArgs: args);

  runApp(TimbreApp(controller: controller));
}
