import 'package:flutter/material.dart';
import 'package:luna_comics/screens/home_page.dart';

void main() {
  runApp(const MyApp());
}

// MAIN WIDGET TREE
class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Luna Library',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
        visualDensity: VisualDensity.compact,
        iconTheme: const IconThemeData(size: 19),
        appBarTheme: const AppBarTheme(
          elevation: 0,
          scrolledUnderElevation: 0,
          toolbarHeight: 48,
          titleTextStyle: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        cardTheme: const CardThemeData(
          elevation: 0,
          shadowColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          margin: EdgeInsets.zero,
        ),
        floatingActionButtonTheme: const FloatingActionButtonThemeData(
          elevation: 0,
          focusElevation: 0,
          hoverElevation: 0,
          highlightElevation: 0,
        ),
        bottomSheetTheme: const BottomSheetThemeData(elevation: 0),
        dialogTheme: const DialogThemeData(elevation: 0),
        filledButtonTheme: FilledButtonThemeData(
          style: ButtonStyle(
            elevation: const WidgetStatePropertyAll<double>(0),
            minimumSize: const WidgetStatePropertyAll<Size?>(Size(0, 44)),
            padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
              EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            ),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: ButtonStyle(
            minimumSize: const WidgetStatePropertyAll<Size?>(Size(0, 42)),
            padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
              EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            ),
          ),
        ),
      ),
      home: const HomePage(),
    );
  }
}
