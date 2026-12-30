import 'package:flutter/material.dart';
/// Completion celebration rendered only from server payload values.
/// No locally invented rewards; reduced-motion disables decorative motion.
class CompletionCelebration extends StatelessWidget {
  const CompletionCelebration({super.key, required this.arabic, required this.stars,
    required this.coins, required this.hints, this.reduceMotion=false,
    this.onNextDaily, this.onShare});
  final bool arabic; final int stars; final int coins; final int hints;
  final bool reduceMotion; final VoidCallback? onNextDaily; final VoidCallback? onShare;
  static String shareText({required bool arabic, required int stars, required int coins}) =>
    arabic ? 'كملت بازل النهاردة في PuzzleQuest بـ $stars نجوم وكسبت $coins عملة!'
           : 'I completed today\'s PuzzleQuest puzzle with $stars stars and earned $coins coins!';
  @override Widget build(BuildContext context) {
    final title = arabic ? 'أحسنت! كملت البازل' : 'Well done! Puzzle complete';
    return Semantics(liveRegion:true, label:title, child: Card(child: Padding(
      padding: const EdgeInsets.all(20), child: Column(mainAxisSize:MainAxisSize.min, children:[
        Icon(Icons.emoji_events, size: reduceMotion?40:56, color: Colors.amber),
        Text(title, style: Theme.of(context).textTheme.headlineSmall),
        Row(mainAxisAlignment:MainAxisAlignment.center, children:[
          for(var i=0;i<3;i++) Icon(i<stars?Icons.star:Icons.star_border, color:Colors.amber)]),
        Text(arabic ? '+$coins عملة · +$hints تلميح' : '+$coins coins · +$hints hints'),
        Wrap(spacing:12, children:[
          if(onNextDaily!=null) FilledButton(onPressed:onNextDaily,
            child:Text(arabic?'بازل بكرة':'Tomorrow\'s puzzle')),
          if(onShare!=null) OutlinedButton(onPressed:onShare,
            child:Text(arabic?'شارك النتيجة':'Share result')),
        ]),
      ]))));
  }
}
