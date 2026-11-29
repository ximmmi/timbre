import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timbre/app/timbre_app.dart';
import 'package:timbre/core/core.dart';

class _OfflineStubHttpClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    return http.StreamedResponse(const Stream<List<int>>.empty(), 404);
  }
}

void main() {
  testWidgets('TimbreApp boots cleanly in Demo Mode', (tester) async {
    tester.view.physicalSize = const Size(1200, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    SharedPreferences.setMockInitialValues(<String, Object>{});

    final catalog = CatalogRepository();
    await tester.runAsync(catalog.load);
    final demoService = DemoEdifierBleService(
      catalog: catalog,
      simulatedLatency: Duration.zero,
    );
    final controller = AppController(
      catalog: catalog,
      imageCache: ImageCacheService(client: _OfflineStubHttpClient()),
      updateService: UpdateService(client: _OfflineStubHttpClient()),
      demoBleService: demoService,
      enableDesktopIntegration: false,
    );
    addTearDown(controller.dispose);
    await controller.initialize();
    controller.setKeepAliveEnabled(false);

    await tester.pumpWidget(TimbreApp(controller: controller));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text(AppMetadata.appName), findsWidgets);
    expect(controller.isDemoMode, isTrue);
    expect(controller.deviceState.isConnected, isTrue);
  });
}
