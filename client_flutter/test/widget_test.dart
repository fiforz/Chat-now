// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';

import 'package:chat_now/main.dart';
import 'package:chat_now/src/api_client.dart';
import 'package:chat_now/src/app_environment.dart';

void main() {
  testWidgets('Login page smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: LoginPage(
          api: ApiClient(),
          onSignedIn: (_, __) async {},
        ),
      ),
    );

    expect(find.text('Chat-now'), findsOneWidget);
    expect(find.text(AppEnvironment.apiBaseUrl), findsOneWidget);
  });
}
