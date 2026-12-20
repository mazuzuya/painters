import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ui/game_view.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Draw edge to edge; the HUD keeps to the safe area itself.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  runApp(const InkboundApp());
}

class InkboundApp extends StatelessWidget {
  const InkboundApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Painter of Echoes',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(fontFamily: 'Fredoka', scaffoldBackgroundColor: const Color(0xFF0e0e10)),
      home: const Scaffold(body: GameView()),
    );
  }
}
