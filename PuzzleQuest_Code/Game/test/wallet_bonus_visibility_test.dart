import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/screens/screens.dart';

void main(){
  test('x2 doubling offered for first (500) and repeat (50) base awards',(){
    for(final base in [500,50]){
      final result={'coins_awarded':base,'bonus_coins_claimed':false,
        'double_reward_claimed':false,'double_reward_coins':base};
      expect(shouldOfferDoubleReward(result,alreadyClaimed:false,
        authenticated:true,offline:false,adsAllowed:true),isTrue);
    }
  });
  test('x2 doubling hidden when claimed, bonused, zero, or ads not allowed',(){
    final completed={'coins_awarded':50,'bonus_coins_claimed':false,
      'double_reward_claimed':false,'double_reward_coins':50};
    bool offer(Map<String,dynamic> r,{bool claimed=false,bool auth=true,
        bool offline=false,bool ads=true})=>shouldOfferDoubleReward(r,
      alreadyClaimed:claimed,authenticated:auth,offline:offline,adsAllowed:ads);
    expect(offer(completed,claimed:true),isFalse);
    expect(offer({...completed,'double_reward_claimed':true}),isFalse);
    expect(offer({...completed,'bonus_coins_claimed':true}),isFalse);
    expect(offer({...completed,'coins_awarded':0,'double_reward_coins':0}),isFalse);
    expect(offer({...completed,'double_reward_coins':0}),isFalse);
    expect(offer(completed,ads:false),isFalse); // ad-free/suppressed players
    expect(offer(completed,offline:true),isFalse);
    expect(offer(completed,auth:false),isFalse);
  });
}
