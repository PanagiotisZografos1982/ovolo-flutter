import 'package:material_ui/material_ui.dart';

import 'core/app/app_dependencies.dart';
import 'core/app/app_shell.dart';
import 'core/theme/ovolo_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(await initializeApp());
}

/// Builds the application only after its shared dependencies are ready.
Future<Widget> initializeApp({
  Future<AppDependencies> Function()? openDependencies,
}) async {
  try {
    final dependencies = await (openDependencies ?? AppDependencies.open)();
    return MyApp(dependencies: dependencies);
  } catch (error, stackTrace) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        context: ErrorDescription('while initializing Ovolo'),
      ),
    );
    return MaterialApp(
      title: 'Ovolo',
      theme: OvoloTheme.light,
      home: const Scaffold(
        body: Center(
          child: Text('Unable to start Ovolo. Please restart the app.'),
        ),
      ),
    );
  }
}

class MyApp extends StatelessWidget {
  const MyApp({super.key, this.dependencies});

  // The shell can also be rendered independently in widget tests.
  final AppDependencies? dependencies;

  // This widget is the root of your application.
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Ovolo',
      theme: OvoloTheme.light,
      home: AppShell(dependencies: dependencies),
    );
  }
}
