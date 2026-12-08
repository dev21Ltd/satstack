import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:satstack/widgets.dart';

void main() {
  testWidgets('export explains the JSON password and offers to set it', (tester) async {
    bool? choice;

    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) {
        return Scaffold(
          body: TextButton(
            onPressed: () async {
              choice = await showDialog<bool>(
                context: context,
                builder: (context) => const JsonPasswordNeededDialog(isDarkMode: true),
              );
            },
            child: const Text('open'),
          ),
        );
      }),
    ));

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('JSON password needed'), findsOneWidget);
    expect(find.textContaining('locks the backup file'), findsOneWidget);
    expect(find.textContaining('app PIN only opens SatStack'), findsOneWidget);

    await tester.tap(find.text('Set JSON password'));
    await tester.pumpAndSettle();
    expect(choice, isTrue);
    expect(find.text('JSON password needed'), findsNothing);
  });

  testWidgets('import asks for the password from the export', (tester) async {
    String? entered;

    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) {
        return Scaffold(
          body: TextButton(
            onPressed: () async {
              entered = await showDialog<String>(
                context: context,
                builder: (context) => const JsonPasswordEntryDialog(isDarkMode: true),
              );
            },
            child: const Text('open'),
          ),
        );
      }),
    ));

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.textContaining('when you exported this file'), findsOneWidget);
    expect(find.textContaining('app PIN only opens SatStack'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'short');
    await tester.tap(find.text('Import'));
    await tester.pump();
    expect(find.textContaining('at least'), findsOneWidget);
    expect(entered, isNull);

    await tester.enterText(find.byType(TextField), 'backup-pass');
    await tester.tap(find.text('Import'));
    await tester.pumpAndSettle();
    expect(entered, 'backup-pass');
  });
}
