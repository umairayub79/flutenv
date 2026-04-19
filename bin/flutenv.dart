import 'dart:io';
import 'package:flutenv/flutenv.dart';

void main(List<String> args) async {
  final exitCode = await runFlutenv(args);
  exit(exitCode);
}
