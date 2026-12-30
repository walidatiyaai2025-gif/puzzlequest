import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/widgets/completion_celebration.dart';
void main(){ testWidgets('shows server rewards only',(t)async{
  await t.pumpWidget(const MaterialApp(home:Scaffold(body:CompletionCelebration(
    arabic:false,stars:3,coins:200,hints:1,reduceMotion:true))));
  expect(find.textContaining('200 coins'),findsOneWidget);
  expect(CompletionCelebration.shareText(arabic:false,stars:3,coins:200),contains('3 stars'));
});}
