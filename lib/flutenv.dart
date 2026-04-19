import 'dart:io';

// ─────────────────────────────────────────────────────────────────────────────
// .env Parser
// ─────────────────────────────────────────────────────────────────────────────

/// Parses a .env file and returns a map of key-value pairs.
///
/// Supports:
///   - `KEY=VALUE`
///   - `KEY="VALUE"` or `KEY='VALUE'`  (quotes stripped)
///   - `# comment lines`  (ignored)
///   - Blank lines  (ignored)
///   - Inline comments: `KEY=VALUE  # this is ignored`
///   - Windows CRLF line endings
///   - Values containing `=` signs  (e.g. `TOKEN=abc=def`)
Map<String, String> parseEnvFile(String content) {
  final env = <String, String>{};

  for (final rawLine in content.split('\n')) {
    final line = rawLine.trimRight(); // strip trailing \r
    if (line.isEmpty || line.trimLeft().startsWith('#')) continue;

    final eqIndex = line.indexOf('=');
    if (eqIndex <= 0) continue;

    final key = line.substring(0, eqIndex).trim();
    String rawValue = line.substring(eqIndex + 1);

    rawValue = _stripInlineComment(rawValue).trim();

    if ((rawValue.startsWith('"') && rawValue.endsWith('"')) ||
        (rawValue.startsWith("'") && rawValue.endsWith("'"))) {
      rawValue = rawValue.substring(1, rawValue.length - 1);
    }

    if (key.isNotEmpty) env[key] = rawValue;
  }

  return env;
}

/// Strips an inline `#` comment from [value], respecting quoted strings.
String _stripInlineComment(String value) {
  var inSingleQuote = false;
  var inDoubleQuote = false;

  for (var i = 0; i < value.length; i++) {
    final ch = value[i];
    if (ch == "'" && !inDoubleQuote) {
      inSingleQuote = !inSingleQuote;
    } else if (ch == '"' && !inSingleQuote) {
      inDoubleQuote = !inDoubleQuote;
    } else if (ch == '#' && !inSingleQuote && !inDoubleQuote) {
      return value.substring(0, i);
    }
  }
  return value;
}

// ─────────────────────────────────────────────────────────────────────────────
// .env Loader
// ─────────────────────────────────────────────────────────────────────────────

/// Loads `.env` from [directory] (defaults to the current working directory).
///
/// Returns `null` if no `.env` file is found.
Map<String, String>? loadEnv({String? directory}) {
  final dir = directory ?? Directory.current.path;
  final envFile = File('$dir/.env');

  if (!envFile.existsSync()) return null;

  try {
    return parseEnvFile(envFile.readAsStringSync());
  } catch (e) {
    stderr.writeln('[flutenv] Warning: could not read .env — $e');
    return null;
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// init command
// ─────────────────────────────────────────────────────────────────────────────

/// Implements `flutenv init`:
///   1. Adds `.env` to `.gitignore` if not already present.
///   2. Warns if `.env` is listed under `assets:` in `pubspec.yaml`.
Future<int> runInit({String? directory}) async {
  final dir = directory ?? Directory.current.path;
  var hasIssues = false;

  // ── 1. .gitignore ────────────────────────────────────────────────────────
  final gitignoreFile = File('$dir/.gitignore');

  if (!gitignoreFile.existsSync()) {
    gitignoreFile.writeAsStringSync('.env\n');
    stdout.writeln('✅ Created .gitignore and added .env');
  } else {
    final lines = gitignoreFile.readAsLinesSync();
    final alreadyIgnored = lines.any((l) => l.trim() == '.env');

    if (alreadyIgnored) {
      stdout.writeln('✅ .env is already listed in .gitignore');
    } else {
      // Append with a trailing newline
      final content = gitignoreFile.readAsStringSync();
      final separator = content.endsWith('\n') ? '' : '\n';
      gitignoreFile.writeAsStringSync('$content$separator.env\n');
      stdout.writeln('✅ .env added to .gitignore');
    }
  }

  // ── 2. pubspec.yaml asset scan ───────────────────────────────────────────
  final pubspecFile = File('$dir/pubspec.yaml');

  if (pubspecFile.existsSync()) {
    final pubspecContent = pubspecFile.readAsStringSync();
    // Look for .env listed as an asset (handles various whitespace/quotes)
    final assetPattern =
        RegExp(r'''^\s*-\s+['"]?\.env['"]?\s*$''', multiLine: true);

    if (assetPattern.hasMatch(pubspecContent)) {
      stderr.writeln(
        "⚠️  Warning: Found '.env' listed under assets: in pubspec.yaml.\n"
        "   This will bundle your secrets as a plain file inside the APK.\n"
        "   Remove it from assets: and use flutenv to inject vars at build time.",
      );
      hasIssues = true;
    } else {
      stdout.writeln(
          '✅ pubspec.yaml looks clean — .env is not listed as an asset');
    }
  } else {
    stdout.writeln('ℹ️  No pubspec.yaml found — skipping asset check');
  }

  return hasIssues ? 1 : 0;
}

// ─────────────────────────────────────────────────────────────────────────────
// Main runner
// ─────────────────────────────────────────────────────────────────────────────

/// Entry point for the `flutenv` CLI.
///
/// Dispatches to [runInit] for `init`, or proxies through to `flutter`
/// with auto-injected `--dart-define` flags for all other subcommands.
Future<int> runFlutenv(List<String> args) async {
  // ── Help ──────────────────────────────────────────────────────────────────
  if (args.isEmpty ||
      args.contains('--help') ||
      args.contains('-h') ||
      args.contains('--flutenv-help')) {
    _printHelp();
    return 0;
  }

  // ── Init ──────────────────────────────────────────────────────────────────
  if (args.first == 'init') {
    return runInit();
  }

  // ── Load .env ─────────────────────────────────────────────────────────────
  final env = loadEnv();

  if (env == null) {
    stderr.writeln(
      '[flutenv] No .env file found in the current directory. '
      'Running flutter without extra --dart-define flags.',
    );
  } else if (env.isEmpty) {
    stderr.writeln(
      '[flutenv] .env file is empty. '
      'Running flutter without extra --dart-define flags.',
    );
  } else {
    stderr.writeln('[flutenv] Loaded ${env.length} variable(s) from .env');
  }

  // ── Build --dart-define args ──────────────────────────────────────────────
  final dartDefines = <String>[];
  if (env != null) {
    for (final entry in env.entries) {
      dartDefines.add('--dart-define=${entry.key}=${entry.value}');
    }
  }

  // ── Skip keys already supplied by the caller ──────────────────────────────
  final alreadyDefined = <String>{};
  for (final arg in args) {
    if (arg.startsWith('--dart-define=')) {
      final kv = arg.substring('--dart-define='.length);
      final eq = kv.indexOf('=');
      if (eq > 0) alreadyDefined.add(kv.substring(0, eq));
    }
  }

  final filteredDefines = dartDefines.where((d) {
    final kv = d.substring('--dart-define='.length);
    final eq = kv.indexOf('=');
    final key = eq > 0 ? kv.substring(0, eq) : kv;
    return !alreadyDefined.contains(key);
  }).toList();

  // ── Compose final flutter command ─────────────────────────────────────────
  final flutterArgs = [...args, ...filteredDefines];

  if (env != null && env.isNotEmpty) {
    final injected =
        env.keys.where((k) => !alreadyDefined.contains(k)).toList();
    if (injected.isNotEmpty) {
      stderr.writeln('[flutenv] Injecting keys: ${injected.join(', ')}');
    }
  }

  stderr.writeln('[flutenv] → flutter ${flutterArgs.join(' ')}');
  stderr.writeln('');

  // ── Spawn flutter ─────────────────────────────────────────────────────────
  final process = await Process.start(
    'flutter',
    flutterArgs,
    mode: ProcessStartMode.inheritStdio,
    runInShell: true,
  );

  return process.exitCode;
}

// ─────────────────────────────────────────────────────────────────────────────
// Help text
// ─────────────────────────────────────────────────────────────────────────────

void _printHelp() {
  stdout.writeln('''
flutenv — Secure Flutter environment variable injection
=======================================================

Usage:
  flutenv <command> [flutter-options]

Commands:
  init                     Set up your project for safe .env usage
  run                      Proxy to: flutter run  + .env vars injected
  build <target>           Proxy to: flutter build + .env vars injected
  test                     Proxy to: flutter test + .env vars injected
  <any flutter command>    All flutter subcommands are supported

Examples:
  flutenv init                         # add .env to .gitignore, warn if in assets
  flutenv run                          # flutter run with .env vars auto-injected
  flutenv run -d chrome                # pass any flutter flag
  flutenv build apk --release          # works with build commands too
  flutenv test                         # works with flutter test
  flutenv run --dart-define=FOO=bar    # manual defines take precedence over .env

How it works:
  1. Reads .env from the current working directory
  2. Converts KEY=VALUE lines to --dart-define=KEY=VALUE
  3. Skips keys you have already provided manually
  4. Spawns: flutter <your-args> <env-dart-defines>

.env format:
  API_KEY=super_secret_key
  API_URL="https://api.example.com"
  # full-line comments are ignored
  DEBUG=true   # inline comments are stripped

Install:
  dart pub global activate --source path /path/to/flutenv
  dart pub global activate flutenv    (once published to pub.dev)
''');
}
