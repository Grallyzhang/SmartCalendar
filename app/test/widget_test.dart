import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_calendar/app.dart';

void main() {
  testWidgets('App smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const SmartCalendarApp());
    await tester.pump();
    // 未登录时展示登录页
    expect(find.byType(MaterialApp), findsOneWidget);
  });
}
