import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:satstack/constants.dart';
import 'package:satstack/services.dart';

void main() {
  test('user agent follows the pubspec marketing version', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(r'^version:\s*([0-9]+\.[0-9]+\.[0-9]+)', multiLine: true)
        .firstMatch(pubspec);
    expect(match, isNotNull, reason: 'pubspec.yaml must declare version: x.y.z+build');

    final version = match!.group(1)!;
    expect(satstackVersion, version);
    expect(
      ApiService.userAgent,
      'SatStack/$version (https://github.com/dev21Ltd/satstack)',
    );
    expect(ApiService.userAgent, isNot(contains('1.0.1')));
  });
}
