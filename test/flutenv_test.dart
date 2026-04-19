import 'package:flutenv/flutenv.dart';
import 'package:test/test.dart';

void main() {
  group('parseEnvFile', () {
    test('parses simple KEY=VALUE pairs', () {
      final result = parseEnvFile('FOO=bar\nBAZ=qux');
      expect(result, {'FOO': 'bar', 'BAZ': 'qux'});
    });

    test('strips double-quoted values', () {
      final result = parseEnvFile('KEY="hello world"');
      expect(result['KEY'], 'hello world');
    });

    test('strips single-quoted values', () {
      final result = parseEnvFile("KEY='hello world'");
      expect(result['KEY'], 'hello world');
    });

    test('ignores comment lines', () {
      final result = parseEnvFile('# this is a comment\nFOO=bar');
      expect(result, {'FOO': 'bar'});
    });

    test('ignores blank lines', () {
      final result = parseEnvFile('\n\nFOO=bar\n\n');
      expect(result, {'FOO': 'bar'});
    });

    test('strips inline comments', () {
      final result = parseEnvFile('FOO=bar # this is ignored');
      expect(result['FOO'], 'bar');
    });

    test('preserves # inside quoted value', () {
      final result = parseEnvFile('FOO="bar#baz"');
      expect(result['FOO'], 'bar#baz');
    });

    test('handles Windows CRLF line endings', () {
      final result = parseEnvFile('FOO=bar\r\nBAZ=qux\r\n');
      expect(result, {'FOO': 'bar', 'BAZ': 'qux'});
    });

    test('handles value with equals sign', () {
      final result = parseEnvFile('TOKEN=abc=def==ghi');
      expect(result['TOKEN'], 'abc=def==ghi');
    });

    test('returns empty map for empty content', () {
      final result = parseEnvFile('');
      expect(result, isEmpty);
    });

    test('trims key whitespace', () {
      final result = parseEnvFile('  KEY  =value');
      expect(result.containsKey('KEY'), isTrue);
      expect(result['KEY'], 'value');
    });
  });
}
